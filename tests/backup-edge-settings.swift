// Run tests/backup-edge-settings.zsh. No app launch, network or paired device.
import Foundation
import SwiftUI

extension Color { static let pine = Color.green }

@main struct ArchiveSettingsChecks {
    @MainActor static func main() throws {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let output = root.appendingPathComponent("PhysicsInkUpdates.json")
        let suite = "io.test.settings." + UUID().uuidString
        let store = UserDefaults(suiteName: suite)!
        defer { store.removePersistentDomain(forName: suite) }
        let release = ReleaseInfo(version:"1.0", build:13, personal:true)
        func check(_ value: Bool, _ label: String) throws {
            guard value else { throw InkError.problem("FAIL " + label) }
            print("PASS",label)
        }
        func read() throws -> UpdateNotice {
            let data = try Data(contentsOf:output)
            let fields = try JSONSerialization.jsonObject(with:data) as! [String:Any]
            guard Set(fields.keys) == ["schema","build","automatic","active","request","published"] else {
                throw InkError.problem("USB notice contains unexpected fields")
            }
            return try JSONDecoder().decode(UpdateNotice.self,from:data)
        }
        let app = UpdateSettings(release:release,store:store,root:root)
        app.change(false)
        app.checkOnce()
        let request = try read()
        try check(request.active && !request.automatic && !request.request.isEmpty, "foreground stays busy after request")
        let start = Date().timeIntervalSince1970 - 23 * 3600
        store.set(start, forKey:"requestedAt")
        let resumed = UpdateSettings(release:release,store:store,root:root)
        resumed.activate(true)
        try check(try read().published == start, "relaunch leaves the original request timestamp intact")
        resumed.activate(false)
        let idle = try read()
        try check(!idle.active && idle.published == start && idle.request == request.request,
                  "background does not extend a one-shot grant")
        resumed.cancel()
        try check(try read().request.isEmpty && store.object(forKey:"requestedBuild") == nil,
                  "cancel clears the request and its build")
        for age in [86401.0,-120.0] {
            app.checkOnce()
            store.set(Date().timeIntervalSince1970 - age,forKey:"requestedAt")
            let stale = UpdateSettings(release:release,store:store,root:root)
            stale.activate(false)
            try check(try read().request.isEmpty && stale.request == nil, "invalid one-shot age \(age)")
        }
        app.checkOnce()
        let upgraded = UpdateSettings(release:.init(version:"1.1",build:14,personal:true),store:store,root:root)
        upgraded.activate(false)
        try check(try read().request.isEmpty && !upgraded.automatic,"upgrade preserves opt-out and consumes old request")
        upgraded.change(true)
        let failure = UpdateNotice(build:14,automatic:false,active:true,request:nil,date:Date(timeIntervalSince1970:.nan))
        do { try failure.publish(in:root) } catch {}
        try check(!fm.fileExists(atPath:output.path),"failed publication revokes an earlier idle grant")
        let unrelated = Data("unrelated".utf8)
        try unrelated.write(to:output)
        do { try failure.publish(in:root) } catch {}
        try check(try Data(contentsOf:output) == unrelated,"unrelated document survives failed publication")
        try fm.removeItem(at:output)
        try fm.createDirectory(at:output,withIntermediateDirectories:false)
        upgraded.activate(true)
        try check(upgraded.warning != nil && fm.fileExists(atPath:output.path),
                  "unwritable update location warns without deleting its contents")
        try fm.removeItem(at:output)
        upgraded.activate(true)
        try check(try read().active && upgraded.warning == nil,"retry records active state and clears warning")
        try fm.removeItem(at:output)
        let external = ReleaseInfo(version:"1.1",build:14,personal:false)
        let publicApp = UpdateSettings(release:external,store:store,root:root)
        publicApp.checkOnce()
        publicApp.activate(false)
        try check(!fm.fileExists(atPath:output.path) && publicApp.request == nil,"non-personal builds publish nothing")
        let note = "模拟隐私 123?&/#"
        let privateText = FeedbackText(topic:.math,text:note,version:release)
        let publicText = FeedbackText(topic:.math,text:note,version:external)
        let query = URLComponents(url:privateText.issueURL!,resolvingAgainstBaseURL:false)?.queryItems
        try check(query == [URLQueryItem(name:"title",value:privateText.subject)] && publicText.issueURL == nil,
                  "private issue link has only a fixed topic and never receives the draft")
        let long = FeedbackText(topic:.file,text:String(repeating:"试",count:1601),version:release)
        try check(!long.valid && long.issueURL == nil, "over-limit draft cannot start a GitHub submission")
    }
}

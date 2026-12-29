import Foundation
import SwiftUI
import UIKit
extension Color {
    static let pine=Color(red:0.045,green:0.345,blue:0.31)
}
@main struct SupportProbe {
    @MainActor static func main()async throws {
        let dir=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let file=dir.appendingPathComponent("PhysicsInkUpdates.json")
        let suite="com.lzy.PhysicsInk.UpdateFixture."+UUID().uuidString
        guard let store=UserDefaults(suiteName:suite) else {exit(1)}
        defer {store.removePersistentDomain(forName:suite)}
        let version=ReleaseInfo(version:"1.0",build:3,personal:true)
        let app=UpdateSettings(release:version,store:store,root:dir)
        var n=0
        func check(_ a:Bool,_ b:String) throws {
            if !a {throw InkError.problem("FAIL "+b)}
            n+=1;print("PASS",b)
        }
        func read()throws->UpdateNotice {
            let data=try Data(contentsOf:file)
            let parsed=try JSONDecoder().decode(UpdateNotice.self,from:data)
            let json=try JSONSerialization.jsonObject(with:data) as? [String:Any]
            try check(json?.count==6 && parsed.schema==1 && parsed.published>0 && data.count<4096,"limited protocol")
            return parsed
        }
        app.activate(true)
        let first=try read()
        try check(first.automatic && first.active && first.build==3 && first.request.isEmpty,"foreground blocked")
        app.change(false);app.activate(false)
        let off=try read()
        try check(!off.automatic && !off.active && off.request.isEmpty,"off and idle")
        app.checkOnce()
        let once=try read()
        try check(UUID(uuidString:once.request) != nil && !once.automatic,"explicit request")
        let other=UpdateSettings(release:version,store:store,root:dir)
        try check(!other.automatic && other.request==app.request,"settings persist across relaunch")
        app.cancel()
        try check(try read().request.isEmpty,"cancel request")
        app.checkOnce()
        store.set(Date().timeIntervalSince1970-90001,forKey:"requestedAt")
        let stale=UpdateSettings(release:version,store:store,root:dir)
        stale.activate(false)
        try check(try read().request.isEmpty,"expired request")
        app.checkOnce()
        let next=UpdateSettings(release:.init(version:"1.1",build:4,personal:true),store:store,root:dir)
        next.activate(true)
        try check(try read().request.isEmpty,"new build consumes request")
        try FileManager.default.removeItem(at:file)
        let publicApp=UpdateSettings(release:.init(version:"1.1",build:4,personal:false),store:store,root:dir)
        publicApp.activate(true)
        try check(!FileManager.default.fileExists(atPath:file.path),"other distribution channels never publish USB settings")
        for topic in FeedbackTopic.allCases {
            let note=FeedbackText(topic:topic,text:"  模拟私密内容 v₀² / +? & γ \n",version:version)
            let url=note.issueURL!
            let plain=url.absoluteString.removingPercentEncoding ?? ""
            try check(url.host=="github.com" && url.scheme=="https" && url.path.hasSuffix("/physics-ink-ipad/issues/new") &&
                !plain.contains("模拟私密") && !plain.contains("body=") && note.valid && note.body.contains("v₀²") &&
                note.body.contains("1.0（3）"),topic.rawValue)
        }
        try check(!FeedbackText(topic:.pen,text:" \n ",version:version).valid,"no empty feedback")
        print("Checks passed",n)
        // Same self-check used on a physical iPad; all pages are generated.
        let board=BoardSession()
        board.connect()
        let report=dir.appendingPathComponent("InkCheck.json")
        for _ in 0..<450 {
            if FileManager.default.fileExists(atPath:report.path) {break}
            try await Task.sleep(nanoseconds:100_000_000)
        }
        let bytes=try Data(contentsOf:report)
        guard let obj=(try JSONSerialization.jsonObject(with:bytes)) as? [String:Any] else {exit(1)}
        print(String(decoding:bytes,as:UTF8.self))
        try check(obj["success"] as? Bool == true,"complete in-app startup check")
        exit(0)
    }
}

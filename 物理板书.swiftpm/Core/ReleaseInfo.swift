import Foundation

/// This is the whole USB update protocol. Never include a page or feedback draft.
struct UpdateNotice:Codable,Equatable,Sendable {
    let schema:Int
    let build:Int
    let automatic:Bool
    let active:Bool
    let request:String
    let published:Double
    init(build:Int,automatic:Bool,active:Bool,request:UUID?,date:Date,requestedAt:Double?=nil) {
        self.schema=1;self.build=build;self.automatic=automatic;self.active=active
        self.request=request?.uuidString ?? ""
        // The v1 Mac reader uses published as the start of a one-shot grant.
        // A new foreground/background notice must never extend that grant.
        self.published = !automatic && request != nil ? (requestedAt ?? date.timeIntervalSince1970) : date.timeIntervalSince1970
    }
    func publish(in directory:URL)throws {
        let output=directory.appendingPathComponent("PhysicsInkUpdates.json")
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys]
        do {
            try encoder.encode(self).write(to:output,options:.atomic)
        } catch {
            // An atomic-write failure leaves the previous notice in place.
            // Revoke a still-authorizing notice if possible (e.g. disk full).
            // Never remove a directory, link or unrelated document.
            if let info = try? output.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
               info.isRegularFile == true, info.isSymbolicLink == false,
               let size = info.fileSize, (1...4096).contains(size),
               let data = try? Data(contentsOf:output),
               let old = try? JSONDecoder().decode(Self.self,from:data),
               old.schema == 1, !old.active, old.automatic || !old.request.isEmpty {
                try? FileManager.default.removeItem(at:output)
            }
            throw error
        }
    }
}

struct ReleaseInfo:Equatable,Sendable {
    static let current=Self(bundle:Bundle.main)
    let version:String
    let build:Int
    let personal:Bool
    var display:String {"\(version)（\(build)）"}
    init(bundle:Bundle) {
        self.version=bundle.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.0"
        self.build=Int(bundle.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "") ?? 0
        self.personal=bundle.bundleIdentifier=="com.lzy.PhysicsInk.Pad" &&
            bundle.url(forResource:"embedded",withExtension:"mobileprovision") != nil
    }
    init(version:String,build:Int,personal:Bool){
        self.version=version; self.build=build; self.personal=personal
    }
}

enum FeedbackTopic:String,CaseIterable,Identifiable {
    case math="公式与角标", recognition="文字与希腊字母", layout="格子与位置"
    case pen="书写与记号笔",file="保存与导出",update="安装与更新",other="其他建议"
    var id:String {rawValue}
}
struct FeedbackText {
    static let limit = 1600
    let topic:FeedbackTopic
    let text:String
    let version:ReleaseInfo
    var detail:String {text.trimmingCharacters(in:.whitespacesAndNewlines)}
    var valid:Bool {!detail.isEmpty && detail.count <= Self.limit}
    var subject:String {"[书圣模拟器] "+topic.rawValue}
    var body:String {detail+"\n\n书圣模拟器 "+version.display+" · "+topic.rawValue}
    // Only the fixed topic goes in the URL. The user pastes the draft and
    // confirms publication in GitHub. No private content in browser history.
    var issueURL:URL? {
        guard version.personal, valid else {return nil}
        var parts=URLComponents()
        parts.scheme="https";parts.host="github.com"
        parts.path="/xyxjxyxj11-stack/physics-ink-ipad/issues/new"
        parts.queryItems=[URLQueryItem(name:"title",value:subject)]
        return parts.url
    }
}

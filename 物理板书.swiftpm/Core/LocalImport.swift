#if os(iOS)
import Foundation
import CoreGraphics
import CoreText
import CryptoKit
import PDFKit
import UIKit

// Access a Files URL only while staging the selected item. Reviews and retries
// use our private copy so a provider change cannot silently swap an exam.
enum LocalInput: String, Sendable { case pdf, font }

// A normal 256 MiB archive also contains its manifest, ink and corrections.
// Reserve 1 MiB when deciding whether to review an import. This is advisory,
// not a size cap on PDFs. The large-file format can hold one whole original.
enum PDFBackupAdvice: Equatable {
    case separate, unavailable
    static let reviewBytes = (256 - 1) * 1_048_576
    static let originalLimit = 512 * 1_048_576
}

struct InputFile: Identifiable, Sendable {
    let id = UUID()
    let name: String
    var title = ""
    var english = false
    var pages = 0
    var bytes = 0
    var digest = ""
    var issue: String?
    var repeated = false
    var selected = true
    var preview: Data?
    var valid: Bool { issue == nil && !digest.isEmpty }
    var backupAdvice: PDFBackupAdvice? {
        guard valid, pages > 0, bytes >= PDFBackupAdvice.reviewBytes else { return nil }
        return bytes > PDFBackupAdvice.originalLimit ? .unavailable : .separate
    }
}

final class ImportFolder: Sendable {
    let root: URL
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("PhysicsInk-Selection-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    }
    deinit { try? FileManager.default.removeItem(at: root) }
    func url(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString) }
}

struct InputReview: Identifiable, Sendable {
    let id = UUID()
    let folder: ImportFolder
    let kind: LocalInput
    var files: [InputFile]
    var accepted: [InputFile] { files.filter { $0.valid && $0.selected } }
    var totalPages: Int { accepted.reduce(0) { $0 + $1.pages } }
    var hasFailures: Bool { files.contains { !$0.valid } }
    var canSkipReview: Bool {
        kind == .pdf && files.count == 1 && accepted.count == 1 && !files[0].repeated
            && !exceedsBackupLimit(existingPages:0, existingBytes:0)
    }
    enum BackupNotice: Equatable {
        case originals(separate: Int, unavailable: Int)
        case pageCount, combinedSize
    }
    // Count each checked attempt, even if the same PDF was selected twice.
    // File-specific guidance takes precedence over a generic notebook warning.
    func backupNotice(existingPages: Int, existingBytes: Int64) -> BackupNotice? {
        guard kind == .pdf else { return nil }
        var pagesLeft = 2_048 - max(0, existingPages)
        var bytesLeft = Int64(PDFBackupAdvice.reviewBytes) - max(0, existingBytes)
        var separate = 0, unavailable = 0
        var tooManyPages = false, nearCapacity = false
        for item in files where item.valid && item.selected {
            switch item.backupAdvice {
            case .separate: separate += 1
            case .unavailable: unavailable += 1
            case nil: break
            }
            if item.pages > pagesLeft { tooManyPages = true }
            else { pagesLeft -= item.pages }
            if Int64(item.bytes) >= bytesLeft { nearCapacity = true }
            else { bytesLeft -= Int64(item.bytes) }
        }
        if separate + unavailable > 0 { return .originals(separate:separate, unavailable:unavailable) }
        if tooManyPages { return .pageCount }
        return nearCapacity ? .combinedSize : nil
    }
    func exceedsBackupLimit(existingPages: Int, existingBytes: Int64) -> Bool {
        backupNotice(existingPages:existingPages, existingBytes:existingBytes) != nil
    }
    static func title(_ name: String) -> String {
        let s = name.components(separatedBy: .controlCharacters).joined(separator: " ")
            .replacingOccurrences(of: "/", with: " ").replacingOccurrences(of: "\\", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return "未命名试卷" }
        // Preserve distinguishing suffixes such as the exam session and paper
        // number, while respecting the archive's 140-character title limit.
        return s.count <= 140 ? s : String(s.prefix(100)) + "…" + String(s.suffix(39))
    }

    static func prepare(_ urls: [URL], kind: LocalInput, known: Set<String> = [],
                        authorized: Bool = false,
                        progress: @escaping @Sendable (Int,Int) async -> Void = {_,_ in}) async throws -> InputReview {
        guard !urls.isEmpty else { throw CancellationError() }
        guard kind != .font || authorized else { throw InkError.problem("请先确认字体授权。") }
        let worker = Task.detached(priority: .userInitiated) { () throws -> InputReview in
            let folder = try ImportFolder()
            var files = [InputFile](), seen = known
            for (n, url) in urls.enumerated() {
                try Task.checkCancellation()
                await progress(n+1,urls.count)
                let stem = title(url.deletingPathExtension().lastPathComponent)
                let name = kind == .pdf && stem == "未命名试卷" ? stem + ".pdf" : title(url.lastPathComponent)
                var entry = InputFile(name:name, title:stem)
                let file = folder.url(entry.id)
                do {
                    try autoreleasepool {
                        let copied = try readScoped(url, to: file, kind: kind)
                        entry.digest = copied.0
                        entry.bytes = copied.1
                        switch kind {
                        case .pdf: try inspectPDF(file, entry: &entry)
                        case .font:
                            let data = try Data(contentsOf: file, options: .mappedIfSafe)
                            let face = try InkRenderer.inspectFont(data)
                            entry.title = face.title
                            entry.english = face.english
                            entry.preview = fontPreview(data, english: face.english)
                        }
                        entry.repeated = !seen.insert(entry.digest).inserted
                        if entry.repeated {
                            entry.selected = false
                            if kind == .font { entry.issue = "与已选或已导入的字体相同" }
                        }
                    }
                } catch is CancellationError { throw CancellationError() }
                catch {
                    entry.issue = (error as? InkError)?.localizedDescription ?? "文件暂时无法读取，请检查下载状态和可用空间。"
                    entry.selected = false
                }
                if !entry.valid { try? FileManager.default.removeItem(at: file) }
                files.append(entry)
            }
            try Task.checkCancellation()
            return InputReview(folder: folder, kind: kind, files: files)
        }
        return try await withTaskCancellationHandler(operation: {
            let batch = try await worker.value
            try Task.checkCancellation()
            return batch
        }, onCancel: { worker.cancel() })
    }

    private static func readScoped(_ url: URL, to target: URL, kind: LocalInput) throws -> (String, Int) {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        var coordinatorError: NSError?
        var copy: Result<(String, Int),Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinatorError) { local in
            copy = Result {
                let attrs = try local.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard attrs.isRegularFile == true, attrs.isSymbolicLink != true else { throw InkError.problem("请选择单个文件。") }
                try Task.checkCancellation()
                let source = try FileHandle(forReadingFrom: local)
                defer { try? source.close() }
                try Data().write(to: target, options: .withoutOverwriting)
                let output = try FileHandle(forWritingTo: target)
                defer { try? output.close() }
                var hash = SHA256(), bytes = 0
                while let part = try autoreleasepool(invoking: { try source.read(upToCount: 1_048_576) }), !part.isEmpty {
                    try Task.checkCancellation()
                    bytes += part.count
                    if kind == .font && bytes >= 36_000_000 { throw InkError.problem("单个字体需小于 36 MB。") }
                    try output.write(contentsOf: part)
                    hash.update(data: part)
                }
                guard bytes > 0 else { throw InkError.problem("文件是空的。") }
                try output.synchronize()
                return (hash.finalize().map { String(format:"%02x", $0) }.joined(), bytes)
            }
        }
        if let coordinatorError { throw coordinatorError }
        guard let copy else { throw InkError.problem("没有读取到这个文件。") }
        return try copy.get()
    }

    private static func inspectPDF(_ url: URL, entry: inout InputFile) throws {
        guard let doc = CGPDFDocument(url as CFURL), doc.isUnlocked, doc.numberOfPages > 0 else {
            throw InkError.problem("PDF 受密码保护、内容损坏或没有可读页面。")
        }
        entry.pages = doc.numberOfPages
        for i in 1...doc.numberOfPages {
            try Task.checkCancellation()
            guard let page = doc.page(at: i) else { throw InkError.problem("无法读取第 \(i) 页。") }
            let box = page.getBoxRect(.cropBox).intersection(page.getBoxRect(.mediaBox))
            let ratio = page.rotationAngle % 180 == 0 ? box.width/box.height : box.height/box.width
            guard (1...100_000).contains(box.width), (1...100_000).contains(box.height),
                  (0.15...6).contains(ratio) else { throw InkError.problem("第 \(i) 页尺寸异常。") }
            if i == 1 {
                let bounds = CGRect(x: 0,y: 0,width: 104,height: 128)
                entry.preview = thumbnail(bounds) { ctx in
                    // Quartz skips annotation appearances. Use PDFKit only
                    // for an annotated cover, and let it apply crop/rotation.
                    var annotations: CGPDFArrayRef?
                    if let dict = page.dictionary, CGPDFDictionaryGetArray(dict, "Annots", &annotations),
                       let annotations, CGPDFArrayGetCount(annotations) > 0,
                       let source = PDFDocument(url:url), let cover = source.page(at:0),
                       cover.annotations.contains(where: \.shouldDisplay) {
                        let size = page.rotationAngle % 180 == 0 ? box.size : CGSize(width:box.height,height:box.width)
                        let scale = min(bounds.width/size.width, bounds.height/size.height)
                        ctx.translateBy(x:bounds.midX-size.width*scale/2,y:bounds.midY-size.height*scale/2)
                        ctx.scaleBy(x:scale,y:scale)
                        withExtendedLifetime(source) { cover.draw(with:.cropBox,to:ctx) }
                        return
                    }
                    ctx.concatenate(page.getDrawingTransform(.cropBox,rect:bounds,rotate:0,preserveAspectRatio:true))
                    ctx.drawPDFPage(page)
                }
            }
        }
    }
    // Core Text draws from the approved face in memory only. Do not register
    // a user's font globally or resolve an unrelated installed family by name.
    static func fontPreview(_ data: Data, english: Bool = false) -> Data? {
        guard let provider = CGDataProvider(data: data as CFData), let face = CGFont(provider) else { return nil }
        let ct = CTFontCreateWithGraphicsFont(face, english ? 36 : 40,nil,nil)
        // Some approved Latin faces contain just one case. Preview their
        // actual glyphs, without substituting letters from a system font.
        func supported(_ sample: String) -> String {
            var characters = Array(sample.utf16)
            let count = characters.count
            var glyphs = [CGGlyph](repeating:0, count:count)
            _ = CTFontGetGlyphsForCharacters(ct, &characters, &glyphs, count)
            return String(zip(sample, glyphs).compactMap { $0.1 == 0 ? nil : $0.0 })
        }
        let sample: String
        if english {
            guard let latin = ["Physics", "PHYSICS", "physics"].first(where:{ supported($0) == $0 }) else { return nil }
            sample = latin
        } else {
            sample = String(supported("物理与运动力速度").prefix(5))
            guard !sample.isEmpty else { return nil }
        }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: sample,
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): ct]))
        return thumbnail(CGRect(x:0,y:0,width:222,height:60)) { ctx in
            let width = CTLineGetTypographicBounds(line, nil, nil, nil)
            if width > 206 { ctx.scaleBy(x:206/width,y:206/width) }
            ctx.textPosition = CGPoint(x:8,y:14)
            CTLineDraw(line,ctx)
        }
    }
    private static func thumbnail(_ rect: CGRect, draw: (CGContext)->Void) -> Data? {
        guard let context = CGContext(data:nil,width:Int(rect.width),height:Int(rect.height),bitsPerComponent:8,
            bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return nil}
        context.setFillColor(gray:1,alpha:1);context.fill(rect)
        context.setFillColor(gray:0.12,alpha:1)
        draw(context)
        return context.makeImage().flatMap { UIImage(cgImage:$0).pngData() }
    }
}

// A digest is also the filename of a confirmed import. No incoming filename
// or archive field can specify a path. Pre-English shelves have no language
// field. A missing value always means Chinese, including the approved v1 copy.
struct UserFace: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let title: String
    let legacy: Bool
    var english: Bool? = nil
    var valid: Bool {
        id.utf8.count == 64 && id.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
            && !title.isEmpty && title.count <= 160 && !(legacy && english == true)
    }
    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format:"%02x", $0) }.joined()
    }
    func url(in folder: URL) -> URL {
        precondition(valid)
        let file = legacy ? InkRenderer.approvedCopy : "Confirmed-" + id + ".font"
        return folder.appendingPathComponent(file)
    }
    static func data(at url: URL) throws -> Data {
        let size = try url.resourceValues(forKeys:[.fileSizeKey, .isRegularFileKey,.isSymbolicLinkKey])
        guard size.isRegularFile == true, size.isSymbolicLink != true,
              let bytes=size.fileSize, (1..<36_000_000).contains(bytes) else { throw FaceShelf.badData }
        return try Data(contentsOf:url,options:.mappedIfSafe)
    }
    func read(in folder: URL) throws -> Data {
        guard valid else { throw FaceShelf.badData }
        let data=try Self.data(at:url(in:folder))
        guard Self.digest(data)==id else { throw FaceShelf.badData }
        let inspected=try InkRenderer.inspectFont(data)
        guard inspected.title==title, inspected.english==(english == true) else { throw FaceShelf.badData }
        return data
    }
}

struct FaceShelf: Codable, Sendable {
    var faces=[UserFace]()
    var active:String?
    var activeEnglish:String?
    static var badData: InkError { .problem("个人字体副本已变化，原笔记未动。请重新选择已授权的文件。") }
    private static func index(_ folder:URL) -> URL {folder.appendingPathComponent("ApprovedFonts-v2.json")}
    private var valid:Bool {
        func matches(_ id:String?, english:Bool) -> Bool {
            let language = faces.filter { ($0.english == true) == english }
            return language.isEmpty ? id == nil : language.contains { $0.id == id }
        }
        return Set(faces.map(\.id)).count==faces.count && faces.allSatisfy(\.valid)
            && faces.filter(\.legacy).count<=1 && matches(active, english:false) && matches(activeEnglish, english:true)
    }
    static func read(_ folder:URL) throws -> Self {
        let file=index(folder)
        if let bytes=try LocalPaperStorage(root:folder).bytes(file) {
            let shelf=try JSONDecoder().decode(Self.self,from:bytes)
            guard shelf.valid else {throw badData}
            return shelf
        }
        // Upgrade without disturbing a pre-existing approved single copy.
        let old=folder.appendingPathComponent(InkRenderer.approvedCopy)
        guard let data=try? UserFace.data(at:old),
              let inspected=try? InkRenderer.inspectFont(data), !inspected.english else {return Self()}
        let face=UserFace(id:UserFace.digest(data),title:inspected.title,legacy:true)
        return Self(faces:[face],active:face.id)
    }
    func write(_ folder:URL) throws {
        guard valid else {throw Self.badData}
        _ = try LocalPaperStorage(root:folder).regularFileIfPresent(Self.index(folder))
        try JSONEncoder().encode(self).write(to:Self.index(folder),options:.atomic)
    }

    // The catalog is published last. A failed batch is never visible, and
    // an interrupted installation can reuse an identical unpublished copy.
    func installing(_ input:InputReview,in folder:URL) throws -> Self {
        let entries=input.accepted
        guard input.kind == .font, let first=entries.first else {throw Self.badData}
        var next=self, known=Set(faces.map(\.id)), created=[URL]()
        let fm=FileManager.default
        do {
            for entry in entries {
                try Task.checkCancellation()
                let face=UserFace(id:entry.digest,title:entry.title,legacy:false,english:entry.english ? true : nil)
                guard face.valid, known.insert(face.id).inserted else {throw Self.badData}
                let file=face.url(in:folder)
                if try !LocalPaperStorage(root:folder).regularFileIfPresent(file) {
                    guard try LocalPaperStorage(root:input.folder.root).isRegular(input.folder.url(entry.id)) else { throw Self.badData }
                    try fm.linkItem(at:input.folder.url(entry.id),to:file)
                    created.append(file)
                }
                // Only one mapped file is alive at a time, even for a large selection.
                try autoreleasepool { _=try face.read(in:folder) }
                next.faces.append(face)
            }
            // Apply only the first checked face. A second language keeps its
            // previous choice, or remembers its first import for later use.
            if first.english { next.activeEnglish=first.digest }
            else { next.active=first.digest }
            if next.active == nil { next.active=next.faces.first { $0.english != true }?.id }
            if next.activeEnglish == nil { next.activeEnglish=next.faces.first { $0.english == true }?.id }
            try Task.checkCancellation()
            try next.write(folder)
            return next
        } catch {
            for url in created { try? fm.removeItem(at:url) }
            throw error
        }
    }
    mutating func remove(_ face:UserFace,in folder:URL) throws {
        guard face.valid, let i=faces.firstIndex(of:face) else {throw Self.badData}
        let file=face.url(in:folder)
        let present=try LocalPaperStorage(root:folder).regularFileIfPresent(file)
        var next=self
        next.faces.remove(at:i)
        if active==face.id { next.active=next.faces.first { $0.english != true }?.id }
        if activeEnglish==face.id { next.activeEnglish=next.faces.first { $0.english == true }?.id }
        try next.write(folder)
        do {
            if present {try FileManager.default.removeItem(at:file)}
        } catch {try write(folder);throw error}
        self=next
    }
}
#endif

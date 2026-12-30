import Foundation
import CoreGraphics
import ImageIO
import PencilKit
import CryptoKit

/// A .physicsink v1 file is the 8-byte marker, a 4-byte big-endian JSON length,
/// a versioned canonical Codable manifest, the declared payloads in sequence,
/// and a SHA-256 checksum of all preceding bytes. No paths come from the file.
/// The checksum detects damage. All decoded records are still untrusted inputs.
enum NotebookArchive {
    private static let marker = Data("PHYINK\r\n".utf8)
    private static let trailerSize = 32
    private static let mb = 1_048_576
    private static let maxSize = 256 * mb
    private static let maxManifest = 2 * mb
    private static let maxPages = 2_048

    enum Kind: String, Codable {
        case pdf, drawing, corrections, fixed
        func filename(_ uuid: UUID) -> String {
            let id = uuid.uuidString
            switch self {
            case .pdf: return id + ".pdf"
            case .drawing: return id + ".drawing"
            case .corrections: return "check-" + id + ".json"
            case .fixed: return "fixed-" + id + ".json"
            }
        }
        var limit: Int {
            switch self {
            case .pdf: return maxSize
            case .drawing: return 32 * mb
            case .corrections, .fixed: return 16 * mb
            }
        }
    }
    struct Entry: Codable {
        let kind: Kind
        let owner: UUID
        let bytes: Int
        var filename: String { kind.filename(owner) }
    }
    struct Manifest: Codable {
        let version: Int
        let pages: [Paper.Leaf]
        let selected: Int
        let assets: [Entry]
    }
    private struct Overrides: Decodable { let values: [Fragment] }
    private static var invalid: InkError { .problem("备份不完整或格式无效。请使用原始 .physicsink 文件。") }
    private static var tooLarge: InkError {
        .problem("备份超出本机处理范围。每份最多 2,048 页、256 MB，每页笔迹最多 32 MB，校对或固定记录最多 16 MB。")
    }

    private static func encode(_ manifest: Manifest) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(manifest)
    }

    private static func length(of url: URL) throws -> Int {
        let info = try FileManager.default.attributesOfItem(atPath: url.path)
        guard info[.type] as? FileAttributeType == .typeRegular,
              let size = info[.size] as? NSNumber, size.int64Value > 0 else { throw invalid }
        guard size.uint64Value <= maxSize else { throw tooLarge }
        return size.intValue
    }

    private static func verify(_ manifest: Manifest, bytes: Int) throws -> Int {
        guard manifest.version == 1 else {
            throw InkError.problem("此备份来自不同版本的书圣模拟器，当前版本无法读取。")
        }
        guard bytes <= maxManifest, manifest.pages.count <= maxPages,
              manifest.assets.count <= 4 * maxPages else { throw tooLarge }
        guard manifest.pages.indices.contains(manifest.selected) else { throw invalid }
        let pageIDs = Set(manifest.pages.map(\.id))
        let pdfIDs = Set(manifest.pages.compactMap(\.source))
        guard pageIDs.count == manifest.pages.count, pdfIDs.isDisjoint(with: pageIDs) else { throw invalid }
        for page in manifest.pages {
            if let text = page.pdfTitle {
                guard page.number == 1, text.count <= 140, text.utf8.count <= 2048,
                      text.rangeOfCharacter(from: .controlCharacters) == nil else { throw invalid }
            }
            if let digest = page.pdfDigest {
                guard page.number == 1, digest.utf8.count == 64,
                      digest.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { throw invalid }
            }
            if let count = page.pdfBytes { guard page.number == 1, count > 0 else { throw invalid } }
            if page.source == nil {
                guard page.number == 0 else { throw invalid }
            } else {
                guard (1...maxPages).contains(page.number) else { throw invalid }
            }
            if let grid = page.grid {
                guard (32...96).contains(grid.step), grid.step.truncatingRemainder(dividingBy: 4) == 0 else { throw invalid }
            }
            if let formulas=page.formulas,!formulas.isEmpty {
                let w:CGFloat = page.source==nil && page.portrait==true ? 834:1194
                let h:CGFloat = page.source==nil && page.portrait != true ? 834:1194
                guard (page.source != nil || page.portrait != nil),PlacedFormula.valid(formulas,in:.init(width:w,height:h)) else {throw invalid}
            }
            if let bands = page.bands, !bands.isEmpty {
                // A freehand page may contain explicit local formula guides.
                // They still require a pitch and validated, disjoint cells.
                guard let grid = page.grid else { throw invalid }
                let w: CGFloat = page.source == nil && page.portrait == true ? 834 : 1194
                let h: CGFloat = page.source == nil && page.portrait != true ? 834 : 1194
                guard FormulaBand.mapping(bands, cols: Int(w/grid.step), rows: Int(h/grid.step)) != nil else { throw invalid }
            }
        }
        var total = marker.count + 4 + bytes + trailerSize
        var names = Set<String>(), sources = Set<UUID>()
        for item in manifest.assets {
            guard item.bytes > 0, names.insert(item.filename).inserted else { throw invalid }
            guard item.bytes <= item.kind.limit, item.bytes <= maxSize - total else { throw tooLarge }
            total += item.bytes
            if item.kind == .pdf {
                guard pdfIDs.contains(item.owner) else { throw invalid }
                sources.insert(item.owner)
            } else if !pageIDs.contains(item.owner) { throw invalid }
        }
        guard sources == pdfIDs else { throw invalid }
        return total
    }

    private static func read(_ file: FileHandle, count: Int) throws -> Data {
        var result = Data()
        while result.count < count {
            guard let next = try file.read(upToCount: count - result.count), !next.isEmpty else { throw invalid }
            result.append(next)
        }
        return result
    }

    private static func transfer(_ file: FileHandle, to output: FileHandle, count: Int, hash: inout SHA256) throws {
        var remaining = count
        while remaining > 0 {
            try Task.checkCancellation()
            let size = min(256 * 1024, remaining)
            try autoreleasepool {
                let bytes = try read(file, count: size)
                hash.update(data: bytes)
                try output.write(contentsOf: bytes)
            }
            remaining -= size
        }
    }

    private static func writeNew<T>(_ to: URL, _ body: (FileHandle) throws -> T) throws -> T {
        try Data().write(to: to, options: .withoutOverwriting)
        let out = try FileHandle(forWritingTo: to)
        do {
            let value = try body(out)
            try out.synchronize()
            try out.close()
            return value
        } catch { try? out.close(); throw error }
    }

    static func exportBook(_ state: Paper.ArchiveState, to destination: URL) throws {
        guard destination.isFileURL, destination.pathExtension.lowercased() == "physicsink" else {
            throw InkError.problem("请使用 .physicsink 作为备份扩展名。")
        }
        let access = destination.startAccessingSecurityScopedResource()
        defer { if access { destination.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        guard !fm.fileExists(atPath: destination.path) else {
            throw InkError.problem("已有同名备份。请另存一份，原备份将保留。")
        }
        guard state.pages.count <= maxPages else { throw tooLarge }
        var entries = [Entry](), pdfs = Set<UUID>()
        func record(_ kind: Kind, _ owner: UUID) throws {
            let file = state.directory.appendingPathComponent(kind.filename(owner))
            if kind == .pdf || fm.fileExists(atPath: file.path) {
                entries.append(Entry(kind: kind, owner: owner, bytes: try length(of: file)))
            }
        }
        for (index, page) in state.pages.enumerated() {
            try Task.checkCancellation()
            if let pdf = page.source, pdfs.insert(pdf).inserted {
                do { try record(.pdf, pdf) }
                catch { throw InkError.problem("第 \(index+1) 页的 PDF 底图无法读取，未导出不完整的备份。") }
            }
            if state.drawingIDs.contains(page.id),
               !fm.fileExists(atPath: state.directory.appendingPathComponent(Kind.drawing.filename(page.id)).path) {
                throw InkError.problem("第 \(index+1) 页的笔迹文件缺失。请先打开该页，核对恢复结果再备份。")
            }
            try record(.drawing, page.id)
            try record(.corrections, page.id)
            try record(.fixed, page.id)
        }
        let manifest = Manifest(version: 1, pages: state.pages, selected: state.selected, assets: entries)
        let body = try encode(manifest)
        let total = try verify(manifest, bytes: body.count)
        let temporary = destination.deletingLastPathComponent().appendingPathComponent(".ink-export-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: temporary) }
        try writeNew(temporary) { output in
            var header = marker, n = UInt32(body.count).bigEndian
            withUnsafeBytes(of: &n) { header.append(contentsOf: $0) }
            header.append(body)
            var hash = SHA256()
            hash.update(data: header)
            try output.write(contentsOf: header)
            for entry in entries {
                try Task.checkCancellation()
                let url = state.directory.appendingPathComponent(entry.filename)
                do { try autoreleasepool { try validate(url, as: entry, pages: state.pages) } }
                catch {
                    let label: String
                    switch entry.kind {
                    case .pdf: label = "PDF 底图"
                    case .drawing: label = "笔迹"
                    case .fixed: label = "排版记录"
                    case .corrections: label = "校对记录"
                    }
                    guard let index = state.pages.firstIndex(where: { $0.id == entry.owner || $0.source == entry.owner })
                    else { throw error }
                    throw InkError.problem("第 \(index+1) 页的\(label)无法通过检查，原件已保留。请核对后再备份。")
                }
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                try transfer(file, to: output, count: entry.bytes, hash: &hash)
                if let more = try file.read(upToCount: 1), !more.isEmpty { throw invalid }
            }
            try output.write(contentsOf: Data(hash.finalize()))
        }
        guard try length(of: temporary) == total else { throw invalid }
        try Task.checkCancellation()
        try fm.moveItem(at: temporary, to: destination)
    }

    /// Read into a private, empty directory. The originating UUIDs are used
    /// solely as lookup keys. Every page and shared PDF gets a fresh UUID.
    static func stage(_ archive: URL, into folder: URL) throws -> [Paper.Leaf] {
        guard archive.isFileURL, archive.pathExtension.lowercased() == "physicsink" else { throw invalid }
        let access = archive.startAccessingSecurityScopedResource()
        defer { if access { archive.stopAccessingSecurityScopedResource() } }
        let expected = try length(of: archive)
        let file = try FileHandle(forReadingFrom: archive)
        defer { try? file.close() }
        let prefix = try read(file, count: marker.count + 4)
        guard prefix.starts(with: marker) else { throw invalid }
        let size = prefix.suffix(4).reduce(0) { ($0 << 8) | Int($1) }
        guard size > 0, size <= maxManifest, size <= expected - prefix.count - trailerSize else { throw invalid }
        let data = try read(file, count: size)
        let book = try JSONDecoder().decode(Manifest.self, from: data)
        // Reject duplicate keys, unknown fields and any noncanonical paths.
        guard try verify(book, bytes: size) == expected, try encode(book) == data else { throw invalid }
        var hash = SHA256()
        hash.update(data: prefix)
        hash.update(data: data)
        var ids = [UUID:UUID]()
        func fresh(_ id: UUID) -> UUID {
            if let current = ids[id] { return current }
            let next = UUID()
            ids[id] = next
            return next
        }
        let pages = book.pages.map { original in
            var copy = original
            copy.id = fresh(original.id)
            copy.source = original.source.map(fresh)
            return copy
        }
        for entry in book.assets {
            try Task.checkCancellation()
            let target = folder.appendingPathComponent(entry.kind.filename(fresh(entry.owner)))
            try writeNew(target) { targetFile in
                try transfer(file, to: targetFile, count: entry.bytes, hash: &hash)
            }
        }
        guard try read(file, count: trailerSize) == Data(hash.finalize()) else {
            throw InkError.problem("备份内容校验失败。文件可能受损，请重新选择完整的备份。")
        }
        if let more = try file.read(upToCount: 1), !more.isEmpty { throw invalid }
        // No PDF, PencilKit or image parser sees payload data until the outer
        // container has passed its size, reference and checksum checks.
        for entry in book.assets {
            try Task.checkCancellation()
            try autoreleasepool {
                let url = folder.appendingPathComponent(entry.kind.filename(fresh(entry.owner)))
                try validate(url, as: entry, pages: book.pages)
            }
        }
        return pages
    }

    private static func validate(_ url: URL, as entry: Entry, pages: [Paper.Leaf]) throws {
        switch entry.kind {
        case .pdf:
            guard let doc = CGPDFDocument(url as CFURL), doc.isUnlocked,
                  (1...maxPages).contains(doc.numberOfPages) else { throw invalid }
            for leaf in pages where leaf.source == entry.owner {
                guard leaf.number <= doc.numberOfPages, let page = doc.page(at: leaf.number) else { throw invalid }
                let box = page.getBoxRect(.cropBox).intersection(page.getBoxRect(.mediaBox))
                guard (1...100_000).contains(box.width), (1...100_000).contains(box.height) else { throw invalid }
                let ratio = page.rotationAngle % 180 == 0 ? box.width / box.height : box.height / box.width
                guard (0.15...6).contains(ratio) else { throw invalid }
                let size=CGSize(width:1194*min(1,ratio),height:1194*min(1,1/ratio))
                guard PlacedFormula.valid(leaf.formulas ?? [],in:size) else {throw invalid}
                if let bands=leaf.bands, !bands.isEmpty {
                    guard let grid=leaf.grid, FormulaBand.mapping(bands,cols:Int(1194 * min(1,ratio)/grid.step),
                        rows:Int(1194 * min(1,1/ratio)/grid.step)) != nil else {throw invalid}
                }
            }
        case .drawing:
            let drawing = try Paper.decodeDrawing(Data(contentsOf: url, options: .mappedIfSafe))
            guard drawing.strokes.count <= 50_000 else { throw tooLarge }
            var points = 0
            for stroke in drawing.strokes {
                let time = stroke.path.creationDate.timeIntervalSinceReferenceDate
                let box = stroke.renderBounds
                guard time.isFinite, abs(time) < 1e13, !box.isNull, !box.isInfinite,
                      [box.minX, box.minY, box.maxX, box.maxY].allSatisfy({$0.isFinite && abs($0) < 100_000}) else {
                    throw invalid
                }
                guard stroke.path.count <= 2_000_000 - points else { throw tooLarge }
                points += stroke.path.count
            }
        case .corrections:
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            let list = try JSONDecoder().decode(Overrides.self, from: data)
            guard list.values.count <= 1_024 else { throw tooLarge }
            for fragment in list.values { try validate(fragment) }
        case .fixed:
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            let list = try JSONDecoder().decode([InkBinding].self, from: data)
            guard list.count <= 4_096 else { throw tooLarge }
            var seen = Set<UUID>()
            for binding in list {
                guard seen.insert(binding.fragment.id).inserted, !binding.paths.isEmpty,
                      binding.paths.count <= 50_000 else { throw invalid }
                try validate(binding.fragment)
            }
        }
    }

    private static func validate(_ f: Fragment) throws {
        for rect in [f.frame, f.originalFrame] {
            guard rect.size.width > 0, rect.size.height > 0,
                  rect.minX >= -0.001, rect.minY >= -0.001, rect.maxX <= 1.001, rect.maxY <= 1.001 else { throw invalid }
        }
        if let color = f.inkColor {
            guard color.utf8.count == 7, color.first == "#",
                  color.dropFirst().allSatisfy({$0.isASCII && $0.isHexDigit}) else { throw invalid }
        }
        if let mark = f.cell {
            guard (0...128).contains(mark.at.row), (0...128).contains(mark.at.col) else { throw invalid }
        }
        guard f.text.utf8.count <= 16_384, f.latex.utf8.count <= 8_192,
              f.note.utf8.count <= 4_096, f.source.count <= 8 * mb else { throw tooLarge }
        if !f.source.isEmpty {
            guard f.source.starts(with: [137,80,78,71,13,10,26,10]),
                  let image = CGImageSourceCreateWithData(f.source as CFData, nil),
                  CGImageSourceGetCount(image) == 1, CGImageSourceGetStatus(image) == .statusComplete,
                  let props = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString:Any],
                  let w = props[kCGImagePropertyPixelWidth] as? NSNumber,
                  let h = props[kCGImagePropertyPixelHeight] as? NSNumber,
                  (1...4096).contains(w.intValue), (1...4096).contains(h.intValue) else { throw invalid }
        }
    }
}

extension Paper {
    private func backupFailure(_ error: Error) -> Error {
        if error is CancellationError || error is InkError { return error }
        return InkError.problem("未能导出完整备份。请检查可用空间和保存位置。")
    }
    private func rollbackImport(_ error: Error) -> Error {
        do { try cleanImportStage() }
        catch { return InkError.problem("恢复未完成，原页面未变。临时文件将在下次启动时重新清理。") }
        if error is CancellationError || error is InkError { return error }
        return InkError.problem("备份无法读取或写入。请检查文件与可用空间，原页面未变。")
    }
    // Shares the crash-safe publication path with notebook recovery. Prepared
    // files are private immutable copies, each with an independent PDF identity.
    @MainActor @discardableResult func appendExams(_ input: InputReview) throws -> Int {
        let files = input.accepted
        guard input.kind == .pdf, !files.isEmpty, Set(files.map(\.id)).count == files.count,
              files.allSatisfy({ $0.pages > 0 }) else { throw InkError.problem("请选择至少一份有效 PDF。") }
        try Task.checkCancellation()
        _ = try beginArchive()
        defer { endArchive() }
        let stage = try makeImportStage()
        do {
            var leaves = [Leaf]()
            for file in files {
                try Task.checkCancellation()
                let source = input.folder.url(file.id)
                let attrs = try FileManager.default.attributesOfItem(atPath: source.path)
                guard attrs[.type] as? FileAttributeType == .typeRegular,
                      (attrs[.size] as? NSNumber)?.intValue == file.bytes else {
                    throw InkError.problem("预览文件已变化，请重新选择。原笔记未变。")
                }
                let id = UUID()
                try FileManager.default.linkItem(at: source, to: stage.appendingPathComponent(id.uuidString + ".pdf"))
                for n in 1...file.pages {
                    leaves.append(Leaf(source: id, pdfTitle: n == 1 ? file.title : nil,
                        pdfDigest: n == 1 ? file.digest : nil, pdfBytes: n == 1 ? file.bytes : nil,
                        number: n, fitBackground: true, grid: GridSettings(enabled: false)))
                }
            }
            try appendArchiveCopies(leaves, openFirst: true)
            try? cleanImportStage()
            return leaves.count
        } catch {
            let issue = rollbackImport(error)
            if error is CancellationError || error is InkError { throw issue }
            throw InkError.problem("无法保存这批试卷。请检查可用空间后重试，原笔记已保留。")
        }
    }
    @MainActor func backup(to url: URL) throws {
        let state = try beginArchive()
        defer { endArchive() }
        do {
            for (i, page) in state.pages.enumerated() {
                try Task.checkCancellation()
                try state.checkMetadata(on: page, number: i + 1)
            }
            try NotebookArchive.exportBook(state, to: url)
        } catch { throw backupFailure(error) }
    }
    @MainActor @discardableResult func restore(from url: URL) throws -> Int {
        _ = try beginArchive()
        defer { endArchive() }
        let stage = try makeImportStage()
        do {
            let copies = try NotebookArchive.stage(url, into: stage)
            try appendArchiveCopies(copies)
            try? cleanImportStage()
            return copies.count
        } catch { throw rollbackImport(error) }
    }

    /// Heavy reads, format validation and checksum work stay off the UI thread.
    /// Files in the active library are written by atomic replacement. Linking
    /// a snapshot before yielding preserves its exact bytes during export.
    @MainActor func backupInBackground(to url: URL) async throws {
        let state = try beginArchive()
        defer { endArchive() }
        let fm = FileManager.default
        let snapshot = fm.temporaryDirectory.appendingPathComponent("physicsink-snapshot-"+UUID().uuidString)
        try fm.createDirectory(at:snapshot,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:snapshot) }
        do {
            let available = Set(try fm.contentsOfDirectory(atPath:state.directory.path))
            var names = Set<String>()
            for (i, page) in state.pages.enumerated() {
                try Task.checkCancellation()
                try state.checkMetadata(on: page, number: i + 1)
                for kind in [NotebookArchive.Kind.drawing, .corrections, .fixed] {
                    names.insert(kind.filename(page.id))
                }
                if let pdf = page.source { names.insert(NotebookArchive.Kind.pdf.filename(pdf)) }
            }
            for name in names.intersection(available) {
                try Task.checkCancellation()
                let item = state.directory.appendingPathComponent(name)
                let info = try fm.attributesOfItem(atPath:item.path)
                guard info[.type] as? FileAttributeType == .typeRegular else { throw InkError.problem("笔记资源格式无效。") }
                try fm.linkItem(at:item,to:snapshot.appendingPathComponent(name))
            }
            let stable = ArchiveState(directory:snapshot,pages:state.pages,selected:state.selected,drawingIDs:state.drawingIDs)
            let task = Task.detached(priority:.userInitiated) {
                try NotebookArchive.exportBook(stable,to:url)
            }
            try await withTaskCancellationHandler(operation:{ try await task.value },onCancel:{ task.cancel() })
        } catch { throw backupFailure(error) }
    }
    @MainActor @discardableResult func restoreInBackground(from url: URL) async throws -> Int {
        _ = try beginArchive()
        defer { endArchive() }
        let stage = try makeImportStage()
        do {
            let task = Task.detached(priority:.userInitiated) {
                try NotebookArchive.stage(url,into:stage)
            }
            let copies = try await withTaskCancellationHandler(operation:{ try await task.value },onCancel:{ task.cancel() })
            try Task.checkCancellation()
            _ = try archiveState()
            try appendArchiveCopies(copies)
            try? cleanImportStage()
            return copies.count
        } catch { throw rollbackImport(error) }
    }
}

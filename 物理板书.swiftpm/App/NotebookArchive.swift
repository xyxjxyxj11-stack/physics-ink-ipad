import Foundation
import CoreGraphics
import ImageIO
import PencilKit
import CryptoKit

/// A .physicsink file is the 8-byte marker, a 4-byte big-endian JSON length,
/// a versioned canonical Codable manifest, the declared payloads in sequence,
/// and a SHA-256 checksum of all preceding bytes. No paths come from the file.
/// The checksum detects damage. All decoded records are still untrusted inputs.
/// v2 marks pages or corrections that require pitch-aware cell addresses.
/// Ordinary pages retain the v1 encoding, including in a partial export.
enum NotebookArchive {
    private static let marker = Data("PHYINK\r\n".utf8)
    private static let trailerSize = 32
    private static let mb = 1_048_576
    private static let maxSize = 256 * mb
    private static let maxOriginal = 512 * mb
    private static let maxExtras = 64 * mb
    private static let maxManifest = 2 * mb
    static let maxPages = 2_048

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
        // Only a range missing the PDF's first page uses these fields.
        // Full exams retain the original v1 cover-page representation.
        var pdfTitle: String?
        var pdfDigest: String?
        var filename: String { kind.filename(owner) }
    }
    struct Manifest: Codable {
        var version: Int
        let pages: [Paper.Leaf]
        let selected: Int
        let assets: [Entry]
    }
    private struct Overrides: Decodable { let values: [Fragment] }

    private struct GridFormat {
        var mixedPages = [UUID: (grid: Paper.GridSettings, size: CGSize)]()
        var pitchedCorrection = false
        init(_ pages: [Paper.Leaf]) {
            for page in pages {
                guard let grid = page.grid, grid.kept != nil else { continue }
                mixedPages[page.id] = (grid, maximumSize(page))
            }
        }
        func cells(for owner: UUID) -> CellGrid? {
            guard let page = mixedPages[owner] else { return nil }
            return CellGrid(size: page.size, step: page.grid.step, kept: page.grid.kept)
        }
        var version: Int { mixedPages.isEmpty && !pitchedCorrection ? 1 : 2 }
    }

    private static var invalid: InkError { .problem("备份不完整或格式无效。请使用原始 .physicsink 文件。") }
    static var tooLarge: InkError {
        .problem("每份备份最多 2,048 页，通常上限为 256 MiB。单卷原 PDF 最大 512 MiB，系统会为笔迹和目录等另留至少 64 MiB 的容量。请分卷或缩小页码范围。每页笔迹最多 32 MiB，校对或排版记录各最多 16 MiB。")
    }

    private static func encode(_ manifest: Manifest) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(manifest)
    }

    private static func fileSize(_ url: URL) throws -> Int {
        let info = try FileManager.default.attributesOfItem(atPath: url.path)
        guard info[.type] as? FileAttributeType == .typeRegular,
              let size = info[.size] as? NSNumber, size.int64Value > 0 else { throw invalid }
        return size.intValue
    }
    private static func length(of url: URL, limit: Int = maxSize) throws -> Int {
        let size = try fileSize(url)
        guard size <= limit else { throw tooLarge }
        return size
    }

    private static func verifyPDFInfo(title: String?, digest: String?) throws {
        if let title {
            guard title.count <= 140, title.utf8.count <= 2048,
                  title.rangeOfCharacter(from: .controlCharacters) == nil else { throw invalid }
        }
        if let digest {
            guard digest.utf8.count == 64, digest.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { throw invalid }
        }
    }

    private static func maximumSize(_ page: Paper.Leaf) -> CGSize {
        if page.source != nil { return CGSize(width: 1194, height: 1194) }
        return page.portrait == true ? CGSize(width: 834, height: 1194) : CGSize(width: 1194, height: 834)
    }

    private static func checkLayout(_ page: Paper.Leaf, in size: CGSize) throws {
        if let grid = page.grid {
            guard grid.valid(size: size, bands: page.bands ?? []) else { throw invalid }
        } else if page.bands?.isEmpty == false { throw invalid }
        if let formulas = page.formulas, !formulas.isEmpty {
            guard page.source != nil || page.portrait != nil,
                  PlacedFormula.valid(formulas, in: size) else { throw invalid }
        }
    }

    private static func verify(_ manifest: Manifest, bytes: Int) throws -> Int {
        guard manifest.version == 1 || manifest.version == 2 else {
            throw InkError.problem("此备份来自不同版本的书圣模拟器，当前版本无法读取。")
        }
        guard bytes <= maxManifest, manifest.pages.count <= maxPages,
              manifest.assets.count <= 4 * maxPages else { throw tooLarge }
        guard manifest.pages.indices.contains(manifest.selected) else { throw invalid }
        let pageIDs = Set(manifest.pages.map(\.id))
        let pdfIDs = Set(manifest.pages.compactMap(\.source))
        guard pageIDs.count == manifest.pages.count, pdfIDs.isDisjoint(with: pageIDs) else { throw invalid }
        var pdfNumbers = [UUID:Set<Int>]()
        var pdfSizes = [UUID:Int]()
        for page in manifest.pages {
            if page.pdfTitle != nil || page.pdfDigest != nil {
                guard page.number == 1 else { throw invalid }
                try verifyPDFInfo(title:page.pdfTitle, digest:page.pdfDigest)
            }
            if let source = page.source {
                // A range may start in the middle of an exam. Keep its original
                // page numbers, but never let two leaves claim the same PDF row.
                guard page.number > 0, pdfNumbers[source, default: []].insert(page.number).inserted else { throw invalid }
                if let count = page.pdfBytes {
                    guard page.number == 1, count > 0 else { throw invalid }
                    pdfSizes[source] = count
                }
            } else if page.number != 0 || page.pdfBytes != nil { throw invalid }
            guard page.grid?.kept == nil || manifest.version == 2 else { throw invalid }
            // Bound PDF geometry before opening any payload. Its exact
            // cropped and rotated canvas is checked again after the checksum.
            try checkLayout(page, in: maximumSize(page))
        }
        var total = marker.count + 4 + bytes + trailerSize
        // A single referenced PDF gets at least 64 MiB of headroom for
        // ink, metadata and the checksum. Never shrink the ordinary budget
        // or make a smaller original harder to back up than a larger one.
        let pdfs = manifest.assets.filter { $0.kind == .pdf }
        let limit: Int
        if pdfs.count == 1, let pdf = pdfs.first, pdfIDs == [pdf.owner], (1...maxOriginal).contains(pdf.bytes) {
            limit = max(maxSize, pdf.bytes + maxExtras)
        } else {
            limit = maxSize
        }
        var names = Set<String>(), sources = Set<UUID>()
        for item in manifest.assets {
            guard item.bytes > 0, names.insert(item.filename).inserted else { throw invalid }
            let itemLimit = item.kind == .pdf && limit > maxSize ? maxOriginal : item.kind.limit
            guard item.bytes <= itemLimit, item.bytes <= limit - total else { throw tooLarge }
            total += item.bytes
            if item.pdfTitle != nil || item.pdfDigest != nil {
                guard item.kind == .pdf, pdfNumbers[item.owner]?.contains(1) == false else { throw invalid }
                try verifyPDFInfo(title:item.pdfTitle, digest:item.pdfDigest)
            }
            if item.kind == .pdf {
                guard pdfIDs.contains(item.owner) else { throw invalid }
                if let bytes = pdfSizes[item.owner], bytes != item.bytes { throw invalid }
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

    @discardableResult private static func transfer(_ file: FileHandle, to output: FileHandle, count: Int,
                                 hash: inout SHA256, pdfDigest: String? = nil, measurePDF: Bool = false) throws -> String? {
        var remaining = count
        var pdfHash: SHA256? = measurePDF || pdfDigest != nil ? SHA256() : nil
        while remaining > 0 {
            try Task.checkCancellation()
            let size = min(256 * 1024, remaining)
            try autoreleasepool {
                let bytes = try read(file, count: size)
                hash.update(data: bytes)
                pdfHash?.update(data: bytes)
                try output.write(contentsOf: bytes)
            }
            remaining -= size
        }
        let measured = pdfHash.map(hex)
        if let pdfDigest, measured != pdfDigest.lowercased() {
            throw InkError.problem("PDF 底图与原记录不符。请核对原试卷或改用完整备份。")
        }
        return measured
    }
    private static func hex(_ hash: SHA256) -> String {
        hash.finalize().map { String(format:"%02x", $0) }.joined()
    }
    private static func pdfInfo(_ pages: [Paper.Leaf]) -> [UUID:Paper.Leaf] {
        var result = [UUID:Paper.Leaf]()
        for page in pages {
            if let source = page.source, page.pdfTitle != nil || page.pdfDigest != nil || page.pdfBytes != nil {
                result[source] = page
            }
        }
        return result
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

    // Only the bytes that matched the user's review may enter the library.
    // A hard link to the preview would still allow a later in-place edit.
    static func stageExams(_ input: InputReview, into stage: URL) throws -> [Paper.Leaf] {
        let files = input.accepted
        guard input.kind == .pdf, !files.isEmpty, Set(files.map(\.id)).count == files.count,
              files.allSatisfy({ $0.pages > 0 && $0.bytes > 0 && $0.digest.utf8.count == 64 }) else {
            throw InkError.problem("请选择至少一份有效 PDF。")
        }
        let changed = InkError.problem("预览文件已变化，请重新选择。原笔记未变。")
        var leaves = [Paper.Leaf]()
        for file in files {
            try Task.checkCancellation()
            let id = UUID()
            try autoreleasepool {
                let source = input.folder.url(file.id)
                guard try fileSize(source) == file.bytes else { throw changed }
                let target = stage.appendingPathComponent(Kind.pdf.filename(id))
                let reader = try FileHandle(forReadingFrom: source)
                defer { try? reader.close() }
                try writeNew(target) { output in
                    var hash = SHA256()
                    try transfer(reader, to: output, count: file.bytes, hash: &hash)
                    guard hex(hash) == file.digest, try reader.read(upToCount: 1)?.isEmpty != false else { throw changed }
                }
                guard let pdf = CGPDFDocument(target as CFURL), pdf.isUnlocked,
                      pdf.numberOfPages == file.pages else { throw changed }
            }
            for n in 1...file.pages {
                try Task.checkCancellation()
                leaves.append(Paper.Leaf(source: id, pdfTitle: n == 1 ? file.title : nil,
                    pdfDigest: n == 1 ? file.digest : nil, pdfBytes: n == 1 ? file.bytes : nil,
                    number: n, fitBackground: true, grid: Paper.GridSettings(enabled: false)))
            }
        }
        return leaves
    }

    static func exportBook(_ state: Paper.ArchiveState, to destination: URL, pageOffset: Int = 0,
                           sourcePages: [Paper.Leaf]? = nil) throws {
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
        let originals = pdfInfo(sourcePages ?? state.pages)
        var manifestPages = state.pages
        // Record the sheet's actual mode. Local upgrade metadata is never
        // exported: the v1 reader checks the manifest's bytes canonically.
        for i in manifestPages.indices {
            guard var grid=manifestPages[i].grid else {continue}
            if grid.explicitMode != true,manifestPages[i].source==nil,grid.kept==nil {
                grid.enabled=false
            }
            grid.explicitMode=nil
            manifestPages[i].grid=grid
        }
        var covers = [UUID:Int]()
        for (i,page) in state.pages.enumerated() where page.number == 1 {
            if let source = page.source { covers[source] = i }
        }
        var entries = [Entry](), pdfs = Set<UUID>()
        func record(_ kind: Kind, _ owner: UUID) throws {
            let file = state.directory.appendingPathComponent(kind.filename(owner))
            if fm.fileExists(atPath: file.path) {
                entries.append(Entry(kind: kind, owner: owner, bytes: try length(of: file)))
            }
        }
        for (index, page) in state.pages.enumerated() {
            try Task.checkCancellation()
            let number = pageOffset + index + 1
            if let pdf = page.source, pdfs.insert(pdf).inserted {
                let file = state.directory.appendingPathComponent(Kind.pdf.filename(pdf))
                guard let size = try? fileSize(file) else {
                    throw InkError.problem("第 \(number) 页的 PDF 底图无法读取，未导出不完整的备份。")
                }
                guard size <= maxOriginal else {
                    throw InkError.problem("第 \(number) 页的原 PDF 超过 512 MiB。仅选一页也需附上整份 PDF。请按卷备份其他页面，并单独保留这份原 PDF。")
                }
                let original = originals[pdf]
                if let recorded = original?.pdfBytes, recorded != size {
                    throw InkError.problem("第 \(number) 页的 PDF 底图大小已变化，请核对原试卷。")
                }
                var entry = Entry(kind:.pdf, owner:pdf, bytes:size)
                if page.number != 1 {
                    // The local catalog keeps metadata on its first visible row.
                    // Move it only in this manifest copy, never in the notebook.
                    manifestPages[index].pdfTitle = nil
                    manifestPages[index].pdfDigest = nil
                    manifestPages[index].pdfBytes = nil
                    if let cover = covers[pdf] {
                        manifestPages[cover].pdfTitle = original?.pdfTitle
                        manifestPages[cover].pdfDigest = original?.pdfDigest
                        manifestPages[cover].pdfBytes = original?.pdfBytes
                    } else {
                        entry.pdfTitle = original?.pdfTitle
                        entry.pdfDigest = original?.pdfDigest
                    }
                }
                entries.append(entry)
            }
            if state.drawingIDs.contains(page.id),
               !fm.fileExists(atPath: state.directory.appendingPathComponent(Kind.drawing.filename(page.id)).path) {
                throw InkError.problem("第 \(number) 页的笔迹文件缺失。请先打开该页，核对恢复结果再备份。")
            }
            try record(.drawing, page.id)
            try record(.corrections, page.id)
            try record(.fixed, page.id)
        }
        var format = GridFormat(manifestPages)
        var manifest = Manifest(version: format.version, pages: manifestPages, selected: state.selected, assets: entries)
        var body = try encode(manifest)
        let total = try verify(manifest, bytes: body.count)
        func check(_ entry: Entry, at url: URL) throws {
            do { try autoreleasepool { try validate(url, as: entry, pages: state.pages, format: &format) } }
            catch is CancellationError { throw CancellationError() }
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
                throw InkError.problem("第 \(pageOffset + index + 1) 页的\(label)无法通过检查，原件已保留。请核对后再备份。")
            }
        }
        // Explicit corrections can outlive erased cells. Older readers ignore
        // unknown fields in these payloads. Inspect them once, before writing
        // a v1 header, so even a historical pitch cannot be silently dropped.
        let checkHistory = format.version == 1
        if checkHistory {
            for entry in entries where entry.kind == .corrections {
                try Task.checkCancellation()
                try check(entry, at: state.directory.appendingPathComponent(entry.filename))
            }
            if format.version != manifest.version {
                manifest.version = format.version
                body = try encode(manifest) // Both version numbers occupy one byte.
            }
        }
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
                if !checkHistory || entry.kind != .corrections { try check(entry, at: url) }
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                try transfer(file, to: output, count: entry.bytes, hash: &hash, pdfDigest: originals[entry.owner]?.pdfDigest)
                if let more = try file.read(upToCount: 1), !more.isEmpty { throw invalid }
            }
            try output.write(contentsOf: Data(hash.finalize()))
        }
        guard try fileSize(temporary) == total else { throw invalid }
        try Task.checkCancellation()
        try fm.moveItem(at: temporary, to: destination)
    }

    /// Read into a private, empty directory. The originating UUIDs are used
    /// solely as lookup keys. Every page and shared PDF gets a fresh UUID.
    static func stage(_ archive: URL, into folder: URL) throws -> [Paper.Leaf] {
        guard archive.isFileURL, archive.pathExtension.lowercased() == "physicsink" else { throw invalid }
        let access = archive.startAccessingSecurityScopedResource()
        defer { if access { archive.stopAccessingSecurityScopedResource() } }
        // This physical ceiling only permits reading the bounded manifest.
        // verify() applies the exact lower limit before staging any payload.
        let expected = try length(of: archive, limit: maxOriginal + maxExtras)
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
        let originals = pdfInfo(book.pages)
        var firstRows = [UUID:Int]()
        var pages = book.pages.enumerated().map { index, original in
            var copy = original
            // A restore deliberately preserves the layout of each saved
            // sheet, independent of the user's choice for new paper.
            copy.grid?.explicitMode=true
            copy.id = fresh(original.id)
            copy.source = original.source.map(fresh)
            if let source = original.source {
                if firstRows[source] == nil { firstRows[source] = index }
                copy.pdfTitle = nil
                copy.pdfDigest = nil
                copy.pdfBytes = nil
            }
            return copy
        }
        for entry in book.assets {
            try Task.checkCancellation()
            let target = folder.appendingPathComponent(entry.kind.filename(fresh(entry.owner)))
            let original = originals[entry.owner]
            let measured = try writeNew(target) { targetFile in
                try transfer(file, to: targetFile, count: entry.bytes, hash: &hash,
                             pdfDigest: entry.pdfDigest ?? original?.pdfDigest, measurePDF: entry.kind == .pdf)
            }
            if entry.kind == .pdf {
                guard let index = firstRows[entry.owner], let measured else { throw invalid }
                pages[index].pdfTitle = entry.pdfTitle ?? original?.pdfTitle
                // Always use the hash and byte count of the restored payload,
                // including for legacy v1 archives without a recorded digest.
                pages[index].pdfDigest = measured
                pages[index].pdfBytes = entry.bytes
            }
        }
        guard try read(file, count: trailerSize) == Data(hash.finalize()) else {
            throw InkError.problem("备份内容校验失败。文件可能受损，请重新选择完整的备份。")
        }
        if let more = try file.read(upToCount: 1), !more.isEmpty { throw invalid }
        // No PDF, PencilKit or image parser sees payload data until the outer
        // container has passed its size, reference and checksum checks.
        var format = GridFormat(book.pages)
        // Check background sizes first even if the file lists its fixed
        // records before the shared PDF.
        for pdf in [true, false] {
            for entry in book.assets where (entry.kind == .pdf) == pdf {
                try Task.checkCancellation()
                try autoreleasepool {
                    let url = folder.appendingPathComponent(entry.kind.filename(fresh(entry.owner)))
                    try validate(url, as: entry, pages: book.pages, format: &format)
                }
            }
        }
        guard book.version == format.version else { throw invalid }
        return pages
    }

    private static func validate(_ url: URL, as entry: Entry, pages: [Paper.Leaf], format: inout GridFormat) throws {
        switch entry.kind {
        case .pdf:
            guard let doc = CGPDFDocument(url as CFURL), doc.isUnlocked, doc.numberOfPages > 0 else { throw invalid }
            for leaf in pages where leaf.source == entry.owner {
                try Task.checkCancellation()
                guard leaf.number <= doc.numberOfPages, let page = doc.page(at: leaf.number) else { throw invalid }
                let box = page.getBoxRect(.cropBox).intersection(page.getBoxRect(.mediaBox))
                guard (1...100_000).contains(box.width), (1...100_000).contains(box.height) else { throw invalid }
                let bounds = page.rotationAngle % 180 == 0 ? box.size : CGSize(width: box.height, height: box.width)
                guard (0.15...6).contains(bounds.width / bounds.height) else { throw invalid }
                // Use Paper.activate's exact arithmetic at full-cell boundaries.
                let scale = 1194 / max(bounds.width, bounds.height)
                let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
                try checkLayout(leaf, in: size)
                format.mixedPages[leaf.id]?.size = size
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
            guard Set(list.values.map(\.id)).count == list.values.count else { throw invalid }
            for fragment in list.values {
                try validate(fragment)
                if fragment.cell?.at.pitch != nil { format.pitchedCorrection = true }
            }
        case .fixed:
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            let list = try JSONDecoder().decode([InkBinding].self, from: data)
            guard list.count <= 4_096 else { throw tooLarge }
            var seen = Set<UUID>()
            let grid = format.cells(for: entry.owner)
            for binding in list {
                guard seen.insert(binding.fragment.id).inserted, !binding.paths.isEmpty,
                      binding.paths.count <= 50_000 else { throw invalid }
                try validate(binding.fragment)
                if let at = binding.fragment.cell?.at, at.pitch != nil, grid?.contains(at) != true { throw invalid }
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
            guard mark.at.validPitch, (0...128).contains(mark.at.row), (0...128).contains(mark.at.col) else { throw invalid }
            // A historical correction may predate the page's current layout,
            // but its explicit cell must fit on some supported canvas.
            if let pitch = mark.at.pitch {
                guard mark.at.row < 1194 / pitch, mark.at.col < 1194 / pitch else { throw invalid }
            }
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
    private func rollbackExams(_ error: Error) -> Error {
        let issue = rollbackImport(error)
        if error is CancellationError || error is InkError { return issue }
        return InkError.problem("无法保存这批试卷。请检查可用空间后重试，原笔记已保留。")
    }
    private func publishExams(_ leaves: [Leaf]) throws -> Int {
        try Task.checkCancellation()
        try appendArchiveCopies(leaves, openFirst: true)
        try? cleanImportStage()
        return leaves.count
    }
    // Keep the synchronous entry point for local tools. The app uses the
    // asynchronous path below so hashing scanned exams never blocks drawing.
    @MainActor @discardableResult func appendExams(_ input: InputReview) throws -> Int {
        try Task.checkCancellation()
        _ = try beginArchive()
        defer { endArchive() }
        let stage = try makeImportStage()
        do {
            return try publishExams(NotebookArchive.stageExams(input, into: stage))
        } catch { throw rollbackExams(error) }
    }
    @MainActor @discardableResult func appendExamsInBackground(_ input: InputReview) async throws -> Int {
        try Task.checkCancellation()
        _ = try beginArchive()
        defer { endArchive() }
        let stage = try makeImportStage()
        do {
            let task = Task.detached(priority: .userInitiated) {
                try NotebookArchive.stageExams(input, into: stage)
            }
            let leaves = try await withTaskCancellationHandler(operation: { try await task.value },
                                                               onCancel: { task.cancel() })
            try Task.checkCancellation()
            _ = try archiveState()
            return try publishExams(leaves)
        } catch { throw rollbackExams(error) }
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
    @MainActor func backupInBackground(to url: URL, pages: Range<Int>? = nil) async throws {
        let full = try beginArchive()
        defer { endArchive() }
        let range = pages ?? full.pages.indices
        guard !range.isEmpty, range.lowerBound >= 0, range.upperBound <= full.pages.count else {
            throw InkError.problem("页码范围无效。请按当前笔记页码重新选择。")
        }
        guard range.count <= NotebookArchive.maxPages else { throw NotebookArchive.tooLarge }
        let selected = range.contains(full.selected) ? full.selected - range.lowerBound : 0
        let state = ArchiveState(directory: full.directory, pages: Array(full.pages[range]),
                                 selected: selected, drawingIDs: full.drawingIDs)
        let fm = FileManager.default
        let snapshot = fm.temporaryDirectory.appendingPathComponent("physicsink-snapshot-"+UUID().uuidString)
        try fm.createDirectory(at:snapshot,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:snapshot) }
        do {
            let available = Set(try fm.contentsOfDirectory(atPath:state.directory.path))
            var names = Set<String>()
            for (i, page) in state.pages.enumerated() {
                try Task.checkCancellation()
                try state.checkMetadata(on: page, number: range.lowerBound + i + 1)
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
                try NotebookArchive.exportBook(stable,to:url,pageOffset:range.lowerBound,sourcePages:full.pages)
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

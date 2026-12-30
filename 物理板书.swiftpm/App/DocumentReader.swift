import Foundation
import CoreGraphics
import PDFKit
import ImageIO
import UniformTypeIdentifiers
import Vision

struct DocumentEntry: Identifiable, Sendable {
    let id: String
    let title: String
    var page: Int
    var depth: Int
    /// Fraction of the rotated crop box, with the origin in the upper left.
    let area: CGRect?
    // String indices belong to the immutable, possibly excerpted display title.
    var highlight: Range<String.Index>? = nil
    var folder = false
    /// Offsets of hyphens ending actual PDF lines, never inline minus signs.
    var lineHyphens = Set<Int>()
    var scanned: Bool { id.hasPrefix("scan/") }
}

/// Each result window is bounded even when a common word matches a whole
/// textbook. A continuation points at the next entry, including mid-page.
struct DocumentSearchBatch: Sendable {
    struct Cursor: Hashable, Sendable {
        var group = 0       // outline, then one group per page
        var entry = 0
        var withoutText = 0
        var partialPages = 0
        var skipped = 0
    }
    var hits: [DocumentEntry] = []
    var visited = 0
    var withoutText = 0
    var partialPages = 0
    var restricted = false
    var skipped = 0
    var next: Cursor?
}

/// Owns the PDFKit objects for one local document. Open lazily on the actor.
actor DocumentReader {
    private enum Failure: LocalizedError {
        case unreadable, locked, invalidPage, invalidPreview, restricted, unsupported, recognition

        var errorDescription: String? {
            switch self {
            case .unreadable: return "无法打开此 PDF。"
            case .locked: return "此 PDF 需要密码。"
            case .invalidPage: return "此 PDF 页码无效。"
            case .invalidPreview: return "无法生成此页的预览。"
            case .restricted: return "此 PDF 不允许提取文字，可继续查看原页。"
            case .unsupported: return "这台设备暂不支持中英文离线识别，可查看原页。"
            case .recognition: return "未能完成本机识别，可重试或查看原页。"
            }
        }
    }

    private let url: URL
    private var document: PDFDocument?

    init(url: URL) {
        self.url = url
    }

    private func open() throws -> PDFDocument {
        try Task.checkCancellation()
        if let document { return document }
        guard url.isFileURL, let pdf = PDFDocument(url: url) else { throw Failure.unreadable }
        guard !pdf.isLocked else { throw Failure.locked }
        document = pdf
        return pdf
    }

    private func source(_ page: Int) throws -> PDFPage {
        let pdf = try open()
        guard page >= 1, page <= pdf.pageCount, let result = pdf.page(at: page - 1)
        else { throw Failure.invalidPage }
        return result
    }

    private struct Cache<Key: Hashable, Value> {
        let limit: Int
        let budget: Int
        private var recent: [Key] = []
        private var entries: [Key: (Value, Int)] = [:]
        private var used = 0

        init(limit: Int, budget: Int) {
            self.limit = limit
            self.budget = budget
        }

        mutating func get(_ key: Key) -> Value? {
            guard let item = entries[key] else { return nil }
            recent.removeAll { $0 == key }
            recent.append(key)
            return item.0
        }

        mutating func insert(_ key: Key, _ value: Value, cost: Int) {
            guard cost <= budget else { return }
            if let old = entries.removeValue(forKey: key) {
                used -= old.1
                recent.removeAll { $0 == key }
            }
            while entries.count >= limit || used + cost > budget {
                used -= entries.removeValue(forKey: recent.removeFirst())?.1 ?? 0
            }
            entries[key] = (value, cost)
            used += cost
            recent.append(key)
        }
    }

    private struct Preview: Hashable {
        let page: Int
        let width: Int
    }

    private var outline: [DocumentEntry]?
    private var text = Cache<Int, [DocumentEntry]>(limit: 16, budget: 1_048_576)
    private var images = Cache<Preview, Data>(limit: 40, budget: 8_388_608)
    private var scans = Cache<Int, [DocumentEntry]>(limit: 32, budget: 2_097_152)
    private var generation = 0

    func releaseCaches() {
        generation &+= 1
        document = nil
        outline = nil
        text = Cache(limit: text.limit, budget: text.budget)
        images = Cache(limit: images.limit, budget: images.budget)
        scans = Cache(limit: scans.limit, budget: scans.budget)
    }

    func chapters() throws -> [DocumentEntry] {
        try Task.checkCancellation()
        if let outline { return outline }
        let pdf = try open()
        guard let root = pdf.outlineRoot else {
            outline = []
            return []
        }

        // Keep folders that only group bookmarks, pointing them to their first
        // local child. A PDF action is never executed, including remote links.
        var results: [DocumentEntry] = []
        var ancestors = Set<ObjectIdentifier>()
        let pageCount = pdf.pageCount
        var remaining = 10_000
        func visit(_ parent: PDFOutline, _ path: String, depth: Int) throws {
            // Empty containers don't indent their children. Bound recursion
            // independently so even a chain of nameless items is harmless.
            let key = ObjectIdentifier(parent)
            guard ancestors.count < 64, ancestors.insert(key).inserted else { return }
            defer { ancestors.remove(key) }
            for i in 0..<parent.numberOfChildren {
                guard remaining > 0 else { break }
                try Task.checkCancellation()
                remaining -= 1
                guard let item = parent.child(at: i) else { continue }
                let id = path + "/\(i)"
                let title = Self.clean(item.label ?? "", limit: 300)
                let position = results.count
                let index = item.destination?.page.map { pdf.index(for: $0) }
                let page = index.flatMap { (0..<pageCount).contains($0) ? $0 + 1 : nil }
                try visit(item, id, depth: depth + (title.isEmpty ? 0 : 1))
                guard !title.isEmpty, let target = page ?? (position < results.count ? results[position].page : nil)
                else { continue }
                results.insert(DocumentEntry(id: id, title: title, page: target, depth: depth, area: nil,
                                             folder: page == nil), at: position)
            }
        }
        try visit(root, "c", depth: 0)
        try Task.checkCancellation()
        outline = results
        return results
    }

    /// A restored portion of a notebook may begin on page 38 or have gaps.
    /// Preserve source numbers, omit absent destinations and rebind folders
    /// only to a retained descendant of that same folder.
    func chapters(in pages: Set<Int>) throws -> [DocumentEntry] {
        let all = try chapters()
        if all.allSatisfy({ pages.contains($0.page) }) { return all }
        var kept = [DocumentEntry]()
        for var item in all.reversed() {
            try Task.checkCancellation()
            if !pages.contains(item.page) {
                guard item.folder, let child = kept.last, child.id.hasPrefix(item.id + "/") else { continue }
                item.page = child.page
            }
            kept.append(item)
        }
        kept.reverse()
        var ancestors = [String]()
        for i in kept.indices {
            let path = kept[i].id
            while let last = ancestors.last, !path.hasPrefix(last + "/") { ancestors.removeLast() }
            kept[i].depth = ancestors.count
            ancestors.append(path)
        }
        return kept
    }

    /// Keep page selection bounds and preview drawing in exactly the same
    /// rotated, cropped coordinate space as the paper renderer.
    private struct Geometry {
        let size: CGSize
        let transform: CGAffineTransform
        let crop: CGRect

        init(_ page: CGPDFPage) throws {
            crop = page.getBoxRect(.cropBox).intersection(page.getBoxRect(.mediaBox))
            guard !crop.isEmpty, crop.origin.x.isFinite, crop.origin.y.isFinite,
                  crop.width.isFinite, crop.height.isFinite else { throw Failure.invalidPage }
            size = page.rotationAngle % 180 == 0 ? crop.size : CGSize(width: crop.height, height: crop.width)
            transform = page.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size),
                                                 rotate: 0, preserveAspectRatio: false)
        }

        func area(_ bounds: CGRect) -> CGRect? {
            let visible = bounds.intersection(crop)
            guard !visible.isEmpty else { return nil }
            let rect = visible.applying(transform).intersection(CGRect(origin: .zero, size: size))
            guard !rect.isEmpty else { return nil }
            let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
            return CGRect(x: rect.minX / size.width, y: (size.height - rect.maxY) / size.height,
                          width: rect.width / size.width, height: rect.height / size.height).intersection(unit)
        }
    }

    private static func clean(_ value: String, limit: Int) -> String {
        value.prefix(limit).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private struct Line {
        let title: String
        let box: CGRect

        func continues(_ earlier: Line) -> Bool {
            let h = max(earlier.box.height, box.height)
            let gap = earlier.box.minY - box.maxY
            guard min(earlier.box.height, box.height) >= 0.75 * h,
                  gap >= -0.3 * h, gap <= 0.62 * h,
                  abs(earlier.box.minX - box.minX) <= 1.5 * h,
                  earlier.box.width > 5 * h else { return false }
            if let last = earlier.title.last, ".!?。？！：:".contains(last) { return false }
            return true
        }

        func joined(to earlier: String) -> String {
            guard let a = earlier.last, let b = title.first else { return earlier + title }
            let space = a.isASCII && b.isASCII && a != "-" && !".,!?)]".contains(b)
            return earlier + (space ? " " : "") + title
        }
    }

    func paragraphs(on page: Int) throws -> [DocumentEntry] {
        try Task.checkCancellation()
        if let cached = scans.get(page) ?? text.get(page) { return cached }
        let original = try source(page)
        guard let ref = original.pageRef else { throw Failure.invalidPage }
        let geometry = try Geometry(ref)
        let result = try autoreleasepool { () throws -> [DocumentEntry] in
            guard original.document?.allowsCopying == true else { return [] }
            let length = original.numberOfCharacters
            try Task.checkCancellation()
            guard length > 0, let selection = original.selection(for: NSRange(location: 0, length: length))
            else { return [] }
            let lines = selection.selectionsByLine()
            try Task.checkCancellation()
            var entries: [DocumentEntry] = []
            var previous: Line?
            var paragraph = ""
            var lineHyphens = Set<Int>()
            var bounds = CGRect.null
            func flush() {
                if let area = geometry.area(bounds), !paragraph.isEmpty {
                    entries.append(DocumentEntry(id: "p/\(page)/\(entries.count)", title: paragraph,
                                                 page: page, depth: 0, area: area, lineHyphens: lineHyphens))
                }
                paragraph = ""
                lineHyphens.removeAll()
                bounds = .null
            }
            for fragment in lines {
                try Task.checkCancellation()
                let box = fragment.bounds(for: original).intersection(geometry.crop)
                guard !box.isEmpty else { continue }
                let title = Self.clean(fragment.string ?? "", limit: .max)
                guard !title.isEmpty else { continue }
                let next = Line(title: title, box: box)
                if let previous, paragraph.utf8.count >= 1024 || !next.continues(previous) {
                    flush()
                }
                if paragraph.last == "-", paragraph.dropLast().last?.isLetter == true,
                   title.first?.isLetter == true {
                    lineHyphens.insert(paragraph.count - 1)
                }
                paragraph = next.joined(to: paragraph)
                bounds = bounds.union(box)
                previous = next
            }
            flush()
            return entries
        }
        try Task.checkCancellation()
        text.insert(page, result, cost: result.reduce(0) { $0 + $1.title.utf8.count + 128 })
        return result
    }

    func thumbnail(on page: Int, width: Int) throws -> Data {
        try Task.checkCancellation()
        let key = Preview(page: page, width: width)
        if let data = images.get(key) { return data }
        guard (1...2048).contains(width) else { throw Failure.invalidPreview }
        let data = try autoreleasepool { () throws -> Data in
            let original = try source(page)
            guard let ref = original.pageRef else { throw Failure.invalidPage }
            let image = try raster(original, ref: ref, geometry: Geometry(ref), width: width)
            let bytes = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)
            else { throw Failure.invalidPreview }
            CGImageDestinationAddImage(dest, image, nil)
            guard CGImageDestinationFinalize(dest) else { throw Failure.invalidPreview }
            return bytes as Data
        }
        try Task.checkCancellation()
        images.insert(key, data, cost: data.count)
        return data
    }

    private func raster(_ original: PDFPage, ref: CGPDFPage, geometry: Geometry, width: Int) throws -> CGImage {
        let size = geometry.size
        let rows = (CGFloat(width) * size.height / size.width).rounded()
        guard rows.isFinite, rows <= 8192, rows * CGFloat(width) <= 6_291_456 else { throw Failure.invalidPreview }
        let height = max(1, Int(rows))
        return try autoreleasepool {
            guard let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                    bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { throw Failure.invalidPreview }
            c.setFillColor(gray: 1, alpha: 1)
            c.fill(CGRect(x: 0, y: 0, width: width, height: height))
            c.scaleBy(x: CGFloat(width) / size.width, y: CGFloat(height) / size.height)
            try Task.checkCancellation()
            if original.annotations.contains(where: \.shouldDisplay) {
                // PDFKit applies the crop and rotation itself, including to
                // native annotations. Never composite the source page twice.
                original.draw(with: .cropBox, to: c)
            } else {
                c.concatenate(geometry.transform)
                c.drawPDFPage(ref)
            }
            try Task.checkCancellation()
            guard let result = c.makeImage() else { throw Failure.invalidPreview }
            return result
        }
    }

    /// Scanners sometimes add a real page number or header over an image.
    /// Limit the extra offer to pages with just a few marginal text runs and
    /// a substantial embedded image. Native body text remains authoritative.
    private static func hasScannedBody(_ page: PDFPage, lines: [DocumentEntry]) -> Bool {
        guard (1...3).contains(lines.count), lines.allSatisfy({ line in
            guard !line.scanned, line.title.utf8.count <= 180, let r = line.area else { return false }
            return r.maxY < 0.18 || r.minY > 0.82 || r.maxX < 0.18 || r.minX > 0.82
        }), let ref = page.pageRef, let dict = ref.dictionary else { return false }
        var resources: CGPDFDictionaryRef?, images: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(dict, "Resources", &resources), let resources,
              CGPDFDictionaryGetDictionary(resources, "XObject", &images), let images else { return false }
        var found = false
        CGPDFDictionaryApplyBlock(images, { _, object, _ in
            var stream: CGPDFStreamRef?
            var name: UnsafePointer<CChar>?
            var width: CGPDFInteger = 0, height: CGPDFInteger = 0
            guard CGPDFObjectGetValue(object, .stream, &stream), let stream,
                  let info = CGPDFStreamGetDictionary(stream),
                  CGPDFDictionaryGetName(info, "Subtype", &name), let name, String(cString: name) == "Image",
                  CGPDFDictionaryGetInteger(info, "Width", &width),
                  CGPDFDictionaryGetInteger(info, "Height", &height),
                  min(width, height) >= 160 else { return true }
            found = true
            return false
        }, nil)
        return found
    }

    func canScan(on page: Int) throws -> Bool {
        let lines = try paragraphs(on: page)
        let original = try source(page)
        guard original.document?.allowsCopying == true else { throw Failure.restricted }
        return lines.isEmpty || Self.hasScannedBody(original, lines: lines)
    }

    /// Do not add a text layer to the PDF. The OCR cache lasts only for the
    /// lifetime of this sidebar and is separate from the native PDF text.
    func scan(page: Int) async throws -> [DocumentEntry] {
        let existing = try paragraphs(on: page)
        guard try canScan(on: page) else { return existing }
        let original = try source(page)
        guard let ref = original.pageRef else { throw Failure.invalidPage }
        let geometry = try Geometry(ref)
        let longSide = max(geometry.size.width, geometry.size.height)
        let width = max(1, Int((2048 * (geometry.size.width / longSide)).rounded()))
        let image = try raster(original, ref: ref, geometry: geometry, width: width)
        let started = generation
        let rotation = (Int(ref.rotationAngle) % 360 + 360) % 360
        var result: [DocumentEntry]
        do {
            result = try await Self.recognize(image, page: page, rotation: rotation)
        } catch {
            try Task.checkCancellation()
            throw error as? Failure ?? Failure.recognition
        }
        try Task.checkCancellation()
        guard generation == started else { throw CancellationError() }
        if !existing.isEmpty {
            result.removeAll { line in
                guard let box = line.area else { return true }
                return existing.contains { native in
                    guard let area = native.area else { return false }
                    return area.insetBy(dx: -0.01, dy: -0.01).contains(CGPoint(x: box.midX, y: box.midY))
                }
            }
            if result.isEmpty { return existing }
            result.append(contentsOf: existing)
        }
        if !result.isEmpty {
            scans.insert(page, result, cost: result.reduce(0) { $0 + $1.title.utf8.count + 128 })
        }
        return result
    }

    static func scanLanguages() throws -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        let available = try request.supportedRecognitionLanguages()
        let priorities = ["zh-Hans", "en-US", "zh-Hant"]
        var answer = priorities.filter { available.contains($0) }
        for language in ["zh", "en"] where !answer.contains(where: { $0.hasPrefix(language) }) {
            if let alternative = available.first(where: { $0.hasPrefix(language) }) { answer.append(alternative) }
        }
        guard !answer.isEmpty else { throw Failure.unsupported }
        return answer
    }

    // Only the image, not a live PDFKit object, crosses out of the reader.
    // The normal pass recognizes the view the user sees. A sideways scan may
    // instead need the PDF rotation undone, then projected back for navigation.
    private static func recognize(_ image: CGImage, page: Int, rotation: Int) async throws -> [DocumentEntry] {
        let languages = try scanLanguages()
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        for turn in rotation == 0 ? [0] : [0, rotation] {
            try Task.checkCancellation()
            let orientation: CGImagePropertyOrientation
            switch turn {
            case 90: orientation = .left
            case 180: orientation = .down
            case 270: orientation = .right
            default: orientation = .up
            }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = languages
            request.usesLanguageCorrection = false
            request.minimumTextHeight = 0.006
            let entries = try await withTaskCancellationHandler {
                try autoreleasepool { () throws -> [DocumentEntry] in
                    try Task.checkCancellation()
                    try VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
                    var entries = [DocumentEntry]()
                    for observation in request.results ?? [] {
                        try Task.checkCancellation()
                        guard let best = observation.topCandidates(1).first, best.confidence >= 0.25 else { continue }
                        let title = clean(best.string, limit: .max)
                        guard !title.isEmpty else { continue }
                        let b = observation.boundingBox
                        let rect: CGRect
                        switch turn {
                        case 90: rect = CGRect(x: b.minY, y: b.minX, width: b.height, height: b.width)
                        case 180: rect = CGRect(x: 1-b.maxX, y: b.minY, width: b.width, height: b.height)
                        case 270: rect = CGRect(x: 1-b.maxY, y: 1-b.maxX, width: b.height, height: b.width)
                        default: rect = CGRect(x: b.minX, y: 1-b.maxY, width: b.width, height: b.height)
                        }
                        let area = rect.intersection(unit)
                        guard !area.isEmpty else { continue }
                        entries.append(DocumentEntry(id: "scan/\(page)/\(entries.count)", title: title,
                                                     page: page, depth: 0, area: area))
                    }
                    return entries
                }
            } onCancel: {
                request.cancel()
            }
            if !entries.isEmpty { return entries }
        }
        return []
    }

    /// Accept full-width Latin, mixed CJK spacing and English wrapped lines.
    /// Clip long results around the actual hit, retaining the paragraph area.
    private static func match(_ entry: DocumentEntry, query: String) -> DocumentEntry? {
        let original = entry.title
        let options: String.CompareOptions = [.caseInsensitive, .widthInsensitive, .diacriticInsensitive]
        var text = original.filter { !$0.isWhitespace }
        var found = text.range(of: query, options: options)
        var ignored = Set<String.Index>()
        if found == nil && !entry.lineHyphens.isEmpty {
            for offset in entry.lineHyphens {
                ignored.insert(original.index(original.startIndex, offsetBy: offset))
            }
            text = ""
            for i in original.indices where !ignored.contains(i) && !original[i].isWhitespace {
                text.append(original[i])
            }
            found = text.range(of: query, options: options)
        }
        guard let match = found else { return nil }
        let first = text.distance(from: text.startIndex, to: match.lowerBound)
        let limit = text.distance(from: text.startIndex, to: match.upperBound)
        var index = 0, anchor = original.endIndex, finish = original.endIndex
        for i in original.indices where !original[i].isWhitespace && !ignored.contains(i) {
            if index == first { anchor = i }
            index += 1
            if index == limit { finish = original.index(after: i); break }
        }
        guard anchor < finish else { return entry }
        let start = original.count <= 120 ? original.startIndex :
            original.index(anchor, offsetBy: -26, limitedBy: original.startIndex) ?? original.startIndex
        let end = original.index(start, offsetBy: 120, limitedBy: original.endIndex) ?? original.endIndex
        let left = (start == original.startIndex ? "" : "…") + original[start..<anchor]
        let word = original[anchor..<min(finish,end)]
        let title = String(left + word + original[min(finish,end)..<end]) + (end == original.endIndex ? "" : "…")
        let lo = title.index(title.startIndex, offsetBy:left.count)
        let hi = title.index(lo, offsetBy:word.count, limitedBy:title.endIndex) ?? title.endIndex
        return DocumentEntry(id:entry.id,title:title,page:entry.page,depth:entry.depth,area:entry.area,highlight:lo..<hi)
    }

    /// Search the local outline first. Normal searches never run OCR. Each
    /// update contains only the newly found rows and cumulative page counts.
    func search(_ value: String, pages: [Int], includeScans: Bool = false,
                from cursor: DocumentSearchBatch.Cursor = .init(),
                receive: @MainActor @Sendable (DocumentSearchBatch) -> Void) async throws {
        try Task.checkCancellation()
        let query = value.filter { !$0.isWhitespace }
        guard !query.isEmpty, (0...pages.count).contains(cursor.group) else { return }
        let valid = Set(pages)
        var batch = DocumentSearchBatch()
        batch.withoutText = cursor.withoutText
        batch.partialPages = cursor.partialPages
        batch.skipped = cursor.skipped
        batch.restricted = try !open().allowsCopying
        var found = 0
        for group in cursor.group...pages.count {
            try Task.checkCancellation()
            // Resuming re-reads this page, so carry forward only totals from
            // completed pages even if a boundary falls on its first hit.
            var resume = DocumentSearchBatch.Cursor(group: group, withoutText: batch.withoutText,
                                                     partialPages: batch.partialPages, skipped: batch.skipped)
            let items: [DocumentEntry]
            var scanned = false
            if group == 0 {
                items = try chapters(in: valid)
            } else {
                let page = pages[group-1]
                batch.visited = group
                do {
                    var lines = try paragraphs(on: page)
                    let partial = try (1...3).contains(lines.count) && Self.hasScannedBody(source(page), lines: lines)
                    if !batch.restricted && (lines.isEmpty || partial) && includeScans {
                        scanned = true
                        lines = try await scan(page: page)
                    }
                    if lines.isEmpty && !batch.restricted { batch.withoutText += 1 }
                    if partial && !lines.contains(where: \.scanned) { batch.partialPages += 1 }
                    items = lines
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    try Task.checkCancellation()
                    batch.skipped += 1
                    items = []
                }
            }
            let first = group == cursor.group ? max(cursor.entry, 0) : 0
            for (index, item) in items.enumerated() where index >= first {
                try Task.checkCancellation()
                guard let hit = Self.match(item, query: query) else { continue }
                if found == 250 {
                    resume.entry = index
                    batch.next = resume
                    await receive(batch)
                    return
                }
                batch.hits.append(hit)
                found += 1
            }
            if scanned || group == pages.count || group % 8 == 0 || batch.hits.count >= 12 {
                try Task.checkCancellation()
                await receive(batch)
                batch.hits.removeAll(keepingCapacity: true)
            }
        }
        try Task.checkCancellation()
    }
}

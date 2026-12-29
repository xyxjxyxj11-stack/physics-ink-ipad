import Foundation
import CoreGraphics
import PDFKit
import ImageIO
import UniformTypeIdentifiers

struct DocumentEntry: Identifiable, Sendable {
    let id: String
    let title: String
    let page: Int
    let depth: Int
    /// Fraction of the rotated crop box, with the origin in the upper left.
    let area: CGRect?
}

/// Owns the PDFKit objects for one local document. Open lazily on the actor.
actor DocumentReader {
    private enum Failure: LocalizedError {
        case unreadable, locked, invalidPage, invalidPreview

        var errorDescription: String? {
            switch self {
            case .unreadable: return "无法打开此 PDF。"
            case .locked: return "此 PDF 需要密码。"
            case .invalidPage: return "此 PDF 页码无效。"
            case .invalidPreview: return "无法生成此页的缩略图。"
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
                results.insert(DocumentEntry(id: id, title: title, page: target, depth: depth, area: nil), at: position)
            }
        }
        try visit(root, "c", depth: 0)
        try Task.checkCancellation()
        outline = results
        return results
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
        if let cached = text.get(page) { return cached }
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
            var bounds = CGRect.null
            func flush() {
                if let area = geometry.area(bounds), !paragraph.isEmpty {
                    entries.append(DocumentEntry(id: "p/\(page)/\(entries.count)", title: paragraph,
                                                 page: page, depth: 0, area: area))
                }
                paragraph = ""
                bounds = .null
            }
            for fragment in lines {
                try Task.checkCancellation()
                let box = fragment.bounds(for: original).intersection(geometry.crop)
                guard !box.isEmpty else { continue }
                let title = Self.clean(fragment.string ?? "", limit: 512)
                guard !title.isEmpty else { continue }
                let next = Line(title: title, box: box)
                if let previous, paragraph.utf8.count >= 1024 || !next.continues(previous) {
                    flush()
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
        let sourcePage = try source(page)
        guard let ref = sourcePage.pageRef else { throw Failure.invalidPage }
        let geometry = try Geometry(ref)
        let size = geometry.size
        let rows = (CGFloat(width) * size.height / size.width).rounded()
        guard rows.isFinite, rows <= 8192, rows * CGFloat(width) <= 6_291_456 else { throw Failure.invalidPreview }
        let height = max(1, Int(rows))
        let data = try autoreleasepool { () throws -> Data in
            guard let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                    bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { throw Failure.invalidPreview }
            c.setFillColor(gray: 1, alpha: 1)
            c.fill(CGRect(x: 0, y: 0, width: width, height: height))
            c.scaleBy(x: CGFloat(width) / size.width, y: CGFloat(height) / size.height)
            c.concatenate(geometry.transform)
            try Task.checkCancellation()
            c.drawPDFPage(ref)
            try Task.checkCancellation()
            let bytes = NSMutableData()
            guard let image = c.makeImage(),
                  let dest = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)
            else { throw Failure.invalidPreview }
            CGImageDestinationAddImage(dest, image, nil)
            guard CGImageDestinationFinalize(dest) else { throw Failure.invalidPreview }
            return bytes as Data
        }
        try Task.checkCancellation()
        images.insert(key, data, cost: data.count)
        return data
    }
}

import Foundation
import CoreGraphics
import PencilKit
import PDFKit

/// Input numbers always refer to the original PDF, not the notebook's
/// absolute leaf positions. Emit each chosen page once, in source order.
enum DocumentPages {
    static func parse(_ input: String, in document: PaperDocument) throws -> [Int] {
        let invalid = InkError.problem("请输入这份 PDF 的页码，如 1、3-5。")
        guard input.utf8.count <= 4096 else { throw invalid }
        let normalized = input.folding(options: .widthInsensitive, locale: nil)
            .replacingOccurrences(of: "、", with: ",")
            .replacingOccurrences(of: ";", with: ",")
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: "至", with: "-")
            .replacingOccurrences(of: "~", with: "-")
        var chosen = IndexSet()
        for part in normalized.split(separator: ",", omittingEmptySubsequences: false) {
            let values = part.split(separator: "-", omittingEmptySubsequences: false).map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard (1...2).contains(values.count),
                  values.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
                  let first = Int(values[0]), let last = Int(values[values.count-1]),
                  first >= 1, first <= last, last < Int.max, last-first < document.rows.count,
                  document.rows[first] != nil, document.rows[last] != nil else { throw invalid }
            chosen.insert(integersIn: first...last)
        }
        guard !chosen.isEmpty, chosen.allSatisfy({ document.rows[$0] != nil }) else { throw invalid }
        return Array(chosen)
    }
}

/// This actor owns both Core Graphics documents. Large, unannotated pages do
/// not visit UIKit, allocate a screenshot, or queue the whole output in RAM.
private actor DocumentWriter {
    private var source: CGPDFDocument?
    private var annotatedSource: PDFDocument?
    private let url: URL
    private let target: URL
    private var output: CGContext?

    init(source: URL, target: URL) {
        url = source
        self.target = target
    }

    func open() throws {
        try Task.checkCancellation()
        guard let source = CGPDFDocument(url as CFURL), source.isUnlocked,
              let context = CGContext(target as CFURL, mediaBox: nil, nil) else {
            throw InkError.problem("无法建立 PDF 副本，请检查剩余空间。")
        }
        self.source = source
        output = context
    }

    /// Keep file reads and validation off the UI thread. A valid empty drawing
    /// is only legitimate when the catalog also records an erased sheet.
    func drawing(in snapshot: Paper.ArchiveState, at index: Int, raw: Bool, visible: Bool) throws -> PKDrawing? {
        try Task.checkCancellation()
        let leaf = snapshot.pages[index]
        if !raw { try snapshot.checkMetadata(on: leaf, number: leaf.number) }
        let file = snapshot.directory.appendingPathComponent(leaf.id.uuidString + ".drawing")
        let storage = LocalPaperStorage(root: snapshot.directory)
        let expected = snapshot.drawingIDs.contains(leaf.id)
        do {
            if visible, try storage.isRegular(file) { return nil }
            guard let data = try storage.bytes(file) else {
                if !expected { return nil }
                throw InkError.problem("笔迹文件缺失。")
            }
            let drawing = try autoreleasepool { try Paper.decodeDrawing(data) }
            if drawing.strokes.isEmpty {
                if !expected { return nil }
                throw InkError.problem("笔迹文件为空。")
            }
            return drawing
        } catch {
            throw InkError.problem("PDF 第 \(leaf.number) 页的笔迹缺失或无法读取。请先打开该页，核对恢复结果再导出。")
        }
    }

    func append(page: Int, rendered: Data?) throws {
        try Task.checkCancellation()
        guard let output, let source else { throw InkError.problem("导出已经结束。") }
        try autoreleasepool {
            let image: CGPDFPage?
            let box: CGPDFBox
            if let rendered {
                guard let provider = CGDataProvider(data: rendered as CFData),
                      let sheet = CGPDFDocument(provider), sheet.numberOfPages == 1 else {
                    throw InkError.problem("无法核对第 \(page) 页的排版。")
                }
                image = sheet.page(at: 1)
                box = .mediaBox
            } else {
                image = source.page(at: page)
                box = .cropBox
            }
            guard let image else { throw InkError.problem("无法读取第 \(page) 页。") }
            let size = image.getBoxRect(box).intersection(image.getBoxRect(.mediaBox)).size
            let targetSize = image.rotationAngle % 180 == 0 ? size : CGSize(width: size.height, height: size.width)
            guard targetSize.width > 0, targetSize.height > 0,
                  targetSize.width.isFinite, targetSize.height.isFinite else {
                throw InkError.problem("第 \(page) 页的尺寸不可用。")
            }
            var bounds = CGRect(origin: .zero, size: targetSize)
            let media = Data(bytes: &bounds, count: MemoryLayout<CGRect>.size)
            output.beginPDFPage([kCGPDFContextMediaBox: media] as CFDictionary)
            output.saveGState()
            output.setFillColor(gray: 1, alpha: 1)
            output.fill(bounds)
            output.clip(to: bounds)
            output.concatenate(image.getDrawingTransform(box, rect: bounds, rotate: 0, preserveAspectRatio: false))
            var missingLayer = false
            if rendered != nil {
                // Both the live page and the composer already flattened the
                // original annotations. They must not be applied twice.
                output.drawPDFPage(image)
            } else {
                Paper.drawPDFPage(image, box: box, in: output) {
                    if annotatedSource == nil { annotatedSource = PDFDocument(url: url) }
                    let sheet = annotatedSource?.page(at: page - 1)
                    missingLayer = sheet == nil
                    return sheet
                }
            }
            output.restoreGState()
            output.endPDFPage()
            if missingLayer { throw InkError.problem("无法读取 PDF 第 \(page) 页的原有批注。") }
        }
        try Task.checkCancellation()
    }

    func close(expected: Int?) throws {
        output?.closePDF()
        output = nil
        source = nil
        annotatedSource = nil
        if let expected {
            guard let check = CGPDFDocument(target as CFURL), check.numberOfPages == expected,
                  check.page(at: expected) != nil else {
                throw InkError.problem("导出文件不完整，请检查剩余空间后重试。")
            }
        }
    }
}

struct DocumentOutput {
    let url: URL
    let fallbackPages: Int
}

extension Paper {
    struct ExistingInk {
        let directory: URL
        let leaf: Leaf
        let writing: PKDrawing
        let image: Gray
        let size: CGSize
    }

    /// Snapshot the notebook after flushing the last PencilKit sample. Neither
    /// previous nor next changes, even if a render is cancelled mid-document.
    func exportPDFPages(in id: UUID, pages: [Int], raw: Bool,
                        render: (ExistingInk) async throws -> RenderResult?,
                        progress: (Int, Int) -> Void) async throws -> DocumentOutput {
        try Task.checkCancellation()
        guard let document, document.id == id, !pages.isEmpty, Set(pages).count == pages.count,
              pages.allSatisfy({ document.rows[$0] != nil }) else {
            throw InkError.problem("请选择当前 PDF 中的有效页码。")
        }
        let snapshot = try beginArchive()
        defer { endArchive() }
        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.appendingPathComponent("export-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: false)
        var complete = false
        defer { if !complete { try? fm.removeItem(at: scratch) } }
        let name = pages.count == 1 ? "第 \(pages[0]) 页" : "\(pages.count) 页"
        let destination = scratch.appendingPathComponent("书圣模拟器 · \(name).pdf")
        let writer = DocumentWriter(source: document.url, target: destination)
        var composer: PDFComposer?
        var fallback = 0
        do {
            try await writer.open()
            for (position, page) in pages.sorted().enumerated() {
                try Task.checkCancellation()
                guard let index = document.rows[page], snapshot.pages.indices.contains(index),
                      self.document == document, self.index == snapshot.selected else { throw CancellationError() }
                let leaf = snapshot.pages[index]
                guard leaf.number == page && leaf.source == id else { throw InkError.problem("题纸页码不匹配。") }
                // Keep the actual active overlay, including manual corrections.
                var printed = index == snapshot.selected ? try visiblePDFPage(raw: raw) : nil
                let drawing = try await writer.drawing(in: snapshot, at: index, raw: raw, visible: printed != nil)
                try Task.checkCancellation()
                if printed == nil && (drawing != nil || leaf.fitBackground == false || leaf.formulas?.isEmpty == false) {
                    if composer == nil { composer = try PDFComposer(url: document.url, scratch: scratch) }
                    guard let composer else { throw InkError.problem("未能创建排版副本。") }
                    let locks = snapshot.directory.appendingPathComponent("fixed-" + leaf.id.uuidString + ".json")
                    let needsLayout = !raw && fm.fileExists(atPath: locks.path)
                    let result = try await composer.compose(leaf, ink: drawing ?? PKDrawing(), raw: !needsLayout) { ink, image, size in
                        try await render(ExistingInk(directory: snapshot.directory, leaf: leaf,
                                                     writing: ink, image: image, size: size))
                    }
                    printed = result.data
                    if result.fallback { fallback += 1 }
                }
                try Task.checkCancellation()
                try await writer.append(page: page, rendered: printed)
                progress(position + 1, pages.count)
                await Task.yield()
            }
            try Task.checkCancellation()
            try await writer.close(expected: pages.count)
            try Task.checkCancellation()
            guard self.document == document, self.index == snapshot.selected else { throw CancellationError() }
            complete = true
            return DocumentOutput(url: destination, fallbackPages: fallback)
        } catch {
            try? await writer.close(expected: nil)
            throw error
        }
    }
}

extension InkRenderer {
    /// Validate surviving locks on a copy only. Never save, OCR or update
    /// corrections while exporting another page.
    func renderExistingPDFInk(_ input: Paper.ExistingInk) async throws -> RenderResult? {
        let url = input.directory.appendingPathComponent("fixed-" + input.leaf.id.uuidString + ".json")
        var locked = try LockedInk.readValidated(file: url)
        guard !locked.current.isEmpty else { return nil }
        let strokes = StrokeMap(drawing: input.writing, size: input.size)
        let remaining = locked.remaining(input.image, strokes: strokes)
        let oldPage = locked.merge(InkPage(rows: []), source: remaining)
        let colored = strokes.colored(oldPage)
        guard colored.rows.joined().contains(where: { $0.kind != .ink }) else { return nil }
        var result=try await render(colored, size: input.size, bands: input.leaf.bands ?? [])
        result.printedPaths=locked.paintedPaths(result.items)
        return result
    }
}

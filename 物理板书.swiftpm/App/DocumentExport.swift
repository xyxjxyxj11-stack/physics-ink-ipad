import Foundation
import CoreGraphics
import PencilKit

/// Input numbers always refer to the original PDF, not the notebook's
/// absolute leaf positions. Emit each chosen page once, in source order.
enum DocumentPages {
    static func parse(_ input: String, in document: PaperDocument) throws -> [Int] {
        let invalid = InkError.problem("请输入这份 PDF 的页码，如 1、3-5。")
        guard input.utf8.count <= 4096 else { throw invalid }
        let normalized = input.folding(options: .widthInsensitive, locale: nil)
            .replacingOccurrences(of: "、", with: ",")
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: "~", with: "-")
        var chosen = IndexSet()
        for part in normalized.split(separator: ",", omittingEmptySubsequences: false) {
            let values = part.split(separator: "-", omittingEmptySubsequences: false).map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard (1...2).contains(values.count),
                  values.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
                  let first = Int(values[0]), let last = Int(values[values.count-1]),
                  first >= 1, first <= last, last-first < document.rows.count,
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
    private let source: CGPDFDocument
    private let target: URL
    private var output: CGContext?

    init(source url: URL, target: URL) throws {
        guard let source = CGPDFDocument(url as CFURL), source.isUnlocked,
              let context = CGContext(target as CFURL, mediaBox: nil, nil) else {
            throw InkError.problem("无法建立 PDF 副本，请检查剩余空间。")
        }
        self.source = source
        self.target = target
        output = context
    }

    func append(page: Int, rendered: Data?) throws {
        try Task.checkCancellation()
        guard let output else { throw InkError.problem("导出已经结束。") }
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
            output.drawPDFPage(image)
            output.restoreGState()
            output.endPDFPage()
        }
        try Task.checkCancellation()
    }

    func close(expected: Int?) throws {
        output?.closePDF()
        output = nil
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
        let writer = try DocumentWriter(source: document.url, target: destination)
        var composer: PDFComposer?
        var fallback = 0
        do {
            for (position, page) in pages.enumerated() {
                try Task.checkCancellation()
                guard let index = document.rows[page], snapshot.pages.indices.contains(index),
                      self.document == document, self.index == snapshot.selected else { throw CancellationError() }
                let leaf = snapshot.pages[index]
                guard leaf.number == page && leaf.source == id else { throw InkError.problem("题纸页码不匹配。") }
                if !raw { try snapshot.checkMetadata(on: leaf, number: page) }
                let file = snapshot.directory.appendingPathComponent(leaf.id.uuidString + ".drawing")
                // Keep the actual active overlay, including manual corrections.
                var printed = index == snapshot.selected ? try visiblePDFPage(raw: raw) : nil
                let hasFile = try LocalPaperStorage(root: snapshot.directory).isRegular(file)
                if !hasFile && (snapshot.drawingIDs.contains(leaf.id) || fm.fileExists(atPath: file.path)) {
                    throw InkError.problem("PDF 第 \(page) 页的笔迹文件缺失或无法读取。请先打开该页，核对恢复结果再导出。")
                }
                if printed == nil && (hasFile || leaf.fitBackground == false || leaf.formulas?.isEmpty == false) {
                    let drawing: PKDrawing
                    do {
                        drawing = try autoreleasepool {
                            try hasFile ? Paper.decodeDrawing(Data(contentsOf: file)) : PKDrawing()
                        }
                    } catch {
                        throw InkError.problem("PDF 第 \(page) 页的笔迹无法读取，已保留原件。请先打开该页，核对恢复结果再导出。")
                    }
                    if !drawing.strokes.isEmpty || leaf.fitBackground == false || leaf.formulas?.isEmpty == false {
                        if composer == nil { composer = try PDFComposer(url: document.url, scratch: scratch) }
                        guard let composer else { throw InkError.problem("未能创建排版副本。") }
                        let locks = snapshot.directory.appendingPathComponent("fixed-" + leaf.id.uuidString + ".json")
                        let needsLayout = !raw && fm.fileExists(atPath: locks.path)
                        let result = try await composer.compose(leaf, ink: drawing, raw: !needsLayout) { ink, image, size in
                            try await render(ExistingInk(directory: snapshot.directory, leaf: leaf,
                                                         writing: ink, image: image, size: size))
                        }
                        printed = result.data
                        if result.fallback { fallback += 1 }
                    }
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
        var locked = LockedInk(file: url)
        guard !locked.current.isEmpty else { return nil }
        // Damaged metadata must fall back to the original strokes before any
        // conversion into pixel indices or dictionary keys.
        let safe = CGRect(x: -1, y: -1, width: 3, height: 3)
        guard Set(locked.current.map({ $0.fragment.id })).count == locked.current.count,
              locked.current.allSatisfy({ safe.contains($0.fragment.originalFrame) && safe.contains($0.fragment.frame) })
        else { throw InkError.problem("已保留此页的原笔迹。") }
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

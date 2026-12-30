// Run with zsh tests/document-navigation.zsh. The catalog, PDF and PencilKit
// drawing are all synthetic and confined to a single temporary directory.
import Foundation
import UIKit
import PencilKit

private enum NavFixture {
    static let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
    static let flag = CGRect(x: 116, y: 238, width: 22, height: 18)
    static let target = CGRect(x: 194, y: 375, width: 116, height: 16)

    // Expected positions from the source coordinates alone, independent of
    // PDFKit and Paper's respective transforms. PDF sources are bottom-up.
    static func normalized(_ r: CGRect, on page: Int) -> CGRect {
        let x = (r.minX - 36) / 504, y = (r.minY - 54) / 720
        let w = r.width / 504, h = r.height / 720
        switch page {
        case 2: return CGRect(x: y, y: x, width: h, height: w)
        case 3: return CGRect(x: 1-x-w, y: y, width: w, height: h)
        case 4: return CGRect(x: 1-y-h, y: 1-x-w, width: h, height: w)
        default: return CGRect(x: x, y: 1-y-h, width: w, height: h)
        }
    }

    static func pdf() -> Data {
        // A real grayscale image is the only object painted on page five.
        var scan = ""
        for y in 0..<24 {
            for x in 0..<40 {
                scan += y == 3 || y == 18 || x == y || x == 39-y ? "18" : "FA"
            }
        }
        scan += ">\n"
        func stream(_ text: String, _ extra: String = "") -> String {
            "<< \(extra) /Length \(text.utf8.count) >>\nstream\n\(text)endstream"
        }
        var objects = [
            "<< /Type /Catalog /Pages 2 0 R /Outlines 15 0 R /PageMode /UseOutlines >>",
            "<< /Type /Pages /Count 5 /Kids [5 0 R 7 0 R 9 0 R 11 0 R 13 0 R] >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
            stream(scan, "/Type /XObject /Subtype /Image /Width 40 /Height 24 /ColorSpace /DeviceGray /BitsPerComponent 8 /Filter /ASCIIHexDecode")
        ]
        for i in 1...5 {
            let degrees = (i-1)%4 * 90
            objects.append("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 842] /CropBox [36 54 540 774] /Rotate \(degrees) /Resources << /Font << /F1 3 0 R >> /XObject << /Scan 4 0 R >> >> /Contents \(4+2*i) 0 R >>")
            let text = """
            0 g 116 238 22 18 re f
            BT /F1 18 Tf 104 655 Td (Mechanics page \(i)) Tj ET
            BT /F1 16 Tf 194 378 Td (Target sample \(i)) Tj ET
            BT /F1 13 Tf 110 128 Td (Check the resulting force and its direction) Tj ET
            BT /F1 13 Tf 110 112 Td (using the acceleration vector.) Tj ET
            BT /F1 12 Tf 110 809 Td (Printer marks outside crop.) Tj ET

            """
            objects.append(stream(i == 5 ? "q 350 0 0 240 95 246 cm /Scan Do Q\n" : text))
        }
        objects += [
            "<< /Type /Outlines /First 16 0 R /Last 19 0 R /Count 4 >>",
            "<< /Title (Mechanics) /Parent 15 0 R /First 17 0 R /Last 17 0 R /Count 1 /Next 18 0 R /Dest [5 0 R /XYZ 100 660 null] >>",
            "<< /Title (Thermal motion) /Parent 16 0 R /Dest [7 0 R /Fit] >>",
            "<< /Title (Waves) /Parent 15 0 R /Prev 16 0 R /Next 19 0 R /A << /S /GoTo /D [9 0 R /Fit] >> >>",
            "<< /Title (Scan sheet) /Parent 15 0 R /Prev 18 0 R /Dest [13 0 R /Fit] >>"
        ]
        var result = "%PDF-1.4\n", offsets = [Int]()
        for (i, body) in objects.enumerated() {
            offsets.append(result.utf8.count)
            result += "\(i+1) 0 obj\n\(body)\nendobj\n"
        }
        let at = result.utf8.count
        result += "xref\n0 \(objects.count+1)\n0000000000 65535 f \n"
        for offset in offsets { result += String(format: "%010d 00000 n \n", offset) }
        result += "trailer\n<< /Size \(objects.count+1) /Root 1 0 R >>\nstartxref\n\(at)\n%%EOF\n"
        return Data(result.utf8)
    }

    static func pagePixels(_ data: Data) throws -> Gray {
        guard let source = CGDataProvider(data: data as CFData), let pdf = CGPDFDocument(source),
              pdf.numberOfPages == 1, let page = pdf.page(at: 1),
              let image = PDFSheet.raster(page, size: page.getBoxRect(.mediaBox).size)
        else { throw InkError.problem("Invalid exported page") }
        return try Gray(image: image)
    }

    static func flagVisible(_ image: Gray, page: Int) -> Bool {
        let point = normalized(flag, on: page)
        let x = Int(point.midX * CGFloat(image.width)), y = Int(point.midY * CGFloat(image.height))
        return image.pixels[y * image.width + x] < 80
    }

    @MainActor static func stroke(_ x: Int) -> PKStroke {
        let points = (0...25).map { n in
            PKStrokePoint(location: CGPoint(x: x+n, y: 164-abs(n-12)), timeOffset: Double(n)/90,
                          size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        }
        return PKStroke(ink: PKInk(.pen, color: .black),
                        path: PKStrokePath(controlPoints: points, creationDate: Date()))
    }
}

extension Paper {
    static func checkNavigation(root: URL, paperOnly: Bool) async throws {
        var passed = 0
        func check(_ condition: Bool, _ message: String) throws {
            guard condition else { throw InkError.problem("FAIL \(message)") }
            print("PASS", message)
            passed += 1
        }
        let url = root.appendingPathComponent("navigation.pdf")
        let bookURL = root.appendingPathComponent("scratch", isDirectory: true)
        try FileManager.default.createDirectory(at: bookURL, withIntermediateDirectories: false)
        let data = NavFixture.pdf()
        try data.write(to: url)
        let paper = Paper(testFolder: bookURL)
        let scroll = paper.scroll
        var changes = 0, errors = [String]()
        paper.onChange = { changes += 1 }
        paper.onError = { errors.append($0) }
        func resize(_ width: CGFloat, _ height: CGFloat) {
            scroll.frame = CGRect(x: 0, y: 0, width: width, height: height)
            scroll.setNeedsLayout()
            scroll.layoutIfNeeded()
        }
        resize(770, 560)
        try check(paper.document == nil && !paper.isPDF, "empty catalog has no PDF navigator")
        paper.addPage()
        try paper.importPDF(url)
        scroll.layoutIfNeeded()
        guard let doc = paper.document else { throw InkError.problem("Missing PDF descriptor") }
        try check(paper.index == 2 && paper.count == 7 && doc.page == 1 &&
                  doc.rows == [1:2, 2:3, 3:4, 4:5, 5:6], "one-based PDF to zero-based notebook page mapping")
        let copy = try Data(contentsOf: doc.url)
        try check(doc.url != url && copy == data, "navigator uses the notebook copy")
        func jump(_ page: Int, _ area: CGRect? = nil) {
            paper.jump(in: doc.id, page: page, area: area)
            scroll.layoutIfNeeded()
        }
        func focused(_ r: CGRect, in bounds: CGRect? = nil) -> Bool {
            let frame = bounds ?? paper.rect
            let p = CGPoint(x: frame.minX + r.midX * frame.width, y: frame.minY + r.midY * frame.height)
            let projected = scroll.surface.convert(p, to: scroll)
            // Near the edge, allow exactly the unavoidable off-center distance.
            let v = scroll.bounds, z = scroll.zoomScale, inset = scroll.contentInset
            let x = max(v.width/2-inset.left, min(p.x*z, scroll.contentSize.width-v.width/2+inset.right))
            let y = max(v.height/2-inset.top, min(p.y*z, scroll.contentSize.height-v.height/2+inset.bottom))
            let ok = v.contains(projected) && abs(x-v.midX) < 1.5 && abs(y-v.midY) < 1.5
            if !ok { print("focus mismatch", r, projected, v, x, y, z) }
            return ok && z.isFinite && z >= scroll.minimumZoomScale-0.001 && z <= scroll.maximumZoomScale+0.001
        }
        for page in 1...4 {
            jump(page)
            let before = try NavFixture.pagePixels(paper.exportPDF())
            let portrait = page%2 == 1
            try check(paper.index == page+1 && paper.document?.page == page &&
                      before.width == (portrait ? 504 : 720) && before.height == (portrait ? 720 : 504) &&
                      NavFixture.flagVisible(before, page: page), "page \(page) rotated CropBox and output reference mark")
            let area = NavFixture.normalized(NavFixture.target, on: page)
            let oldChanges = changes
            jump(page, area)
            try check(focused(area) && scroll.zoomScale > scroll.minimumZoomScale && changes == oldChanges,
                      "page \(page) same-page focus zooms without a document change")
            let after = try NavFixture.pagePixels(paper.exportPDF())
            let snap = try paper.snapshot()
            try check(after.pixels == before.pixels && snap.inkBox() == nil,
                      "page \(page) no navigation marks in PDF or handwriting snapshot")
        }
        let area = NavFixture.normalized(NavFixture.target, on: 1)
        jump(1, area)
        try check(focused(area) && paper.index == 2, "direct jump back to portrait page")
        resize(440, 810)
        let target = CGPoint(x: area.midX * paper.size.width, y: area.midY * paper.size.height)
        try check(scroll.bounds.contains(scroll.surface.convert(target, to: scroll)),
                  "focused paragraph stays visible through split-window resize")
        paper.zoom(by: 1.75)
        scroll.layoutIfNeeded()
        jump(1, area)
        try check(focused(area), "split-window focus after portrait resize")
        let edge = CGRect(x: 0.97, y: 0.94, width: 0.2, height: 0.25)
        jump(1, edge)
        try check(focused(edge.intersection(NavFixture.unit)), "near-edge partial area clipped to page")
        jump(1)
        try check(abs(scroll.zoomScale-scroll.minimumZoomScale) < 0.001, "chapter selection fits entire page")
        resize(970, 510)
        jump(1, area)
        let original = paper.pageID, oldOffset = scroll.contentOffset, oldZoom = scroll.zoomScale, oldChanges = changes
        for page in [Int.min, -1, 0, 6, Int.max] { jump(page, area) }
        for invalid in [CGRect.zero, .null, .infinite, CGRect(x: 1.5, y: 0, width: 1, height: 1),
                        CGRect(x: 0.8, y: 0.8, width: -0.3, height: 0.1),
                        CGRect(x: 0, y: 0, width: 0.5, height: 1.5),
                        CGRect(x: CGFloat.nan, y: 0, width: 1, height: 1)] { jump(2, invalid) }
        paper.jump(in: UUID(), page: 3, area: nil)
        try check(changes == oldChanges && original == paper.pageID && oldZoom == scroll.zoomScale &&
                  oldOffset == scroll.contentOffset, "invalid pages, rectangles and unknown IDs leave viewport intact")

        paper.configureGrid(step: 60, visible: true, enabled: true)
        let band = FormulaBand(start: .init(row: 2, col: 1), kind: .integral)
        try paper.insertBand(band)
        paper.configureGrid(visible: false)
        let first = NavFixture.stroke(130)
        paper.canvasViewDidBeginUsingTool(paper.canvas)
        paper.canvas.drawing = PKDrawing(strokes: [first])
        paper.canvasViewDrawingDidChange(paper.canvas)
        jump(3, area)
        try check(paper.pageID == original && paper.inStroke && paper.hasInk, "no page switch during a stroke")
        paper.canvasViewDidEndUsingTool(paper.canvas)
        let marks = changes
        jump(1, area)
        try check(paper.needDrawingSave && paper.canUndo && paper.hasInk && changes == marks,
                  "same-page focus preserves undo and pending save")
        let firstLeaf = paper.book.pages[paper.index]
        let drawingURL = try paper.drawingURL(firstLeaf)
        try check(!FileManager.default.fileExists(atPath: drawingURL.path), "writing is still pending on disk")
        // Simulate a late force update arriving before the delegate's final call.
        paper.canvas.delegate = nil
        paper.canvas.drawing = PKDrawing(strokes: [first, NavFixture.stroke(195)])
        paper.canvas.delegate = paper
        jump(2, NavFixture.normalized(NavFixture.target, on: 2))
        let saved = try PKDrawing(data: Data(contentsOf: drawingURL))
        try check(saved.strokes.count == 2 && paper.document?.page == 2 && !paper.hasInk &&
                  !paper.usesGrid && paper.bands.isEmpty, "cross-page jump flushes late ink and isolates local templates")
        paper.configureGrid(step: 84, visible: true, enabled: true)
        jump(5)
        try check(paper.document?.page == 5 && !paper.hasInk && !paper.usesGrid,
                  "scan-only PDF page reachable with independent defaults")
        jump(1, area)
        try check(focused(area) && paper.pageID == original && paper.handwriting.strokes.count == 2 &&
                  paper.bands == [band] && paper.gridStep == 60 && paper.usesGrid && !paper.gridVisible,
                  "return restores 60-point hidden grid, local integral and both strokes")
        let ink = try paper.snapshot(), exported = try NavFixture.pagePixels(paper.exportPDF())
        jump(4)
        jump(2)
        try check(paper.gridStep == 84 && paper.usesGrid && paper.bands.isEmpty && !paper.hasInk,
                  "second page retains its own grid spacing")
        jump(1)
        let inkAfter = try paper.snapshot(), exportAfter = try NavFixture.pagePixels(paper.exportPDF())
        try check(ink.inkBox() != nil && ink.pixels == inkAfter.pixels && exported.pixels == exportAfter.pixels,
                  "round-trip keeps handwriting and exported raster identical")
        paper.save()
        let restored = Paper(testFolder: bookURL)
        let reopened = try restored.snapshot()
        try check(restored.document == doc && restored.pageID == original && restored.bands == [band] &&
                  !restored.gridVisible && restored.gridStep == 60 && reopened.pixels == ink.pixels,
                  "cold reopen retains document map, local template and handwriting")
        // The paper transform must survive a cold launch before the viewport
        // has real bounds. Simulate a pinch and pan on a rotated PDF page.
        jump(3)
        let catalog = try Data(contentsOf: paper.file)
        scroll.setZoomScale(2.1, animated: false)
        scroll.contentOffset = CGPoint(x: 417, y: 908)
        scroll.scrollViewDidEndDecelerating(scroll)
        guard let position = scroll.position, let viewFile = paper.positionFile else {
            throw InkError.problem("Expected a zoomed PDF position")
        }
        try check(try Data(contentsOf: paper.file) == catalog &&
                  FileManager.default.fileExists(atPath: viewFile.path), "pan persists separately without rewriting the catalog")
        func openAt(_ width: CGFloat, _ height: CGFloat) -> Paper {
            let instance = Paper(testFolder: bookURL)
            instance.scroll.frame = CGRect(x: 0, y: 0, width: width, height: height)
            instance.scroll.setNeedsLayout()
            instance.scroll.layoutIfNeeded()
            return instance
        }
        let resumed = openAt(970, 510)
        try check(resumed.document?.page == 3 && abs(resumed.scroll.zoomScale-2.1) < 0.002 &&
                  abs(resumed.scroll.contentOffset.x-417) < 1 && abs(resumed.scroll.contentOffset.y-908) < 1,
                  "cold reopen returns to the previous PDF page, zoom and pan")
        let split = openAt(530, 715)
        let projected = split.scroll.surface.convert(
            CGPoint(x: position.x * split.size.width, y: position.y * split.size.height), to: split.scroll)
        try check(split.scroll.bounds.contains(projected) && split.scroll.zoomScale > split.scroll.minimumZoomScale,
                  "same reading point stays visible on a different split")
        paper.go(2)
        scroll.layoutIfNeeded()
        paper.go(4)
        scroll.layoutIfNeeded()
        try check(abs(scroll.zoomScale-2.1) < 0.002 && abs(scroll.contentOffset.y-908) < 1,
                  "previous and next page preserve each sheet's transform")
        paper.fit()
        try check(!FileManager.default.fileExists(atPath: viewFile.path) && openAt(970, 510).scroll.position == nil,
                  "fit page clears the saved zoom")
        try Data("damaged viewport".utf8).write(to: viewFile)
        let safe = openAt(970, 510)
        try check(safe.document?.page == 3 && safe.scroll.position == nil && safe.count == 7,
                  "invalid viewport metadata falls back to fit without replacing the notebook")
        jump(1)
        if !paperOnly {
            try await verifyReader(doc, focus: { page, area in
                jump(page, area)
                let fit = abs(scroll.zoomScale - scroll.minimumZoomScale) < 0.001
                return paper.document?.page == page && paper.document?.id == doc.id &&
                       (area.map { focused($0) } ?? fit)
            }, verify: check)
            // A partial editable backup can retain nonconsecutive leaves of
            // the same underlying PDF. Its original page numbers are stable.
            let partialRoot = root.appendingPathComponent("partial", isDirectory: true)
            try FileManager.default.createDirectory(at: partialRoot, withIntermediateDirectories: false)
            let seed = Paper(testFolder: partialRoot)
            let partialID = UUID()
            try data.write(to: seed.sourceURL(partialID))
            try seed.storeIndex(Book(pages: [Leaf(source: partialID, number: 2),
                                             Leaf(source: partialID, number: 5)]))
            let partial = Paper(testFolder: partialRoot)
            partial.scroll.frame = CGRect(x: 0, y: 0, width: 700, height: 530)
            partial.scroll.layoutIfNeeded()
            guard let part = partial.document else { throw InkError.problem("Partial PDF missing") }
            let reader = DocumentReader(url: part.url)
            let chapters = try await reader.chapters(in: Set(part.rows.keys))
            try check(part.page == 2 && part.rows == [2:0, 5:1] &&
                      chapters.map(\.title) == ["Thermal motion", "Scan sheet"] &&
                      chapters.map(\.depth) == [0,0] && chapters.map(\.page) == [2,5],
                      "partial PDF starts on original page two, hides unavailable chapters and rebases depth")
            let preview = try Gray.decode(await reader.thumbnail(on: 2, width: 252))
            try check(NavFixture.flagVisible(preview, page: 2), "partial thumbnail uses the original rotated page")
            partial.jump(in: partialID, page: 5, area: nil)
            partial.jump(in: partialID, page: 3, area: nil)
            try check(partial.index == 1 && partial.document?.page == 5, "a missing source page cannot open a neighbor")
            var hits = [DocumentEntry]()
            try await reader.search("Mechanics", pages: part.rows.keys.sorted()) { hits += $0.hits }
            guard hits.count == 1, let result = hits.first, let area = result.area else {
                throw InkError.problem("Unexpected result from an omitted chapter")
            }
            partial.jump(in: partialID, page: result.page, area: area)
            partial.scroll.layoutIfNeeded()
            let target = CGPoint(x: area.midX * partial.size.width, y: area.midY * partial.size.height)
            try check(partial.index == 0 && partial.document?.page == 2 &&
                      partial.scroll.bounds.contains(partial.scroll.surface.convert(target, to: partial.scroll)),
                      "search result on a retained paragraph returns from original page five to two")
        }
        paper.go(0)
        jump(1)
        try check(paper.index == 0 && paper.document == nil, "stale callbacks never reopen a PDF from blank paper")
        try paper.importPDF(url)
        let second = paper.document
        jump(4, area)
        try check(second != nil && second?.id != doc.id && second?.rows[1] == 7 && paper.document == second &&
                  paper.index == 7, "late callbacks from an earlier import cannot navigate a second copy")
        paper.go(2)
        // Re-create an older, centered 1:1 PDF sheet, using only this fixture's
        // own catalog. No automatic fitting or recentering of preexisting ink.
        paper.book.pages[2].fitBackground = false
        paper.needIndexSave = true
        jump(2)
        let legacyArea = NavFixture.normalized(NavFixture.flag, on: 1)
        jump(1, legacyArea)
        let oldFrame = CGRect(x: (paper.size.width-504)/2, y: (paper.size.height-720)/2, width: 504, height: 720)
        let legacyInk = try paper.snapshot()
        try check(paper.legacyPlacement && focused(legacyArea, in: oldFrame) && legacyInk.pixels == ink.pixels &&
                  paper.bands == [band], "older centered PDF uses legacy focus placement without moving ink")
        try check(errors.isEmpty, "no navigation or persistence errors \(errors)")
        print("PASS", passed, paperOnly ? "paper navigation checks" : "document navigation checks")
    }

    private static func verifyReader(_ doc: PaperDocument, focus: (Int, CGRect?) -> Bool,
                                     verify: (Bool, String) throws -> Void) async throws {
        let reader = DocumentReader(url: doc.url)
        let chapters = try await reader.chapters()
        let again = try await reader.chapters()
        print("outline", chapters.map { "\($0.title) [\($0.page), \($0.depth)]" })
        try verify(chapters.map(\.title) == ["Mechanics", "Thermal motion", "Waves", "Scan sheet"] &&
                   chapters.map(\.page) == [1, 2, 3, 5] && chapters.map(\.depth) == [0, 1, 0, 0] &&
                   chapters.allSatisfy { $0.area == nil }, "nested bookmarks and local GoTo action retain pages")
        try verify(Set(chapters.map(\.id)).count == 4 && again.map(\.id) == chapters.map(\.id),
                   "bookmark identities unique and stable on reload")
        for chapter in chapters {
            try verify(focus(chapter.page, chapter.area), "bookmark ‘\(chapter.title)’ opens the correct full page")
        }
        for page in 1...5 {
            let image = try await reader.thumbnail(on: page, width: 252)
            let repeated = try await reader.thumbnail(on: page, width: 252)
            let thumb = try Gray.decode(image)
            let png = image.starts(with: [137, 80, 78, 71, 13, 10, 26, 10])
            let height = page % 2 == 1 ? 360 : 176
            try verify(png && repeated == image && thumb.width == 252 && thumb.height == height &&
                       thumb.inkBox() != nil, "page \(page) local PNG thumbnail, rotated dimensions and cache")
            let entries = try await reader.paragraphs(on: page)
            if page == 5 {
                try verify(entries.isEmpty, "image-only scan never invents paragraph text")
                continue
            }
            try verify(NavFixture.flagVisible(thumb, page: page), "page \(page) preview reference mark matches export")
            print("paragraphs", page, entries.map(\.title))
            guard let item = entries.first(where: { $0.title.contains("Target sample \(page)") }),
                  let rect = item.area else { throw InkError.problem("No focusable target on \(page)") }
            let target = NavFixture.normalized(NavFixture.target, on: page)
            if abs(rect.midX - target.midX) > 0.022 || abs(rect.midY - target.midY) > 0.022 {
                print("bounds mismatch", rect, "expected", target)
            }
            try verify(item.page == page && NavFixture.unit.contains(rect) && rect.intersects(target) &&
                       abs(rect.midX-target.midX) < 0.022 && abs(rect.midY-target.midY) < 0.022,
                       "page \(page) paragraph bounds agree with PDF source geometry")
            try verify(focus(item.page, rect), "page \(page) real reader result focuses the paper viewport")
            try verify(entries.contains { $0.title.contains("direction using the acceleration vector.") } &&
                       !entries.contains { $0.title.contains("Printer marks") },
                       "page \(page) merges wrapped lines and omits off-crop printer marks")
            let cached = try await reader.paragraphs(on: page)
            try verify(cached.map(\.id) == entries.map(\.id) && entries.count == 3 &&
                       Set(entries.map(\.id)).count == 3, "page \(page) paragraphs keep stable separate identities")
        }
        let alternate = try Gray.decode(await reader.thumbnail(on: 2, width: 140))
        try verify(alternate.width == 140 && alternate.height == 98 && NavFixture.flagVisible(alternate, page: 2),
                   "width changes select a distinct, geometrically correct thumbnail")
        for invalid in [Int.min, 0, 6, Int.max] {
            let text = try? await reader.paragraphs(on: invalid)
            let image = try? await reader.thumbnail(on: invalid, width: 200)
            try verify(text == nil && image == nil, "reader rejects out-of-range page \(invalid)")
        }
        let empty = try? await reader.thumbnail(on: 1, width: 0)
        let oversized = try? await reader.thumbnail(on: 1, width: Int.max)
        try verify(empty == nil && oversized == nil, "reader rejects invalid preview sizes")
    }
}

@main private struct DocumentProbe {
    @MainActor static func main() async {
        do {
            guard let folder = ProcessInfo.processInfo.environment["DOCUMENT_PROBE_FOLDER"] else { exit(2) }
            try await Paper.checkNavigation(root: URL(fileURLWithPath: folder, isDirectory: true),
                                            paperOnly: CommandLine.arguments.contains("--paper-only"))
        } catch { print(error.localizedDescription); exit(1) }
    }
}

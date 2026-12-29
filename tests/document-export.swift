// Built together with Paper.swift in a fresh, isolated Catalyst bundle.
import PDFKit

private enum PDFSample {
    static let origin = CGRect(x: 0.16, y: 0.25, width: 0.15, height: 0.12)
    static let display = CGRect(x: 0.46, y: 0.43, width: 0.14, height: 0.10)
    static let spare = CGRect(x: 0.68, y: 0.69, width: 0.15, height: 0.12)
    static let count = 64

    static func source(_ url: URL) throws {
        let sheet = CGRect(x: 0, y: 0, width: 640, height: 850)
        let data = UIGraphicsPDFRenderer(bounds: sheet).pdfData { context in
            for p in 1...count {
                context.beginPage()
                let c = context.cgContext
                c.setFillColor(gray: 0, alpha: 1)
                c.fill(CGRect(x: 82, y: 115, width: 14 + p, height: 12))
            }
        }
        guard let pdf = PDFDocument(data: data) else { throw InkError.problem("No test PDF") }
        for p in 0..<count {
            let page = pdf.page(at: p)!
            page.setBounds(CGRect(x: 42, y: 60, width: 540, height: 720), for: .cropBox)
            page.rotation = (p % 4) * 90
        }
        guard pdf.write(to: url) else { throw InkError.problem("PDF fixture failed") }
    }

    static func page(_ url: URL, _ page: Int) throws -> CGPDFPage {
        guard let doc = CGPDFDocument(url as CFURL), let pg = doc.page(at: page) else {
            throw InkError.problem("Cannot read exported page \(page)")
        }
        return pg
    }

    static func proof(_ url: URL, _ page: Int) throws -> Gray {
        let p = try self.page(url, page)
        guard let cg = PDFSheet.raster(p, size: p.getBoxRect(.mediaBox).size) else {
            throw InkError.problem("Cannot draw page \(page)")
        }
        return try Gray(image: cg)
    }

    static func hasFont(_ url: URL, _ page: Int) throws -> Bool {
        let p = try self.page(url, page)
        var resources: CGPDFDictionaryRef?, fonts: CGPDFDictionaryRef?
        guard let dict = p.dictionary, CGPDFDictionaryGetDictionary(dict, "Resources", &resources), let resources,
              CGPDFDictionaryGetDictionary(resources, "Font", &fonts), let fonts else { return false }
        return CGPDFDictionaryGetCount(fonts) != 0
    }

    static func pixels(_ image: Gray, in area: CGRect, below: UInt8 = 175) -> Int {
        let box = LockedInk.pixelBox(area, in: image)
        return image.crop(box).pixels.filter { $0 < below }.count
    }

    static func colors(_ url: URL, page: Int) throws -> (blue: Int, yellow: Int, red: Int) {
        let pdf = try self.page(url, page)
        let bounds = pdf.getBoxRect(.mediaBox)
        let w = Int(bounds.width), h = Int(bounds.height)
        var bytes = [UInt8](repeating: 255, count: 4*w*h)
        try bytes.withUnsafeMutableBytes { p in
            let flags = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            guard let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4*w,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: flags) else {
                throw InkError.problem("No RGB context")
            }
            c.drawPDFPage(pdf)
        }
        var blue = 0, yellow = 0, red = 0
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let r = Int(bytes[i]), g = Int(bytes[i+1]), b = Int(bytes[i+2])
            if b > r + 55 && b > g + 25 { blue += 1 }
            if r > b + 40 && g > b + 35 && r > 180 { yellow += 1 }
            if r > g + 55 && r > b + 55 { red += 1 }
        }
        return (blue, yellow, red)
    }

    @MainActor static func ink(_ size: CGSize) -> (PKDrawing, InkBinding) {
        func stroke(_ frame: CGRect, _ type: PKInk.InkType, _ color: UIColor, _ width: CGFloat) -> PKStroke {
            let box = frame.applying(CGAffineTransform(scaleX: size.width,y: size.height))
            let points = (0...50).map { i in
                let x = CGFloat(i) / 50
                let y = type == .marker ? 0.5 : (0.75-abs(x-0.5))
                return PKStrokePoint(location: CGPoint(x: box.minX + box.width * (0.15 + x*0.7),
                                                       y: box.minY + box.height * y),
                                     timeOffset: Double(i) / 80, size: CGSize(width: width, height: width),
                                     opacity: type == .marker ? 0.6 : 1, force: 1, azimuth: 0, altitude: 1)
            }
            return PKStroke(ink: PKInk(type, color: color),
                            path: PKStrokePath(controlPoints: points, creationDate: Date()))
        }
        let pen = stroke(origin, .pen, .blue, 7)
        let marker = stroke(origin, .marker, .yellow, 20)
        let spare = stroke(spare, .pen, .red, 8)
        let fragment = Fragment(kind: .text, text: "W", latex: "", note: "", source: Data(),
                                frame: display, inkFrame: origin, inkColor: "#1954BE")
        return (PKDrawing(strokes: [marker, pen, spare]),
                InkBinding(fragment: fragment, paths: [InkBinding.Source(pen)]))
    }
}

extension Paper {
    static func checkExport(_ root: URL) async throws {
        let fm = FileManager.default
        var passed = 0
        func check(_ result: Bool, _ reason: String) throws {
            guard result else { throw InkError.problem("FAIL \(reason)") }
            print("PASS", reason)
            passed += 1
            fflush(stdout)
        }
        let folder = root.appendingPathComponent("notebook")
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        let input = root.appendingPathComponent("handout.pdf")
        try PDFSample.source(input)
        let original = try Data(contentsOf: input)
        let paper = Paper(testFolder: folder)
        let localSentinel = Data("private-pdf-recovery-bytes".utf8)
        try localSentinel.write(to: folder.appendingPathComponent(".physicsink-relief/sentinel"))
        let renderer = InkRenderer()
        let resized = CGRect(x: 0, y: 0, width: 860, height: 650)
        paper.scroll.frame = resized
        try paper.importPDF(input)
        guard let doc = paper.document else { throw InkError.problem("Expected PDF import") }
        let parsed = try DocumentPages.parse("４， ２、3–4, 2, 7~9", in: doc)
        try check(parsed == [2,3,4,7,8,9], "full-width commas, list, ranges, source order, deduplication")
        let invalid = ["", "0", "1, 2,", "1 2", "2-1", "2--4", "1-65", "1-" + String(Int.max), "4a"]
        try check(invalid.allSatisfy { (try? DocumentPages.parse($0, in: doc)) == nil },
                  "reject invalid ranges, out-of-bounds pages and overflow")
        func write(_ page: Int) throws -> Fragment {
            paper.jump(in: doc.id, page: page, area: PDFSample.display)
            let (ink, lock) = PDFSample.ink(paper.size)
            paper.canvas.drawing = ink
            paper.canvasViewDrawingDidChange(paper.canvas)
            let file = folder.appendingPathComponent("fixed-" + paper.pageID + ".json")
            try JSONEncoder().encode([lock]).write(to: file)
            return lock.fragment
        }
        _ = try write(2)
        _ = try write(3)
        let active = try write(1)
        let layer = try await renderer.render(InkPage(rows: [[active]]), size: paper.size)
        try check(layer.items.count == 1 && layer.failed.isEmpty, "real WebKit renders the verified colored lock")
        paper.show(layer, raw: false)
        let view = paper.scroll.position
        let identity = paper.pageID
        let strokeCount = paper.canvas.drawing.strokes.count
        let sourceFile = try paper.drawingURL(paper.book.pages[paper.index])
        let initialUndo = paper.previous.count
        let emptyHistory = paper.next.count
        let all = Array(1...PDFSample.count)
        var rendered = [Int](), progress = [Int]()
        let result = try await paper.exportPDFPages(in: doc.id, pages: all, raw: false, render: { ink in
            rendered.append(ink.leaf.number)
            return try await renderer.renderExistingPDFInk(ink)
        }, progress: { done,_ in progress.append(done) })
        let full = result.url
        try check(result.fallbackPages == 0 && fm.fileExists(atPath: sourceFile.path) &&
                  CGPDFDocument(full as CFURL)?.numberOfPages == all.count, "64 pages stream to disk with current ink flushed")
        try check(rendered == [2,3] && progress == all, "render only annotated non-current pages, progress in source order")
        try check(paper.document == doc && paper.pageID == identity && paper.scroll.position == view &&
                  paper.previous.count == initialUndo && paper.next.count == emptyHistory &&
                  paper.canvas.drawing.strokes.count == strokeCount && !paper.archiveInFlight,
                  "live viewport, catalog, undo, redo and PencilKit strokes remain unchanged")
        for i in 1...4 {
            let proof = try PDFSample.proof(full, i)
            try check(proof.width == (i%2 == 1 ? 540 : 720) && proof.height == (i%2 == 1 ? 720 : 540),
                      "page \(i) uses rotated CropBox dimensions")
            if i <= 3 {
                let count = try PDFSample.colors(full, page: i)
                print("page", i, "colored pixels", count)
                try check(PDFSample.pixels(proof, in: PDFSample.display) > 20 &&
                          PDFSample.pixels(proof, in: PDFSample.origin, below: 120) < 10 &&
                          PDFSample.pixels(proof, in: PDFSample.spare) > 20,
                          "page \(i) replaces locked source and retains unrelated writing")
                try check(count.blue > 20 && count.yellow > 20 && count.red > 20,
                          "page \(i) preserves blue type, yellow marker and red pen")
            }
        }
        func catalog() throws -> [String: Data] {
            let names = try fm.contentsOfDirectory(atPath: folder.path).filter { $0 != ".physicsink-relief" }
            return try Dictionary(uniqueKeysWithValues: names.map { ($0, try Data(contentsOf: folder.appendingPathComponent($0))) })
        }
        let baseline = try catalog()
        let backup = root.appendingPathComponent("lesson.physicsink")
        try paper.backup(to: backup)
        let archive = try Data(contentsOf: backup)
        let shared = try Data(contentsOf: full)
        try check([shared, archive].allSatisfy { $0.range(of: localSentinel) == nil &&
                  $0.range(of: Data(".physicsink-relief".utf8)) == nil }, "recovery area stays out of shared PDF and backup")
        let selection = try await paper.exportPDFPages(in: doc.id, pages: [2,4], raw: false,
            render: renderer.renderExistingPDFInk, progress: { _,_ in })
        try check(try PDFSample.proof(selection.url, 1).pixels == PDFSample.proof(full, 2).pixels &&
                  PDFSample.proof(selection.url, 2).pixels == PDFSample.proof(full, 4).pixels,
                  "selected pages match their full-document rasters exactly")
        let personal = try await paper.exportPDFPages(in: doc.id, pages: [2], raw: false, render: { input in
            var result = try await renderer.renderExistingPDFInk(input)
            result?.personalTypeface = true
            return result
        }, progress: { _,_ in })
        let restricted = try PDFSample.proof(personal.url, 1)
        try check(try !PDFSample.hasFont(personal.url, 1) && PDFSample.pixels(restricted, in: PDFSample.display) > 20,
                  "personal-font protection rasterizes added type while keeping glyphs visible")
        let fallback = try await paper.exportPDFPages(in: doc.id, pages: [2], raw: false, render: { _ in
            throw InkError.problem("Simulated missing font")
        }, progress: { _,_ in })
        let failed = try PDFSample.proof(fallback.url, 1)
        try check(fallback.fallbackPages == 1 && PDFSample.pixels(failed, in: PDFSample.origin, below: 120) > 20 &&
                  PDFSample.pixels(failed, in: PDFSample.display) == 0, "renderer failure keeps raw ink, no hole or phantom glyph")
        let alternate = try await paper.exportPDFPages(in: doc.id, pages: [1], raw: true,
            render: renderer.renderExistingPDFInk, progress: { _,_ in })
        try check(try PDFSample.pixels(PDFSample.proof(alternate.url, 1), in: PDFSample.display) == 0 &&
                  !paper.raw && paper.canvas.layer.mask != nil, "a different requested mode never toggles the live canvas")
        paper.show(layer, raw: true)
        let raw = try await paper.exportPDFPages(in: doc.id, pages: [1,2], raw: true,
            render: { _ in throw InkError.problem("Raw must not request layout") }, progress: { _,_ in })
        try check(try raw.fallbackPages == 0 && PDFSample.proof(raw.url, 2).pixels == failed.pixels &&
                  PDFSample.pixels(PDFSample.proof(raw.url, 1), in: PDFSample.origin, below: 120) > 20,
                  "raw mode applies to every requested sheet")
        paper.show(layer, raw: false)
        let oldDirectories = Set(try fm.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix("export-") })
        let cancelled = Task {
            try await paper.exportPDFPages(in: doc.id, pages: all, raw: false,
                render: renderer.renderExistingPDFInk, progress: { done,_ in
                    if done == 4 { withUnsafeCurrentTask { $0?.cancel() } }
                })
        }
        do { _ = try await cancelled.value; throw InkError.problem("Ignored cancellation") }
        catch is CancellationError {}
        let newDirectories = Set(try fm.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix("export-") })
        try check(oldDirectories == newDirectories && !paper.archiveInFlight, "cancelled export removes partial PDF and unlocks backup")
        for (id, pages) in [(doc.id, []), (doc.id, [2,2]), (doc.id, [65]), (UUID(), [1])] {
            do {
                _ = try await paper.exportPDFPages(in: id, pages: pages, raw: false,
                    render: renderer.renderExistingPDFInk, progress: { _,_ in })
                throw InkError.problem("Accepted invalid export")
            } catch {
                try check(error.localizedDescription != "Accepted invalid export", "reject invalid document or page selection \(pages)")
            }
        }
        let remotePage = try paper.drawingURL(paper.book.pages[doc.rows[2]!])
        let saved = try Data(contentsOf: remotePage)
        for missing in [true, false] {
            if missing { try fm.removeItem(at: remotePage) }
            else { try Data("corrupt".utf8).write(to: remotePage) }
            var reason = ""
            do {
                _ = try await paper.exportPDFPages(in: doc.id, pages: [1,2,4], raw: false,
                    render: renderer.renderExistingPDFInk, progress: { _,_ in })
            } catch { reason = error.localizedDescription }
            let after = Set(try fm.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix("export-") })
            try check(reason.contains("第 2 页") && reason.contains("笔迹") && !paper.archiveInFlight &&
                      oldDirectories == after && paper.pageID == identity,
                      "known ink failure cannot silently export a blank PDF or leave partial output, missing \(missing)")
            try saved.write(to: remotePage, options: .atomic)
        }
        let locksURL = folder.appendingPathComponent("fixed-" + paper.book.pages[doc.rows[2]!].id.uuidString + ".json")
        let savedLocks = try Data(contentsOf: locksURL)
        try savedLocks.write(to: folder.appendingPathComponent(".physicsink-relief").appendingPathComponent(locksURL.lastPathComponent))
        try fm.removeItem(at: locksURL)
        var attachmentWarning = ""
        do {
            _ = try await paper.exportPDFPages(in: doc.id, pages: [2,4], raw: false,
                render: renderer.renderExistingPDFInk, progress: { _,_ in })
        } catch { attachmentWarning = error.localizedDescription }
        try check(attachmentWarning.contains("第 2 页") && attachmentWarning.contains("排版记录") &&
                  !fm.fileExists(atPath: locksURL.path), "missing known locks cannot silently alter a typeset PDF")
        let rawOnly = try await paper.exportPDFPages(in: doc.id, pages: [2], raw: true,
            render: renderer.renderExistingPDFInk, progress: { _,_ in })
        try check(try PDFSample.proof(rawOnly.url, 1).pixels == failed.pixels,
                  "raw PDF export stays available when an optional lock file is missing")
        try savedLocks.write(to: locksURL, options: .atomic)
        try check(try catalog() == baseline && Data(contentsOf: doc.url) == original &&
                  Data(contentsOf: backup) == archive, "source PDF, locks, all notebook bytes and backup untouched")
        let copy = root.appendingPathComponent("after.physicsink")
        try paper.backup(to: copy)
        try check(try Data(contentsOf: copy) == archive, "new editable backup still identical after all exports")
        print("PASS", passed, "PDF export checks")
    }
}

@main struct ExportProbe {
    @MainActor static func main() async {
        do {
            let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
            guard try Assets.userFolder().path.hasPrefix(root.path + "/") else {
                throw InkError.problem("Test isolation failed")
            }
            try await Paper.checkExport(root)
        } catch { print("FAIL", error.localizedDescription); exit(1) }
    }
}

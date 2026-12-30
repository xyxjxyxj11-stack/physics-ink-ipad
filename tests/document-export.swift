// Built together with Paper.swift in a fresh, isolated Catalyst bundle.
import PDFKit

private enum PDFSample {
    static let origin = CGRect(x: 0.16, y: 0.25, width: 0.15, height: 0.12)
    static let display = CGRect(x: 0.46, y: 0.43, width: 0.14, height: 0.10)
    static let spare = CGRect(x: 0.68, y: 0.69, width: 0.15, height: 0.12)
    static let count = 64

    static func source(_ url: URL, annotated: Bool = false) throws {
        let length = annotated ? 8 : count
        let sheet = CGRect(x: 0, y: 0, width: 640, height: 850)
        let data = UIGraphicsPDFRenderer(bounds: sheet).pdfData { context in
            for p in 1...length {
                context.beginPage()
                let c = context.cgContext
                c.setFillColor(gray: 0, alpha: 1)
                c.fill(CGRect(x: 82, y: 115, width: 14 + p, height: 12))
            }
        }
        guard let pdf = PDFDocument(data: data) else { throw InkError.problem("No test PDF") }
        for p in 0..<length {
            let page = pdf.page(at: p)!
            page.setBounds(CGRect(x: 42, y: 60, width: 540, height: 720), for: .cropBox)
            if annotated {
                let frame = PDFAnnotation(bounds: CGRect(x: 175, y: 250, width: 130, height: 90),
                                          forType: .square, withProperties: nil)
                frame.color = .red
                frame.interiorColor = .red
                frame.shouldDisplay = true
                frame.shouldPrint = true
                page.addAnnotation(frame)
                let ink = PDFAnnotation(bounds: CGRect(x: 70, y: 100, width: 300, height: 100),
                                        forType: .ink, withProperties: nil)
                let path = UIBezierPath()
                path.move(to: CGPoint(x: 10, y: 20))
                path.addLine(to: CGPoint(x: 250, y: 60))
                let border = PDFBorder()
                border.lineWidth = 8
                ink.border = border
                ink.color = .blue
                ink.add(path)
                ink.shouldDisplay = true
                ink.shouldPrint = true
                page.addAnnotation(ink)
                let hidden = PDFAnnotation(bounds: CGRect(x: 150, y: 500, width: 120, height: 60),
                                           forType: .square, withProperties: nil)
                hidden.interiorColor = .black
                hidden.shouldDisplay = false
                hidden.shouldPrint = false
                page.addAnnotation(hidden)
            }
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
        let sparse = PaperDocument(id: doc.id, url: doc.url, rows: [2:0,4:1,5:2,6:3], page: 2)
        try check(try DocumentPages.parse("４至５；２、５−６", in: sparse) == [2,4,5,6] &&
                  (try? DocumentPages.parse("2-4", in: sparse)) == nil &&
                  (try? DocumentPages.parse("1", in: sparse)) == nil,
                  "partial PDF uses source numbers and rejects a range across a missing interior page")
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
        let selection = try await paper.exportPDFPages(in: doc.id, pages: [4,2], raw: false,
            render: renderer.renderExistingPDFInk, progress: { _,_ in })
        try check(try PDFSample.proof(selection.url, 1).pixels == PDFSample.proof(full, 2).pixels &&
                  PDFSample.proof(selection.url, 2).pixels == PDFSample.proof(full, 4).pixels,
                  "out-of-order selections retain original PDF order and exact page rasters")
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
        let damaged: [(String, Data?)] = [("missing", nil), ("corrupt", Data("corrupt".utf8)),
                                           ("valid but unexpectedly empty", Paper.encodeDrawing(PKDrawing()))]
        for (kind, bytes) in damaged {
            if let bytes { try bytes.write(to: remotePage) }
            else { try fm.removeItem(at: remotePage) }
            var reason = ""
            do {
                _ = try await paper.exportPDFPages(in: doc.id, pages: [1,2,4], raw: false,
                    render: renderer.renderExistingPDFInk, progress: { _,_ in })
            } catch { reason = error.localizedDescription }
            let after = Set(try fm.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix("export-") })
            try check(reason.contains("第 2 页") && reason.contains("笔迹") && !paper.archiveInFlight &&
                      oldDirectories == after && paper.pageID == identity,
                      "known \(kind) drawing cannot silently export a blank PDF or leave partial output")
            try saved.write(to: remotePage, options: .atomic)
        }
        let locksURL = folder.appendingPathComponent("fixed-" + paper.book.pages[doc.rows[2]!].id.uuidString + ".json")
        let savedLocks = try Data(contentsOf: locksURL)
        for (bytes, count) in [(Data("bad record".utf8), 1), (Data("[]".utf8), 0)] {
            try bytes.write(to: locksURL)
            let recovered = try await paper.exportPDFPages(in: doc.id, pages: [2], raw: false,
                render: renderer.renderExistingPDFInk, progress: { _,_ in })
            try check(try recovered.fallbackPages == count && PDFSample.proof(recovered.url, 1).pixels == failed.pixels &&
                      Data(contentsOf: locksURL) == bytes,
                      "distinguish damaged metadata from legitimate empty layout without dropping ink, fallback \(count)")
        }
        try savedLocks.write(to: locksURL)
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
        let annotated = root.appendingPathComponent("annotated.pdf")
        try PDFSample.source(annotated, annotated: true)
        let originalAnnotations = try Data(contentsOf: annotated)
        let other = root.appendingPathComponent("annotation-notebook")
        try fm.createDirectory(at: other, withIntermediateDirectories: false)
        let mixed = Paper(testFolder: other)
        try mixed.importPDF(annotated)
        guard let book = mixed.document else { throw InkError.problem("Missing annotated sheet") }
        for page in 5...8 {
            mixed.jump(in: book.id, page: page, area: nil)
            mixed.canvas.drawing = PDFSample.ink(mixed.size).0
            mixed.canvasViewDrawingDidChange(mixed.canvas)
        }
        for raw in [true, false] {
            let output = try await mixed.exportPDFPages(in: book.id, pages: Array(1...8), raw: raw,
                render: renderer.renderExistingPDFInk, progress: { _,_ in })
            for number in 1...8 {
                let pixels = try PDFSample.proof(output.url, number)
                let colors = try PDFSample.colors(output.url, page: number)
                func sample(_ x: Int, _ y: Int) -> UInt8 {
                    let u = x - 42, v = y - 60
                    let xy = [(u, 720-v), (v, u), (540-u, v), (720-v, 540-u)][(number-1)%4]
                    return pixels.pixels[xy.1 * pixels.width + xy.0]
                }
                try check(colors.blue > 900 && colors.red > 10_000 && sample(240,295) < 170 &&
                          sample(200,140) < 170 && (number > 4 || sample(210,530) > 245) &&
                          (number <= 4 || colors.yellow > 20),
                          "native visible ink and square retain color and crop position on page \(number), raw \(raw)")
            }
        }
        try check(try Data(contentsOf: book.url) == originalAnnotations && mixed.document?.page == 8,
                  "native annotations stay in the original and export preserves the active sheet")
        print("PASS", passed, "PDF export checks")
        try await checkInserts(root,input:input,renderer:renderer)
    }
    static func checkInserts(_ root:URL,input:URL,renderer:InkRenderer) async throws {
        var count=0
        func check(_ ok:Bool,_ message:String)throws{
            guard ok else {throw InkError.problem("FAIL "+message)}
            count+=1;print("PASS",message);fflush(stdout)
        }
        func rejects(_ what:String,_ action:()throws -> Void)throws {
            do {try action()}catch{try check(true,what);return}
            throw InkError.problem("FAIL accepted "+what)
        }
        let fm=FileManager.default
        let folder=root.appendingPathComponent("formulas")
        try fm.createDirectory(at:folder,withIntermediateDirectories:false)
        let p=Paper(testFolder:folder)
        let t0=ProcessInfo.processInfo.systemUptime
        let all=InsertLibrary.entries
        try check(all.count==200 && InsertLibrary.lookup.count==200 && EquationBook.shared.entries.count==194,"200 insertions independent of OCR dictionary")
        try check(InsertLibrary.tones==InkSwatch.writing.map(\.id),"six matching ink colours")
        let first=all[0],center=CGPoint(x:248,y:255)
        var recents=[String]()
        p.onInsertedFormula={recents.append($0)}
        try p.prepareFormula(first)
        p.cancelPlacement()
        try check(recents.isEmpty && p.formulas.isEmpty && !p.canUndo,"cancelled picker leaves recents and undo clean")
        try p.prepareFormula(first)
        try p.place(at:center)
        let t1=ProcessInfo.processInfo.systemUptime
        print(String(format:"PLATE cold load + first placement commit %.1f ms",(t1-t0)*1000))
        try check(p.formulas.count==1 && p.formulas[0].tex==first.tex && !p.hasInk && !p.canRedo && p.canUndo,"placement saves true equation with its own undo")
        try check(try p.snapshot().inkBox()==nil && p.handwriting.strokes.isEmpty,"insert never re-enters recognition")
        let mark=p.formulas[0]
        try check(mark.frame.midX==center.x && mark.frame.midY==center.y && p.placement==nil,"tap is the center and placement ends")
        p.undo()
        try check(p.formulas.isEmpty && !p.canUndo && p.canRedo,"single undo of insertion")
        p.redo()
        try check(p.formulas==[mark] && p.canUndo && !p.canRedo,"redo retains exact location and identity")
        try p.prepareFormula(all[1])
        try rejects("insertion over another equation"){try p.place(at:center)}
        try check(p.placement != nil && p.formulas==[mark],"overlap keeps the pending choice")
        p.cancelPlacement()
        let at=CellAddress(row:Int(center.y/p.gridStep),col:Int(center.x/p.gridStep))
        try rejects("template cannot cover inserted formula"){try p.insertBand(FormulaBand(start:at,kind:.compoundFraction,count:2))}
        var changed=try mark.scaled(1.15,in:p.size)
        changed.tone=InkSwatch.writing[1].id
        p.beginPlacement(.equation(changed))
        try p.place(at:CGPoint(x:280,y:218))
        let moved=p.formulas[0]
        try check(p.formulas.count==1 && moved.id==mark.id && moved.tone==changed.tone && moved.frame==changed.centered(at:CGPoint(x:280,y:218),in:p.size),"resize recolour and reposition are one edit")
        try p.prepareFormula(all[2],replacing:moved)
        let alternate=p.formulas[0]
        try check(alternate.id==mark.id && alternate.key==all[2].id && alternate.tone==moved.tone,"swap expression retains stable identity and ink")
        try check(recents==[first.id,all[2].id],"recent list changes only on committed insertion or replacement")
        try p.deleteFormula(alternate)
        try check(p.formulas.isEmpty,"delete one independent equation")
        p.undo();p.undo()
        try check(p.formulas==[moved],"undo deletion and replacement")
        let t2=ProcessInfo.processInfo.systemUptime
        let expected=[(540,216),(822,216),(280,515),(540,515),(822,515)]
        for (i,pair) in expected.enumerated(){
            try p.prepareFormula(all[i+1])
            try p.place(at:CGPoint(x:pair.0,y:pair.1))
        }
        let t3=ProcessInfo.processInfo.systemUptime
        print(String(format:"PLATE warm placements with storage %.1f ms average",(t3-t2)*200))
        try check(p.formulas.count==6 && p.formulas.map(\.key)==Array(all.prefix(6)).map(\.id),"six independent placements")
        let sample=root.appendingPathComponent("inserts.pdf")
        try p.exportPDF().write(to:sample)
        let raster=try PDFSample.proof(sample,1)
        try check(try PDFSample.hasFont(sample,1) && PDFSample.colors(sample,page:1).blue>140,"vector formula layer and coloured ink exported")
        let norm=CGAffineTransform(scaleX:1/p.size.width,y:1/p.size.height)
        try check(p.formulas.allSatisfy{PDFSample.pixels(raster,in:$0.frame.applying(norm))>85},"every placed equation in intended PDF region")
        let formulas=p.formulas
        p.go(0)
        let cold=Paper(testFolder:folder)
        try check(cold.formulas==formulas && !cold.hasInk && cold.count==1,"placements persist with no drawing file")
        try check(try !fm.fileExists(atPath:cold.drawingURL(cold.book.pages.first!).path),"no synthetic PencilKit file")
        let archive=root.appendingPathComponent("formula-backup.physicsink")
        try cold.backup(to:archive)
        let restored=root.appendingPathComponent("recovered")
        try fm.createDirectory(at:restored,withIntermediateDirectories:false)
        let q=Paper(testFolder:restored)
        _=try q.restore(from:archive)
        q.go(1)
        try check(q.formulas==formulas && q.count==2,"editable backup restores exact stamps on separate page")
        var invalid=mark
        invalid.frame.origin.x = -.infinity
        try check(!PlacedFormula.valid([invalid],in:p.size) && !PlacedFormula.valid([mark,mark],in:p.size),"invalid rectangle or duplicate identities rejected")
        invalid=mark;invalid.tone="not-a-swatch"
        try check(!PlacedFormula.valid([invalid],in:p.size),"only bundled colours restored")
        var corrupt=try JSONSerialization.jsonObject(with:JSONEncoder().encode(mark)) as! [String:Any]
        corrupt["tex"]="x=0"
        let altered=try JSONDecoder().decode(PlacedFormula.self,from:JSONSerialization.data(withJSONObject:corrupt))
        try check(!PlacedFormula.valid([altered],in:p.size),"incoming formula cannot substitute different TeX under same key")
        try q.importPDF(input)
        guard let doc=q.document else {throw InkError.problem("Missing paper")}
        let point=CGPoint(x:277,y:314)
        try q.prepareFormula(all[0]);try q.place(at:point)
        let old=q.formulas[0]
        q.jump(in:doc.id,page:2,area:nil)
        try q.prepareFormula(all[3]);try q.place(at:point)
        let current=q.formulas[0]
        let live=q.index
        for raw in [true,false] {
            let result=try await q.exportPDFPages(in:doc.id,pages:[1,2],raw:raw,render:renderer.renderExistingPDFInk,progress:{_,_ in})
            if !raw {try fm.copyItem(at:result.url,to:root.appendingPathComponent("two-pages.pdf"))}
            for (n,f) in [old,current].enumerated() {
                let s=try PDFSample.proof(result.url,n+1)
                let t=CGAffineTransform(scaleX:1/(n==0 ? 895.5:1194),y:1/(n==0 ? 1194:895.5))
                try check(try PDFSample.hasFont(result.url,n+1) && PDFSample.pixels(s,in:f.frame.applying(t))>100,
                          "PDF-only mark retained on page \(n+1), raw \(raw)")
            }
        }
        try check(q.index==live && q.formulas==[current] && q.canUndo,"range export keeps live formula and undo stack")
        q.undo()
        try check(q.formulas.isEmpty,"undo after export")
        let (drawing,_)=PDFSample.ink(q.size)
        q.canvas.drawing=drawing;q.canvasViewDrawingDidChange(q.canvas)
        try q.prepareFormula(all[4])
        let overlap=CGPoint(x:PDFSample.origin.midX*q.size.width,y:PDFSample.origin.midY*q.size.height)
        try rejects("insertion over live handwriting"){try q.place(at:overlap)}
        q.cancelPlacement()
        let before=q.canvas.drawing
        try q.prepareFormula(all[1]);try q.place(at:CGPoint(x:0.65*q.size.width,y:0.4*q.size.height))
        try check(q.canvas.drawing==before,"mixed insertion leaves real strokes untouched")
        let start=ProcessInfo.processInfo.systemUptime
        var visible=0
        for entry in all {
            for color in InsertLibrary.tones {
                if FormulaArt.available(entry.id,tone:color) {visible+=1}
            }
        }
        try check(visible==1200,"all local formula pages bound to correct identifiers")
        print(String(format:"1200 page checks %.1f ms",(ProcessInfo.processInfo.systemUptime-start)*1000))
        print("PASS",count,"direct insertion checks")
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
            if ProcessInfo.processInfo.environment["TEST_EXAM_PAIR"]=="1" {
                try await Paper.makeExercisePair(in:root)
            }
        } catch { print("FAIL", error.localizedDescription); exit(1) }
    }
}

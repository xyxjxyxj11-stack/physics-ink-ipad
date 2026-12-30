// Run with zsh tests/document-reader.zsh. This program generates its own PDF
// fixtures, then reopens the saved bytes through the app's isolated reader.
import Foundation
import UIKit
import PDFKit
import ImageIO

@main
struct DocumentProbe {
    struct Failure: Error {
        let reason: String
        init(_ reason: String) { self.reason = reason }
    }

    static let page = CGRect(x: 0, y: 0, width: 600, height: 800)
    static let crop = CGRect(x: 40, y: 80, width: 500, height: 650)
    static let verbose = CommandLine.arguments.contains("--verbose")

    static func check(_ result: Bool, _ reason: String) throws {
        if !result { throw Failure(reason) }
        print("PASS", reason)
    }

    // A known bookmark tree independent of PDFKit's export path. This also
    // covers a destination-less folder and an ignored URI action.
    static func makeOutline(_ folder: URL, additionalChild: Bool = false) throws -> URL {
        let header = [
            "/Type /Catalog /Pages 2 0 R /Outlines 8 0 R",
            "/Type /Pages /MediaBox [0 0 600 800] /Count 5 /Kids [3 0 R 4 0 R 5 0 R 6 0 R 7 0 R]"
        ]
        let pages = Array(repeating: "/Type /Page /Parent 2 0 R /Resources << >> /Contents []", count: 5)
        let title = "动量守恒".utf16.map { String(format: "%04X", $0) }.joined()
        var tree = [
            "/Type /Outlines /First 9 0 R /Last 15 0 R /Count 7",
            "/Parent 8 0 R /Title (Mechanics) /Dest [3 0 R /Fit] /First 10 0 R /Last 11 0 R /Count 3 /Next 13 0 R",
            "/Parent 9 0 R /Title <FEFF\(title)> /A << /S /GoTo /D [4 0 R /XYZ 20 50 null] >> /Next 11 0 R",
            "/Parent 9 0 R /Title (Energy) /Dest [5 0 R /Fit] /Prev 10 0 R /First 12 0 R /Last 12 0 R /Count 1",
            "/Parent 11 0 R /Title (Energy) /Dest [6 0 R /Fit]",
            "/Parent 8 0 R /Title (Scans) /First 14 0 R /Last 14 0 R /Count 1 /Prev 9 0 R /Next 15 0 R",
            "/Parent 13 0 R /Title (First scan) /Dest [7 0 R /Fit]",
            "/Parent 8 0 R /Title (External) /A << /S /URI /URI (https://example.invalid/ignored) >> /Prev 13 0 R"
        ]
        if additionalChild {
            tree[0] = "/Type /Outlines /First 9 0 R /Last 17 0 R /Count 10"
            tree[5] = "/Parent 8 0 R /Title (Scans) /First 14 0 R /Last 16 0 R /Count 2 /Prev 9 0 R /Next 15 0 R"
            tree[6] += " /Next 16 0 R"
            tree[7] += " /Next 17 0 R"
            tree.append("/Parent 13 0 R /Title (Retained scan) /Dest [4 0 R /Fit] /Prev 14 0 R")
            tree.append("/Parent 8 0 R /Title (Absent root) /Dest [7 0 R /Fit] /First 18 0 R /Last 18 0 R /Count 1 /Prev 15 0 R")
            tree.append("/Parent 17 0 R /Title (Another branch) /Dest [3 0 R /Fit]")
        }
        var pdf = "%PDF-1.4\n"
        var table = ["0000000000 65535 f \n"]
        for item in header + pages + tree {
            let offset = pdf.utf8.count
            pdf += "\(table.count) 0 obj\n<< \(item) >>\nendobj\n"
            table.append(String(format: "%010d 00000 n \n", offset))
        }
        let offset = pdf.utf8.count
        pdf += "xref\n0 \(table.count)\n" + table.joined()
        pdf += "trailer\n<< /Size \(table.count) /Root 1 0 R >>\nstartxref\n\(offset)\n%%EOF\n"
        let url = folder.appendingPathComponent(additionalChild ? "partial.pdf" : "outline.pdf")
        try Data(pdf.utf8).write(to: url)
        return url
    }

    @MainActor
    static func makeFixture(_ folder: URL) throws -> URL {
        func label(_ string: String, x: CGFloat, y: CGFloat) {
            (string as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [
                .font: UIFont.systemFont(ofSize: 18), .foregroundColor: UIColor.black
            ])
        }
        let format = UIGraphicsImageRendererFormat()
        format.opaque = true
        format.scale = 1
        let scan = UIGraphicsImageRenderer(size: page.size, format: format).image { image in
            UIColor.white.setFill()
            image.fill(page)
            for index in 1...6 {
                label("Printed text only on an image. 图像页", x: 80, y: CGFloat(index * 90))
            }
        }
        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            for _ in 0..<4 {
                context.beginPage()
                label("Outside crop", x: 45, y: 15)
                label("Motion and waves", x: 100, y: 120)
                label("The initial velocity of this particle", x: 105, y: 220)
                label("can be measured in metres per second.", x: 105, y: 244)
                label("动量守恒定律", x: 150, y: 460)
                label("动量守恒定律", x: 212, y: 590)
            }
            for _ in 0..<2 {
                context.beginPage()
                scan.draw(in: page)
            }
            context.beginPage()
            context.beginPage()
            label("当物体不受外力作用时，", x: 55, y: 90)
            label("系统的总动量保持不变。", x: 55, y: 114)
            label("A slower particle", x: 55, y: 280)
            label("A faster particle", x: 340, y: 280)
            label("has less momentum.", x: 55, y: 304)
            label("has more momentum.", x: 340, y: 304)
            label("Only this heading", x: 55, y: 690)
            label("Hidden", x: 551, y: 690)
            for index in 9...27 {
                context.beginPage()
                label("Unique \(index)", x: 70, y: 130)
            }
            for index in 28...39 {
                context.beginPage()
                for row in 1...24 {
                    label("Window item \(index)-\(row).", x: 78, y: CGFloat(row * 29))
                }
            }
            for index in 40...43 {
                context.beginPage()
                scan.draw(in: page)
                label("Page \(index)", x: 246, y: 680)
            }
            context.beginPage()
            label("A very important achieve-", x: 100, y: 280)
            label("ment in mechanics.", x: 100, y: 304)
            label("Observe the charge-time plot.", x: 100, y: 380)
            let long = String(repeating: "abc", count: 200) + "tailword"
            (long as NSString).draw(at: CGPoint(x: 85, y: 490),
                                    withAttributes: [.font: UIFont.systemFont(ofSize: 1)])
            for _ in 45...48 { context.beginPage() }
        }
        guard let doc = PDFDocument(data: data) else { throw Failure("Fixture construction failed") }
        for index in [0,1,2,3,7] {
            guard let current = doc.page(at: index) else { throw Failure("Fixture page missing") }
            current.setBounds(crop, for: .cropBox)
            if index < 4 { current.rotation = index * 90 }
        }
        for turn in 0..<4 {
            let mixed = doc.page(at: 39 + turn)!
            mixed.setBounds(crop, for: .cropBox)
            mixed.rotation = turn * 90
            let annotated = doc.page(at: 44 + turn)!
            annotated.setBounds(crop, for: .cropBox)
            let square = PDFAnnotation(bounds: CGRect(x: 175, y: 250, width: 130, height: 90),
                                       forType: .square, withProperties: nil)
            square.color = .red
            square.interiorColor = .red
            annotated.addAnnotation(square)
            let ink = PDFAnnotation(bounds: CGRect(x: 70, y: 100, width: 300, height: 100),
                                    forType: .ink, withProperties: nil)
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 10, y: 20))
            path.addLine(to: CGPoint(x: 250, y: 60))
            ink.color = .blue
            let border = PDFBorder()
            border.lineWidth = 8
            ink.border = border
            ink.add(path)
            annotated.addAnnotation(ink)
            let hidden = PDFAnnotation(bounds: CGRect(x: 150, y: 500, width: 120, height: 60),
                                       forType: .square, withProperties: nil)
            hidden.interiorColor = .black
            hidden.shouldDisplay = false
            hidden.shouldPrint = false
            annotated.addAnnotation(hidden)
            annotated.rotation = turn * 90
        }
        let url = folder.appendingPathComponent("fixture.pdf")
        guard doc.write(to: url) else { throw Failure("Could not write temporary fixture") }
        return url
    }

    static func point(x: CGFloat, y: CGFloat, turn: Int) -> CGPoint {
        // Different calculation from DocumentReader. Known UIKit position,
        // then convert clockwise quarter turns around the visible crop.
        let u = (x - crop.minX) / crop.width
        let v = (y - (page.height - crop.maxY)) / crop.height
        switch turn {
        case 1: return CGPoint(x: 1 - v, y: u)
        case 2: return CGPoint(x: 1 - u, y: 1 - v)
        case 3: return CGPoint(x: v, y: 1 - u)
        default: return CGPoint(x: u, y: v)
        }
    }

    static func raster(_ png: Data, width: Int, height: Int) throws -> [UInt8] {
        guard let raw = CGImageSourceCreateWithData(png as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(raw, 0, nil),
              image.width == width, image.height == height else { throw Failure("Wrong thumbnail dimensions") }
        var result = [UInt8](repeating: 255, count: width * height)
        try result.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { throw Failure("No pixel buffer") }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return result
    }

    static func rejected(_ reason: String, run: () async throws -> Void) async throws {
        do { try await run() }
        catch {
            try check((error as? LocalizedError)?.errorDescription != nil, reason)
            return
        }
        throw Failure("Should have rejected \(reason)")
    }

    static func cancellation(_ reason: String, run: @escaping @Sendable () async throws -> Void) async throws {
        let operation = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await run()
        }
        do { try await operation.value }
        catch is CancellationError {
            print("PASS", reason)
            return
        }
        throw Failure("Ignored cancellation \(reason)")
    }

    @MainActor static func searchChecks(_ reader: DocumentReader, _ bookmarks: DocumentReader) async throws {
        var hits = [DocumentEntry]()
        var progress = DocumentSearchBatch()
        func marked(_ entry:DocumentEntry)->String {
            guard let hit=entry.highlight else {return ""}
            return entry.title[hit].filter{!$0.isWhitespace}.lowercased()
        }
        let pages = Array(1...39)
        try await reader.search("动 量守恒", pages: pages) { batch in
            progress = batch
            hits += batch.hits
        }
        try check(hits.map(\.page) == [1,1,2,2,3,3,4,4] && hits.allSatisfy { $0.area != nil && !$0.scanned } &&
                  progress.visited == 39 && progress.withoutText == 3 && progress.next == nil,
                  "search each Chinese text occurrence without triggering OCR")
        try check(hits.allSatisfy{marked($0)=="动量守恒"},"mark the Chinese term in the original PDF spelling")
        hits = []
        try await reader.search("ＶＥＬＯＣＩＴＹ of this particle can", pages: pages) { hits += $0.hits }
        try check(hits.map(\.page) == [1,2,3,4], "width-insensitive English spans a wrapped line")
        try check(hits.allSatisfy{marked($0)=="velocityofthisparticlecan"},"mark an English match across real word boundaries")
        hits = []
        try await bookmarks.search("动量", pages: Array(1...5)) { hits += $0.hits }
        try check(hits.count == 1 && hits.first?.page == 2 && hits.first?.area == nil,
                  "Chinese chapter search uses its internal bookmark")
        try check(hits.allSatisfy{marked($0)=="动量"},"choose a precise range even at the start of a chapter")
        hits = []
        try await reader.search("Window item", pages: pages) { batch in
            progress = batch
            hits += batch.hits
        }
        guard let next = progress.next else { throw Failure("No result continuation") }
        try check(hits.count == 250 && next.entry > 0, "large result set stops in the middle of a page")
        try await reader.search("Window item", pages: pages, from: next) { batch in
            progress = batch
            hits += batch.hits
        }
        try check(hits.count == 288 && Set(hits.map(\.id)).count == 288 && progress.next == nil &&
                  progress.withoutText == 3 && progress.visited == pages.count,
                  "continuation skips no rows and produces no duplicates")
        let search = Task {
            try await reader.search("Window item", pages: pages) { batch in
                if batch.visited >= 8 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        do { try await search.value; throw Failure("Ignored cancellation between search chunks") }
        catch is CancellationError { print("PASS cancel multi-page search after partial progress") }
        try await cancellation("cancel pending recognition") { _ = try await reader.scan(page: 6) }
        let native = try await reader.scan(page: 1)
        try check(!native.isEmpty && native.allSatisfy { !$0.scanned }, "native PDF text stays authoritative")
        let languages = try DocumentReader.scanLanguages()
        print("Offline Vision languages", languages)
        let scanned = try await reader.scan(page: 5)
        print("Offline Vision results", scanned.map(\.title))
        let rows = scanned.filter { $0.title.localizedCaseInsensitiveContains("printed") }
        if languages.contains("zh-Hans") {
            try check(rows.contains { $0.title.contains("图像页") }, "real Vision reads Chinese on a mixed-script scan")
        }
        try check(rows.count == 6 && rows.allSatisfy { $0.scanned && $0.page == 5 && $0.area != nil },
                  "real Vision returns locatable lines from a scan")
        guard let first = rows.first?.area else { throw Failure("Missing OCR rectangle") }
        try check(first.insetBy(dx: -0.01, dy: -0.01).contains(CGPoint(x: 0.2,y: 0.125)),
                  "Vision bottom-up coordinates align to top-down PDF")
        hits = []
        try await reader.search("printed text", pages: [5,6]) { batch in
            progress = batch
            hits += batch.hits
        }
        try check(hits.count == 6 && progress.withoutText == 1 && hits.allSatisfy { $0.page == 5 },
                  "normal search includes only previously requested OCR")
        hits = []
        try await reader.search("printed text", pages: [5,6], includeScans: true) { hits += $0.hits }
        try check(hits.count == 12 && hits.allSatisfy(\.scanned), "explicit scan search reads the next image page")
        try check(try await reader.scan(page: 7).isEmpty, "blank scan does not invent text")
        await reader.releaseCaches()
        try check(try await reader.paragraphs(on: 5).isEmpty, "memory pressure drops ephemeral OCR results")
    }

    @MainActor static func edgeChecks(_ reader: DocumentReader, folder: URL) async throws {
        let partial = DocumentReader(url: try makeOutline(folder, additionalChild: true))
        let rows = try await partial.chapters(in: [2])
        try check(rows.map(\.title) == ["动量守恒", "Scans", "Retained scan"] &&
                  rows.map(\.depth) == [0,0,1] && rows.allSatisfy { $0.page == 2 },
                  "partial notebook rebases orphaned chapters and retains only local folder descendants")
        let branches = try await partial.chapters(in: [1])
        try check(branches.map(\.title) == ["Mechanics", "Another branch"] && branches.map(\.depth) == [0,0],
                  "a retained child of an omitted root never moves under an unrelated bookmark")
        var hits = [DocumentEntry]()
        var progress = DocumentSearchBatch()
        try await partial.search("Scans", pages: [2]) { hits += $0.hits }
        try check(hits.map(\.page) == [2], "search and chapter tap resolve to the same retained page")
        let available = [999, 7, 40] + Array(28...39)
        try await reader.search("Window item", pages: available) { progress = $0 }
        guard let next = progress.next else { throw Failure("Expected continuation after missing and mixed pages") }
        try await reader.search("Window item", pages: available, from: next) { progress = $0 }
        try check(progress.withoutText == 1 && progress.partialPages == 1 && progress.skipped == 1 &&
                  progress.visited == available.count, "pagination retains blank, mixed and unreadable page counts")
        let boundary = Array(28...37) + Array(9...18) + [40]
        try await reader.search("e", pages: boundary) { progress = $0 }
        guard let last = progress.next else { throw Failure("Expected a mixed page at the search boundary") }
        try await reader.search("e", pages: boundary, from: last) { progress = $0 }
        try check(progress.partialPages == 1 && progress.next == nil && progress.hits.count == 1,
                  "a result window ending before a native footer counts its mixed page only once")
        for (query, expected) in [("achievement","achieve-ment"),("achieve-ment","achieve-ment"),
                                  ("tailword","tailword"), ("chargetime","")] {
            hits = []
            try await reader.search(query, pages: [44]) { hits += $0.hits }
            let marked = hits.compactMap { row in row.highlight.map { String(row.title[$0]) } }
            try check(marked == (expected.isEmpty ? [] : [expected]), "line break, inline hyphen and long-line search: \(query)")
        }
        hits = []
        try await reader.search("printed text", pages: Array(40...43)) {
            hits += $0.hits
            progress = $0
        }
        try check(hits.isEmpty && progress.partialPages == 4 && progress.withoutText == 0,
                  "a native footer on a scan offers explicit recognition without running OCR")
        try await reader.search("printed text", pages: Array(40...43), includeScans: true) {
            hits += $0.hits
            progress = $0
        }
        try check(progress.partialPages == 0 && hits.count == 24, "explicit mixed-page search sees six lines on all turns")
        for turn in 0..<4 {
            let number = 40 + turn
            let scanned = try await reader.paragraphs(on: number)
            let native = scanned.filter { !$0.scanned }
            try check(native.map(\.title) == ["Page \(number)"] && scanned.count == 7,
                      "retain one original footer without OCR duplicates at \(turn * 90)°")
            let sample = point(x: 120, y: 100, turn: turn)
            try check(scanned.contains { $0.scanned && $0.area?.insetBy(dx: -0.01, dy: -0.01).contains(sample) == true },
                      "mixed scan navigation agrees with cropped page at \(turn * 90)°")
            let w = Int(turn.isMultiple(of: 2) ? crop.width : crop.height)
            let h = Int(turn.isMultiple(of: 2) ? crop.height : crop.width)
            let preview = try await reader.thumbnail(on: 45 + turn, width: w)
            let pixels = try raster(preview, width: w, height: h)
            func samplePDF(_ x: CGFloat, _ y: CGFloat) -> UInt8 {
                let p = point(x: x, y: page.height - y, turn: turn)
                return pixels[Int(p.y * CGFloat(h)) * w + Int(p.x * CGFloat(w))]
            }
            try check(samplePDF(240,295) < 160 && samplePDF(200,140) < 160 && samplePDF(210,530) > 240,
                      "visible square and ink appear while hidden annotations stay hidden at \(turn * 90)°")
        }
        await reader.releaseCaches()
        try check(try await reader.paragraphs(on: 40).map(\.title) == ["Page 40"],
                  "cache release keeps native text and drops supplemental scan text")
    }

    static func probe(_ folder: URL) async throws {
        let url = try await makeFixture(folder)
        let before = try Data(contentsOf: url)
        let reader = DocumentReader(url: url)
        let bookmarks = DocumentReader(url: try makeOutline(folder))
        let chapters = try await bookmarks.chapters()
        if verbose { print("outline", chapters) }
        try check(chapters.map(\.title) == ["Mechanics", "动量守恒", "Energy", "Energy", "Scans", "First scan"]
                  && chapters.map(\.page) == [1,2,3,4,5,5] && chapters.map(\.depth) == [0,1,1,2,0,1]
                  && Set(chapters.map(\.id)).count == chapters.count, "nested and folder bookmarks, internal destinations only")
        try check(try await reader.chapters().isEmpty, "no built-in outline")
        let sample: [(CGFloat, CGFloat)] = [(115,130),(130,230),(130,254),(165,470),(225,600)]
        for turn in 0..<4 {
            let rows = try await reader.paragraphs(on: turn + 1)
            if verbose { for row in rows { print(row) } }
            let width = 387
            let height = Int((CGFloat(width) * (turn % 2 == 0 ? crop.height / crop.width : crop.width / crop.height)).rounded())
            let png = try await reader.thumbnail(on: turn + 1, width: width)
            if CommandLine.arguments.contains("--preview") {
                print("preview", png.base64EncodedString())
            }
            let gray = try raster(png, width: width, height: height)
            let areas = rows.compactMap(\.area)
            let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
            try check(rows.map(\.title) == ["Motion and waves",
                      "The initial velocity of this particle can be measured in metres per second.",
                      "动量守恒定律", "动量守恒定律"] && Set(rows.map(\.id)).count == 4
                      && rows.allSatisfy { $0.page == turn + 1 && $0.depth == 0 }
                      && areas.count == 4 && areas.allSatisfy { unit.contains($0) },
                      "\(turn * 90)° cropped mixed-script paragraphs")
            for (offset, position) in sample.enumerated() {
                let pt = point(x: position.0, y: position.1, turn: turn)
                let area = areas[[0,1,1,2,3][offset]]
                guard area.contains(pt) else { throw Failure("Wrong region \(area) at \(pt)") }
                let x = Int(pt.x * CGFloat(width)), y = Int(pt.y * CGFloat(height))
                let ink = (-7...7).contains { dy in
                    (-7...7).contains { dx in gray[(y + dy) * width + x + dx] < 150 }
                }
                guard ink else { throw Failure("Thumbnail missed \(position) at \(pt)") }
            }
            try check(try await reader.thumbnail(on: turn + 1, width: width) == png,
                      "\(turn * 90)° five positions on actual preview and repeatability")
        }
        for p in 5...7 {
            let text = try await reader.paragraphs(on: p)
            let image = try await reader.thumbnail(on: p, width: 300)
            let gray = try raster(image, width: 300, height: 400)
            try check(text.isEmpty && gray.contains { $0 < 190 } == (p != 7), "scan/blank page \(p) has no text layer")
        }
        let columns = try await reader.paragraphs(on: 8)
        if verbose { for row in columns { print(row) } }
        try check(Set(columns.map(\.title)) == Set(["当物体不受外力作用时，系统的总动量保持不变。",
                  "A slower particle has less momentum.", "A faster particle has more momentum.",
                  "Only this heading"]), "wrapped CJK, independent English columns and hidden right margin")
        let firstPage = try await reader.paragraphs(on: 1)
        let firstPreview = try await reader.thumbnail(on: 1, width: 180)
        for page in 9...27 {
            let unique = try await reader.paragraphs(on: page)
            guard unique.count == 1, unique[0].title == "Unique \(page)" else {
                throw Failure("Unexpected text layer \(page)")
            }
            for width in [96, 120, 180] {
                _ = try await reader.thumbnail(on: page, width: width)
            }
        }
        let reloaded = try await reader.paragraphs(on: 1)
        try check(firstPage.map(\.id) == reloaded.map(\.id) && firstPage.map(\.area) == reloaded.map(\.area),
                  "page and stable entries reloaded after text cache eviction")
        try check(try await reader.thumbnail(on: 1, width: 180) == firstPreview,
                  "preview reloaded after 57 distinct renders")
        let consistent = try await withThrowingTaskGroup(of: Bool.self) { group in
            for index in 0..<48 {
                group.addTask {
                    let number = index % 19 + 9
                    let rows = try await reader.paragraphs(on: number)
                    let data = try await reader.thumbnail(on: number, width: 108)
                    let gray = try raster(data, width: 108, height: 144)
                    return rows.first?.title == "Unique \(number)" && gray.contains { $0 < 220 }
                }
            }
            var result = true
            for try await value in group { result = result && value }
            return result
        }
        try check(consistent, "48 interleaved page requests stay on their source page")
        try await rejected("zero page") { _ = try await reader.paragraphs(on: 0) }
        try await rejected("overflow page") { _ = try await reader.thumbnail(on: .max, width: 270) }
        try await rejected("invalid preview width") { _ = try await reader.thumbnail(on: 1, width: .max) }
        let nonFile = DocumentReader(url: URL(string: "data:application/pdf,unavailable")!)
        try await rejected("non-file input") { _ = try await nonFile.chapters() }
        try await cancellation("cancel cached chapter lookup") { _ = try await bookmarks.chapters() }
        try await cancellation("cancel cached page lookup") { _ = try await reader.paragraphs(on: 1) }
        try await cancellation("cancel fresh preview render") { _ = try await reader.thumbnail(on: 2, width: 272) }
        try await searchChecks(reader, bookmarks)
        try await edgeChecks(reader, folder: folder)
        try check(try Data(contentsOf: url) == before, "source unchanged")
    }

    static func main() async {
        do {
            let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
            try await probe(folder)
        } catch {
            print("FAIL", error)
            exit(1)
        }
    }
}

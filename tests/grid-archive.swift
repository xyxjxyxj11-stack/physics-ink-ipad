// Run via zsh tests/grid-archive.zsh. All fixtures are synthetic.
import Foundation
import UIKit
import PDFKit
import PencilKit
import CryptoKit

@main struct GridArchiveProbe {
    typealias Entry = NotebookArchive.Entry
    typealias Kind = NotebookArchive.Kind
    typealias Manifest = NotebookArchive.Manifest
    typealias Asset = (kind: Kind, data: Data)
    struct Corrections: Encodable { let values: [Fragment] }

    @MainActor static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let fm = FileManager.default
        func directory() throws -> URL {
            let url = root.appendingPathComponent(UUID().uuidString)
            try fm.createDirectory(at: url, withIntermediateDirectories: false)
            return url
        }
        func check(_ value: Bool, _ label: String) throws {
            guard value else { throw InkError.problem("FAIL " + label) }
            print("PASS", label)
            fflush(stdout)
        }
        func file() -> URL { root.appendingPathComponent(UUID().uuidString + ".physicsink") }
        // Rebuild the full checksum and sorted manifest for each bad case.
        // Damaged bytes must not mask errors in the cell and page validation.
        func make(_ page: Paper.Leaf, _ assets: [Asset] = [], version: Int = 2) throws -> URL {
            let items = assets.map { Entry(kind: $0.kind, owner: $0.kind == .pdf ? page.source! : page.id,
                                           bytes: $0.data.count) }
            let book = Manifest(version: version, pages: [page], selected: 0, assets: items)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let header = try encoder.encode(book)
            var data = Data("PHYINK\r\n".utf8), size = UInt32(header.count).bigEndian
            withUnsafeBytes(of: &size) { data.append(contentsOf: $0) }
            data.append(header)
            for item in assets { data.append(item.data) }
            data.append(contentsOf: SHA256.hash(data: data))
            let url = file()
            try data.write(to: url)
            return url
        }
        func reject(_ label: String, _ page: Paper.Leaf, _ assets: [Asset] = [], version: Int = 2) throws {
            let url = try make(page, assets, version: version), stage = try directory()
            do { _ = try NotebookArchive.stage(url, into: stage) }
            catch is InkError { try check(true, "reject " + label); return }
            throw InkError.problem("Unexpected success " + label)
        }
        let source = try directory()
        func state(_ page: Paper.Leaf) -> Paper.ArchiveState {
            .init(directory: source, pages: [page], selected: 0, drawingIDs: [])
        }
        func put(_ asset: Asset, on page: Paper.Leaf) throws {
            let id = asset.kind == .pdf ? page.source! : page.id
            try asset.data.write(to: source.appendingPathComponent(asset.kind.filename(id)))
        }
        func roundTrip(_ label: String, _ page: Paper.Leaf, _ assets: [Asset] = [], version: Int = 2,
                       all: [Paper.Leaf]? = nil) throws {
            for asset in assets { try put(asset, on: page) }
            let url = file(), stage = try directory()
            try NotebookArchive.exportBook(state(page), to: url, sourcePages: all)
            let bytes = try Data(contentsOf: url)
            let size = bytes[8..<12].reduce(0) { ($0 << 8) | Int($1) }
            let book = try JSONDecoder().decode(Manifest.self, from: bytes[12..<(12+size)])
            try check(book.pages.allSatisfy{$0.grid?.explicitMode==nil},
                      label+" excludes upgrade-only preference from the manifest")
            let copies = try NotebookArchive.stage(url, into: stage)
            let restored = copies[0]
            try check(book.version == version && copies.count == 1 && restored.id != page.id &&
                      restored.grid == page.grid && restored.bands == page.bands && restored.formulas == page.formulas, label)
            for asset in assets {
                let id = asset.kind == .pdf ? restored.source! : restored.id
                let copy = try Data(contentsOf: stage.appendingPathComponent(asset.kind.filename(id)))
                try check(copy == asset.data, label + " preserves " + asset.kind.rawValue + " bytes")
            }
        }
        func layout(_ cells: [CellAddress], base: Int = 52, step: CGFloat = 64) -> Paper.Leaf {
            var grid = Paper.GridSettings(step: step)
            grid.kept = GridFootprint(base: base, cells: cells)
            return Paper.Leaf(portrait: false, grid: grid)
        }
        let origin = CellAddress(row: 0, col: 0)
        let old = CellAddress(row: 2, col: 3, pitch: 72)
        let active = CellAddress(row: 2, col: 5, pitch: 64)
        var mixed = layout([origin, origin.offset(col: 1), old])
        mixed.bands = [.init(start: origin, kind: .fraction, count: 2),
                       .init(start: old, kind: .integralSign), .init(start: active, kind: .math)]
        let plain = Paper.Leaf(portrait: true, grid: .init(step: 52))
        let path = InkBinding.Source(PenFixture.sample().strokes[0])
        func record(_ at: CellAddress, _ kind: Kind = .fixed) throws -> Asset {
            var f = Fragment(kind: .text, text: "字", latex: "", note: "", source: Data(),
                             frame: CGRect(x: 0.1, y: 0.1, width: 0.04, height: 0.04))
            f.cell = CellMark(at: at, slot: .whole)
            let encoder = JSONEncoder()
            if kind == .corrections { return (kind, try encoder.encode(Corrections(values: [f]))) }
            return (kind, try encoder.encode([InkBinding(fragment: f, paths: [path])]))
        }

        try roundTrip("pre-grid page has no required new fields", Paper.Leaf(), version: 1)
        try roundTrip("ordinary range stays v1", plain, [record(origin, .corrections)], version: 1, all: [mixed, plain])
        try roundTrip("three pitches and two migrations use v2", mixed, [record(active), record(old, .corrections)])
        let history = try record(old, .corrections)
        let reset = Paper.Leaf(portrait: false, grid: .init(step: 52))
        try roundTrip("historical correction after grid reset still requires v2", reset, [history])
        try reject("v1 carrying a new address in corrections", reset, [history], version: 1)
        try reject("v1 carrying mixed cells", mixed, version: 1)
        try reject("unknown format", plain, version: 3)
        try reject("active step off the four-point interval", layout([origin], step: 66))
        try reject("invalid original pitch", layout([origin], base: 54))
        try reject("invalid retained pitch", layout([.init(row: 0, col: 0, pitch: 100)]))
        try reject("alias for the original pitch", layout([.init(row: 0, col: 0, pitch: 52)]))
        try reject("duplicate cell", layout([origin, origin]))
        try reject("duplicate of the active pitch", layout([active]))
        try reject("overlap at different row/column labels", layout([origin.offset(col: 1), .init(row: 0, col: 0, pitch: 72)]))
        try reject("oversized cell index", layout([.init(row: Int.max, col: 1)]))
        try reject("retained cell below landscape paper", layout([.init(row: 16, col: 0)]))
        var portrait = layout([.init(row: 0, col: 16)])
        portrait.portrait = true
        try reject("retained cell outside portrait paper", portrait)
        var band = layout([origin])
        band.bands = [.init(start: .init(row: 0, col: 0, pitch: 64), kind: .integralSign)]
        try reject("active template on occupied paper", band)
        band.bands = [.init(start: origin, kind: .fraction, count: 2)]
        try reject("template missing one retained cell", band)
        band.bands = [.init(start: .init(row: 0, col: 2, pitch: Int.max), kind: .math)]
        try reject("invalid template pitch", band)
        var orphan = plain
        orphan.bands = [.init(start: active, kind: .math)]
        try reject("pitch-bearing template without mixed grid metadata", orphan, version: 1)
        try reject("fixed cell outside stored grids", mixed, [record(.init(row: 1, col: 3, pitch: 76))])
        try reject("fixed cell blocked by a retained cell", mixed, [record(.init(row: 0, col: 0, pitch: 64))])
        try reject("fixed address without a mixed page", reset, [history, record(active)])
        try reject("invalid fixed pitch", mixed, [record(.init(row: 0, col: 0, pitch: -4))])
        try reject("invalid correction pitch", mixed, [record(.init(row: 1, col: 1, pitch: 67), .corrections)])
        try reject("historical correction beyond any page", reset, [record(.init(row: 12, col: 0, pitch: 96), .corrections)])

        func pdf(_ w: CGFloat, _ h: CGFloat) -> Data {
            UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: w, height: h)).pdfData { $0.beginPage() }
        }
        let doc = PDFDocument(data: pdf(600, 900))!
        let page = doc.page(at: 0)!
        page.setBounds(CGRect(x: 10, y: 50, width: 300, height: 800), for: .cropBox)
        page.rotation = 90
        let rotated: Asset = (.pdf, doc.dataRepresentation()!)
        func background(_ cell: CellAddress) -> Paper.Leaf {
            var leaf = layout([cell])
            leaf.source = UUID()
            leaf.number = 1
            return leaf
        }
        // On screen, the cropped and rotated PDF is 1194 by 447.75.
        let valid = background(.init(row: 7, col: 21))
        try roundTrip("rotated crop admits the last full row", valid, [rotated])
        guard let row = InsertLibrary.lookup["NOTE-01"], let tone = InsertLibrary.tones.first else {
            throw PlacedFormula.unavailable
        }
        let size = CGSize(width: 1194, height: 447.75)
        var formula = try PlacedFormula(row, tone: tone, step: 52, limit: size)
        formula.frame = formula.centered(at: CGPoint(x: 500, y: 160), in: size)
        var annotated = valid
        annotated.formulas = [formula]
        try roundTrip("inserted formula preserves its frame on rotated PDF", annotated, [rotated])
        formula.frame.origin.y = 448
        annotated.formulas = [formula]
        try reject("inserted formula below rotated PDF crop", annotated, [rotated])
        let overflow = background(.init(row: 8, col: 0))
        try reject("retained cell outside rotated PDF crop", overflow, [rotated])
        try reject("fixed record before its narrow PDF", valid, [record(.init(row: 6, col: 1, pitch: 64)), rotated])
        var template = valid
        template.bands = [.init(start: .init(row: 6, col: 1, pitch: 64), kind: .math)]
        try reject("template outside rotated PDF crop", template, [rotated])
        var exact = background(.init(row: 0, col: 9))
        exact.grid?.kept = GridFootprint(base: 36, cells: [.init(row: 0, col: 9)])
        try roundTrip("120 x 398 PDF fits ten full 36-point columns", exact, [(.pdf, pdf(120, 398))])

        try put(rotated, on: overflow)
        let badExport = file()
        do { try NotebookArchive.exportBook(state(overflow), to: badExport) }
        catch is InkError {
            try check(!fm.fileExists(atPath: badExport.path), "invalid export leaves no destination")
            return
        }
        throw InkError.problem("Invalid PDF grid was exported")
    }
}

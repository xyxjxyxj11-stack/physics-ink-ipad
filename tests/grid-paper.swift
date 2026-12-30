// Run via zsh tests/grid-paper.zsh. The test runner builds a temporary local
// copy including this same-file extension to access isolated private fixtures.
import Foundation
import UIKit
import PencilKit

extension Paper {
    static func checkGuides(in testFolder: URL) throws {
        var count = 0
        func check(_ good: Bool, _ name: String) throws {
            if !good { throw InkError.problem("FAIL \(name)") }
            print("PASS", name)
            count += 1
        }
        let paper = Paper(testFolder: testFolder)
        let scroll = paper.scroll
        let guides = scroll.guides
        guard let layer = guides.layer as? CAShapeLayer else { throw InkError.problem("Expected vector guides") }
        func resize(_ w: CGFloat, _ h: CGFloat) {
            scroll.frame = CGRect(x: 0, y: 0, width: w, height: h)
            scroll.setNeedsLayout()
            scroll.layoutIfNeeded()
        }
        func projected(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            guides.convert(CGPoint(x: x, y: y), to: scroll)
        }
        func gridMatches() -> Bool {
            let countX = Int(paper.size.width/paper.gridStep)
            let countY = Int(paper.size.height/paper.gridStep)
            let edge = CGRect(x: 0, y: 0, width: CGFloat(countX)*paper.gridStep, height: CGFloat(countY)*paper.gridStep)
            guard let path = layer.path, path.boundingBoxOfPath == edge else {return false}
            var n = 0
            var aligned = true
            path.applyWithBlock { element in
                let p = element.pointee.points[0]
                if element.pointee.type == .addLineToPoint { n += 1 }
                if p.x < 0 || p.y < 0 || p.x > edge.maxX || p.y > edge.maxY ||
                        p.x.truncatingRemainder(dividingBy: paper.gridStep) != 0 ||
                        p.y.truncatingRemainder(dividingBy: paper.gridStep) != 0 { aligned = false }
            }
            return aligned && n == countX + countY + 2
        }
        func raster(_ data: Data) throws -> Gray {
            guard let provider = CGDataProvider(data: data as CFData), let pdf = CGPDFDocument(provider),
                  let page = pdf.page(at: 1), let cg = PDFSheet.raster(page, size: page.getBoxRect(.mediaBox).size)
            else { throw InkError.problem("Expected one PDF page") }
            return try Gray(image: cg)
        }
        resize(1060, 730)
        try check(!paper.usesGrid && guides.isHidden && !paper.hasLocalBands, "fresh paper is truly freehand")
        paper.configureGrid(enabled:true)
        try check(paper.gridStep == 52 && paper.gridVisible && paper.usesGrid && !guides.isHidden, "opt-in grid at 52 pt")
        try check(guides.frame == paper.rect && gridMatches(), "whole cells on landscape paper, no partial edges")
        try check(layer.lineWidth == 0.55 && (layer.strokeColor?.alpha ?? 0) == 0.17 &&
                  !guides.isUserInteractionEnabled, "faint 0.55 pt noninteractive guides")
        let stack = scroll.surface.subviews
        try check(stack == [scroll.background, guides, scroll.highlight, scroll.typeset, scroll.sketch, scroll.foreground, paper.canvas] &&
                  !scroll.foreground.isUserInteractionEnabled && scroll.foregroundImage.image==nil,
                  "isolated layer order, noninteractive and empty overlap layer")
        let format = UIGraphicsImageRendererFormat()
        format.opaque = true
        format.scale = 2
        let graphic = UIGraphicsImageRenderer(size: paper.size, format: format).image { ctx in
            ctx.cgContext.setFillColor(UIColor.white.cgColor)
            ctx.cgContext.fill(paper.rect)
            guides.layer.render(in: ctx.cgContext)
        }
        let rendered = try Gray(image: graphic.cgImage!, maxSide: 3000)
        let darkest = rendered.pixels.min() ?? 255
        print("guide gray / 255", darkest)
        try check((205..<250).contains(Int(darkest)), "actual guide raster stays light")
        try check(try paper.snapshot().inkBox(below: 255) == nil, "blank recognition input has no rules")
        try check(try raster(paper.exportPDF()).inkBox(below: 255) == nil, "blank export has no rules")
        resize(665, 972)
        try check(paper.size.height > paper.size.width && guides.bounds.size == paper.size &&
                  gridMatches(), "portrait change rebuilds guide bounds")
        let scripts = layer.sublayers!.first as! CAShapeLayer
        try check(!paper.showsScriptGuides && scripts.isHidden, "script cues default off")
        paper.showsScriptGuides = true
        var corners = [CGPoint](), closes = 0
        scripts.path?.applyWithBlock { item in
            if item.pointee.type == .closeSubpath { closes += 1 }
            else { corners.append(item.pointee.points[0]) }
        }
        let cells = Int(paper.size.width/52) * Int(paper.size.height/52)
        try check(!scripts.isHidden && scripts.frame == guides.bounds && corners.count == 8*cells &&
                  closes == 2*cells && corners[0] == CGPoint(x:0.632*52.0,y:0.041*52.0) &&
                  corners[4] == CGPoint(x:0.632*52.0,y:0.625*52.0) &&
                  corners[2].y < corners[4].y && corners[2].x > corners[0].x && corners[6].y < 52,
                  "paired closed right-hand script squares cover complete cells only")
        let before = projected(52,52).x - projected(0,52).x
        scroll.setZoomScale(scroll.minimumZoomScale * 1.8, animated: false)
        scroll.layoutIfNeeded()
        let after = projected(52,52).x - projected(0,52).x
        try check(abs(after-52*scroll.zoomScale)<0.01 && after>before*1.7, "guide spacing follows pinch zoom")
        let corner = CGPoint(x: 104, y: 312)
        let screenPoint = guides.convert(corner, to: scroll)
        try check(screenPoint == paper.canvas.convert(corner, to: scroll)
                  && screenPoint == scroll.typeset.convert(corner, to: scroll), "zoomed grid, type and pen remain co-located")
        paper.configureGrid(step: 13)
        try check(paper.gridStep == 32 && gridMatches(), "lower clamp")
        paper.configureGrid(step: 1001)
        try check(paper.gridStep == 96 && gridMatches(), "upper clamp")
        paper.configureGrid(step: 54)
        paper.configureGrid(step: .nan)
        try check(paper.gridStep == 56 && gridMatches(), "four-point snap and NaN guard")
        var notifications = 0
        paper.onChange = { notifications += 1 }
        let pts = (0...20).map { n in
            PKStrokePoint(location: CGPoint(x: 68+n, y: 82-abs(n-10)), timeOffset: Double(n)/90,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1.0)
        }
        let original = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black),
                              path: PKStrokePath(controlPoints: pts, creationDate: Date()))])
        paper.canvas.drawing = original
        paper.canvasViewDrawingDidChange(paper.canvas)
        let source = try paper.snapshot()
        let bitmap = paper.inkImage(scale: 2304/max(paper.size.width,paper.size.height),drawing: original).cgImage!
        let reference = try Gray(image: bitmap)
        let mismatch = zip(source.pixels,reference.pixels).filter { $0 != $1 }.count
        try check(source.width==reference.width && source.height==reference.height && mismatch==0,
                  "black ink fast path matches full raster at every pixel (\(mismatch) differences)")
        let printed = UIGraphicsPDFRenderer(bounds: paper.rect).pdfData { ctx in
            ctx.beginPage()
            ctx.cgContext.setFillColor(UIColor.black.cgColor)
            ctx.cgContext.fill(CGRect(x: 62, y: 62, width: 38, height: 8))
        }
        let target = CGRect(x: 56, y: 56, width: 56, height: 56)
            .applying(.init(scaleX: 1/paper.size.width, y: 1/paper.size.height))
        let fragment = Fragment(kind: .text, text: "字", latex: "", note: "", source: Data(), frame: target)
        paper.show(RenderResult(pdf: printed, items:[fragment],failed:[]), raw:false)
        let decorated = try raster(paper.exportPDF())
        let changes = notifications
        let currentMask = paper.canvas.layer.mask
        paper.configureGrid(visible: false)
        try check(scripts.isHidden, "script cues hide with the grid")
        try check(!paper.gridVisible && paper.usesGrid && guides.isHidden &&
                  notifications == changes, "hide without switching recognition or firing callbacks")
        try check(currentMask === paper.canvas.layer.mask && currentMask != nil && paper.canvas.drawing == original
                  && !scroll.typeset.isHidden && paper.canUndo, "hidden guides preserve masks, handwriting and history")
        let hiddenSource = try paper.snapshot()
        let hiddenPDF = try raster(paper.exportPDF())
        try check(hiddenSource.pixels == source.pixels && hiddenSource.inkBox() != nil,
                  "identical raw recognition pixels after hide")
        try check(hiddenPDF.pixels == decorated.pixels && hiddenPDF.inkBox()?.height == 8,
                  "identical visible typeset PDF pixels after hide")
        paper.save()
        let id = paper.pageID
        paper.addPage()
        try check(paper.gridStep == 56 && !paper.gridVisible && paper.usesGrid && !paper.hasInk,
                  "new notepaper inherits ordinary page preference")
        paper.configureGrid(step: 72, visible: true, enabled: false)
        try check(!paper.usesGrid && paper.gridVisible && guides.isHidden, "enabled and visible are independent")
        paper.go(0)
        try check(paper.pageID == id && paper.gridStep == 56 && paper.usesGrid && !paper.gridVisible,
                  "switching pages restores independent state")
        // An edit to a grid page cannot override a later decision to start
        // with free paper. Undo/redo must have the same property.
        paper.configureGrid(step: 64)
        try check(paper.book.newSheet.grid?.enabled==false && paper.book.newSheet.grid?.step==72,
                  "resizing a different grid keeps new sheets free")
        paper.undo()
        try check(paper.gridStep==56 && paper.book.newSheet.grid?.enabled==false && paper.book.newSheet.grid?.step==72,
                  "undo on an older sheet keeps free paper and size")
        let url = testFolder.appendingPathComponent("test-background.pdf")
        try printed.write(to: url)
        try paper.importPDF(url)
        try check(!paper.usesGrid && guides.isHidden && paper.isPDF, "PDFs start without cell recognition")
        try check(scripts.isHidden, "no script cues in disabled grid mode")
        let prompt = try raster(paper.exportPDF())
        paper.configureGrid(step: 88, visible: true, enabled: true)
        try check(!scripts.isHidden && scripts.path != nil, "script cues return after re-enabling")
        paper.showsScriptGuides = false
        try check(scripts.isHidden && paper.usesGrid && !guides.isHidden && gridMatches(),
                  "script cues are a display-only option")
        let updated = try raster(paper.exportPDF())
        try check(paper.usesGrid && paper.gridStep == 88 && !guides.isHidden && gridMatches() &&
                  prompt.pixels == updated.pixels, "PDF opt-in does not modify the original page")
        paper.addPage()
        try check(paper.gridStep == 72 && paper.gridVisible && !paper.usesGrid,
                  "PDF preference never replaces new blank sheet default")
        paper.save()
        let second = Paper(testFolder: testFolder)
        try check(second.count == 4 && second.gridStep == 72 && second.gridVisible && !second.usesGrid,
                  "cold launch persisted selected page")
        second.go(2)
        try check(second.isPDF && second.usesGrid && second.gridStep == 88, "cold launch persisted PDF opt-in")
        second.go(0)
        try check(second.pageID == id && second.hasInk && second.usesGrid && !second.gridVisible &&
                  second.gridStep == 56 && second.size.height > second.size.width, "cold launch persisted hidden active grid")
        // Remove only optional grid fields in this isolated catalog to mimic earlier versions.
        for i in second.book.pages.indices { second.book.pages[i].grid = nil }
        second.book.blankGrid = nil
        second.needIndexSave = true
        second.save()
        let old = Paper(testFolder: testFolder)
        try check(!old.usesGrid && old.hasInk && old.scroll.guides.isHidden,
                  "legacy handwriting never silently moves to cells")
        old.go(1)
        try check(!old.usesGrid && old.scroll.guides.isHidden && old.gridStep == 52, "legacy blank starts unruled")
        old.go(2)
        try check(!old.usesGrid && old.isPDF, "legacy PDF remains ungridded")
        // PencilKit may publish the last stroke before notifying its delegate.
        // Keep that stroke on the old grid, even after a prior slider preview.
        for withPrior in [false, true] {
            let folder = testFolder.appendingPathComponent("late-grid-\(withPrior)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            let p = Paper(testFolder: folder)
            p.configureGrid(enabled:true)
            func pen(_ x: CGFloat) -> PKStroke {
                let points = (0...24).map { i in
                    PKStrokePoint(location: CGPoint(x: x + CGFloat(i), y: 334 + abs(CGFloat(i) - 12)),
                                  timeOffset: Double(i)/90, size: CGSize(width: 3, height: 3),
                                  opacity: 1, force: 1, azimuth: 0, altitude: 1)
                }
                return PKStroke(ink: PKInk(.pen, color: .black),
                                path: PKStrokePath(controlPoints: points, creationDate: Date()))
            }
            let prior = withPrior ? [pen(220)] : []
            if withPrior {
                p.canvas.drawing = PKDrawing(strokes: prior)
                p.canvasViewDrawingDidChange(p.canvas)
            }
            p.canvasViewDidBeginUsingTool(p.canvas)
            p.canvasViewDidEndUsingTool(p.canvas)
            if withPrior { p.previewGrid(step: 76) }
            let both = PKDrawing(strokes: prior + [pen(430)])
            p.canvas.delegate = nil
            p.canvas.drawing = both
            p.canvas.delegate = p
            p.configureGrid(step: 72)
            p.canvasViewDrawingDidChange(p.canvas)
            let at = CellAddress(row: 6, col: 8)
            let scan = p.recognitionGrid.scan(try p.snapshot(), fixed: [])
            try check(p.gridStep == 72 && scan.skipped == 0 && scan.tiles.contains { $0.at == at },
                      "late stroke retains its 52-point cell during resize, prior ink \(withPrior)")
            p.undo()
            try check(p.gridStep == 52 && p.canvas.drawing == both, "undo resize before removing late ink")
            p.undo()
            try check(p.gridStep == 52 && p.canvas.drawing.strokes.count == prior.count, "undo just the late stroke")
            p.redo()
            p.redo()
            try check(p.gridStep == 72 && p.canvas.drawing == both, "redo late stroke and resize separately")
            try p.flush()
            let reopened = Paper(testFolder: folder)
            let cell = reopened.recognitionGrid.address(at: CGPoint(x: 442, y: 338))
            try check(reopened.gridStep == 72 && cell == at && reopened.canvas.drawing.strokes.count == prior.count + 1,
                      "cold reopen preserves the late cell and new grid size")
        }

        print("PASS", count, "grid tests")
    }
}

@main struct GridPaperProbe {
    @MainActor static func main() {
        do {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("GridPaper-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: folder) }
            try Paper.checkGuides(in: folder)
            let baseline = try Paper.selfCheck()
            print("Paper regression suite",baseline)
            guard !baseline.values.contains(false) else { exit(1) }
        } catch { print(error.localizedDescription);exit(1) }
    }
}

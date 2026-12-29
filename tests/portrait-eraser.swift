// Run zsh tests/portrait-probe.zsh to exercise the same PencilKit and
// PDF draw paths as production without reading any actual notes.
import Foundation
import UIKit
import PencilKit

@main struct PortraitEraserProbe {
    @available(iOS 27.0, *)
    @MainActor static func check() throws {
        func path(_ x: Int, _ y: Int, _ dx: Int, _ dy: Int, width: CGFloat) -> PKStrokePath {
            var points=[PKStrokePoint]()
            for n in 0...40 {
                let loc=CGPoint(x: CGFloat(x)+CGFloat(n*dx)/40, y: CGFloat(y)+CGFloat(n*dy)/40)
                points.append(PKStrokePoint(location: loc, timeOffset: Double(n)/90,
                                size: CGSize(width: width,height: width), opacity: 1, force: 1,
                                azimuth: 0, altitude: .pi/2))
            }
            return PKStrokePath(controlPoints:points,creationDate:Date(timeIntervalSinceReferenceDate:812000003.1))
        }
        let stroke=PKStroke(ink:PKInk(.pen,color:.black),path:path(20,100,280,0,width:6))
        let original=PKDrawing(strokes:[stroke])
        let partial=original.erasingPath(path(160,45,0,128,width:15))
        let edge=original.erasingPath(path(20,45,0,128,width:15))
        let full=original.erasingPath(path(0,100,360,0,width:30))
        func report(_ name:String,_ drawing:PKDrawing) {
            print(name,drawing.strokes.count)
            for p in drawing.strokes {
                print("same stroke.id",p.id==stroke.id,"path.id",p.path.id==stroke.path.id,
                    "date difference",p.path.creationDate.timeIntervalSince(stroke.path.creationDate),
                    "seed",p.randomSeed==stroke.randomSeed,"points",p.path.count,
                    "mask",p.mask != nil,"bounds",p.renderBounds)
            }
        }
        report("Original",original)
        report("Middle",partial)
        report("Edge",edge)
        report("Fully erased",full)
        report("Partial reload",try PKDrawing(data:partial.dataRepresentation()))
        let twice=partial.erasingPath(path(90,45,0,128,width:17))
        report("Double cut",twice)
        let loaded=try PKDrawing(data:partial.dataRepresentation())
        guard partial.strokes.count==2, edge.strokes.count==1, full.strokes.isEmpty,
              twice.strokes.count==3, loaded.strokes.count==2 else {exit(1)}
        for drawing in [partial,edge,twice,loaded] {
            guard drawing.strokes.allSatisfy({
                $0.path.id==stroke.path.id && $0.path.creationDate==stroke.path.creationDate && $0.mask != nil
            }) else {exit(1)}
        }
        let checks=try Paper.selfCheck()
        for key in checks.keys.sorted() {print(key,checks[key] ?? false)}
        guard checks["paperPartialUndo"] == true && !checks.values.contains(false) else {exit(1)}
        #if PORTRAIT_PROBE
        try Paper.rotatedFixtures(stroke)
        #endif
    }
    @MainActor static func main() {
        if #available(iOS 27.0, *) {
            do {try check()} catch {print(error);exit(1)}
        }
    }
}

#if PORTRAIT_PROBE
// The local runner appends this extension to an isolated copy of Paper.swift.
// This gives tests access to its private temporary directory initializer while
// keeping the app API unchanged.
extension Paper {
    static func rotatedFixtures(_ stroke: PKStroke) throws {
        let fm=FileManager.default
        let folder=fm.temporaryDirectory.appendingPathComponent("Rotations-" + UUID().uuidString)
        try fm.createDirectory(at:folder,withIntermediateDirectories:false)
        defer {try? fm.removeItem(at:folder)}
        let paper=Paper(testFolder:folder)
        func fixture(_ degrees:Int)->Data {
            let content="0 g 55 45 35 13 re f\n"
            let objects = [
                "<< /Type /Catalog /Pages 2 0 R >>",
                "<< /Type /Pages /Count 1 /Kids [3 0 R] >>",
                "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 300] /CropBox [40 20 340 220] /Rotate \(degrees) /Resources << >> /Contents 4 0 R >>",
                "<< /Length \(content.utf8.count) >>\nstream\n\(content)endstream"
            ]
            var pdf="%PDF-1.4\n"
            var indexes=[Int]()
            for (i,body) in objects.enumerated() {
                indexes.append(pdf.utf8.count)
                pdf += "\(i+1) 0 obj\n\(body)\nendobj\n"
            }
            let at=pdf.utf8.count
            pdf += "xref\n0 5\n0000000000 65535 f \n"
            for index in indexes {pdf += String(format:"%010d 00000 n \n",index)}
            pdf += "trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n\(at)\n%%EOF\n"
            return Data(pdf.utf8)
        }
        let areas:[CGRect]=[
            CGRect(x:15,y:162,width:35,height:13),
            CGRect(x:25,y:15,width:13,height:35),
            CGRect(x:250,y:25,width:35,height:13),
            CGRect(x:162,y:250,width:13,height:35)
        ]
        for (i,expected) in areas.enumerated() {
            let degrees=i*90
            let url=folder.appendingPathComponent("fixture-\(degrees).pdf")
            try fixture(degrees).write(to:url)
            try paper.importPDF(url)
            let data=try paper.exportPDF()
            let target = i%2==0 ? CGSize(width:300,height:200) : CGSize(width:200,height:300)
            guard let provider=CGDataProvider(data:data as CFData),let doc=CGPDFDocument(provider),
                  let page=doc.page(at:1), page.getBoxRect(.mediaBox).size == target,
                  let cg=PDFSheet.raster(page,size:target) else {exit(1)}
            let actual=try Gray(image:cg).inkBox()?.rect ?? .zero
            let ok=expected.insetBy(dx:-1,dy:-1).contains(actual) &&
                abs(expected.width-actual.width) <= 1 && abs(expected.height-actual.height) <= 1
            print("CropBox + rotation",degrees,actual,ok ? "PASS":"FAIL")
            if !ok {exit(1)}
        }
        // Simulate an older import that already carries handwriting. Its PDF
        // body must stay in the pre-upgrade position below the existing strokes.
        paper.canvas.drawing=PKDrawing(strokes:[stroke])
        paper.canvasViewDrawingDidChange(paper.canvas)
        paper.book.pages[paper.index].fitBackground=nil
        paper.needIndexSave=true
        paper.save()
        let beforeID=paper.pageID
        let restored=Paper(testFolder:folder)
        guard restored.pageID==beforeID && restored.legacyPlacement && restored.hasInk else {exit(1)}
        print("Legacy annotated small PDF preserved PASS")
    }
}
#endif

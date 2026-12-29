// Programmatic tests using only PenFixture, an isolated test folder, and system frameworks.
import SwiftUI
import UIKit
import PencilKit

@main struct BoardSessionProbe {
    @MainActor static func main() async {
        do {
            UserDefaults.standard.set("test-session",forKey:"checkedBuild")
            let m=BoardSession()
            let paper=m.paper
            print("Start",paper.size,paper.hasInk,paper.count,try Assets.userFolder().lastPathComponent)
            paper.configureGrid(enabled:false) // legacy / non-grid regression
            m.delay=0.5
            m.assist=true
            m.connect()
            func require(_ success:Bool,_ label:String) throws {
                guard success else {throw InkError.problem("FAIL "+label+" · "+(m.errorMessage ?? m.status))}
                print("PASS",label)
                fflush(stdout)
            }
            func waitResult()async throws {
                for _ in 0..<400 {
                    if !m.pending {break}
                    try await Task.sleep(nanoseconds:50_000_000)
                }
                try require(!m.pending && m.errorMessage==nil,"completed")
            }
            let diagnostics=try LockedInk.selfCheck()
            for k in diagnostics.keys.sorted() {try require(diagnostics[k]==true,k)}
            let drawing=PenFixture.sample()
            let c=paper.canvas
            paper.canvasViewDidBeginUsingTool(c)
            c.drawing=PKDrawing(strokes:Array(drawing.strokes.prefix(1)))
            paper.canvasViewDrawingDidChange(c)
            paper.canvasViewDidEndUsingTool(c)
            try await Task.sleep(nanoseconds:120_000_000)
            try require(m.waiting && m.page.empty,"pen-up debounce")
            paper.canvasViewDidBeginUsingTool(c)
            try require(!m.pending && m.page.empty,"resumed writing cancels previous recognition")
            c.drawing=drawing
            paper.canvasViewDrawingDidChange(c)
            paper.canvasViewDidEndUsingTool(c)
            try await waitResult()
            print("Initial",m.page.parts.map(\.value),m.page.parts.map{ $0.kind.rawValue })
            try require(m.page.parts.map(\.value)==PenFixture.answers,"in-place script recognition")
            try require(c.drawing==drawing && c.layer.mask != nil,"non-destructive replacement")
            let initialID=paper.pageID
            let pdf=try paper.exportPDF()
            let frame=m.page.parts[0].frame
            paper.onFingerTap?(CGPoint(x:frame.midX,y:frame.midY))
            try require(m.quickEdit?.id==m.page.parts[0].id,"tap to edit one fragment")
            m.quickEdit=nil
            var part=m.page.parts[0]
            part.latex="V_{0}";part.note=""
            m.correct(part)
            try await waitResult()
            try require(m.page.parts[0].value=="V_{0}","apply correction")
            m.raw=true;try require(c.layer.mask==nil && c.drawing==drawing,"restore original")
            m.raw=false
            paper.addPage()
            try require(m.page.empty && !paper.hasInk && paper.pageID != initialID,"switch to blank page")
            paper.go(0)
            try await waitResult()
            print("Restored",m.page.parts.map(\.value),"samePage",paper.pageID==initialID)
            let pins=LockedInk.load(pageID:initialID)
            print("Bindings",pins.current.map{$0.fragment.value},pins.current.map{$0.paths.count})
            let edited=try JSONDecoder().decode(Corrections.self,from:Data(contentsOf:Corrections.file(initialID)))
            print("Overrides",edited.values.map(\.value))
            try require(m.page.parts.first?.value=="V_{0}" && paper.pageID==initialID,"preserve correction across page switches")
            let expected=m.page.parts
            func stayed(_ wanted:[Fragment])->Bool {
                m.page.parts.count==wanted.count && zip(m.page.parts,wanted).allSatisfy {
                    $0.id==$1.id && $0.value==$1.value && $0.frame==$1.frame
                }
            }
            try require(stayed(pins.current.map(\.fragment)) && part.id==expected[0].id,"saved identities and geometry")
            if #available(iOS 27.0,macCatalyst 27.0,*) {
                let points=(0...32).map { n in
                    PKStrokePoint(location:CGPoint(x:129,y:60+3*n),timeOffset:Double(n)/120,
                        size:CGSize(width:8,height:8),opacity:1,force:1,azimuth:0,altitude:.pi/2)
                }
                m.eraser=true
                let half=drawing.erasingPath(PKStrokePath(controlPoints:points,creationDate:Date()))
                try require(half != drawing,"pixel eraser actually cut a stroke")
                paper.canvasViewDidBeginUsingTool(c)
                c.drawing=half
                paper.canvasViewDrawingDidChange(c)
                try require(stayed(expected) && c.layer.mask != nil,"no flicker during erasure")
                paper.canvasViewDidEndUsingTool(c)
                try await waitResult()
                try require(stayed(expected),"partial erasure preserves all five results")
                paper.go(1);paper.go(0)
                try await waitResult()
                try require(stayed(expected),"partially erased lock survives page reload")
                c.drawing=PKDrawing(strokes:Array(drawing.strokes.dropFirst()))
                paper.canvasViewDrawingDidChange(c)
                try await waitResult()
                try require(stayed(expected),"subscript alone retains original formula")
                c.drawing=PKDrawing(strokes:Array(drawing.strokes.dropFirst(2)))
                paper.canvasViewDrawingDidChange(c)
                try await waitResult()
                try require(stayed(Array(expected.dropFirst())),"full erasure removes only its own formula")
                paper.undo()
                try await waitResult()
                try require(stayed(expected),"undo restores corrected result and exact frame")
                paper.redo()
                try await waitResult()
                try require(stayed(Array(expected.dropFirst())),"redo removes exactly one")
                paper.undo()
                try await waitResult()
                paper.save()
                let reloaded=BoardSession()
                reloaded.connect()
                for _ in 0..<400 {
                    if !reloaded.pending {break}
                    try await Task.sleep(nanoseconds:50_000_000)
                }
                try require(reloaded.page.parts.map(\.id)==expected.map(\.id) &&
                        reloaded.page.parts.map(\.frame)==expected.map(\.frame) &&
                        reloaded.page.parts.map(\.value)==expected.map(\.value),"partial lock after cold open")
                m.eraser=false
            }
            let url=try Assets.userFolder().appendingPathComponent("board-export.pdf")
            try pdf.write(to:url,options:.atomic)
            try paper.importPDF(url)
            try require(paper.isPDF && !paper.hasInk && m.page.empty,"background does not enter OCR")
            let after=try paper.exportPDF()
            guard let data=CGDataProvider(data:after as CFData),let document=CGPDFDocument(data),let first=document.page(at:1),
                  let raster=PDFSheet.raster(first,size:paper.size) else {throw InkError.problem("PDF raster")}
            let proof=try Gray(image:raster)
            let good=PenFixture.answers.indices.allSatisfy { i in
                let y=[80,200,320,450,580][i]
                return proof.inkBox(Box(110,y-28,340,y+55)) != nil
            }
            try require(good,"all five formulas stay in original positions in the PDF")
            try require(proof.inkBox(Box(440,0,proof.width,proof.height))==nil,"no spill into surrounding whitespace")
            print("Board-to-PDF session verified.")
            exit(0)
        } catch {print(error.localizedDescription);exit(1)}
    }
}

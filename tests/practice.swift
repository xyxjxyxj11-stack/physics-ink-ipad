import UIKit
import PencilKit

/// A one-leaf, ink-free example. Test-only code, never in the application.
@MainActor enum PracticeSheet {
    static func test(in root:URL,session:BoardSession,visit:((String) async throws->Void)?=nil)async throws {
        let generated=root.appendingPathComponent("practice.physicsink")
        let source=root.appendingPathComponent("practice.pdf")
        let paper=session.paper
        let input=ScienceInk(narrow:2.5)
        func check(_ ok:Bool,_ title:String)throws {
            guard ok else {throw InkError.problem("Practice: "+title)}
            print("PASS",title);fflush(stdout)
        }
        func wait(_ b:BoardSession)async throws {
            for _ in 0..<650 where b.pending {try await Task.sleep(nanoseconds:50_000_000)}
            if let issue=b.errorMessage {throw InkError.problem(issue)}
            if b.pending {throw InkError.problem("Timed out")}
        }
        let guides:[FormulaBand]=[
            .init(start:.init(row:4,col:2),kind:.math),
            .init(start:.init(row:4,col:13),kind:.integral),
            .init(start:.init(row:8,col:2),kind:.fraction,count:3),
            .init(start:.init(row:8,col:13),kind:.chemistry,count:2),
            .init(start:.init(row:12,col:2),kind:.decay)
        ]
        try await wait(session)
        let bundled=Assets.root.appendingPathComponent("Practice.pdf")
        try check(FileManager.default.contentsEqual(atPath:source.path,andPath:bundled.path),"bundled practice PDF matches original handout")
        try paper.addPracticePage()
        try await wait(session)
        let state=try paper.archiveState()
        let page=state.pages[state.selected]
        let one=Paper.ArchiveState(directory:state.directory,pages:[page],selected:0,drawingIDs:[])
        try check(paper.isPDF && paper.hasLocalBands && paper.gridVisible && paper.size==input.size &&
                  !paper.hasInk && state.drawingIDs.isEmpty && page.bands==guides,"aligned five templates on one blank local PDF")
        try NotebookArchive.exportBook(one,to:generated)
        let restored=try await paper.restoreInBackground(from:generated)
        try check(paper.count==3 && paper.pageID==page.id.uuidString,"restore appends one page without changing the original selection")
        paper.go(paper.count-restored);try await wait(session)
        try check(try restored==1 && paper.pageID != page.id.uuidString && paper.bands==guides &&
                  !paper.usesGrid && paper.gridVisible && paper.snapshot().inkBox()==nil,
                  "importing only the blank exercise leaves earlier pages alone")
        try await visit?("practice-blank")
        var strokes=[PKStroke]()
        func insert(_ row:Int,col:Int,y:Int) {
            let d=input.drawing{$0.row==row}
            strokes.append(contentsOf:d.transformed(using:.init(translationX:CGFloat(col-1)*52,
                                                                 y:CGFloat(y-row)*52)).strokes)
        }
        insert(3,col:2,y:4)
        insert(1,col:13,y:4)
        insert(5,col:13,y:8)
        insert(7,col:2,y:12)
        let grid=paper.recognitionGrid
        let glyphs=PenFixture.gridSample().strokes
        func half(_ indices:[Int],_ col:Int,_ slot:CellSlot) {
            let glyph=indices.map{glyphs[$0]}
            let box=PKDrawing(strokes:glyph).bounds
            let f=grid.frame(.init(row:8,col:col),slot:slot)
                .applying(.init(scaleX:paper.size.width,y:paper.size.height))
            let h:CGFloat=indices == [0] ? 33:box.height/0.85
            let k=min(f.width*0.85/box.width,f.height/h)
            let transform=CGAffineTransform(a:k,b:0,c:0,d:k,tx:f.midX-box.midX*k,ty:f.midY-box.midY*k)
            for sample in glyph {
                let path=PKStrokePath(controlPoints:Array(sample.path),
                    creationDate:Date(timeIntervalSinceReferenceDate:Double(strokes.count)+5000))
                strokes.append(PKStroke(ink:sample.ink,path:path,transform:transform,randomSeed:UInt32(strokes.count)+100))
            }
        }
        half([2],3,.lower);half([0],2,.upper);half([14,15],3,.upper);half([2],4,.upper)
        let hand=PKDrawing(strokes:Array(PenFixture.sample().strokes[5...11]))
            .transformed(using:.init(translationX:586,y:316))
        strokes.append(contentsOf:hand.strokes)
        let canvas=paper.canvas
        paper.canvasViewDidBeginUsingTool(canvas)
        canvas.drawing=PKDrawing(strokes:strokes)
        paper.canvasViewDrawingDidChange(canvas)
        paper.canvasViewDidEndUsingTool(canvas)
        try await wait(session)
        print("PRACTICE",session.page.plain)
        for formula in [#"v_{0}^{2}"#,#"\int_{0}^{1}x^{2}\mathrm{d}x"#,#"\frac{v+2}{2}"#,
                        #"\mathrm{H}_{2}\mathrm{O}"#,#"{}_{92}^{238}\mathrm{U}\to{}_{90}^{234}\mathrm{Th}+{}_{2}^{4}\mathrm{He}"#,"F=ma"] {
            try check(session.page.plain.contains(formula),"read "+formula)
        }
        let sheet=session.page
        try check(sheet.parts.count==29 && sheet.parts.allSatisfy{$0.kind != .ink} &&
                  sheet.parts.filter{$0.cell==nil}.count==1,"29 printed targets including the freehand equation")
        try await visit?("practice-filled")
        for raw in [false,true] {
            session.raw=raw
            let out=try paper.exportPDF()
            try out.write(to:root.appendingPathComponent(raw ? "practice-raw.pdf":"practice-print.pdf"))
        }
        session.raw=false
        paper.save()
        let reopened=BoardSession()
        reopened.connect();try await wait(reopened)
        try check(reopened.page.plain==sheet.plain && reopened.page.parts.map(\.id)==sheet.parts.map(\.id) &&
                  reopened.paper.bands==guides && reopened.paper.isPDF,"reopening the completed practice page preserves the original answers")
        let filled=reopened.paper.pageID
        try reopened.paper.addPracticePage();try await wait(reopened)
        try check(reopened.paper.count==4 && reopened.paper.pageID != filled && reopened.paper.bands==guides &&
                  !reopened.paper.hasInk && reopened.page.empty,"another practice sheet is always blank")
        try reopened.paper.importPDF(bundled);try await wait(reopened)
        try check(reopened.paper.count==5 && reopened.paper.bands.isEmpty,"ordinary import of the same PDF receives no implicit template")
        reopened.paper.go(2);try await wait(reopened)
        try check(reopened.paper.pageID==filled && reopened.page.parts.map(\.id)==sheet.parts.map(\.id),
                  "the pen strokes and typesetting of the completed exercise are preserved")
        reopened.interrupt()
    }
}

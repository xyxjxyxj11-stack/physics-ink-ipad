// Appended to the disposable Paper.swift only by tests/mixed-grid-lasso.zsh.
final class EditPreferences {
    static let shared=EditPreferences()
    var values:[String:Any]=["checkedBuild":"edit"]
    func set(_ value:Any,forKey key:String) {values[key]=value}
    func register(defaults:[String:Any]) {values.merge(defaults){a,_ in a}}
    func double(forKey key:String)->Double {values[key] as? Double ?? 0}
    func string(forKey key:String)->String? {values[key] as? String}
    func bool(forKey key:String)->Bool {values[key] as? Bool ?? false}
}

@main struct GridLassoProbe {
    @MainActor static func main() async {
        do {
            guard let folder=ProcessInfo.processInfo.environment["EDIT_PROBE_ROOT"],
                  try Assets.userFolder().path==folder+"/PhysicsInk" else {throw InkError.problem("Not isolated")}
            let board=BoardSession()
            board.cellMode = .physics
            board.connect()
            try await board.paper.checkEdits(board)
            print("Grid lasso verified")
            exit(0)
        } catch {print("FAIL",error.localizedDescription);exit(1)}
    }
}
extension Paper {
    fileprivate func checkEdits(_ board:BoardSession) async throws {
        // MIXED_CONTROL=1 repeats the gestures at the original pitch as a baseline.
        let step:CGFloat=ProcessInfo.processInfo.environment["MIXED_CONTROL"]=="1" ? 52:72
        let sample=PenFixture.gridSample().strokes
        func check(_ ok:Bool,_ message:String)throws {
            if !ok {
                print("Grid",gridStep,"parts",board.page.parts.map{($0.value,$0.frame,$0.role as Any)},"notice",lassoNotice as Any,"bands",bands.map(bandRect))
                throw InkError.problem(message)
            }
            print("PASS",message);fflush(stdout)
        }
        func wait()async throws {
            if board.pending {await board.testWait()}
            guard !board.pending,board.errorMessage==nil else {throw InkError.problem(board.errorMessage ?? "pending")}
        }
        func write(_ strokes:[PKStroke])async throws {
            canvasViewDidBeginUsingTool(canvas)
            canvas.drawing=PKDrawing(strokes:strokes)
            canvasViewDrawingDidChange(canvas)
            canvasViewDidEndUsingTool(canvas)
            try await wait()
        }
        func move(_ selected:[Int],_ dx:CGFloat,_ dy:CGFloat)async throws {
            board.select(.lasso)
            var strokes=drawing.strokes
            for i in selected {strokes[i].transform=strokes[i].transform.concatenating(.init(translationX:dx,y:dy))}
            try await write(strokes)
        }
        func translate(_ old:[Fragment],_ dx:CGFloat=0,_ dy:CGFloat=0)->Bool {
            let pageSize=size
            return old.allSatisfy{ f in
                guard let now=board.page.parts.first(where:{$0.id==f.id}),now.value==f.value,
                      now.role==f.role,now.cell?.slot==f.cell?.slot else {return false}
                func match(_ a:CGRect,_ b:CGRect)->Bool {
                    let rect=a.offsetBy(dx:dx/pageSize.width,dy:dy/pageSize.height)
                    return abs(rect.minX-b.minX)<1e-6 && abs(rect.minY-b.minY)<1e-6 &&
                           abs(a.width-b.width)<1e-6 && abs(a.height-b.height)<1e-6
                }
                return match(f.frame,now.frame) && match(f.originalFrame,now.originalFrame)
            }
        }
        func shifted(_ ink:PKDrawing,_ picked:[Int],_ dx:CGFloat,_ dy:CGFloat)->Bool {
            guard ink.strokes.count==drawing.strokes.count,canvas.drawing==drawing else {return false}
            return ink.strokes.enumerated().allSatisfy { i,s in
                let t=picked.contains(i) ? s.transform.concatenating(.init(translationX:dx,y:dy)):s.transform
                return t==drawing.strokes[i].transform && InkSource(s)==InkSource(drawing.strokes[i])
            }
        }
        try await wait()
        configureGrid(enabled:true)
        try await write([sample[0]])
        let old=board.page.parts
        try check(gridStep==52 && old.map(\.value)==["v"],"52pt glyph recognized")
        configureGrid(step:step);try await wait()
        try check(gridStep==step && translate(old),"pitch changes without moving 52pt glyph")
        let fresh=(6...8).map {i -> PKStroke in
            var s=sample[i]
            s.transform=CGAffineTransform(scaleX:step/52,y:step/52).concatenating(.init(translationX:4*step,y:0))
            return s
        }
        try await write(drawing.strokes+fresh)
        let all=board.page.parts,new=all.filter{$0.id != old[0].id}
        try check(translate(old) && new.map(\.value)==["F"] && abs(new[0].frame.width*size.width-step*0.57)<0.01,"new F uses current pitch, v stays locked")
        let before=drawing
        for (picked,subject,other,pitch) in [([0],old,new,CGFloat(52)),([1,2,3],new,old,step)] {
            let dx=CGFloat((90/pitch).rounded())*pitch
            try await move(picked,90,56)
            let moved=drawing
            try check(shifted(before,picked,dx,pitch) && translate(subject,dx,pitch) && translate(other) && board.page.parts.count==2,
                      "move only \(subject[0].value) by \(dx) × \(pitch) pt, keep original ID, size and source")
            undo();try await wait()
            try check(drawing==before && translate(all) && gridStep==step,"undo glyph move")
            redo();try await wait()
            try check(drawing==moved && translate(subject,dx,pitch) && translate(other),"redo glyph move")
            undo();try await wait()
        }
        try await move([0],step==72 ? 312:208,step==72 ? 208:104)
        try check(drawing==before && canvas.drawing==before && translate(all),"reject old glyph dropped onto occupied new glyph")
        try await move([1,2,3],step==72 ? -360:-208,step==72 ? -216:-104)
        try check(drawing==before && canvas.drawing==before && translate(all),"reject new F overlapping old v even when only typeset bounds intersect")
        if step==72 {
            try await move([0,1,2,3],90,56)
            try check(drawing==before && translate(all) && lassoNotice != nil,"refuse a combined lasso at two pitches")
            try await move([0],208,104)
            try check(shifted(before,[0],208,104) && translate(old,208,104) && translate(new) && board.page.parts.count==2,
                      "same logical row and column at different pitches retain distinct physical cells")
            undo();try await wait()
            // The new 72pt cell is hidden by the retained v. This raw x
            // lies in its exposed margin, beyond v and outside any usable cell.
            board.select(.writing)
            try await write(before.strokes+[sample[3],sample[4]])
            let raw=drawing
            try check(board.page.parts.count==2 && translate(all) && raw.strokes.count==6,
                      "x in a gap stays raw outside both pitches")
            try await move([0],52,0)
            try check(drawing==raw && canvas.drawing==raw && translate(all),
                      "reject moving an old glyph onto raw ink in a gap")
        }
        board.select(.writing)
        addPage();try await wait()
        configureGrid(step:52,enabled:false)
        let band=FormulaBand(start:.init(row:2,col:2),kind:.math,count:3)
        try insertBand(band)
        try await write(Array(sample.prefix(2)))
        let local=board.page.parts,initial=drawing
        try check(!usesGrid && local.map(\.value)==["v","0"],"local v with subscript recognized")
        configureGrid(step:step);try await wait()
        let home=CGRect(x:104,y:104,width:156,height:52)
        try check(gridStep==step && bandRect(bands[0])==home && translate(local),"local strip keeps physical geometry after pitch change")
        let obstacle=FormulaBand(start:.init(row:2,col:6),kind:.math,count:2)
        try insertBand(obstacle)
        let reserved=CGRect(x:6*step,y:2*step,width:2*step,height:step)
        try check(bands.map(bandRect)==[home,reserved],"second local strip uses current pitch")
        try await move([0],94,59)
        try check(drawing==initial && bands.map(bandRect)==[home,reserved] && translate(local),"reject partial local formula move")
        try await move([0,1],step==72 ? 208:104,0)
        try check(drawing==initial && bands.map(bandRect)==[home,reserved] && translate(local),"protect blank column from overlapping another strip")
        try await move([0,1],94,59)
        let moved=home.offsetBy(dx:104,dy:52),after=drawing
        try check(bands.map(bandRect)==[moved,reserved] && shifted(initial,[0,1],104,52) && translate(local,104,52),
                  "move one complete 52pt strip, keeping unrelated strip intact")
        let translated=board.page.parts
        board.select(.writing)
        let tail=(2...5).map{i -> PKStroke in
            var s=sample[i];s.transform = .init(translationX:104,y:52);return s
        }
        try await write(after.strokes+tail)
        let supplemented=board.page.parts
        let expected=CellGrid(size:size,step:52,bands:[band.at(.init(row:3,col:4))])
        try check(translate(translated) && supplemented.map(\.value)==["v","0","2","x","2"] && supplemented.allSatisfy{f in
            guard let slot=f.cell?.slot,f.role == .math else {return false}
            let col=f.frame.midX*size.width<260 ? 4:5
            // Exact comparison against the saved, translated rectangle for
            // existing letters. Recomputing x+dx as (col+2)*pitch differs by 1 ulp.
            if let prior=translated.first(where:{$0.id==f.id}) {return f==prior}
            return f.frame==expected.frame(.init(row:3,col:col),slot:slot)
        },"supplement moved v₀ with superscript and x² in original 52pt strip")
        undo();try await wait()
        try check(drawing==after && translate(translated) && board.page.parts.count==2 && bands.map(bandRect)==[moved,reserved],"undo only the supplement")
        undo();try await wait()
        try check(drawing==initial && translate(local) && bands.map(bandRect)==[home,reserved] && gridStep==step,"undo only the formula move")
        redo();try await wait();redo();try await wait()
        try check(translate(supplemented) && board.page.parts.count==5 && bands.map(bandRect)==[moved,reserved],"redo movement and supplement with all glyph identities")
        if step==72 {
            // On ruled paper the empty tail must protect raw ink as well.
            addPage();try await wait()
            configureGrid(step:52,enabled:true)
            try insertBand(band)
            try await write([sample[0]])
            configureGrid(step:72)
            let edge=(3...4).map {i -> PKStroke in
                var s=sample[i];s.transform = .init(translationX:101,y:0);return s
            }
            try await write(drawing.strokes+edge)
            let saved=drawing,locked=board.page.parts
            try check(usesGrid && gridStep==72 && locked.map(\.value)==["v"] && saved.strokes.count==3,
                      "raw x lies just outside the retained strip")
            try await move([0],52,0)
            try check(drawing==saved && canvas.drawing==saved && translate(locked) && bands.map(bandRect)==[home],
                      "blank tail of a moved strip cannot cover raw ink")
        }
    }
}

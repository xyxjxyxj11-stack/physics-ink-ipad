// Appended to the disposable Paper.swift only by tests/canvas-soak.zsh.
// Fixed working set for comparability. Each round draws and edits new strokes,
// checks a persisted intermediate version, then removes only the new edits.
final class SoakPrefs {
    static let shared=SoakPrefs()
    var values:[String:Any]=["checkedBuild":"soak","cellMode":"physics","pauseStyle":"manual","pause":0.20]
    func set(_ value:Any,forKey key:String) {values[key]=value}
    func register(defaults:[String:Any]) {values.merge(defaults){a,_ in a}}
    func double(forKey key:String)->Double {values[key] as? Double ?? 0}
    func string(forKey key:String)->String? {values[key] as? String}
    func bool(forKey key:String)->Bool {values[key] as? Bool ?? false}
}

@main private struct SoakProbe {
    @MainActor static func main() async {
        do {
            guard let home=ProcessInfo.processInfo.environment["SOAK_HOME"],
                  try Assets.userFolder().path==home+"/PhysicsInk",
                  let duration=Double(CommandLine.arguments[1]) else {throw InkError.problem("Isolation failed")}
            let probe=Paper.CanvasSoak(root:URL(fileURLWithPath:home,isDirectory:true))
            try await probe.run(duration,scenario:CommandLine.arguments[2])
            exit(0)
        } catch {print("FAIL",error.localizedDescription);exit(1)}
    }
}

extension Paper {
@MainActor fileprivate final class CanvasSoak {
    let root:URL
    var b=BoardSession()
    var p:Paper {b.paper}
    var now:Double {ProcessInfo.processInfo.systemUptime}
    var counts=[String:Int]()
    var samples=[Double]()
    var control=[CellAddress:[String]]()
    var readings=[String:Int]()
    var cycles=0
    var sequence:UInt32=3000
    var active=false
    let glyph=Array(PenFixture.gridSample().strokes.prefix(3))
    let site=CellAddress(row:11,col:13)
    struct Original {
        let page:String
        let ink:PKDrawing
        let locked:[Fragment]
        let bands:[FormulaBand]
    }
    var originals=[Original]()
    init(root:URL){self.root=root}

    func count(_ key:String){if active {counts[key,default:0]+=1}}
    func check(_ value:Bool,_ message:String)throws {
        guard value else {throw InkError.problem("cycle \(cycles), page \(p.index+1): "+message)}
        count("assertions")
    }
    func wait()async throws {
        if b.pending {await b.observedTask?.value}
        try check(!b.pending && b.errorMessage==nil,b.errorMessage ?? "unfinished job")
    }
    func open()async throws {
        p.viewport.frame=CGRect(x:0,y:0,width:760,height:600)
        p.viewport.setNeedsLayout();p.viewport.layoutIfNeeded()
        b.connect()
        try await wait()
        try check(b.cellMode == .physics && b.effectiveDelay==0.20,"debounce or mode changed")
    }
    func stroke(_ index:Int=0,_ location:CellAddress,ink:PKInk=PKInk(.pen,color:.black))->PKStroke {
        sequence+=1
        let points=Array(glyph[index].path)
        let path=PKStrokePath(controlPoints:points,creationDate:Date(timeIntervalSinceReferenceDate:Double(sequence)))
        var s=PKStroke(ink:ink,path:path,randomSeed:sequence)
        s.transform=CGAffineTransform(translationX:CGFloat(location.col-2)*52,y:CGFloat(location.row-2)*52)
        return s
    }
    func write(_ drawing:PKDrawing,partial:PKDrawing?=nil)throws {
        let c=p.canvas
        p.canvasViewDidBeginUsingTool(c)
        try check(!p.safeForUpdate(),"allowed update with pen down")
        if let partial {
            c.drawing=partial
            p.canvasViewDrawingDidChange(c)
        }
        c.drawing=drawing
        p.canvasViewDrawingDidChange(c)
        p.canvasViewDidEndUsingTool(c)
        count("gestures")
    }
    func seed()async throws {
        try await open()
        try check(p.count==1 && !p.hasInk,"new folder is not blank")
        for i in 0...2 {
            var ink=[PKStroke]()
            if i==0 {ink=PenFixture.gridSample().strokes}
            if i==1 {
                p.addPage()
                for row in 2...12 {for col in 2...11 {ink.append(stroke(0,.init(row:row,col:col)))}}
            }
            if i==2 {
                let pdf=root.appendingPathComponent("seed.pdf")
                let data=UIGraphicsPDFRenderer(bounds:CGRect(x:0,y:0,width:597,height:417)).pdfData{context in
                    context.beginPage()
                    context.cgContext.setFillColor(UIColor.black.cgColor)
                    context.cgContext.fill(CGRect(x:15,y:18,width:78,height:6))
                }
                try data.write(to:pdf)
                try p.importPDF(pdf)
                ink=Array(PenFixture.sample().strokes.prefix(2))
                try write(PKDrawing(strokes:ink))
                try await wait()
                try p.insertBand(FormulaBand(start:site,kind:.math))
                try await wait()
                try check(p.hasLocalBands && !p.usesGrid,"expected unruled PDF")
            }
            ink.append(stroke(0,.init(row:1,col:15),ink:PKInk(.marker,color:.yellow)))
            ink.append(stroke(0,.init(row:1,col:14),ink:PKInk(.monoline,color:.red)))
            try write(PKDrawing(strokes:ink))
            try await wait()
            let locked=b.page.parts.filter{$0.kind != .ink}
            try check(!locked.isEmpty && (i != 1 || locked.count==110),"missing fixture locks \(locked.count)")
            try check(p.safeForUpdate(),"fixture save")
            originals.append(Original(page:p.pageID,ink:p.canvas.drawing,locked:locked,bands:p.bands))
            print("Initialized page",p.index+1,"strokes",ink.count,"locked",locked.count)
            fflush(stdout)
        }
        p.go(0)
        try await wait()
        try verify(0)
    }
    func same(_ a:PKDrawing,_ b:PKDrawing)throws {
        let x=a.strokes,y=b.strokes
        try check(x.count==y.count,"stroke count \(x.count), expected \(y.count)")
        for (s,t) in zip(x,y) {
            guard InkBinding.Source(s)==InkBinding.Source(t),s.ink.inkType==t.ink.inkType,
                  s.path.count==t.path.count,s.transform==t.transform,(s.mask==nil)==(t.mask==nil)
            else {throw InkError.problem("stroke identity, mask or transform changed")}
            for (v,w) in zip(s.path,t.path) {
                guard abs(v.location.x-w.location.x)<0.02,abs(v.location.y-w.location.y)<0.02 else {
                    throw InkError.problem("stroke path moved")
                }
            }
        }
        count("drawingAudits")
    }
    func verify(_ index:Int)throws {
        let seed=originals[index]
        try check(p.index==index && p.count==3 && p.pageID==seed.page && p.bands==seed.bands && p.isPDF==(index==2),"wrong sheet or bands")
        try same(p.canvas.drawing,seed.ink)
        let locks=b.page.parts.filter{$0.kind != .ink}
        try check(locks.count==seed.locked.count && seed.locked.allSatisfy(locks.contains),"lock positions or identities changed \(locks.count)/\(seed.locked.count)")
        count("pageAudits")
    }
    func persisted()throws {
        b.inactive()
        try check(b.errorMessage==nil && !p.needDrawingSave,"flush failed")
        let file=try p.drawingURL(p.book.pages[p.index])
        try same(Paper.decodeDrawing(Data(contentsOf:file)),p.canvas.drawing)
        count("diskAudits")
    }
    func reopen()async throws {
        let index=p.index
        b.inactive();b.interrupt()
        weak let previous=b
        weak let oldPaper=p
        b=BoardSession()
        try await open()
        try verify(index)
        try check(previous==nil && oldPaper==nil,"previous board or paper still retained after reopening")
        count("boardReopens")
    }
    func pressure()throws {
        let before=try p.snapshot()
        b.memoryPressure()
        try check(p.snapshotCache==nil,"snapshot not released")
        let restored=try p.snapshot()
        try check(before.inkBox()==restored.inkBox() && before.width==restored.width,"ink missing after pressure handler")
        count("memoryPressureCallbacks")
    }
    func cancelBackup()async throws {
        let destination=root.appendingPathComponent("cancel.physicsink")
        let task=Task {try await p.backupInBackground(to:destination)}
        task.cancel()
        do {try await task.value;try check(false,"cancelled backup reported success")}
        catch is CancellationError {}
        try check(!FileManager.default.fileExists(atPath:destination.path) && p.safeForUpdate(),"cancel leaked backup or blocked editor")
        count("preCancelledBackups")
    }
    func export()throws {
        let bytes=try p.exportPDF()
        guard let provider=CGDataProvider(data:bytes as CFData),let doc=CGPDFDocument(provider),
              doc.numberOfPages==1,let page=doc.page(at:1),let image=PDFSheet.raster(page,size:page.getBoxRect(.mediaBox).size),
              let box=try Gray(image:image).inkBox() else {throw InkError.problem("empty export")}
        try check(box.height>image.height/2 && (p.index != 2 || (box.t==18 && box.l==15 && image.width==597)),"missing PDF background or annotation \(box)")
        count("pdfExports")
    }
    func zoom()throws {
        let view=p.viewport
        view.layoutIfNeeded()
        let before=view.minimumZoomScale
        view.setZoomScale(3,animated:false)
        view.contentOffset=CGPoint(x:1630,y:1400)
        try check(view.zoomScale>before && view.contentOffset.x>0,"viewport did not zoom or pan")
        b.raw=true
        b.raw=false
        p.fit()
        try check(abs(view.zoomScale-before)<0.001,"viewport did not fit")
        count("zoomPanFit")
    }
    func round()async throws {
        let start=now
        let index=p.index
        let seed=originals[index]
        let prior=p.canvas.drawing
        b.select(.writing)
        for i in 0...2 {
            let replaced=b.pending ? b.observedTask:nil
            let next=PKDrawing(strokes:p.canvas.drawing.strokes+[stroke(i,site)])
            try write(next)
            count("newPenStrokes")
            if let replaced {
                try check(replaced.isCancelled,"stale recognition task")
                await replaced.value
                count("penCancellations")
            }
            if i<2 {
                if i==0 && cycles%2==0 {try await wait()}
                else {try await Task.sleep(nanoseconds:55_000_000)}
            }
        }
        try await wait()
        let initial=b.page.parts
        let recent=initial.filter{$0.cell?.at==site}
        try check(recent.map(\.value)==["v","0","2"] && seed.locked.allSatisfy(initial.contains),"new script or old lock changed \(recent.map(\.value))")
        let pixels=try p.snapshot()
        b.select(.marker)
        let mark=stroke(0,site,ink:PKInk(.marker,color:.yellow))
        let marked=PKDrawing(strokes:p.canvas.drawing.strokes+[mark])
        try write(marked);try await wait()
        try check(try p.snapshot().pixels==pixels.pixels && b.page.parts==initial && p.highlights.strokes.count==2,"marker altered OCR")
        count("newMarkers")
        try zoom()
        if cycles%3==2 {try export()}
        try persisted()
        b.select(.eraser)
        if #available(iOS 27.0,macCatalyst 27.0,*) {
            func cut(_ x:Int,_ width:CGFloat)->PKDrawing {
                let points=(0...23).map { n in
                    PKStrokePoint(location:CGPoint(x:x+52*(site.col-2),y:52*site.row+n),timeOffset:Double(n)/120,
                                  size:CGSize(width:width,height:width),opacity:1,force:1,azimuth:0,altitude:.pi/2)
                }
                return marked.erasingPath(PKStrokePath(controlPoints:points,creationDate:Date()))
            }
            try write(cut(146,16),partial:cut(148,6))
            count("bitmapSweeps")
        } else {
            var strokes=marked.strokes
            strokes.remove(at:strokes.count-2)
            try write(PKDrawing(strokes:strokes))
            count("fallbackStrokeRemovals")
        }
        try await wait()
        let reduced=b.page.parts
        try check(reduced.count==initial.count-1 && initial.filter{$0.id != recent[2].id}.allSatisfy(reduced.contains),"eraser touched other slots")
        p.undo();try await wait()
        try check(b.page.parts==initial,"undo failed")
        try same(p.canvas.drawing,marked)
        p.redo();try await wait()
        try check(b.page.parts==reduced,"redo failed")
        p.undo();try await wait()
        try check(b.page.parts==initial,"second undo failed")
        count("undoRedoUndo")
        if cycles%7==0 {try pressure()}
        if cycles%13==0 {try await cancelBackup()}
        // Page change before a pending redraw commits should cancel it.
        b.select(.writing)
        try write(prior)
        guard let stale=b.observedTask,b.pending else {throw InkError.problem("no job to cancel on page change")}
        let next=(index+1)%3
        p.go(next)
        await stale.value
        try check(stale.isCancelled,"page switch did not cancel stale job")
        try await wait()
        try verify(next)
        count("pageCancellations")
        samples.append(now-start)
        cycles+=1
    }
    // Stay on one dense page. Do not clear caches, release the session or
    // navigate until the entire timed interval ends. Change the destination
    // each round, eventually revisiting a cell with different stroke IDs.
    func uninterruptedRound(reference:Gray)async throws {
        let start=now
        // Leave one clear row between the sweep and permanent marker/sketch.
        let at=CellAddress(row:3+cycles%10,col:13+cycles%7)
        let c=p.canvas
        b.select(.writing)
        try write(PKDrawing(strokes:c.drawing.strokes+[stroke(0,at)]))
        count("newPenStrokes")
        guard let job=b.observedTask,b.pending else {throw InkError.problem("pen job never started")}
        // Wait through the production debounce. The main actor can observe
        // checking==true only after the job has started its async work.
        try await Task.sleep(nanoseconds:170_000_000)
        while b.pending && !b.checking {try await Task.sleep(nanoseconds:1_000_000)}
        let oldItems=b.page.parts,oldMask=c.layer.mask
        let activeJob=b.checking
        let next=PKDrawing(strokes:c.drawing.strokes+[stroke(1,at)])
        p.canvasViewDidBeginUsingTool(c)
        c.drawing=next
        p.canvasViewDrawingDidChange(c)
        await job.value
        if activeJob {
            try check(job.isCancelled && !b.pending && b.page.parts==oldItems && oldMask===c.layer.mask,
                      "old recognition modified the sheet during the next stroke")
            try same(c.drawing,next)
            count("checkingCancellations")
        } else {count("alreadyFinishedBeforeNextStroke")}
        p.canvasViewDidEndUsingTool(c)
        count("gestures")
        count("newPenStrokes")
        try await Task.sleep(nanoseconds:55_000_000)
        try write(PKDrawing(strokes:c.drawing.strokes+[stroke(2,at)]))
        count("newPenStrokes")
        try await wait()
        let updated=b.page.parts
        let slots=updated.filter{$0.cell?.at==at}
        let local=slots.map(\.value)
        try check(originals[1].locked.allSatisfy(updated.contains),"late output changed an unrelated lock")
        try check(slots.compactMap{$0.cell?.slot}==[.base,.lower,.upper],
                  "unexpected \(at) layout \(local), count \(updated.count), active \(activeJob)")
        if slots.contains(where:{$0.kind == .ink}) {count("rawFallbacks")}
        readings[local.map{$0.isEmpty ? "<ink>":$0}.joined(separator:"/"),default:0]+=1
        if local==["v","0","2"] {count("exactScriptReadings")}
        b.select(.marker)
        let marked=PKDrawing(strokes:c.drawing.strokes+[stroke(0,at,ink:PKInk(.marker,color:.yellow))])
        try write(marked);try await wait()
        try check(b.page.parts==updated && p.highlights.strokes.count==2,"marker entered OCR")
        count("newMarkers")
        try zoom()
        b.select(.eraser)
        if #available(iOS 27.0,macCatalyst 27.0,*) {
            let points=(0...32).map { n in
                PKStrokePoint(location:CGPoint(x:at.col*52+26,y:at.row*52+10+n),timeOffset:Double(n)/120,
                              size:CGSize(width:58,height:58),opacity:1,force:1,azimuth:0,altitude:.pi/2)
            }
            try write(marked.erasingPath(PKStrokePath(controlPoints:points,creationDate:Date())))
            count("bitmapSweeps")
        } else {
            try write(PKDrawing(strokes:Array(marked.strokes.dropLast(4))))
            count("fallbackStrokeRemovals")
        }
        try await wait()
        try verify(1)
        p.undo();try await wait()
        try same(c.drawing,marked)
        let restored=b.page.parts
        try check(updated.filter{$0.kind != .ink}.allSatisfy(restored.contains) &&
                  restored.filter{$0.cell?.at==at}.map(\.value)==local,"undo failed on a reused cell at \(at)")
        p.redo();try await wait()
        count("undoRedo")
        try verify(1)
        // Compare against the identical physical location without cancellation.
        // Subpixel rasterization can change an OCR choice, e.g. 0 versus O.
        // Record every alternative instead of attributing it to a stale task.
        if control[at]==nil {
            b.select(.writing)
            let replay=(0...2).map {stroke($0,at)}
            let baseline=c.drawing
            try write(PKDrawing(strokes:baseline.strokes+replay));try await wait()
            control[at]=b.page.parts.filter{$0.cell?.at==at}.map(\.value)
            b.select(.eraser)
            try write(baseline);try await wait()
            try verify(1)
            count("distinctControlCells")
        }
        try check(control[at]==local,"cancelled path \(local) differs from clean replay \(control[at] ?? []) at \(at)")
        count("matchingControlReadings")
        let after=try p.snapshot()
        try check(after.pixels==reference.pixels,"residual pixels after erasing")
        try persisted()
        let depth=p.previous.count+p.next.count
        try check(depth<=80,"unbounded edit history")
        counts["maxHistoryDepth"]=max(depth,counts["maxHistoryDepth"] ?? 0)
        samples.append(now-start)
        cycles+=1
    }
    // Complete recognition after each pen-up. Each new stroke must preserve
    // the IDs and placement of all previously locked slots in the same cell.
    func separateLifts(reference:Gray)async throws {
        let begin=now
        let at=CellAddress(row:3+cycles%10,col:13+cycles%7)
        let c=p.canvas
        let baseline=c.drawing
        b.select(.writing)
        var history=[Fragment]()
        var sequence=[[String]]()
        for i in 0...2 {
            try write(PKDrawing(strokes:c.drawing.strokes+[stroke(i,at)]))
            try await wait()
            count("newPenStrokes")
            let current=b.page.parts.filter{$0.cell?.at==at}
            try check(history.allSatisfy(current.contains),"prior lift was overwritten \(at)")
            history=current.filter{$0.kind != .ink}
            sequence.append(current.map(\.value))
        }
        let values=sequence[2]
        if control[at]==nil {
            control[at]=values
            count("distinctControlCells")
            if values != ["v","0","2"] {print("Different reading",at,sequence);fflush(stdout)}
            else {count("distinctExactCells")}
        }
        try check(control[at]==values,"result changed across repeats")
        readings[values.map{$0.isEmpty ? "<ink>":$0}.joined(separator:"/"),default:0]+=1
        if values==["v","0","2"] {count("exactScriptReadings")}
        b.select(.eraser)
        try write(baseline)
        try await wait()
        try verify(1)
        try check(try p.snapshot().pixels==reference.pixels,"residual pixels after erasing")
        try persisted()
        samples.append(now-begin)
        cycles+=1
    }
    func run(_ duration:Double,scenario:String)async throws {
        try await seed()
        let singlePage=scenario != "paging"
        var reference:Gray?
        if singlePage {
            p.go(1);try await wait();try verify(1)
            reference=try p.snapshot()
        }
        let begin=now
        var lastReport=begin,lastRestart=begin
        active=true
        try Data(String(Date().timeIntervalSince1970).utf8).write(to:root.appendingPathComponent("editing"),options:.atomic)
        repeat {
            if let reference,scenario=="three-lifts" {try await separateLifts(reference:reference)}
            else if let reference {try await uninterruptedRound(reference:reference)}
            else {try await round()}
            if !singlePage && (now-lastRestart>=30 || cycles==3) {
                try await reopen()
                lastRestart=now
            }
            if now-lastReport>=20 || cycles==1 {
                print("Elapsed",Int(now-begin),"cycles",cycles,"page audits",counts["pageAudits"] ?? 0,"reopens",counts["boardReopens"] ?? 0)
                fflush(stdout)
                lastReport=now
            }
        } while now-begin<duration
        let elapsed=now-begin
        active=false
        try Data().write(to:root.appendingPathComponent("finished"))
        if scenario=="single-page" {
            try check((counts["checkingCancellations"] ?? 0)>0,"no in-flight cancellations observed")
        }
        try await reopen()
        for i in originals.indices {
            p.go(i);try await wait();try verify(i);try persisted()
        }
        let sorted=samples.sorted()
        let output:[String:Any]=["elapsedSeconds":elapsed,"cycles":cycles,"counts":counts,"finalPageAudits":originals.count,
            "singlePageReadings":readings,
            "fixtureStrokes":originals.map{$0.ink.strokes.count},"fixtureLocks":originals.map{$0.locked.count},
            "manualPauseSeconds":b.effectiveDelay,"rapidLiftIntervalSeconds":0.055,
            "cycleP50Seconds":sorted[sorted.count/2],"cycleP95Seconds":sorted[Int(Double(sorted.count)*0.95)]]
        try JSONSerialization.data(withJSONObject:output).write(to:root.appendingPathComponent("result.json"))
    }
}
}

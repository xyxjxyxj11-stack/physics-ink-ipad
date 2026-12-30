// Appended to the disposable Paper.swift only by tests/auto-bilingual.zsh.
final class EditPreferences {
    static let shared=EditPreferences()
    var values:[String:Any]=["checkedBuild":"edit"]
    func set(_ value:Any,forKey key:String) {values[key]=value}
    func register(defaults:[String:Any]) {values.merge(defaults){a,_ in a}}
    func double(forKey key:String)->Double {values[key] as? Double ?? 0}
    func string(forKey key:String)->String? {values[key] as? String}
    func bool(forKey key:String)->Bool {values[key] as? Bool ?? false}
}
@main struct AutoBilingual {
    @MainActor static func main() async {
        do {
            guard let folder=ProcessInfo.processInfo.environment["EDIT_PROBE_ROOT"],
                  try Assets.userFolder().path==folder+"/PhysicsInk" else {throw InkError.problem("Not isolated")}
            let b=BoardSession()
            b.adaptive=false;b.delay=0.20;b.cellMode = .english
            b.connect()
            // This suite verifies cell-level locks. Free paper is covered
            // separately by tests/free-writing.zsh.
            b.paper.configureGrid(enabled:true)
            try await b.paper.verify(b)
            exit(0)
        } catch {print("FAIL",error.localizedDescription);exit(1)}
    }
}
extension Paper {
    fileprivate func verify(_ b:BoardSession) async throws {
        func wait() async throws {
            if b.pending {await b.testWait()}
            if b.pending || b.errorMessage != nil {throw InkError.problem(b.errorMessage ?? "Pending")}
        }
        func write(_ strokes:[PKStroke]) async throws {
            canvasViewDidBeginUsingTool(canvas)
            canvas.drawing=PKDrawing(strokes:strokes)
            canvasViewDrawingDidChange(canvas)
            canvasViewDidEndUsingTool(canvas)
            try await wait()
        }
        func check(_ result:Bool,_ reason:String) throws {
            if !result {throw InkError.problem(reason+" → "+b.page.plain)}
        }
        func pen(_ col:Int,_ path:[(Int,Int)],_ t:Int)->PKStroke {
            var pts=[PKStrokePoint]()
            for i in 1..<path.count {
                let a=path[i-1],c=path[i]
                for n in 0...18 {
                    let loc=CGPoint(x:CGFloat(col*52+a.0)+CGFloat((c.0-a.0)*n)/18,y:CGFloat(104+a.1)+CGFloat((c.1-a.1)*n)/18)
                    pts.append(PKStrokePoint(location:loc,timeOffset:Double(pts.count)/120,size:CGSize(width:2.5,height:2.5),opacity:1,force:1,azimuth:0,altitude:.pi/2))
                }
            }
            let p=PKStrokePath(controlPoints:pts,creationDate:Date(timeIntervalSinceReferenceDate:Double(t)+47210000))
            return PKStroke(ink:PKInk(.pen,color:InkSwatch.writing[1].color),path:p,randomSeed:UInt32(t+1192))
        }
        let h=[pen(2,[(11,8),(10,43)],1),pen(2,[(39,8),(38,43)],2),pen(2,[(11,25),(39,25)],3)]
        let e=[pen(3,[(39,9),(11,9),(10,42),(39,42)],4),pen(3,[(11,25),(34,25)],5)]
        let a=[pen(4,[(10,42),(25,8),(39,42)],6),pen(4,[(15,30),(34,30)],7)]
        let t=[pen(5,[(9,9),(43,8)],8),pen(5,[(25,9),(25,43)],9)]

        let groups=[h,e,a,t]
        for mode:CellMode in [.auto,.english] {
            for vertical in [false,true] {
                let runs=groups.enumerated().map { i,strokes in
                    strokes.map { original -> PKStroke in
                        var stroke=original
                        if vertical {stroke.transform=CGAffineTransform(translationX:CGFloat(-52*i),y:CGFloat(52*i))}
                        return stroke
                    }
                }
                for pauses in [false,true] {
                    addPage()
                    b.cellMode=mode
                    try check(b.englishEnabled && b.chineseEnabled==(mode == .auto) && !b.formulaEnabled,"tool selection")
                    var all=[PKStroke](),locks=[Fragment]()
                    let label="\(mode.rawValue) \(vertical ? "column":"row") \(pauses ? "separate lifts":"one lift")"
                    for batch in pauses ? runs:[runs.flatMap{$0}] {
                        all+=batch
                        try await write(all)
                        let values=b.page.parts
                        try check(locks.allSatisfy{values.contains($0)},label+" previous letters moved")
                        let n=pauses ? locks.count+1:4
                        let prefix=String("HEAT".prefix(n))
                        try check(values.map(\.value).joined()==prefix && values.count==n,label+" letters")
                        try check(b.page.plain==prefix.map(String.init).joined(separator:vertical ? "\n":""),label+" transcription")
                        for (i,f) in values.enumerated() {
                            let at=CellAddress(row:vertical ? 2+i:2,col:vertical ? 2:2+i)
                            let rect=recognitionGrid.frame(at,slot:.whole)
                            let visual=b.visualFrame(f)
                            try check(f.kind == .text && f.cell==CellMark(at:at,slot:.whole) &&
                                      f.frame==rect && !f.source.isEmpty && f.latex.isEmpty,label+" body cell")
                            try check(abs((visual.midX-rect.midX)*size.width)<0.01 &&
                                      abs((visual.midY-rect.midY)*size.height)<0.01,label+" visual position")
                        }
                        locks=values
                    }
                    if mode == .auto && pauses {
                        var edited=locks[1]
                        edited.text="B"
                        edited.note=""
                        b.correct(edited)
                        try await wait()
                        try check(b.page.parts.contains(edited) && locks.filter{$0.id != edited.id}.allSatisfy{b.page.parts.contains($0)},
                                  label+" correction affected neighbours")
                    }
                    print("PASS",label)
                }
            }
        }
        // Same full-sized letters, displaced slightly left in the same
        // 52-point cells, must use the same layout as the joined word.
        for vertical in [false,true] {
            addPage()
            b.cellMode = .auto
            var strokes=[PKStroke]()
            for (i,batch) in groups.enumerated() {
                strokes+=batch.map { source -> PKStroke in
                    var stroke=source
                    stroke.transform=CGAffineTransform(translationX:CGFloat(-5-(vertical ? 52*i:0)),
                                                        y:CGFloat(vertical ? 52*i:0))
                    return stroke
                }
                try await write(strokes)
                try check(b.page.parts.map(\.value).joined()==String("HEAT".prefix(i+1)) &&
                          b.page.parts.allSatisfy{$0.kind == .text && $0.cell?.slot == .whole},
                          "off-centre letters \(i+1), vertical \(vertical)")
            }
            let before=b.page.parts.map(\.frame)
            addPage()
            try await write(strokes)
            try check(b.page.parts.map(\.frame)==before && b.page.parts.map(\.value).joined()=="HEAT",
                      "off-centre word changed layout")
            print("PASS off-centre word in separate and joined lifts, vertical",vertical)

            let earth=[pen(2,[(9,19),(40,19)],103),pen(2,[(24,8),(24,42)],104),pen(2,[(6,42),(45,42)],105)]
            let ten=[pen(3,[(7,24),(43,24)],101),pen(3,[(25,8),(25,44)],102)].map { source -> PKStroke in
                var stroke=source
                if vertical {stroke.transform=CGAffineTransform(translationX:-52,y:52)}
                return stroke
            }
            for paused in [false,true] {
                addPage()
                b.cellMode = .chinese
                try await write(earth)
                guard var saved=b.page.parts.first,saved.text=="土" else {throw InkError.problem("Initial Han")}
                if paused {
                    saved.text="第"
                    saved.note=""
                    b.correct(saved)
                    try await wait()
                }
                b.cellMode = .auto
                try await wait()
                let fixed=b.page.parts
                if paused {
                    try await write(earth+[ten[0]])
                    try check(b.page.parts.filter{$0.kind != .ink}==fixed &&
                              b.page.parts.filter{$0.kind == .ink}.count==1 &&
                              LockedInk.load(pageID:pageID).current.count==1,
                              "early lock on the high bar of 十")
                }
                try await write(earth+ten)
                try check(b.page.parts.count==2 && b.page.parts.first==fixed.first &&
                          b.page.parts.last?.text=="十" && overlayInk.strokes.isEmpty,
                          "ten after a fixed Han cell")
                print("PASS locked Han before ten, vertical",vertical,"pause",paused)
            }
        }
        for mixed in [true,false] {
            addPage()
            b.cellMode = .physics
            if mixed {b.cellMode = .auto;b.toggle(.formula)}
            try check(b.formulaEnabled && b.mixedScripts==mixed,"formula switch")
            try await write(h+e+a+t)
            try check(b.page.parts.count==4 && b.page.parts.allSatisfy{$0.kind == .formula && $0.cell?.slot == .base},
                      "formula selection")
            print("PASS",mixed ? "mixed":"physics",b.page.plain)
        }
        // Undo restores the old crossbar alongside a newer, unrelated stroke.
        // Only the original letter may occupy the cell until erased again.
        for corrected in [true,false] {
            addPage()
            b.cellMode = .auto
            b.select(.writing)
            try await write(h+e+a+t)
            let word=corrected ? "QEAT":"HEAT"
            let label="same-cell undo "+word
            try check(b.page.parts.count==4 && b.page.plain=="HEAT",label+" initial word")
            var expected=b.page.parts
            if corrected {
                expected[0].text="Q"
                expected[0].note=""
                b.correct(expected[0])
                try await wait()
            }
            let rest=e+a+t
            let crossbar=[h[2]]+rest
            let refill=pen(2,[(12,10),(10,40)],506)
            let source=InkSource(refill)
            func verifyCell(_ stage:String,restored:Bool) throws {
                let live=b.page.parts
                let disk=LockedInk.load(pageID:pageID).current
                let first=disk.filter{$0.fragment.cell?.at==expected[0].cell?.at}
                let message=label+" "+stage+" disk="+disk.map{$0.fragment.value}.joined()
                try check(live.count==4 && live.dropFirst().elementsEqual(expected.dropFirst()) &&
                          disk.count==4 && first.count==1 && disk.allSatisfy{live.contains($0.fragment)},
                          message+" duplicate or displaced letter")
                if restored {
                    try check(live==expected && b.page.plain==word && first[0].paths==Set(h.map{InkSource($0)}) &&
                              overlayInk.strokes.map{InkSource($0)}==[source],message+" original or overlay")
                } else {
                    try check(live[0].value=="1" && live[0].id != expected[0].id && first[0].paths==[source] &&
                              overlayInk.strokes.isEmpty,message+" refill ownership")
                }
            }
            b.select(.eraser)
            try await write(crossbar)
            try check(b.page.parts==expected,label+" partial erasure")
            b.select(.writing)
            try await write(crossbar+[refill])
            try verifyCell("refill",restored:true)
            b.select(.eraser)
            try await write(rest+[refill])
            try verifyCell("erase",restored:false)
            undo();try await wait()
            try verifyCell("undo",restored:true)
            redo();try await wait()
            try verifyCell("redo",restored:false)
            undo();try await wait()
            try verifyCell("second undo",restored:true)
            b.select(.writing)
            let old=index
            save();addPage()
            try check(index != old,label+" leave page")
            go(old);try await wait()
            try verifyCell("reopen",restored:true)
            print("PASS",label)
        }
    }
}

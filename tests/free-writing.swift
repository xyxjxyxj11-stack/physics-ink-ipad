// Appended to a disposable Paper.swift. No saved settings or drawings are used.
final class EditPreferences {
    static let shared=EditPreferences()
    var values:[String:Any]=["checkedBuild":"edit"]
    func set(_ value:Any,forKey key:String) {values[key]=value}
    func register(defaults:[String:Any]) {values.merge(defaults){a,_ in a}}
    func double(forKey key:String)->Double {values[key] as? Double ?? 0}
    func string(forKey key:String)->String? {values[key] as? String}
    func bool(forKey key:String)->Bool {values[key] as? Bool ?? false}
}

@main struct FreeWritingProbe {
    @MainActor static func main() async {
        do {
            guard let root=ProcessInfo.processInfo.environment["EDIT_PROBE_ROOT"],
                  try Assets.userFolder().path==root+"/PhysicsInk" else {throw InkError.problem("Isolation required")}
            let b=BoardSession()
            b.adaptive=false;b.delay=0.20;b.connect()
            try await b.paper.freeWriting(b)
        } catch {print("FAIL",error.localizedDescription);exit(1)}
    }
}
extension Paper {
    fileprivate func freeWriting(_ b:BoardSession) async throws {
        var failures=[String]()
        func check(_ ok:Bool,_ label:String) {
            print(ok ? "PASS":"FAIL",label);fflush(stdout)
            if !ok {failures.append(label)}
        }
        func wait(_ board:BoardSession) async throws {
            if board.pending {await board.testWait()}
            if board.pending || board.errorMessage != nil {throw InkError.problem(board.errorMessage ?? "Pending")}
        }
        func plain(_ p:Paper)->Bool { !p.usesGrid && !p.hasLocalBands && p.scroll.guides.isHidden && p.bands.isEmpty }
        func send(_ input:[PKStroke]) {
            canvasViewDidBeginUsingTool(canvas)
            canvas.drawing=PKDrawing(strokes:input)
            canvasViewDrawingDidChange(canvas)
            canvasViewDidEndUsingTool(canvas)
        }
        func sameInk(_ a:[PKStroke],_ c:[PKStroke])->Bool {
            guard a.count==c.count else {return false}
            for (s,t) in zip(a,c) {
                if InkSource(s) != InkSource(t) || s.transform != t.transform || s.path.count != t.path.count ||
                   s.ink.inkType != t.ink.inkType || (s.mask==nil) != (t.mask==nil) {return false}
                for i in 0..<s.path.count {
                    let u=s.path[i],v=t.path[i]
                    if abs(u.location.x-v.location.x)>0.003 || abs(u.location.y-v.location.y)>0.003 ||
                        abs(u.size.width-v.size.width)>0.003 || abs(u.size.height-v.size.height)>0.003 {return false}
                }
            }
            return true
        }
        func unchanged(_ old:[Fragment],_ actual:[Fragment])->Bool {
            old.allSatisfy{x in actual.filter{$0==x}.count==1}
        }
        func sequence(_ items:[Fragment])->[String] {items.map{$0.value+"@"+String($0.id.uuidString.prefix(6))}}
        func disk(_ p:Paper)->[Fragment] {LockedInk.load(pageID:p.pageID).current.map(\.fragment)}
        func points(_ r:CGRect)->CGRect {r.applying(.init(scaleX:size.width,y:size.height))}
        func inkLayer(_ p:Paper) throws -> Gray {
            let format=UIGraphicsImageRendererFormat();format.scale=2;format.opaque=true
            let img=UIGraphicsImageRenderer(size:p.size,format:format).image{ctx in
                UIColor.white.setFill();ctx.fill(CGRect(origin:.zero,size:p.size))
                p.scroll.typeset.layer.render(in:ctx.cgContext)
            }
            return try Gray(image:img.cgImage!,maxSide:2600)
        }
        func box(_ region:CGRect,_ image:Gray)->Box {
            let normalized=region.applying(.init(scaleX:1/size.width,y:1/size.height))
            return LockedInk.pixelBox(normalized,in:image)
        }
        func extent(_ image:Gray,_ region:CGRect)->CGRect {
            guard let v=image.inkBox(box(region,image),below:185) else {return .zero}
            return v.rect.applying(.init(scaleX:size.width/CGFloat(image.width),y:size.height/CGFloat(image.height)))
        }
        func description(_ r:CGRect)->String {String(format:"(%.2f,%.2f %.2fx%.2f)",r.minX,r.minY,r.width,r.height)}
        func close(_ a:CGRect,_ c:CGRect,_ margin:CGFloat)->Bool {
            abs(a.minX-c.minX)<=margin && abs(a.minY-c.minY)<=margin &&
                abs(a.maxX-c.maxX)<=margin && abs(a.maxY-c.maxY)<=margin
        }
        // Explicit pen coordinates, independent of every page grid or system typeface.
        let args=CommandLine.arguments
        guard args.count==4,["H","V"].contains(args[1]),let spacing=Double(args[3]) else {
            throw InkError.problem("Expected H or V, a fixture word and the pen spacing")
        }
        let vertical=args[1]=="V",word=args[2],math=word=="F=ma"
        let pitch=CGFloat(spacing)
        let glyphs:[Character:[[(Int,Int)]]]=[
            "H":[[(11,8),(10,43)],[(39,8),(38,43)],[(11,25),(39,25)]],
            "E":[[(39,9),(11,9),(10,42),(39,42)],[(11,25),(34,25)]],
            "A":[[(10,42),(25,8),(39,42)],[(15,30),(34,30)]],
            "T":[[(9,9),(43,8)],[(25,9),(25,43)]],
            "物":[[(10,8),(6,19)],[(9,15),(22,15)],[(15,5),(15,45)],[(4,31),(23,24)],
                 [(29,5),(26,13),(21,21)],[(27,13),(45,13),(43,30),(40,41),(37,44),(31,41)],
                 [(32,14),(29,23),(23,30)],[(39,14),(36,26),(31,35),(21,43)]],
            "理":[[(5,10),(19,10)],[(6,22),(18,22)],[(12,10),(12,34)],[(4,37),(20,31)],
                 [(23,7),(23,28)],[(24,7),(43,7),(43,27)],[(24,16),(43,16)],[(24,25),(43,25)],
                 [(33,8),(33,42)],[(22,33),(44,33)],[(19,43),(47,43)]],
            "学":[[(11,7),(15,12)],[(23,5),(26,11)],[(39,5),(34,12)],[(6,14),(5,22)],
                 [(7,15),(44,15),(42,22)],[(15,22),(34,22),(25,30)],
                 [(24,28),(27,34),(26,41),(23,45),(17,42)],[(5,33),(45,33)]],
            "力":[[(6,18),(40,17),(39,28),(36,39),(32,44),(24,40)],[(25,6),(22,19),(20,29),(15,37),(6,44)]],
            "土":[[(9,19),(40,19)],[(24,8),(24,42)],[(6,42),(45,42)]],
            "工":[[(9,10),(41,10)],[(25,10),(25,42)],[(6,42),(45,42)]],
            "木":[[(7,20),(42,20)],[(25,7),(25,45)],[(24,20),(18,30),(6,42)],[(26,20),(35,33),(46,40)]],
        ]
        guard math || word.allSatisfy({glyphs[$0] != nil}) else {throw InkError.problem("Unknown pen fixture")}
        var serial=0
        func group(_ x:CGFloat,_ y:CGFloat,_ k:CGFloat,across:Bool=false,
                   sample:String?=nil,upright:Bool?=nil,gap:CGFloat?=nil,tone:UIColor = .black)->[PKStroke] {
            let column=upright ?? (vertical && !across)
            let run=sample ?? word
            var ink=[PKStroke]()
            func line(_ ox:CGFloat,_ oy:CGFloat,_ path:[(Int,Int)]) {
                var samples=[PKStrokePoint]()
                for i in 1..<path.count {
                    let a=path[i-1],c=path[i]
                    for j in (i==1 ? 0:1)...18 {
                        let u=CGFloat(a.0)+CGFloat((c.0-a.0)*j)/18
                        let v=CGFloat(a.1)+CGFloat((c.1-a.1)*j)/18
                        let p=CGPoint(x:x+(ox+u)*k,y:y+(oy+v)*k)
                        let w=2.65*k
                        samples.append(PKStrokePoint(location:p,timeOffset:Double(samples.count)/180,
                            size:CGSize(width:w,height:w),opacity:1,force:0.92,azimuth:0.5,altitude:1.28))
                    }
                }
                serial+=1
                let path=PKStrokePath(controlPoints:samples,creationDate:Date(timeIntervalSinceReferenceDate:72100+Double(serial)))
                ink.append(PKStroke(ink:PKInk(.pen,color:tone),path:path,randomSeed:UInt32(1300+serial)))
            }
            if run=="F=ma" {
                line(0,0,[(3,1),(0,39)]);line(0,0,[(0,2),(30,0)]);line(0,0,[(2,19),(23,18)])
                line(45,9,[(0,10),(26,9)]);line(45,9,[(0,20),(27,21)])
                line(90,10,[(3,1),(1,28),(3,11),(8,3),(14,1),(18,6),(18,28),(19,9),(23,5),(29,2),(34,5),(35,26),(38,27)])
                line(137,10,[(18,6),(12,3),(7,6),(3,14),(2,22),(5,27),(11,26),(16,20),(20,12),(21,1),(20,16),(22,26),(27,25)])
            } else {
                for (i,ch) in run.enumerated() {
                    let shift=CGFloat(i)*(gap ?? (across ? 39:pitch))
                    for path in glyphs[ch]! {line(column ? 0:shift,column ? shift:0,path)}
                }
            }
            return ink
        }
        // Export only directly recognized handwriting, before any correction.
        if let folder=ProcessInfo.processInfo.environment["FREE_INK_PROOF"] {
            try await wait(b)
            guard plain(self),!hasInk,b.cellMode == .auto else {throw InkError.problem("Expected empty free paper")}
            let samples:[(String,Bool,CGFloat,CGFloat,CGFloat,CGFloat,Int)]=[
                ("HEAT",false,114,100,1.85,39,1),
                ("HEAT",false,91,213,4.25,39,0),
                ("F=ma",false,134,535,3.86,40,1),
                ("物理学",true,879,95,4.10,51,2)
            ]
            var original=[PKStroke]()
            for (value,column,x,y,k,spacing,swatch) in samples {
                let prior=b.page.parts
                let input=group(x,y,k,sample:value,upright:column,gap:spacing,tone:InkSwatch.writing[swatch].color)
                for pen in input {original.append(pen);send(original)}
                try await wait(b)
                let fresh=b.page.parts.filter{item in !prior.contains(where:{$0.id==item.id})}
                print("PROOF",value,fresh.map(\.value),fresh.map{$0.kind.rawValue},fresh.map{description(points(b.visualFrame($0)))})
                fflush(stdout)
                guard fresh.map(\.value).joined()==value,unchanged(prior,b.page.parts),
                      fresh.allSatisfy({$0.kind == (value=="F=ma" ? .formula:.text) && $0.cell==nil && $0.inColumn==column}),
                      !b.page.incompleteTranscription,unchanged(b.page.parts,disk(self)),plain(self) else {
                    throw InkError.problem("Unverified handwriting: "+value)
                }
            }
            b.raw=true
            guard !allInkReplaced else {throw InkError.problem("Original strokes cannot be dropped")}
            let raw=try exportPDF()
            b.raw=false
            let typeset=try exportPDF()
            guard allInkReplaced else {throw InkError.problem("Fully typeset PDF retained redundant ink")}
            let saved=printedPaths
            printedPaths?.remove(InkSource(drawing.strokes[0]))
            guard !allInkReplaced else {throw InkError.problem("Incomplete ownership cannot hide ink")}
            printedPaths=saved
            print("PDF",raw.count,typeset.count,"complete",allInkReplaced)
            guard sameInk(original,canvas.drawing.strokes),!scroll.typeset.isHidden,overlayInk.strokes.isEmpty else {
                throw InkError.problem("Incomplete or changed ink")
            }
            let root=URL(fileURLWithPath:folder,isDirectory:true)
            try raw.write(to:root.appendingPathComponent("original.pdf"),options:.atomic)
            try typeset.write(to:root.appendingPathComponent("typeset.pdf"),options:.atomic)
            print("PASS",original.count,"PencilKit strokes",b.page.plain.debugDescription)
            return
        }
        print("CASE",args[1],word,pitch)
        try await wait(b)
        check(plain(self) && b.cellMode == .auto,"clean launch uses automatic unruled paper")
        addPage();try await wait(b)
        check(plain(self) && !hasInk,"new page has no grid paths, formula bands or old strokes")
        let startID=pageID,idx=index
        // Same shape at two non-aligned origins, at more than double the pen scale.
        // Pause for recognition after each group and add the third next to the first.
        let small=group(83.25,91.75,0.81)
        let large=group(407.4,251.15,1.72)
        let edge=small.reduce(CGRect.null){$0.union($1.renderBounds)}
        let adjacent=group(vertical ? 83.25:edge.maxX+8,vertical ? edge.maxY+8:91.75,0.81)
        func append(_ input:[PKStroke],_ stage:String,across:Bool=false)async throws -> (raw:CGRect,shown:CGRect,region:CGRect) {
            let column=vertical && !across
            let old=b.page.parts,prior=canvas.drawing.strokes
            var strokes=prior
            for stroke in input {strokes.append(stroke);send(strokes)}
            try await wait(b)
            let fresh=b.page.parts.filter{f in !old.contains(where:{$0.id==f.id})}
            let ids=fresh.map{$0.id.uuidString.prefix(8)}
            let ordered=fresh.sorted{column ? $0.frame.midY<$1.frame.midY : $0.frame.midX<$1.frame.midX}
            let read=ordered.map(\.value).joined().tight
            let area=input.reduce(CGRect.null){$0.union($1.renderBounds)}.insetBy(dx:-3,dy:-3)
            let source=try snapshot(),layer=try inkLayer(self)
            let raw=extent(source,area),shown=extent(layer,area)
            let projected=fresh.reduce(CGRect.null){$0.union(points(b.visualFrame($1)))}
            print("OBS",stage,"read",read,"kinds",fresh.map{$0.kind.rawValue},"ids",ids,"raw",description(raw),"target",description(projected),"shown",description(shown))
            print("ORDER",stage,sequence(b.page.parts),"plain",b.page.plain.debugDescription)
            for f in ordered {
                let frame=points(f.originalFrame),display=points(b.visualFrame(f))
                let glyph=extent(layer,frame.insetBy(dx:-1.5,dy:-1.5))
                print("ITEM",stage,f.value,f.kind.rawValue,"source",description(frame),"frame",description(display),"visible",description(glyph))
            }
            check(plain(self) && b.page.parts.allSatisfy{$0.cell==nil},stage+" no implicit grid assignment")
            check(!fresh.isEmpty && fresh.allSatisfy{$0.kind == (math ? .formula:.text)},stage+" recognized and printed as expected kind")
            check(read==word,stage+" expected reading in handwriting order")
            if column {
                check(fresh.map(\.value).joined()==word && InkPage.transcription(fresh)==word,
                      stage+" copied column follows top to bottom without gaps inside words")
                check(fresh.allSatisfy{$0.columnID != nil && $0.columnWord != nil} &&
                      Set(fresh.map(\.columnID)).count==1 && Set(fresh.map(\.columnWord)).count==1,
                      stage+" column and word identities survive the split")
                if old.isEmpty {check(b.page.plain==word,stage+" first complete column copies as one word")}
            } else {
                check(fresh.allSatisfy{!$0.inColumn},stage+" horizontal ink remains outside neighbouring columns")
            }
            check(!raw.isEmpty && close(projected,raw,2),stage+" target follows pen extents to two points")
            // Measure the separately rendered type layer. A correct model frame alone
            // cannot detect a shrunken glyph or a fallback to unconverted handwriting.
            let ratioX=shown.width/max(raw.width,1),ratioY=shown.height/max(raw.height,1)
            check((0.90...1.10).contains(ratioX) && (0.90...1.10).contains(ratioY) &&
                  abs(raw.midX-shown.midX)<2 && abs(raw.midY-shown.midY)<2,stage+" visible type stays at original size and center")
            if column {
                check(fresh.count==word.count && ordered.allSatisfy{abs(points($0.frame).midX-raw.midX)<raw.width/4},
                      stage+" upright column has independent positions")
            }
            check(unchanged(old,b.page.parts) && unchanged(b.page.parts,disk(self)),stage+" previous characters and on-disk identities")
            check(sameInk(canvas.drawing.strokes,strokes),stage+" original PencilKit samples")
            return (raw,shown,area)
        }
        let a=try await append(small,"small")
        if var edited=b.page.parts.filter({$0.kind == .text}).min(by:{vertical ? $0.frame.midY<$1.frame.midY : $0.frame.midX<$1.frame.midX}) {
            edited.text=edited.text.count==1 ? (edited.text.hasHan ? "日":"B"):"TEAM";edited.note=""
            if vertical {
                var replacement=edited
                replacement.id=UUID();replacement.columnID=UUID();replacement.columnWord=UUID()
                replacement.text="?"
                let refreshed=Corrections(values:[edited]).apply(to:InkPage(rows:[[replacement]]))
                let replay=refreshed.parts.first
                check(replay?.value==edited.value && replay?.columnID==replacement.columnID &&
                      replay?.columnWord==replacement.columnWord && replay?.id==replacement.id,
                      "manual correction follows the current column after re-recognition")
            }
            b.correct(edited);try await wait(b)
            check(b.page.parts.contains(edited) && disk(self).contains(edited),"manual correction keeps original identity and frame")
        }
        let first=b.page.parts,firstInk=try inkLayer(self)
        let firstCrop=firstInk.crop(box(a.region,firstInk)).pixels
        let big=try await append(large,"large")
        let ratio=big.shown.height/max(a.shown.height,1)
        check(abs(ratio-big.raw.height/max(a.raw.height,1))<0.16,"different writing heights produce proportional print")
        _=try await append(adjacent,"adjacent")
        if vertical && word=="HEAT" {
            let beside=group(edge.maxX+9,91.75,0.81,across:true)
            _=try await append(beside,"beside column",across:true)
        }
        if vertical {
            let rows=b.page.rows.filter{$0.first?.inColumn==true}
            let copied=rows.map{InkPage.transcription($0)}
            let corrected=word.hasHan ? "日木工":"BEAT"
            check(rows.count==3 && copied.sorted()==[corrected,word,word].sorted(),
                  "three complete columns stay independent of adjacent handwriting")
            check(rows.allSatisfy{row in row.map{$0.frame.midY}==row.map{$0.frame.midY}.sorted()},
                  "all columns remain in top-to-bottom reading order")
        }
        let full=canvas.drawing.strokes,locked=b.page.parts,plainBefore=b.page.plain
        let before=try inkLayer(self)
        check(before.crop(box(a.region,before)).pixels==firstCrop && unchanged(first,locked),"adjacent input preserves corrected pixels, source, and frame")
        b.select(.eraser);send(Array(full.dropFirst()));try await wait(b);b.select(.writing)
        let cut=try inkLayer(self)
        print("ORDER partial",sequence(b.page.parts),"plain",b.page.plain.debugDescription)
        check(sameInk(canvas.drawing.strokes,Array(full.dropFirst())),"partial erasure removes just one physical stroke")
        check(b.page.parts.count==locked.count && Set(b.page.parts.map(\.id))==Set(locked.map(\.id)),"partial erasure preserves identities")
        check(unchanged(locked,b.page.parts),"partial erasure preserves source, correction, position and size")
        check(disk(self).count==locked.count && unchanged(locked,disk(self)),"partial erasure preserves saved records")
        check(b.page.parts.map(\.id)==locked.map(\.id),"partial erasure preserves fragment sequence")
        check(b.page.plain==plainBefore,"partial erasure preserves transcribed reading order")
        if cut.pixels != before.pixels {
            let count=zip(cut.pixels,before.pixels).filter{abs(Int($0)-Int($1))>5}.count
            print("DELTA partial",count,"pixels exceed five gray levels")
        }
        check(cut.pixels==before.pixels,"partial erasure preserves actual type pixels")
        undo();try await wait(b)
        check(unchanged(locked,b.page.parts) && sameInk(canvas.drawing.strokes,full),"undo restores every raw path")
        redo();try await wait(b)
        check(unchanged(locked,b.page.parts) && canvas.drawing.strokes.count==full.count-1,"redo keeps the locked text")
        undo();try await wait(b)
        let others=locked.filter{u in !first.contains(where:{$0.id==u.id})}
        b.select(.eraser);send(Array(full.dropFirst(small.count)));try await wait(b);b.select(.writing)
        check(b.page.parts.count==others.count && unchanged(others,b.page.parts),"complete erasure removes only the first group")
        undo();try await wait(b)
        check(unchanged(locked,b.page.parts) && sameInk(canvas.drawing.strokes,full),"undo full erasure restores corrected text")
        save();addPage();try await wait(b)
        check(plain(self) && !hasInk,"next blank remains unruled")
        go(idx);try await wait(b)
        check(plain(self) && unchanged(locked,b.page.parts) && sameInk(canvas.drawing.strokes,full),"return preserves all identities and paths")
        save();b.interrupt()
        let cold=BoardSession();cold.connect();try await wait(cold)
        let restored=try inkLayer(cold.paper)
        check(plain(cold.paper) && cold.paper.pageID==startID && cold.page.parts.count==locked.count &&
              unchanged(locked,cold.page.parts) && unchanged(locked,disk(cold.paper)),"reopen retains positions, sizes, IDs and corrections")
        check(sameInk(cold.paper.canvas.drawing.strokes,full),"reopen retains original native paths")
        print("ORDER reopen",sequence(cold.page.parts),"plain",cold.page.plain.debugDescription)
        check(cold.page.plain==plainBefore,"reopen preserves transcription")
        check(restored.pixels==before.pixels,"reopen renders the same glyph pixels")
        cold.interrupt()
        print("SUMMARY",args[1],word,"failures",failures.count)
        if !failures.isEmpty {throw InkError.problem(failures.joined(separator:", "))}
    }
}

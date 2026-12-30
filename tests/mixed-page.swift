// Local synthetic ink only. Run zsh tests/mixed-page.zsh.
import Foundation
import CoreGraphics
import CoreText

private let origin=CellAddress(row:2,col:4)
private let dx=FormulaBand(start:origin,kind:.differential)
private let integral=FormulaBand(start:origin,kind:.integralSign)

private struct Paper {
    var ink:Gray
    let grid:CellGrid
    init(_ bands:[FormulaBand]=[dx],size:CGSize=CGSize(width:960,height:640),step:CGFloat=80,scale:CGFloat=1) {
        ink=Gray(Int(size.width*scale),Int(size.height*scale))
        grid=CellGrid(size:size,step:step,bands:bands)
    }
    mutating func glyph(_ text:String,x:Int,y:Int,w:Int,h:Int,face:String="HelveticaNeue") throws {
        let font=GreekFixtures.font(face)
        let path=CGMutablePath()
        var start:CGFloat=0
        for ch in text {
            guard let shape=GreekFixtures.path(ch,font) else {throw InkError.problem("Missing "+String(ch))}
            let r=shape.boundingBoxOfPath
            path.addPath(shape,transform:.init(translationX:start-r.minX,y:0))
            start+=r.width+6
        }
        let image=try GreekFixtures.raster(path,cap:156)
        let cut=image.crop(image.inkBox()!)
        let scale=min(Double(w)/Double(cut.width),Double(h)/Double(cut.height))
        let g=try cut.resized(max(1,Int(Double(cut.width)*scale)),max(1,Int(Double(cut.height)*scale)))
        let left=x-g.width/2,top=y-g.height/2
        precondition(left>=0 && top>=0 && left+g.width<=ink.width && top+g.height<=ink.height)
        for j in 0..<g.height {for i in 0..<g.width {
            let index=(top+j)*ink.width+left+i
            ink.pixels[index]=min(ink.pixels[index],g.pixels[j*g.width+i])
        }}
    }
    mutating func han(_ word:String,x:Int,y:Int,size:Int=48,vertical:Bool=false) throws {
        for (n,ch) in word.enumerated() {
            let d=n*(size+7)
            try glyph(String(ch),x:x+(vertical ? 0:d),y:y+(vertical ? d:0),
                      w:size,h:size,face:"PingFangSC-Regular")
        }
    }
    mutating func column(_ text:String,size:Int=44) throws {
        for (i,ch) in text.enumerated() {
            try glyph(String(ch),x:108,y:48+i*(size+6),w:size,h:size,
                      face:String(ch).hasHan ? "PingFangSC-Regular":"HelveticaNeue")
        }
    }
    mutating func write(_ text:String,_ at:CellAddress=origin,_ slot:CellSlot = .base) throws {
        let area=grid.frame(at,slot:slot).applying(.init(scaleX:CGFloat(ink.width),y:CGFloat(ink.height)))
        try glyph(text,x:Int(area.midX),y:Int(area.midY),w:Int(area.width*0.84),h:Int(area.height*0.8))
    }
    mutating func stroke(_ x:Int,_ y:Int,_ dx:Int,_ dy:Int,_ n:Int,value:UInt8=0) {
        for k in 0..<n {ink.pixels[(y+k*dy)*ink.width+x+k*dx]=value}
    }
    func read(_ engine:PageEngine,_ fixed:Set<CellMark>=[],mode:CellMode = .auto,assist:Bool=true) async throws ->InkPage {
        try await engine.parseMixed(ink,grid:grid,mode:mode,fixed:fixed,assist:assist)
    }
}
private extension InkPage {
    var all:[Fragment] {Array(rows.joined())}
    var fields:[Fragment] {all.filter{$0.cell != nil}}
    var free:[Fragment] {all.filter{$0.cell == nil}}
    func report(_ name:String) {
        let text=rows.map{$0.map{f in
            let r=f.frame
            let label=f.vertical==true ? "↓":(f.cell?.slot.rawValue ?? "→")
            let pos=[r.minX,r.minY,r.maxX,r.maxY].map{String(Int(($0*1000).rounded()))}.joined(separator:",")
            return label+f.value+"@"+pos
        }.joined(separator:" ")}.joined(separator:" / ")
        print(name,text,"skipped",outsideGrid ?? -1)
        fflush(stdout)
    }
}
private struct Checks {
    var passed=0,failed=0
    mutating func expect(_ value:Bool,_ name:String) {
        if value {passed+=1}
        else {failed+=1;print("FAIL",name);fflush(stdout)}
    }
}
@main struct MixedPageTest {
    static func main() async throws {
        var check=Checks()
        let engine=PageEngine(assets:URL(fileURLWithPath:"物理板书.swiftpm/Assets"))
        let second=CellAddress(row:2,col:5)
        var page=Paper()
        let blank=try await page.read(engine)
        check.expect(blank.empty && blank.outsideGrid==0 && !blank.truncated,"blank guide and blank paper")
        let cancelled=Task {
            withUnsafeCurrentTask{$0?.cancel()}
            return try await page.read(engine)
        }
        do {_=try await cancelled.value;check.expect(false,"cancellation")}
        catch is CancellationError {check.expect(true,"cancellation")}

        try page.han("加速度",x:85,y:200)
        try page.glyph("velocity",x:695,y:200,w:260,h:48)
        let old=try await engine.parse(page.ink)
        let noGuide=try await engine.parseMixed(page.ink,grid:Paper([]).grid,mode:.physics,fixed:[],assist:true)
        let empty=try await page.read(engine)
        empty.report("blank template between words")
        for (name,p) in [("absent",noGuide),("unwritten",empty)] {
            check.expect(p.plain==old.plain && p.free.map(\.frame)==old.free.map(\.frame),name+" guide preserves free text")
            check.expect(p.fields.isEmpty && p.truncated==old.truncated,name+" guide emits no cells")
        }
        check.expect(noGuide.outsideGrid==nil,"old page semantics")
        try page.write("d")
        try page.write("x",second)
        let both=try await page.read(engine,mode:.english,assist:false)
        both.report("same line")
        check.expect(both.rows.count==1 && both.all.map(\.value)==["加速度",#"\mathrm{d}"#,"x","velocity"],"same line ordering")
        check.expect(both.free.map(\.frame)==old.free.map(\.frame),"free frames")
        check.expect(both.fields.allSatisfy{f in
            let mark=f.cell!
            return f.frame==page.grid.frame(mark.at,slot:mark.slot) && f.role==page.grid.role(mark.at) &&
                   page.grid.rect(mark.at).contains(f.originalFrame)
        },"cell frames")
        check.expect(both.plain == #"加速度 $\mathrm{d}x$ velocity"#,"copy mixed line")
        let again=InkPage.mixed(both.rows,cells:both.fields,skipped:2,truncated:true)
        check.expect(again.rows==both.rows && again.outsideGrid==2 && again.truncated,"stable rebuild")
        let locked=try await page.read(engine,[CellMark(at:origin,slot:.base),CellMark(at:second,slot:.whole)])
        check.expect(locked.fields.isEmpty && locked.free.map(\.frame)==old.free.map(\.frame),"locked cells")

        var partial=Paper([integral])
        try partial.write("1",origin,.upper)
        try partial.han("积分",x:110,y:200)
        let one=try await partial.read(engine,[CellMark(at:origin,slot:.base),CellMark(at:origin,slot:.lower)])
        one.report("only new upper bound")
        check.expect(one.rows.count==1 && one.fields.map(\.cell)==[CellMark(at:origin,slot:.upper)],"locked base receives fresh upper")
        check.expect(one.fields.first?.latex=="1","new upper value")
        var redraw=Paper([integral])
        try redraw.write("S")
        let replaced=try await redraw.read(engine,[CellMark(at:origin,slot:.upper)])
        check.expect(replaced.fields.map(\.value)==[#"\int"#],"only erased base redrawn")
        let complete=InkPage.mixed([one.free],cells:one.fields+replaced.fields,skipped:0,truncated:false)
        check.expect(complete.plain == #"积分 $\int^{1}$"#,"erased lower stays absent")
        var lower=Paper([integral])
        try lower.write("0",origin,.lower)
        let zero=try await lower.read(engine,[CellMark(at:origin,slot:.base),CellMark(at:origin,slot:.upper)])
        let bounds=InkPage.mixed(complete.rows,cells:zero.fields,skipped:0,truncated:false)
        check.expect(bounds.fields.map(\.cell)==[.base,.lower,.upper].map{CellMark(at:origin,slot:$0)},
                     "independent correction preserves base, lower and upper")
        check.expect(bounds.plain == #"积分 $\int_{0}^{1}$"#,"copy limits in correct order")
        var correction=zero.fields
        if !correction.isEmpty {correction[0].latex="2"}
        let edited=InkPage.mixed(bounds.rows,cells:correction,skipped:0,truncated:false)
        check.expect(edited.fields.count==3 && edited.plain == #"积分 $\int_{2}^{1}$"#,"last correction wins once")

        // The synthetic rows are close enough that projecting a wide
        // horizontal strip through A and B can resemble a fraction.
        for (word,size) in [("AB",44),("HEAT",54),("FORCE",32),("MILE",44),("Time",44),("动能E",44),("物理A",54)] {
            var letters=Paper()
            try letters.column(word,size:size)
            try letters.write("d")
            try letters.write("x",second)
            let p=try await letters.read(engine)
            p.report("upright "+word)
            check.expect(p.free.count==1 && p.free.first?.value==word && p.free.first?.vertical==true,
                         "Latin and bilingual upright "+word)
            let split=p.free.flatMap{CharacterLayout.glyphs($0,on:letters.ink)}
            check.expect(split.map(\.value).joined()==word && split.count==word.count &&
                         split.enumerated().allSatisfy { i,part in
                             let expected=CGPoint(x:108,y:48+i*(size+6))
                             return part.frame.applying(.init(scaleX:960,y:640)).contains(expected)
                         },"one in-place correction target for each upright letter "+word)
        }
        for gap in [0,1,3,5,9] {
            for width in [40,50,60,78] {
                for touch in (gap==0 ? [true]:[true,false]) {
                    var ratio=Paper([])
                    try ratio.glyph("A",x:108,y:52,w:44,h:44)
                    let bar=ratio.ink.inkBox()!.b+gap
                    try ratio.glyph("B",x:108,y:bar+25+(touch ? 0:gap),w:44,h:44)
                    for y in bar...(bar+2) {ratio.stroke(108-width/2,y,1,0,width)}
                    let boundsOfRatio=ratio.ink.inkBox()!
                    let actualRatio=try await engine.parse(ratio.ink)
                    let part=actualRatio.free.first
                    let normalized=part?.latex.replacingRx(#"\\mathrm\{~?([A-Za-z])~?\}"#,"$1")
                    let ok=PageLayout.uprightLetterCount(ratio.ink,boundsOfRatio)==nil &&
                        actualRatio.free.count==1 && part?.vertical != true && part?.kind == .formula &&
                        normalized == #"\frac{A}{B}"#
                    if !ok {actualRatio.report("ruled A over B")}
                    check.expect(ok,"fraction gap \(gap) width \(width) touches denominator \(touch)")
                }
            }
        }
        var hanControl=Paper([])
        try hanControl.han("合",x:108,y:90,size:66)
        let hanResult=try await engine.parse(hanControl.ink)
        check.expect(hanResult.free.map(\.value)==["合"] && hanResult.free.first?.kind == .text,
                     "a real Han glyph with a crossbar remains text")

        var columns=Paper()
        try columns.han("动量守恒",x:155,y:88,size:55,vertical:true)
        let upright=try await engine.parse(columns.ink)
        try columns.write("d")
        try columns.write("x",second)
        let vertical=try await columns.read(engine)
        vertical.report("vertical")
        check.expect(vertical.rows.count==2 && vertical.free.map(\.value)==["动量守恒"] && vertical.free.first?.vertical==true,"preserve vertical label")
        check.expect(vertical.free.map(\.frame)==upright.free.map(\.frame),"vertical frame")
        check.expect(vertical.fields.count==2 && vertical.rows.allSatisfy{$0.allSatisfy{$0.cell==nil} || $0.allSatisfy{$0.cell != nil}},"no vertical flattening")
        var dual=Paper([integral])
        try dual.han("动量",x:220,y:200,size:60,vertical:true)
        try dual.han("守恒",x:515,y:200,size:60,vertical:true)
        try dual.write("S")
        let pair=try await dual.read(engine)
        pair.report("adjacent upright columns")
        check.expect(pair.rows.count==3 && pair.free.map(\.value)==["动量","守恒"] && pair.free.allSatisfy{$0.vertical==true},
                     "two upright labels and a narrow guide stay disjoint")

        var close=Paper([integral])
        try close.han("功率",x:210,y:200,size:64)
        try close.han("能量",x:439,y:200,size:64)
        try close.write("S")
        let tight=try await close.read(engine)
        tight.report("single narrow template")
        check.expect(tight.rows.count==1 && tight.all.map(\.value)==["功率",#"\int"#,"能量"],"tight flanking text")
        check.expect(tight.free.allSatisfy{!$0.frame.intersects(close.grid.rect(origin))},"no text through a guide")

        var numbers=Paper([integral])
        try numbers.glyph("32",x:260,y:200,w:114,h:64)
        try numbers.glyph("55",x:460,y:200,w:114,h:64)
        let unfilled=try await numbers.read(engine)
        check.expect(unfilled.rows.count==1 && unfilled.free.map(\.value)==["32","55"] && unfilled.fields.isEmpty,
                     "empty guide separates adjacent free numbers")
        try numbers.write("S")
        let flanks=try await numbers.read(engine)
        flanks.report("narrow numeric gap")
        check.expect(flanks.rows.count==1 && flanks.all.map(\.value)==["32",#"\int"#,"55"],"independent numeric flanks")
        check.expect(flanks.free.allSatisfy{!$0.frame.intersects(numbers.grid.rect(origin))},"no spanning numeric frame")
        try numbers.glyph("Force",x:360,y:75,w:220,h:45)
        let titled=try await numbers.read(engine)
        titled.report("header over gap")
        check.expect(titled.rows.count==2 && titled.all.map(\.value)==["Force","32",#"\int"#,"55"],"unrelated header not split")
        var stacked=Paper([integral])
        try stacked.han("速度",x:134,y:145,size:34)
        try stacked.han("功率",x:134,y:200,size:34)
        try stacked.han("加速度",x:134,y:255,size:34)
        try stacked.write("S")
        let derivation=try await stacked.read(engine)
        check.expect(derivation.rows.map{$0.map(\.value)} == [["速度"],["功率",#"\int"#],["加速度"]],"stacked rows stay distinct")
        let split=vertical.free.flatMap{CharacterLayout.glyphs($0,on:columns.ink)}
        let grouped=InkPage.mixed([split],cells:vertical.fields,skipped:0,truncated:false)
        check.expect(grouped.rows.contains(split) && split.map(\.value).joined()=="动量守恒","already split upright column stays together")

        for (n,stroke) in [(275,200,1,0,76),(341,131,0,1,69),(297,137,1,1,46),(410,250,-1,-1,36)].enumerated() {
            var cut=Paper([integral])
            cut.stroke(stroke.0,stroke.1,stroke.2,stroke.3,stroke.4,value:n==3 ? 201:0)
            let p=try await cut.read(engine)
            check.expect(p.empty && p.outsideGrid==1,"crossed guide \(n)")
        }
        var cross=Paper()
        cross.stroke(356,177,1,0,70)
        let joined=try await cross.read(engine)
        check.expect(joined.empty && joined.outsideGrid==2,"crossed adjacent cells")
        var separate=Paper([integral])
        separate.stroke(276,200,1,0,74)
        try separate.han("物理",x:71,y:200)
        let safe=try await separate.read(engine)
        check.expect(safe.free.map(\.value)==["物理"] && safe.fields.isEmpty && safe.outsideGrid==1,"independent text survives crossing")
        var gap=Paper([integral])
        try gap.han("物理",x:240,y:200,size:48)
        gap.stroke(320,181,0,1,37)
        let grazed=try await gap.read(engine)
        check.expect(grazed.free.map(\.value)==["物理"] && grazed.fields.map(\.value)==[#"\int"#] && grazed.outsideGrid==0,
                     "one column of white between word and template edge")
        var many=Paper([integral,FormulaBand(start:.init(row:4,col:6),kind:.partial,variable:.t)])
        try many.write("S")
        try many.write("d",.init(row:4,col:6))
        try many.write("t",.init(row:4,col:7))
        try many.han("物理",x:120,y:360)
        let multiple=try await many.read(engine,mode:.chinese,assist:false)
        check.expect(multiple.rows.map{$0.map(\.value)} == [[#"\int"#],["物理",#"\partial"#,"t"]],"separate guides keep roles")

        var edge=Paper([FormulaBand(start:.init(row:0,col:0),kind:.differential)],
                       size:CGSize(width:635,height:475),step:79,scale:1.43)
        try edge.write("d",.init(row:0,col:0))
        try edge.han("物理",x:826,y:652)
        let rim=try await edge.read(engine)
        rim.report("fractional page")
        check.expect(rim.fields.count==1 && rim.fields.first?.frame==edge.grid.frame(.init(row:0,col:0),slot:.base),"nonintegral scale")
        check.expect(rim.free.map(\.value)==["物理"] && rim.outsideGrid==0,"unused edge is free paper")
        print("Mixed page:",check.passed,"passed,",check.failed,"failed")
        if check.failed>0 {exit(1)}
    }
}

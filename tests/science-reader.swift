// Local synthetic type and stroke samples only. Run zsh tests/science-reader.zsh.
import Foundation
import CoreGraphics
import CoreText

private enum Glyphs {
    static func symbol(_ text:String,font:String,width:Int,height:Int)throws->Gray {
        let face=GreekFixtures.font(font)
        let path=CGMutablePath()
        var x:CGFloat=0
        for ch in text {
            guard let sub=GreekFixtures.path(ch,face) else {throw InkError.problem("Missing "+String(ch)+" in "+font)}
            let r=sub.boundingBoxOfPath
            path.addPath(sub,transform:.init(translationX:x-r.minX,y:0))
            x+=r.width+6
        }
        let ink=try GreekFixtures.raster(path,cap:118)
        let shape=ink.crop(ink.inkBox()!)
        let scale=min(Double(width)/Double(shape.width),Double(height)/Double(shape.height))
        return try shape.resized(max(1,Int(Double(shape.width)*scale)),max(1,Int(Double(shape.height)*scale)))
    }
}

private struct Sheet {
    let step:Int
    let face:String
    let grid:CellGrid
    var image:Gray
    var expected=[CellMark:String]()
    init(_ face:String,_ step:Int,_ bands:[FormulaBand]) {
        self.step=step;self.face=face
        image=Gray(step*14,step*12)
        grid=CellGrid(size:CGSize(width:image.width,height:image.height),step:CGFloat(step),bands:bands)
    }
    mutating func put(_ r:Int,_ c:Int,_ symbol:String,_ want:String?=nil,
                      _ slot:CellSlot = .base,faint:Bool=false,scale:CGFloat=1) throws {
        let at=CellAddress(row:r,col:c)
        let role=grid.role(at)
        let unit=role?.unit(slot) ?? CGRect(x:0.11,y:0.11,width:0.78,height:0.78)
        let w=Int(unit.width*CGFloat(step)*0.91)
        let h=Int(unit.height*CGFloat(step)*0.86*scale)
        let g=try Glyphs.symbol(symbol,font:face,width:w,height:h)
        let x=step*c+Int(unit.midX*CGFloat(step))-g.width/2
        let y=step*r+Int(unit.midY*CGFloat(step))-g.height/2
        for j in 0..<g.height {for i in 0..<g.width {
            let pos=(y+j)*image.width+x+i
            let value=g.pixels[j*g.width+i]
            image.pixels[pos]=faint ? UInt8(200+Int(value)*55/255):value
        }}
        let mark=CellMark(at:at,slot:slot)
        precondition(expected[mark]==nil)
        expected[mark]=want ?? symbol
    }
    mutating func word(_ text:String,at row:Int,_ col:Int) throws {
        // Preserve the typeface's x-height. Resizing every letter to fill a
        // square makes S and s effectively identical and erases the case cue.
        let font=GreekFixtures.font(face)
        let cap=GreekFixtures.path("H",font)!.boundingBoxOfPath.height
        for (i,ch) in text.enumerated() {
            let height=GreekFixtures.path(ch,font)!.boundingBoxOfPath.height
            try put(row,col+i,String(ch),nil,.whole,scale:min(1.2,height/cap))
        }
    }
    mutating func isotope(_ row:Int,_ column:Int,_ mass:String,_ atomic:String,_ element:String,_ value:String?=nil) throws {
        try put(row,column,mass,nil,.upper)
        try put(row,column,atomic,nil,.lower)
        try put(row,column+1,element,value ?? "\\mathrm{"+element+"}")
    }
    static func examples(_ font:String,_ size:Int)throws->Sheet {
        var s=Sheet(font,size,[
            band(0,1,.integral),band(1,1,.partial,1,.t),band(1,4,.differential,1,.custom),
            band(1,7,.differential,1,.custom),band(2,1,.reaction,5),band(3,1,.decay),
            band(4,1,.chemistry,6),band(5,1,.isotope),band(5,4,.isotope),band(5,7,.isotope),
            band(6,1,.chemistry,5),band(7,1,.integral,1,.custom)
        ])
        // Write another shape over fixed guides. A blank guide must stay blank.
        try s.put(0,1,"S",#"\int"#)
        try s.put(0,1,"0",nil,.lower);try s.put(0,1,"1",nil,.upper)
        try s.put(0,2,"x");try s.put(0,2,"2",nil,.upper)
        try s.put(0,3,"D",#"\mathrm{d}"#);try s.put(0,4,"K","x")
        try s.put(1,1,"Q",#"\partial"#);try s.put(1,2,"T","t")
        try s.put(1,4,"d",#"\mathrm{d}"#);try s.put(1,5,"y")
        try s.put(1,7,"d",#"\mathrm{d}"#);try s.put(1,8,"dx","x")
        // 2H₂ + O₂ → 2H₂O. Leave the extra slots on either side empty.
        try s.put(2,2,"2");try s.put(2,3,"H",#"\mathrm{H}"#);try s.put(2,3,"2",nil,.lower)
        try s.put(2,4,"+");try s.put(2,5,"O",#"\mathrm{O}"#);try s.put(2,5,"2",nil,.lower)
        try s.put(2,6,"=",#"\to"#)
        try s.put(2,7,"2");try s.put(2,8,"H",#"\mathrm{H}"#);try s.put(2,8,"2",nil,.lower)
        try s.put(2,9,"O",#"\mathrm{O}"#)
        try s.isotope(3,1,"238","92","U");try s.put(3,3,"=",#"\to"#)
        try s.isotope(3,4,"234","90","Th");try s.put(3,6,"X","+")
        try s.isotope(3,7,"4","2","He")
        try s.put(4,1,"Ca",#"\mathrm{Ca}"#);try s.put(4,1,"2+",nil,.upper)
        try s.put(4,2,"Cl",#"\mathrm{Cl}"#);try s.put(4,2,"-",nil,.upper)
        try s.put(4,3,"Fe",#"\mathrm{Fe}"#);try s.put(4,3,"3+",nil,.upper)
        try s.put(4,4,"Na",#"\mathrm{Na}"#);try s.put(4,4,"+",nil,.upper)
        try s.put(4,5,"O",#"\mathrm{O}"#);try s.put(4,5,"2-",nil,.upper)
        try s.put(4,6,"12")
        try s.isotope(5,1,"0","-1","β",#"\beta"#)
        try s.isotope(5,4,"14","6","C")
        try s.isotope(5,7,"235","92","U")
        for (i,t) in ["Na","Co","Mg","Cu","Li"].enumerated() {
            try s.put(6,i+1,t,"\\mathrm{"+t+"}")
        }
        try s.put(7,1,"S",#"\int"#);try s.put(7,1,"∞",#"\infty"#,.upper)
        try s.put(7,2,"x");try s.put(7,3,"d",#"\mathrm{d}"#);try s.put(7,4,"y")
        return s
    }
}
private func band(_ row:Int,_ col:Int,_ kind:FormulaBand.Kind,_ n:Int=1,
                  _ variable:FormulaBand.Variable = .x)->FormulaBand {
    FormulaBand(start:CellAddress(row:row,col:col),kind:kind,count:n,variable:variable)
}
private struct Report {
    var total=[Int:Int](),hits=[Int:Int]()
    mutating func inspect(_ s:Sheet,_ p:InkPage,mode:CellMode,assist:Bool) throws {
        let all=Array(p.rows.joined())
        if all.count != s.expected.count || p.outsideGrid != 0 {
            throw InkError.problem("Unexpected fragment count \(s.face), wanted \(s.expected.count), found \(all.count), rejected \(p.outsideGrid ?? -1)")
        }
        var seen=Set<CellMark>()
        for item in all {
            guard let mark=item.cell,let wanted=s.expected[mark],seen.insert(mark).inserted,
                  item.frame==s.grid.frame(mark.at,slot:mark.slot) else {throw InkError.problem("Unexpected or duplicate cell")}
            let row=mark.at.row
            total[row,default:0]+=1
            let ok=item.kind == .formula && item.latex==wanted
            if ok {hits[row,default:0]+=1}
            print([s.face,String(s.step),mode.rawValue,assist ? "on":"off",String(row),String(mark.at.col),
                   mark.slot.rawValue,wanted,item.value,ok ? "ok":"miss",item.note].joined(separator:"\t"))
        }
        fflush(stdout)
    }
}
@main struct ScienceProbe {
    private static func check(_ condition:Bool,_ message:String)throws {
        guard condition else {throw InkError.problem(message)}
    }
    private static func boundaries(_ engine:PageEngine) async throws {
        let f="ArialMT"
        let blank=Sheet(f,100,[band(0,1,.integral),band(3,1,.decay),band(4,1,.reaction,5)])
        let empty=try await engine.parseCells(blank.image,grid:blank.grid,mode:.auto)
        try check(empty.empty,"unwritten placeholders appeared in the result")
        var additions=Sheet(f,100,[band(1,1,.integral),band(2,1,.chemistry),band(3,1,.isotope)])
        try additions.put(1,1,"2",nil,.upper)
        try additions.put(2,1,"2+",nil,.upper)
        try additions.put(3,1,"238",nil,.upper)
        let locks:Set<CellMark>=[CellMark(at:.init(row:1,col:1),slot:.base),
                                 CellMark(at:.init(row:2,col:1),slot:.base),
                                 CellMark(at:.init(row:3,col:1),slot:.lower)]
        let fresh=try await engine.parseCells(additions.image,grid:additions.grid,mode:.chinese,fixed:locks,assist:false)
        try check(fresh.rows.joined().count==3 && fresh.rows.joined().allSatisfy{ $0.cell?.slot == .upper && $0.value==additions.expected[$0.cell!] },"locked symbols replaced")
        var invalid=Sheet(f,100,[band(1,1,.isotope),band(2,1,.chemistry,2)])
        try invalid.put(1,1,"1234",nil,.upper)
        try invalid.put(1,2,"Xx")
        try invalid.put(2,1,"ZZ")
        let bad=try await engine.parseCells(invalid.image,grid:invalid.grid,mode:.physics)
        try check(bad.rows.joined().count==3 && bad.rows.joined().allSatisfy{$0.kind == .ink},"unsupported input was invented or shortened")
        var adjacent=Sheet(f,100,[band(1,5,.math),band(2,5,.chemistry)])
        for row in 1...2 {for (i,ch) in "Wave".enumerated() {try adjacent.put(row,i+1,String(ch),nil,.whole)}}
        let baseline=try await engine.parseCells(adjacent.image,grid:adjacent.grid,mode:.auto)
        try adjacent.put(1,5,"=")
        try adjacent.put(2,5,"H",#"\mathrm{H}"#)
        let normal=try await engine.parseCells(adjacent.image,grid:adjacent.grid,mode:.auto)
        try check(normal.rows.count==2 && baseline.rows.count==2,"missing ordinary row")
        for (row,plain) in zip(normal.rows,baseline.rows) {
            let adjacent=Array(row.prefix(4))
            try check(plain.count==4 && plain.allSatisfy{$0.kind == .text} &&
                      adjacent.map(\.text)==plain.map(\.text) && adjacent.map(\.frame)==plain.map(\.frame),
                      "template affected ordinary text: "+plain.map(\.text).joined()+" -> "+adjacent.map(\.text).joined())
        }
        var light=Sheet(f,100,[band(1,1,.isotope)])
        try light.put(1,1,"92",nil,.lower,faint:true)
        try light.put(1,1,"238",nil,.upper,faint:true)
        let lightResult=try await engine.parseCells(light.image,grid:light.grid,mode:.auto)
        try check(lightResult.rows.joined().map(\.value)==["92","238"],"low-contrast nuclear indices")
        var signed=Sheet(f,100,[band(0,1,.isotope),band(1,1,.isotope)])
        try signed.put(0,1,"-12",nil,.lower)
        try signed.put(0,1,"+1",nil,.upper)
        try signed.put(1,1,"-",nil,.lower)
        let left=try await engine.parseCells(signed.image,grid:signed.grid,mode:.english,assist:false)
        try check(left.rows.joined().map(\.value)==["-12","+1","-"],"a signed label or lone minus sign was lost")
        var partial=Sheet(f,100,[band(0,1,.integral),band(2,1,.reaction,3)])
        try partial.put(0,1,"1",nil,.upper)
        try partial.put(2,1,"H",#"\mathrm{H}"#)
        let missing=try await engine.parseCells(partial.image,grid:partial.grid,mode:.auto)
        try check(missing.rows.joined().map(\.value)==["1",#"\mathrm{H}"#],"an absent integral or reaction arrow was inserted")
        var local=Sheet(f,100,[band(0,1,.math),band(1,1,.chemistry)])
        try local.put(0,1,"ω",#"\omega"#);try local.put(1,1,"H",#"\mathrm{H}"#)
        let selected=try await engine.parseCells(local.image,grid:local.grid,mode:.greek)
        try check(selected.rows.joined().map(\.value)==[#"\omega"#,#"\mathrm{H}"#],"Greek selection or local chemistry override")
        // A deliberately misleading shape in a designated integral slot
        // must not change the same glyph in a neighbouring English cell.
        var quick=Sheet(f,100,[band(2,1,.integralSign)])
        try quick.put(2,1,"S")
        try quick.put(2,1,"0",nil,.lower)
        try quick.put(2,1,"1",nil,.upper)
        try quick.word("Speed",at:2,2)
        let english=try await engine.parseCells(quick.image,grid:quick.grid,mode:.english,assist:false)
        try check(english.rows.count==1 && english.rows[0].prefix(3).map(\.value)==[#"\int"#,"0","1"] &&
                  english.rows[0].dropFirst(3).allSatisfy{$0.kind == .text && $0.cell?.slot == .whole} &&
                  english.rows[0].dropFirst(3).map(\.text).joined()=="Speed","English-only text and forced integral: "+english.plain)
        var adjacentLower=Sheet(f,100,[band(2,1,.integralSign)])
        try adjacentLower.put(2,1,"s")
        try adjacentLower.word("speed",at:2,2)
        let lower=try await engine.parseCells(adjacentLower.image,grid:adjacentLower.grid,mode:.english,assist:false)
        try check(lower.rows.joined().map(\.value)==[#"\int"#,"s","p","e","e","d"],"lowercase word beside integral: "+lower.plain)
        var index=Sheet(f,100,[band(2,1,.math)])
        try index.put(2,1,"2",nil,.upper)
        var plain=CellGrid(size:index.grid.size,step:index.grid.step)
        let top=try await engine.parseCells(index.image,grid:plain,mode:.physics)
        try check(top.rows.joined().map{$0.cell?.slot}==[.upper],"writing a physics exponent first must reserve the base")
        try index.put(2,1,"x")
        try index.put(2,1,"0",nil,.lower)
        try index.word("Speed",at:2,2)
        plain.mixedScripts=true
        let mixed=try await engine.parseCells(index.image,grid:plain,mode:.english)
        try check(mixed.rows.count==1 && mixed.rows[0].prefix(3).map(\.value)==["x","0","2"] &&
                  mixed.rows[0].dropFirst(3).map(\.text).joined()=="Speed","mixed formulas and English: "+mixed.plain)
        var cases=Sheet(f,100,[band(1,1,.math,2)])
        for (i,value) in ["X","x"].enumerated() {
            try cases.put(1,1+i,value)
            try cases.put(1,1+i,"2",nil,.upper)
        }
        let caseResults=try await engine.parseCells(cases.image,grid:cases.grid,mode:.physics,assist:true)
        try check(caseResults.rows.joined().map(\.value)==["X","2","x","2"],
                  "preserve visibly distinct capital and lower-case powers: "+caseResults.plain)
        print("PASS integral typed by position within plain English, script first and mixed switches")
        print("PASS empty cells, fixed slots, invalid input, neighbouring words, signed labels, faint digits, local mode")
    }
    private static func elements(_ engine:PageEngine) async throws {
        let elements="""
        H He Li Be B C N O F Ne Na Mg Al Si P S Cl Ar K Ca Sc Ti V Cr Mn Fe Co Ni Cu Zn
        Ga Ge As Se Br Kr Rb Sr Y Zr Nb Mo Tc Ru Rh Pd Ag Cd In Sn Sb Te I Xe Cs Ba
        La Ce Pr Nd Pm Sm Eu Gd Tb Dy Ho Er Tm Yb Lu Hf Ta W Re Os Ir Pt Au Hg
        Tl Pb Bi Po At Rn Fr Ra Ac Th Pa U Np Pu Am Cm Bk Cf Es Fm Md No Lr
        Rf Db Sg Bh Hs Mt Ds Rg Cn Nh Fl Mc Lv Ts Og
        """.split(whereSeparator:{$0.isWhitespace}).map(String.init)
        try check(Set(elements).count==118,"incomplete chemical symbol fixture")
        var ok=0,raw=0,misread=0
        for font in ["ArialMT","Baskerville-Italic","Georgia","TimesNewRomanPS-ItalicMT",
                     "HelveticaNeue","ChalkboardSE-Regular","BradleyHandITCTT-Bold","STIXTwoMath-Regular"] {
            for kind in [FormulaBand.Kind.chemistry,.isotope] {
                let isotope=kind == .isotope
                let bands=(0..<10).flatMap { row -> [FormulaBand] in
                    isotope ? (0..<6).map{band(row,1+$0*2,.isotope)}:[band(row,1,.chemistry,12)]
                }
                var sheet=Sheet(font,100,bands)
                let symbols=isotope ? Array(elements.prefix(57))+["Th","U","He"]:elements
                let count=isotope ? 6:12
                for (i,t) in symbols.enumerated() {
                    try sheet.put(i/count,isotope ? 2+(i%6)*2:1+i%12,t,"\\mathrm{"+t+"}")
                }
                let read=try await engine.parseCells(sheet.image,grid:sheet.grid,mode:.auto)
                let parts=Array(read.rows.joined())
                try check(parts.count==symbols.count && Set(parts.compactMap(\.cell))==Set(sheet.expected.keys),
                          "chemical cells misplaced")
                for cell in parts {
                    guard let mark=cell.cell,let wanted=sheet.expected[mark] else {throw InkError.problem("Unexpected element")}
                    if cell.value==wanted {ok+=1;continue}
                    if cell.kind == .ink {raw+=1} else {misread+=1}
                    print("DIFF",font,kind,mark.at.row,mark.at.col,wanted,cell.value,cell.kind,cell.note)
                }
            }
        }
        print("ELEMENTS",ok,"correct",raw,"raw",misread,"wrong",ok+raw+misread,"total")
        try check(misread==0 && ok>=1379 && ok+raw==1424,"chemical element regression")
    }
    static func main() async {
        do {try await run()} catch {print("FAIL",error.localizedDescription);exit(1)}
    }
    private static func run() async throws {
        let engine=PageEngine(assets:URL(fileURLWithPath:"物理板书.swiftpm/Assets"))
        if CommandLine.arguments.contains("--elements") {try await elements(engine);return}
        var report=Report()
        let extra=CommandLine.arguments.contains("--extra")
        let fonts=extra ? ["AvenirNext-Regular","CourierNewPSMT","Verdana","Palatino-Italic","STIXTwoMath-Regular","BradleyHandITCTT-Bold"] :
            ["ArialMT","Baskerville-Italic","Georgia","TimesNewRomanPS-ItalicMT","HelveticaNeue","ChalkboardSE-Regular"]
        let sizes=extra ? [64,100,92,84,90,100]:[96,104,64,88,64,98]
        let runAll=CommandLine.arguments.contains("--all")
        print("face\tstep\tmode\tassist\trow\tcol\tslot\texpected\tresult\tstatus\tnote")
        for (i,font) in fonts.enumerated() {
            let s=try Sheet.examples(font,sizes[i])
            if CommandLine.arguments.contains("--fixtures") {
                try s.image.png()?.write(to:URL(fileURLWithPath:"tmp/science-reader/"+font+".png"))
            }
            let modes:[CellMode]=runAll ? [.auto,.chinese,.english,.physics]:[i%2==0 ? .chinese:.auto]
            for mode in modes {
                let assist=mode == .auto || mode == .physics
                let result=try await engine.parseCells(s.image,grid:s.grid,mode:mode,assist:assist)
                try report.inspect(s,result,mode:mode,assist:assist)
            }
        }
        for key in report.total.keys.sorted() {
            print("ROW",key,report.hits[key] ?? 0,"/",report.total[key] ?? 0)
        }
        try await boundaries(engine)
        if extra {
            // Keep these harder fonts as a separate diagnostic set. Report
            // every mismatch even when the standard suite is perfect.
            let passed=report.hits.values.reduce(0,+),total=report.total.values.reduce(0,+)
            print("EXTRA",passed,"/",total)
        } else {try check(report.hits==report.total,"one or more formula cells changed")}
    }
}

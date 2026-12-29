// Synthetic typography, independent labels. Does not use or upload any real notes.
import Foundation
import CoreGraphics
import CoreText

private struct CellWorksheet {
    let edge:Int
    var page:Gray
    var grid:CellGrid {CellGrid(size:CGSize(width:page.width,height:page.height),step:CGFloat(edge))}
    init(_ step:Int,_ rows:Int=6,_ cols:Int=10) {edge=step;page=Gray(cols*step+step/2,rows*step+step/2)}
    mutating func paste(_ source:Gray,_ row:Int,_ col:Int,_ slot:CellSlot,scaleFactor:Double=1)throws {
        let xr=slot.isScript ? 0.81:0.375,yr=slot == .upper ? 0.23:slot == .lower ? 0.775:0.5
        let centerX=Int(Double(edge)*(Double(col)+xr)),centerY=Int(Double(edge)*(Double(row)+yr))
        let size=Double(edge)*(slot.isScript ? 0.255:0.51)*scaleFactor
        let scale=size/Double(max(source.width,source.height))
        let g=try source.resized(max(1,Int(Double(source.width)*scale)),max(1,Int(Double(source.height)*scale)))
        for i in 0..<g.height {for j in 0..<g.width {
            let k=(centerY+i-g.height/2)*page.width+centerX+j-g.width/2
            page.pixels[k]=min(page.pixels[k],g.pixels[i*g.width+j])
        }}
    }
    mutating func write(_ text:String,_ row:Int,_ column:Int,font:String) throws {
        let f=GreekFixtures.font(font)
        var col=column,whereNext=CellSlot.base
        for ch in text {
            if ch=="_" {whereNext = .lower;continue}
            if ch=="^" {whereNext = .upper;continue}
            guard let path=GreekFixtures.path(ch,f) else {throw InkError.problem("Missing "+String(ch)+" in "+font)}
            let original=try GreekFixtures.raster(path,cap:82)
            try paste(original.crop(original.inkBox()!),row,whereNext.isScript ? col-1:col,whereNext)
            if !whereNext.isScript {col+=1}
            whereNext = .base
        }
    }
}
@main struct GridPhysicsTests {
    static func main()async throws {
        let engine=PageEngine(assets:URL(fileURLWithPath:"物理板书.swiftpm/Assets"))
        let dir=URL(fileURLWithPath:"tmp/grid-physics")
        let values=["v_0^2","x^2","F=ma","E=mc^2","P=IV","v^2=u^2+2as"]
        let expected=["v_{0}^{2}","x^{2}","F=ma","E=mc^{2}","P=IV","v^{2}=u^{2}+2as"]
        try GridControls.geometry()
        var report=[String:Int](),total=0
        for (index,font) in ["Georgia-Italic","Palatino-Italic","HelveticaNeue","TimesNewRomanPS-ItalicMT","STIXGeneral-Italic","Baskerville-Italic"].enumerated() {
            var sample=CellWorksheet([88,102,112][index%3])
            try await GridControls.fresh(engine,font,sample.edge)
            for (n,v) in values.enumerated(){try sample.write(v,n,0,font:font)}
            try sample.page.png()?.write(to:dir.appendingPathComponent(font+".png"))
            for mode in [CellMode.auto,.physics] {
                let result=try await engine.parseCells(sample.page,grid:sample.grid,mode:mode)
                precondition((result.outsideGrid ?? 0)==0)
                for i in values.indices {
                    let row=result.rows.first(where:{$0.first?.cell?.at.row==i}) ?? []
                    let key=InkPage.transcription(row).replacingOccurrences(of:"$",with:"")
                    let ok=key==expected[i]
                    if ok {report[mode.rawValue,default:0]+=1}
                    total+=1
                    print([font,mode.rawValue,values[i],key,ok ? "ok":"miss",row.filter{$0.showCheck}.map(\.value).joined(separator:" ")].joined(separator:"\t"))
                    for item in row {
                        guard let mark=item.cell else {fatalError("Missing cell")}
                        precondition(item.frame==sample.grid.frame(mark.at,slot:mark.slot))
                        precondition(sample.grid.rect(mark.at).contains(item.frame))
                    }
                }
            }
        }
        let face="Palatino-Italic"
        var diagonal=CellWorksheet(92)
        for i in 0..<4 {try diagonal.write("E",i,i,font:face)}
        let diag=try await engine.parseCells(diagonal.page,grid:diagonal.grid,mode:.physics)
        precondition(diag.empty && diag.outsideGrid==4)
        var outside=CellWorksheet(82)
        for y in 109...118 {for x in 48...243 {outside.page.pixels[y*outside.page.width+x]=30}}
        for y in (82*6+5)...(82*6+34) {for x in 7...28 {outside.page.pixels[y*outside.page.width+x]=0}}
        let cross=try await engine.parseCells(outside.page,grid:outside.grid,mode:.physics)
        precondition(cross.empty && (cross.outsideGrid ?? 0)>=4)
        print("PASS diagonal, cross-cell strokes, margins, fixed coordinates")
        print("Result",report,"total",total)
        if !CommandLine.arguments.contains("--report") {
            try GridControls.verify(report.values.reduce(0,+)==total,"six reference formulas and fonts")
        }
        if CommandLine.arguments.contains("--full") {
            try await GridControls.exercise(engine)
            try await GridControls.outsideFonts(engine)
        }
        if CommandLine.arguments.contains("--pairs") {
            try await GridControls.ambiguousSymbols(engine)
        }
    }
}

// Local vector controls. Real pencil samples stay on the device.
private extension CellWorksheet {
    mutating func writePen(_ text:String,_ row:Int,skew:CGFloat) throws {
        let strokes:[String:[[Int]]]=[
            "F":[[12,90,16,10,83,8],[14,48,67,47]],"=":[[8,26,91,24],[8,61,92,61]],
            "+":[[6,51,94,50],[50,5,51,91]],
            "2":[[10,25,20,11,39,5,67,8,75,20,73,36,53,55,8,90,52,89,85,86]],
            "s":[[78,18,67,9,42,9,24,17,20,28,28,38,60,53,69,64,66,76,49,85,23,85,11,75]],
            "V":[[4,5,41,91,84,4]],"I":[[12,10,80,10],[47,11,44,89],[8,89,79,89]],
            "R":[[15,89,18,9,59,11,72,18,72,32,56,44,18,46,47,47,79,86]],
            "Q":[[47,4,24,7,12,23,8,49,16,73,35,85,56,85,76,69,83,49,78,23,66,7,47,4],[52,60,86,94]],
            "t":[[40,4,34,69,36,82,46,86,66,80],[8,35,62,34]]
        ]
        var col=0,slot=CellSlot.base
        for c in text {
            if c=="_" {slot = .lower;continue}
            if c=="^" {slot = .upper;continue}
            let glyph:CGPath
            if let paths=strokes[String(c)] {
                let path=CGMutablePath()
                for line in paths {
                    path.move(to:CGPoint(x:line[0],y: -line[1]))
                    for k in stride(from:2,to:line.count,by:2) {path.addLine(to:CGPoint(x:line[k],y: -line[k+1]))}
                }
                glyph=path
            } else {glyph=GreekPen.shape(String(c))}
            let g=try GreekFixtures.raster(glyph,cap:68,skew:skew,stroke:5.4)
            let magnification:Double=slot.isScript ? 1 : c.isUppercase || c.isNumber ? 1.21:0.93
            try paste(g.crop(g.inkBox()!),row,slot.isScript ? col-1:col,slot,scaleFactor:magnification)
            if !slot.isScript {col+=1}
            slot = .base
        }
    }
}

private enum GridControls {
    /// Keep confusable characters at equal visual sizes. There is intentionally
    /// no equation or neighbouring case evidence to disambiguate identical forms.
    static func ambiguousSymbols(_ engine:PageEngine) async throws {
        let faces=["AvenirNext-Regular","CourierNewPSMT","Verdana","ChalkboardSE-Regular",
                   "BradleyHandITCTT-Bold","Georgia","AmericanTypewriter","HoeflerText-Regular"]
        let tex=Dictionary(uniqueKeysWithValues:GreekSymbols.palette.map{($0.symbol,$0.tex)})
        let greek=Set(tex.values)
        for mode:CellMode in [.physics,.greek,.auto] {
            var hits=0,total=0,foreign=0
            for (i,name) in faces.enumerated() {
                let font=GreekFixtures.font(name)
                guard CTFontCopyPostScriptName(font) as String == name else {continue}
                let letters=mode == .greek ? "νρωλΛ" : "νvVρpPωwWλΛIl1"
                for symbol in letters {
                    guard let path=GreekFixtures.path(symbol,font) else {continue}
                    let original=try GreekFixtures.raster(path,cap:82)
                    var sheet=CellWorksheet([91,111,79][i%3],2,2)
                    try sheet.paste(original.crop(original.inkBox()!),0,0,.base)
                    let result=try await engine.parseCells(sheet.page,grid:sheet.grid,mode:mode)
                    let actual=result.rows.first?.first?.value ?? ""
                    let want=tex[String(symbol)] ?? String(symbol)
                    if symbol.isASCII && greek.contains(actual) {foreign+=1}
                    if actual==want {hits+=1}
                    total+=1
                    print(["PAIR",name,mode.rawValue,want,actual,want==actual ? "ok":"miss"].joined(separator:"\t"))
                }
            }
            print("REPORT pairs-"+mode.rawValue,hits,"/",total,"Latin/digit to Greek",foreign)
            if !CommandLine.arguments.contains("--report") {
                try verify(total>0 && foreign==0,"isolated Latin letter changed alphabet")
            }
        }
    }
    /// Shape templates and high-level formula matching must not conceal
    /// failures on isolated symbols in fonts outside the reference set.
    static func outsideFonts(_ engine:PageEngine) async throws {
        let faces=["AvenirNext-Regular","CourierNewPSMT","Verdana","ChalkboardSE-Regular",
                   "BradleyHandITCTT-Bold","Georgia"]
        let commands=Dictionary(uniqueKeysWithValues:GreekSymbols.palette.map{($0.symbol,$0.tex)})
        for mode:CellMode in [.physics,.greek] {
            var hits=0,total=0
            for (i,face) in faces.enumerated() {
                let font=GreekFixtures.font(face)
                guard CTFontCopyPostScriptName(font) as String == face else {continue}
                let letters=mode == .greek ? "φϕΦΟοΠπκΚ0" : "vVuUsS0OoQ"
                let edge=[91,111,79][i%3]
                for symbol in letters {
                    guard let path=GreekFixtures.path(symbol,font) else {continue}
                    let raster=try GreekFixtures.raster(path,cap:82)
                    var paper=CellWorksheet(edge,2,2)
                    try paper.paste(raster.crop(raster.inkBox()!),0,0,.base)
                    let result=try await engine.parseCells(paper.page,grid:paper.grid,mode:mode)
                    let actual=result.rows.first?.first?.value ?? ""
                    let expected=commands[String(symbol)] ?? String(symbol)
                    total+=1
                    if actual==expected {hits+=1}
                    print(["OUTSIDE",face,mode.rawValue,expected,actual,actual==expected ? "ok":"miss"].joined(separator:"\t"))
                }
            }
            print("REPORT outside-"+mode.rawValue,hits,"/",total)
        }
    }
    static func verify(_ valid:Bool,_ message:String) throws {
        if !valid {throw InkError.problem("Grid regression "+message)}
    }
    static func fresh(_ engine:PageEngine,_ font:String,_ edge:Int) async throws {
        let at=CellAddress(row:1,col:2)
        let base=CellMark(at:at,slot:.base)
        for (text,expected) in [("_0",[CellSlot.lower:"0"]),("^2",[CellSlot.upper:"2"]),("_0^2",[.lower:"0",.upper:"2"])] {
            var page=CellWorksheet(edge,3,6)
            // An existing base is masked out in LockedInk.remaining. The only
            // new pixels are the superscript and/or subscript, in the same tile.
            try page.write(text,1,3,font:font)
            let occupied:Set<CellMark>=[base,CellMark(at:CellAddress(row:0,col:1),slot:.whole)]
            let parsed=try await engine.parseCells(page.page,grid:page.grid,mode:.physics,fixed:occupied)
            let items=Array(parsed.rows.joined())
            let ok=items.count==expected.count && items.allSatisfy { item in
                guard let mark=item.cell else {return false}
                return mark.at==at && mark.slot.isScript && item.kind == .formula &&
                       expected[mark.slot]==item.latex && item.frame==page.grid.frame(at,slot:mark.slot)
            }
            print("FRESH",font,text,items.map(\.latex),ok ? "ok":"miss")
            if !CommandLine.arguments.contains("--report") {try verify(ok,"new script with locked base")}
            if expected.count==2 {
                let locked=occupied.union([CellMark(at:at,slot:.lower)])
                let upper=try await engine.parseCells(page.page,grid:page.grid,mode:.physics,fixed:locked)
                let cells=Array(upper.rows.joined())
                if !CommandLine.arguments.contains("--report") {try verify(cells.count==1 && cells.first?.cell?.slot == .upper,"locked lower index")}
            }
        }
    }
    static func geometry() throws {
        func scan(_ addresses:[(Int,Int)],fixed:Set<CellMark>=[])->(tiles:[CellGrid.Tile],skipped:Int) {
            var page=CellWorksheet(52,12,12)
            for (row,col) in addresses {
                for y in 20...30 {for x in 18...29 {
                    page.page.pixels[(row*52+y)*page.page.width+col*52+x]=0
                }}
            }
            return page.grid.scan(page.page,fixed:fixed)
        }
        let sample=[(2,2),(2,4),(4,2),(4,3),(4,4),(4,5),(6,2),(6,3),(6,4),(6,5),(8,2)]
        let axes=[sample,[(0,0),(0,2),(1,1),(1,3)],[(0,0),(2,0),(1,1),(3,1)],
                  [(1,1),(1,4),(2,2),(2,5)],[(0,0),(4,7)],[(2,3),(2,6)],[(3,2),(6,2)]]
        for group in axes {
            let result=scan(group)
            try verify(result.tiles.count==group.count && result.skipped==0,"aligned or independent notes")
        }
        let first=CellMark(at:CellAddress(row:2,col:2),slot:.whole)
        let fixed=scan([(2,4),(4,2)],fixed:[first])
        try verify(fixed.tiles.count==2 && fixed.skipped==0,"spaced aligned notes with prior ink")
        let tilted=scan([(4,3)],fixed:[first])
        try verify(tilted.tiles.isEmpty && tilted.skipped==1,"diagonal continuation after fixed character")
        var corner=CellWorksheet(52,2,2)
        for i in 20...78 {corner.page.pixels[i*corner.page.width+i]=0}
        let crossed=corner.grid.scan(corner.page,fixed:[])
        try verify(crossed.tiles.isEmpty && crossed.skipped==2,"one-pixel stroke crossing the exact corner")
        let shape=try GreekFixtures.raster(GreekPen.shape("O"),cap:26,stroke:2.5)
        let text=Reading(value:"O",score:0.77,lowest:0.77),math=Reading(value:"\\",score:0.85,lowest:0.85)
        let base=GridReader.choose(shape,ocr:text,math:math,mode:.physics,script:false)
        let index=GridReader.choose(shape,ocr:text,math:math,mode:.physics,script:true)
        try verify(base?.value=="O" && index?.value=="0" && index?.note.isEmpty==false,"body O and numeric script zero")
        let charge=Reading(value:"Q",score:0.98,lowest:0.98)
        try verify(GridReader.choose(shape,ocr:charge,math:charge,mode:.physics,script:true)?.value=="Q","strong Q preserved")
        print("PASS locked controls, grid spacing, crossing strokes, body O vs index zero, Q")
    }
    static func exercise(_ engine:PageEngine) async throws {
        let vectors=["v_0^2","x^2","F=ma","v^2=u^2+2as","V=IR","Q=It"]
        let controls=["V=IR","Q=It","Q=CV","V_0^2","Q^2","V^2/R","O","Q=V","V^2=Q^2+2ab","v^2=u^2-2as","F=ma+Q"]
        let contrast=["0","O","S","U","V","V^2","R=0","Q=0","v^2=u^2+2aS"]
        var total=[String:Int](),hits=[String:Int]()
        func record(_ set:String,_ face:String,_ type:CellMode,_ want:String,_ got:String) {
            let tag=set+"-"+type.rawValue
            let ok=EquationSpelling.key(want)==EquationSpelling.key(got)
            total[tag,default:0]+=1
            if ok {hits[tag,default:0]+=1}
            print([set,face,type.rawValue,want,got,ok ? "ok":"miss"].joined(separator:"\t"))
        }
        for (i,font) in ["Georgia-Italic","Palatino-Italic","HelveticaNeue","TimesNewRomanPS-ItalicMT","STIXGeneral-Italic","Baskerville-Italic","pen","pen-small","pen-lean"].enumerated() {
            let step=[88,102,112,88,102,112,104,64,92][i]
            let pen=font.hasPrefix("pen"),values=pen ? vectors:(controls+contrast)
            var page=CellWorksheet(step,values.count,10)
            for (row,s) in values.enumerated() {
                if pen {try page.writePen(s,row,skew:[0,-0.09,0.13][i-6])}
                else {try page.write(s,row,0,font:font)}
            }
            try page.page.png()?.write(to:URL(fileURLWithPath:"tmp/grid-physics/"+font+"-controls.png"))
            for mode:CellMode in [.physics,.auto] {
                let result=try await engine.parseCells(page.page,grid:page.grid,mode:mode)
                if !CommandLine.arguments.contains("--report") {try verify(result.outsideGrid==0,"adjacent multi-line controls")}
                for (row,value) in values.enumerated() {
                    let output=result.rows.first(where:{$0.first?.cell?.at.row==row}) ?? []
                    let rendered=InkPage.transcription(output).replacingOccurrences(of:"$",with:"")
                    let paired = !pen && row>=controls.count
                    record(pen ? "PEN":(paired ? "CONTRAST":"CONTROL"),font,mode,value,rendered)
                    if !CommandLine.arguments.contains("--report") {
                        if value.contains("-") {
                            try verify(EquationSpelling.key(value)==EquationSpelling.key(rendered),"custom negative term changed")
                        } else {
                            try verify(EquationSpelling.key(value)==EquationSpelling.key(rendered),"physics control "+value)
                        }
                    }
                }
            }
        }
        let focus=Set("ω ν ρ μ α λ θ φ Δ Ω σ π".split(separator:" ").map(String.init))
        let tex=Dictionary(uniqueKeysWithValues:GreekSymbols.palette.map{($0.symbol,$0.tex)})
        for (i,name) in ["STIXTwoMath-Regular","Georgia-Italic","HelveticaNeue","pen","pen-small","pen-lean"].enumerated() {
            let pen=name.hasPrefix("pen"),font=GreekFixtures.font(name)
            let edge=[100,88,76,104,64,92][i]
            var sample=CellWorksheet(edge,6,10),labels=[String]()
            for c in GreekFixtures.main {
                let glyph:Gray
                if pen {
                    guard GreekPen.paths[String(c)] != nil else {continue}
                    glyph=try GreekFixtures.raster(GreekPen.shape(String(c)),cap:64,skew:[0,-0.09,0.13][i-3],stroke:5.2)
                } else {
                    guard let path=GreekFixtures.path(c,font) else {continue}
                    glyph=try GreekFixtures.raster(path,cap:82)
                }
                try sample.paste(glyph.crop(glyph.inkBox()!),labels.count/10,labels.count%10,.base)
                labels.append(String(c))
            }
            for mode:CellMode in [.greek,.auto] {
                let result=try await engine.parseCells(sample.page,grid:sample.grid,mode:mode)
                let all=Array(result.rows.joined())
                for (j,label) in labels.enumerated() {
                    let at=CellAddress(row:j/10,col:j%10)
                    let actual=all.first(where:{$0.cell?.at==at})?.value ?? ""
                    record(pen ? "GREEK-PEN":"GREEK",name,mode,tex[label]!,actual)
                    if focus.contains(label) {record("FOCUS",name,mode,tex[label]!,actual)}
                }
            }
        }
        for key in total.keys.sorted() {print("REPORT",key,hits[key] ?? 0,"/",total[key]!)}
        if !CommandLine.arguments.contains("--report") {
            for group in ["GREEK-greek","GREEK-PEN-greek","FOCUS-greek"] {
                let count=total[group] ?? 0
                try verify(count>0 && (hits[group] ?? 0)*100>=count*95,group+" accuracy below 95%")
            }
        }
    }
}

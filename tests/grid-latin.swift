// Run tests/grid-latin-paired.zsh, which provides the two paths in a
// temporary copy. No personal ink, profile, external assets or device APIs.
import Foundation
import CoreText
import CoreGraphics

private struct LatinSheet {
    var gray:Gray
    let grid:CellGrid
    let step:Int
    let label:String
    var code:[CellAddress:Character]=[:]

    init(_ expressions:[String],face:String,profile:String,step:Int=88) throws {
        self.step=step
        self.label=face+"-"+profile
        let width=((expressions.map(\.count).max() ?? 0)+2)*step,height=(expressions.count+2)*step
        gray=Gray(width,height)
        grid=CellGrid(size:.init(width:width,height:height),step:CGFloat(step))
        let font=GreekFixtures.font(face)
        let reference=GreekFixtures.path("H",font)!.boundingBoxOfPath.height
        var glyphs=[Character:Gray]()
        for (row,expr) in expressions.enumerated() {
            for (col,ch) in expr.enumerated() {
                if ch.isWhitespace {continue}
                if glyphs[ch]==nil {
                    guard let path=GreekFixtures.path(ch,font) else {continue}
                    let box=path.boundingBoxOfPath
                    let size=max(box.width,box.height)
                    let natural=min(1,size/reference)
                    let scale:CGFloat
                    switch profile {
                    case "tall":scale=ch.isLowercase ? 0.66:0.68*natural
                    case "small":scale=ch.isLetter || ch.isNumber ? 0.46:0.53*natural
                    case "slant":scale=ch.isLowercase ? 0.52:0.64*natural
                    default:scale=0.64*natural
                    }
                    let glyph=try GreekFixtures.raster(path,cap:CGFloat(step)*scale,skew:profile=="slant" ? 0.1:0)
                    let ink=glyph.crop(glyph.inkBox()!)
                    glyphs[ch]=ink
                }
                guard let ink=glyphs[ch] else {continue}
                let addr=CellAddress(row:row+1,col:col+1)
                code[addr]=ch
                let x=addr.col*step+step/2-ink.width/2, y=addr.row*step+step/2-ink.height/2
                gray.replace(Box(x,y,x+ink.width,y+ink.height),from:ink,x:0,y:0)
            }
        }
    }
}

@main private struct LatinProbe {
    private static func checkGuards() throws {
        let assets=URL(fileURLWithPath:"物理板书.swiftpm/Assets")
        let reader=GridReader(words:try LineReader(assets),math:try FormulaReader(assets),
                              library:EquationIndex(EquationBook(assets:assets)))
        var comparisons=0,same=0,protected=0
        func check(_ page:LatinSheet,_ mode:CellMode,_ assist:Bool=true,_ locked:Set<CellMark>=[])throws {
            CompareLatin.on=false
            let old=try reader.parse(page.gray,grid:page.grid,mode:mode,locked:locked,assist:assist)
            CompareLatin.on=true
            let new=try reader.parse(page.gray,grid:page.grid,mode:mode,locked:locked,assist:assist)
            let parts=Array(old.rows.joined()),result=Array(new.rows.joined())
            precondition(old.plain==new.plain && parts.count==result.count && old.outsideGrid==new.outsideGrid,
                         "changed "+page.label+" "+mode.rawValue+" "+old.plain+" -> "+new.plain)
            for (a,b) in zip(parts,result) {
                guard let cell=b.cell else {fatalError("missing cell")}
                precondition(a.cell==cell && a.kind==b.kind && a.value==b.value && a.frame==b.frame &&
                             a.source==b.source && a.note==b.note && !locked.contains(cell))
                same+=1
            }
            comparisons+=1
            protected+=locked.count
        }
        for (font,profile) in [("ArialMT","tall"),("ChalkboardSE-Regular","small")] {
            let loose=try LatinSheet(["v V p P q Q y Y","c C x X S s U u","0 1 4 5 7 8 9"],face:font,profile:profile)
            for mode:CellMode in [.physics,.auto,.english] {try check(loose,mode)}
            let greek=try LatinSheet(["α ν υ ρ λ μ χ","F=mα","p=mυ","ρ=mv"],face:font,profile:profile)
            try check(greek,.greek)
            let prose=try LatinSheet(["Quiet","Speed","Physics","A-level","Test."],face:font,profile:profile)
            for mode:CellMode in [.english,.auto] {try check(prose,mode)}
            let math=try LatinSheet(["F=ma","p=mv","P=Fv","Q=CV","F=qE","t=xy"],face:font,profile:profile)
            for mode:CellMode in [.auto,.physics] {try check(math,mode,false)}
            let current=try LatinSheet(["F=qE"],face:font,profile:profile)
            for slot:CellSlot in [.whole,.base,.upper,.lower] {
                let at=CellAddress(row:1,col:3)
                try check(current,.physics,true,[.init(at:at,slot:slot)])
            }
        }
        print("PASS",comparisons,"paired isolation cases,",same,"unchanged fragments,",protected,"locks")
    }
    static func main() throws {
        if CommandLine.arguments.contains("--guards") {try checkGuards();return}
        let assets=URL(fileURLWithPath:"物理板书.swiftpm/Assets")
        let reader=GridReader(words:try LineReader(assets),math:try FormulaReader(assets),
                              library:EquationIndex(EquationBook(assets:assets)))
        let names=Dictionary(uniqueKeysWithValues:GreekSymbols.palette.map{($0.symbol,$0.tex)})
        let rows=["F=ma","p=mv","W=mg","E=mgh","F=kx","P=Fv","Q=It","V=IR","P=IV","E=hf","v=u+at","s=vt","v=fλ","F=BIl","E=Pt","Q=mc","p=Ft","Q=CV","W=Fs","F=qE","a=bc","p=ma","A=ab","t=xy"]
        let controls=["F=mA","F=Ma","F=MA","P=mv","p=MV","p=mV","P=MV","P=Iv","V=Ir","F=mx","W=Mg","E=mgH","F=kX","F=mα","ρ=mv","p=mν","V=I2","Q=10","m=2a","F=2a","W=0g","x=9v","V=12","p=0v","F=m4","F=m9","X=UV","I=1l"]
        let capitals=["Q=mC","a=bC","C=2Q","Q=CV","E=MC","C=AB","P=MF","F=QE","Q=IE","t=xY","y=YV","P=Fv","W=m9","p=9V","V=UI","F=Q9","Q=99","X=UV","S=VT","S=vt","W=FS","p=mυ","F=χE","F=αm","U=QW"]
        let labels=["Latin","control","capitals"]
        let faces=["ArialMT","TimesNewRomanPS-ItalicMT","Georgia-Italic","Menlo-Regular","ChalkboardSE-Regular","Palatino-Italic"]
        print("face\tstyle\tgroup\tmode\tequation\tparsed\tcol\tch\tanswer\tmatched\ttext\tts\tmath\tms\tw\th\tnote\tcatalogue\tshape\told\tprior")
        for face in faces {
            for profile in ["natural","small","tall","slant"] {
                if !CommandLine.arguments.contains("--extended") && (face=="Menlo-Regular" || profile=="slant") {continue}
                for (group,exprs) in zip(labels,[rows,controls,capitals]) {
                    let page=try LatinSheet(exprs,face:face,profile:profile)
                    let tiles=page.grid.scan(page.gray,fixed:[]).tiles
                    let table=Dictionary(uniqueKeysWithValues:tiles.map{($0.at,$0)})
                    let both=CommandLine.arguments.contains("--auto") || face=="ArialMT" && profile=="natural"
                    for mode:CellMode in (both ? [.physics,.auto]:[.physics]) {
                        CompareLatin.on=false
                        let before=try reader.parse(page.gray,grid:page.grid,mode:mode,locked:[],assist:true)
                        let old=Dictionary(uniqueKeysWithValues:before.rows.joined().compactMap{f -> (CellMark,Fragment)? in guard let mark=f.cell else{return nil};return (mark,f)})
                        CompareLatin.on=true
                        let parsed=try reader.parse(page.gray,grid:page.grid,mode:mode,locked:[],assist:true)
                        precondition(parsed.rows.count==exprs.count && parsed.rows.joined().count==old.count)
                        for row in parsed.rows {
                            guard let at=row.first?.cell?.at else {continue}
                            let expression=exprs[at.row-1]
                            precondition(row.count==expression.count,"Missing cell in "+expression)
                            let line=row.map(\.value).joined()
                            let match=reader.library.byCase[expression.lowercased()]?.map(\.key).joined(separator:"|") ?? ""
                            for f in row {
                                guard let a=f.cell?.at,let tile=table[a],let glyph=page.code[a],glyph.isLetter || glyph.isNumber else {continue}
                                let b=tile.ink,crop=page.gray.crop(b,margin:max(3,b.height/9))
                                let text=try reader.words.read(crop),math=try reader.math.read(crop)
                                let want=names[String(glyph)] ?? String(glyph)
                                let t=GridReader.shortMath(text.value),m=GridReader.shortMath(math.value)
                                let shape=GreekSymbols.distinctShape(page.gray,b,glyph.lowercased()+glyph.uppercased(),limit:0.35,lead:0.04) ?? ""
                                let head=[face,profile,group,mode.rawValue,expression,line,String(a.col),want,f.value,f.value==want ? "1":"0"]
                                let tail=[t,String(format:"%.3f",text.score),m,String(format:"%.3f",math.score),String(b.width),String(b.height),f.note,match,shape]
                                let original=old[f.cell!]!
                                precondition(original.source==f.source && original.frame==f.frame && original.role==f.role)
                                if original.value==want {precondition(f.value==want,"Regression "+face+" "+profile+" "+expression)}
                                let prior=[original.value,original.value==want ? "1":"0"]
                                print((head+tail+prior).joined(separator:"\t"))
                            }
                        }
                    }
                }
                fflush(stdout)
            }
        }
    }
}

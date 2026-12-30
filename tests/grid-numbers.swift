// Synthetic raster inputs only. Uses the same local GridReader as PageEngine.parseCells.
import Foundation
import CoreText
import CoreGraphics

private enum NumeralProbe {
    static let integers=["0123456789","2026","12345","101","100","1001","110","0912","60709","21003","2401","7","0","1"]
    static let decimals=["3.14","9.81","0.01","10.0","12.50","1.23","2.5","1.0","0.5","100.01"]
    static let controls=["l","I","O","o",".","+","-","=","IOn","Oil","IO","Ill","III","ion","in","Ohm","coil","loop","IOL","F=ma","V=IR","2I","2l","2O","I2","O2","2I3","2O3","2l3","O24","24O","24I","I24","2+3","2.3.4","2,3","2·3","v=10","F=2I","1O2","O.25"]
    static let heldOutFonts=["Georgia-Italic","Palatino-Italic","Verdana","CourierNewPSMT","HelveticaNeue","TimesNewRomanPS-ItalicMT"]
    static let heldOutIntegers=["97","4001","249","7096","040","563","50000","301094"]
    static let heldOutDecimals=["6.02","0.125","14.7","273.15","0.004","2.718","48.03","50.1"]
    static let heldOutControls=["12+34","12-34","2·53","1,25","10.2.3","2O35","2I35","2l35","3.4V","9.8m","3.4=V","O.25","OO1","Ill","Oil","F=ma","2I3","2O3","2l3","I24","24O"]
    static let fonts=["ArialMT","ChalkboardSE-Regular","BradleyHandITCTT-Bold","Baskerville-Italic"]
    static func page(_ s:String,_ step:Int,_ glyphs:[Character:Gray])->Gray {
        var page=Gray((s.count+2)*step,3*step)
        for (idx,c) in s.enumerated() {
            let g=glyphs[c]!,left=(idx+1)*step+(step-g.width)/2
            let top=step+((c=="." || c==",") ? step*4/5-g.height : (step-g.height)/2)
            for y in 0..<g.height {
                let start=(y+top)*page.width+left
                page.pixels[start..<(start+g.width)]=g.pixels[(y*g.width)..<((y+1)*g.width)]
            }
        }
        return page
    }
    static func pen(_ c:Character)->CGPath? {
        if "08Ool".contains(c){return GreekPen.shape(String(c))}
        let points:[Character:[[CGFloat]]]=[
            "1":[[17,29,38,7,36,86]],"2":[[6,24,17,-5,68,2,52,36,46,50,19,69,6,84],[6,84,59,83]],
            "3":[[9,21,28,-9,85,9,25,42,70,34,63,96,9,80]],
            "4":[[45,8,5,59,62,59],[45,8,44,86]],"5":[[53,6,13,8,9,43],[9,43,68,11,70,109,6,79]],
            "6":[[48,4,8,13,-10,100,38,85,75,75,48,22,11,49]],
            "7":[[6,8,57,7,21,84]],"9":[[53,18,14,-18,-17,69,38,46,64,35,57,12,52,17],[54,17,39,85]],
            "I":[[9,6,59,7],[35,6,32,84],[10,85,53,84]]]
        guard let paths=points[c] else{return nil}
        let path=CGMutablePath()
        for stroke in paths {
            func point(_ i:Int)->CGPoint{.init(x:stroke[i],y:-stroke[i+1])}
            path.move(to:point(0))
            var i=2
            while i<stroke.count {
                if stroke.count-i>=6 && "23569".contains(c) {
                    path.addCurve(to:point(i+4),control1:point(i),control2:point(i+2));i+=6
                } else {path.addLine(to:point(i));i+=2}
            }
        }
        return path
    }
    static func glyphs(_ name:String,_ step:Int)throws->[Character:Gray] {
        let font=GreekFixtures.font(name.hasPrefix("Pen") ? "ArialMT":name)
        if !name.hasPrefix("Pen"){precondition(CTFontCopyPostScriptName(font) as String==name)}
        let height=CTFontGetCapHeight(font),cap=CGFloat(step)*0.64
        var out=[Character:Gray]()
        for c in Set((integers+decimals+controls+heldOutControls).joined()) {
            let g:Gray
            if name.hasPrefix("Pen"),let path=pen(c) {
                g=try GreekFixtures.raster(path,cap:cap,skew:name=="Pen" ? 0:0.17,stroke:CGFloat(step)*0.052)
            } else {
                let path=GreekFixtures.path(c,font)!,b=path.boundingBoxOfPath
                g=try GreekFixtures.raster(path,cap:cap*min(1,max(b.width,b.height)/height))
            }
            out[c]=g.crop(g.inkBox(below:185)!)
        }
        return out
    }
}

@main struct GridNumberTests {
    static func main() throws {
        let assets=URL(fileURLWithPath:"物理板书.swiftpm/Assets")
        let reader=GridReader(words:try LineReader(assets),math:try FormulaReader(assets),
                              library:EquationIndex(EquationBook(assets:assets)))
        let spec=NumeralProbe.self
        let heldOut=CommandLine.arguments.contains("--holdout")
        let cases=heldOut ? [("integer",spec.heldOutIntegers),("decimal",spec.heldOutDecimals),("control",spec.heldOutControls)] :
            [("integer",spec.integers),("decimal",spec.decimals),("control",spec.controls)]
        let fonts=heldOut ? spec.heldOutFonts:spec.fonts+["Pen","PenTilt"]
        print("face\tstep\tmode\tgroup\ttarget\tgot\tmatched\ttotal\tplain\toutside\tdetails")
        for name in fonts {
            for step in heldOut ? [48,88] : [64,100] {
                let glyphs=try spec.glyphs(name,step)
                for (group,examples) in cases {
                    for target in examples {
                        let page=spec.page(target,step,glyphs)
                        let grid=CellGrid(size:.init(width:page.width,height:page.height),step:CGFloat(step))
                        for mode in [CellMode.auto,.physics] {
                            let result=try reader.parse(page,grid:grid,mode:mode,locked:[],assist:true)
                            let all=Array(result.rows.joined())
                            var got="",detail=[String](),matched=0
                            for (i,c) in target.enumerated(){
                                guard let f=all.first(where:{$0.cell?.at.col==i+1}) else {got+="∅";continue}
                                got+=f.kind == .ink ? "?":f.value
                                if f.value==String(c) {matched+=1}
                                else if let g=try? Gray.decode(f.source) {
                                    let t=try reader.words.read(g),m=try reader.math.read(g)
                                    detail.append("\(c)→\(f.value) [\(t.value),\(Int(t.score*100))|\(m.value),\(Int(m.score*100))] \(f.note)")
                                }
                            }
                            let values=[name,String(step),mode.rawValue,group,target,got,String(matched),String(target.count),result.plain,String(result.outsideGrid ?? -1),detail.joined(separator:"; ")]
                            print(values.joined(separator:"\t"))
                        }
                    }
                    fflush(stdout)
                }
            }
        }
    }
}

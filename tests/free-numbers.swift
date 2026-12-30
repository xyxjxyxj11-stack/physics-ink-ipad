// Synthetic free handwriting. No cells, known transcript or pen paths are supplied to PageEngine.
import Foundation
import CoreGraphics
import CoreText

private enum FreeNumberInk {
    static let main=[("integer",["0123456789","1001","2026","7409","13"]),
                     ("decimal",["3.14","0.05","9.81","10.0","120.75"]),
                     ("unit",["12 kg","20 m","7 N","100 V","25 cm"]),
                     ("control",["F=ma","V=IR","2+3","2-3","2·3","1,23","2O3","2I3","Oil","Air"])]
    static let extra=[("integer",["103","0023","9174","40581","15"]),
                      ("decimal",["0.125","6.02","273.15","100.01","42.7"]),
                      ("unit",["31 kg","14 m","22 V","60 W","300 cm"]),
                      ("control",["F=ma","12+34","35-10","1.2.3","3·14","1,237","O2","IO","mgh","coil"])]
    static let stress=[("integer",["2026","41009","1738","501"]),
                     ("decimal",["3.14","0.05","9.81","10.0","120.75","1.23","0.001","6.02","21.5"]),
                     ("unit",["12 kg","20 m","7 N","100 V","25 cm"]),
                     ("control",["F=ma","7N","2+3","2-3","2·3","1,23","2O3","2I3","12 34","1 000","3 m K","20m","31kg","2mK","4.5.6","2a","1/2"])]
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
    static func glyphs(_ face:String,_ cap:Int,_ all:String)throws->[Character:Gray] {
        let font=GreekFixtures.font(face=="Pen" ? "ArialMT":face)
        if face != "Pen"{precondition(CTFontCopyPostScriptName(font) as String==face)}
        let h=CTFontGetCapHeight(font)
        var glyphs=[Character:Gray]()
        for c in Set(all) where c != " " {
            let g:Gray
            if face=="Pen",let shape=pen(c){
                g=try GreekFixtures.raster(shape,cap:CGFloat(cap)*0.94,skew:0.055,stroke:max(1.75,CGFloat(cap)*0.076))
            } else {
                let path=GreekFixtures.path(c,font)!,b=path.boundingBoxOfPath
                g=try GreekFixtures.raster(path,cap:CGFloat(cap)*min(1.28,max(b.width,b.height)/h))
            }
            glyphs[c]=g.crop(g.inkBox(below:185)!)
        }
        return glyphs
    }

    static func raster(_ s:String,_ g:[Character:Gray],_ cap:Int,_ style:Int,stress:Bool)throws->Gray {
        let base=[68,172,269,203][style],left=[37,183,91,201][style]
        var penX=left
        var glyphs=[(Gray,Int,Int)]()
        for (j,c) in s.enumerated(){
            if c==" " {penX+=cap*(stress ? 65:31)/100;continue}
            let scale=style==2 ? [0.90,1.05,1.0,0.93,1.09][j%5]:1.0
            var ink=g[c]!
            if stress && c=="." {
                let w=max(2,Int([0.085,0.06,0.055,0.085][style]*Double(cap)))
                ink=Gray(w,w,fill:style==3 ? 90:15)
            }
            let b=scale==1 ? ink:try ink.resized(max(1,Int(Double(ink.width)*scale)),max(1,Int(Double(ink.height)*scale)))
            let y=base+(style==2 ? [0,-7,4,6,-2][j%5]*cap/100:0)
            let top="=+-·".contains(c) ? y-(cap+b.height)/2:y-b.height+("g,".contains(c) ? cap/5:0)
            glyphs.append((b,penX,top))
            let gap=style==1 ? [7,27,6,32,14][j%5]:style==2 ? [16,7,36,19,9][j%5]:style==3 ? [12,57,8,60,18][j%5]:12
            penX+=b.width+max(2,cap*gap/100)
        }
        var page=Gray(max(490,penX+43),350)
        for (g,x,y) in glyphs {
            page.replace(Box(x,y,x+g.width,y+g.height),from:g,x:0,y:0)
        }
        return page
    }
}

@main struct FreeNumbersTest {
    static func main() async throws {
        let assets=URL(fileURLWithPath:"物理板书.swiftpm/Assets")
        let engine=PageEngine(assets:assets)
        let extra=CommandLine.arguments.contains("--holdout")
        let stress=CommandLine.arguments.contains("--stress")
        let cases=stress ? FreeNumberInk.stress:extra ? FreeNumberInk.extra:FreeNumberInk.main
        let fonts=extra ? ["Georgia-Italic","HelveticaNeue","BradleyHandITCTT-Bold"]:["Pen","ArialMT","ChalkboardSE-Regular"]
        let caps=stress ? [18,30,60,44]:extra ? [21,35,65,46]:[24,42,72,54]
        let all=cases.flatMap{$0.1}.joined()
        print("face\tstyle\tcap\tgroup\ttarget\tgot\tplain\traw\tmath\tparts\tframe\tkind\tnote")
        for face in fonts {
            for (style,cap) in caps.enumerated(){
                let glyphs=try FreeNumberInk.glyphs(face,cap,all)
                for (group,tokens) in cases {
                    for token in tokens {
                        let image=try FreeNumberInk.raster(token,glyphs,cap,style,stress:stress)
                        let result=try await engine.parse(image)
                        let items=Array(result.rows.joined())
                        let text=items.map{$0.kind == .ink ? "?":$0.value}.joined()
                        let got=EquationSpelling.key(text).tight
                        let raw=items.map(\.text).joined(separator:"|")
                        let math=items.map(\.latex).joined(separator:"|")
                        let notes=items.map(\.note).joined(separator:"|")
                        let kind=items.map{String(describing:$0.kind)}.joined(separator:"|")
                        let expected=image.inkBox(below:185)!.rect
                        let actual=items.reduce(CGRect.null){$0.union($1.originalFrame)}.applying(.init(scaleX:CGFloat(image.width),y:CGFloat(image.height)))
                        let ok=zip([expected.minX,expected.minY,expected.maxX,expected.maxY],[actual.minX,actual.minY,actual.maxX,actual.maxY]).allSatisfy{abs($0-$1)<1.1}
                        let out=[face,String(style),String(cap),group,token,got,result.plain,raw,math,String(items.count),ok ? "yes":"no",kind,notes]
                        print(out.map{$0.replacingOccurrences(of:"\n",with:"~").replacingOccurrences(of:"\t",with:" ")}.joined(separator:"\t"))
                    }
                    fflush(stdout)
                }
            }
        }
    }
}

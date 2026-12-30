// Full-page, unruled, upright figures. Synthetic outlines and pen paths only.
import Foundation
import CoreText
import CoreGraphics

private struct Specimen {
    var page=Gray(520,840)
    var marks=[Box]()
    let face:String,cap:Int
    func glyph(_ c:Character,_ height:Int)throws->Gray {
        let isHan=String(c).hasHan
        let font=GreekFixtures.font(isHan ? "STHeitiSC-Light":face=="Pen" ? "ArialMT":face)
        let pen=face=="Pen" ? digit(c):nil
        guard let path=pen ?? GreekFixtures.path(c,font) else {throw InkError.problem("Missing glyph "+String(c))}
        let ref=CTFontGetCapHeight(font),box=path.boundingBoxOfPath
        let side=CGFloat(height)
        let scale=pen != nil ? 0.93:isHan ? 1.0:min(1.23,max(box.width,box.height)/ref)
        let g=try GreekFixtures.raster(path,cap:side*scale,skew:pen==nil ? 0:0.06,stroke:pen==nil ? 0:max(1.9,0.07*side))
        return g.crop(g.inkBox(below:185)!)
    }
    func digit(_ c:Character)->CGPath? {
        if "08Ol".contains(c){return GreekPen.shape(String(c))}
        let strokes:[Character:[[Int]]]=[
            "1":[[22,29,41,8,40,88]],"2":[[12,22,18,11,35,7,53,12,60,28,49,51,9,85,65,84]],
            "3":[[9,16,25,7,49,9,57,24,47,37,28,43,49,44,58,56,56,74,43,85,22,86,9,78]],
            "4":[[44,7,7,55,63,54],[46,8,45,87]],"5":[[54,8,14,9,11,41,26,34,46,35,58,51,55,70,41,84,19,85,8,78]],
            "6":[[49,7,27,17,10,43,9,69,20,85,42,84,55,70,53,55,42,44,25,44,11,56]],
            "7":[[8,7,64,8,21,86]],"9":[[58,28,52,13,36,8,20,12,11,29,19,45,36,49,56,36,58,22,35,87]]]
        guard let shape=strokes[c] else {return nil}
        let path=CGMutablePath()
        for stroke in shape {
            for i in stride(from:0,to:stroke.count,by:2) {
                let p=CGPoint(x:stroke[i],y:-stroke[i+1])
                if i==0 {path.move(to:p)} else {path.addLine(to:p)}
            }
        }
        return path
    }
    mutating func write(_ text:String,x:Int=180,y:Int=52,style:String="straight")throws {
        var top=y
        for (i,c) in text.enumerated() {
            let varied=style=="drift"
            let h=varied ? cap*[100,94,109,98][i%4]/100:cap
            let delta=varied ? [0,5,-4,1][i%4]*cap/100:style=="diagonal" ? i*cap/2:0
            var g=try glyph(c,h)
            if (style=="slim" || style=="thin") && (c=="O" || c=="o") {
                let width=style=="slim" ? 9:8
                g=try g.resized(max(1,g.width*width/10),g.height)
            }
            if style=="ratio" && c=="-" {g=Gray(cap+14,max(3,cap/16),fill:0)}
            let left=x+delta-g.width/2
            let b=Box(left,top,left+g.width,top+g.height)
            page.replace(b,from:g,x:0,y:0)
            marks.append(b)
            let gap=CommandLine.arguments.contains("--tight") ? 2:style=="distant" ? cap:style=="narrow" ? 2:style=="ratio" ? 5:
                varied ? max(3,cap*[12,26,15,19][i%4]/100):max(3,cap/5)
            top=b.b+gap
        }
    }
}

@main struct NumberColumnProbe {
    static func main()async throws {
        let engine=PageEngine(assets:URL(fileURLWithPath:"物理板书.swiftpm/Assets"))
        let tests=["123","2026","3141","7003","8459","101","45678","902781"]
        let controls=["1","0","12","000","111","2O3","2I3","2l3","2.5","12.3","2/3","12/3","/","2+3","2-3","3=4","12V","3kg","F=ma","√9","物理","动量守恒","Air"]
        let reviews=CommandLine.arguments.contains("--ovals") || CommandLine.arguments.contains("--tight")
        print("face\tcap\tstyle\ttarget\tgroup\tvertical\tplaced\twrongway\tfragments\tink\tplain\ttrace"+(reviews ? "\tchecks":""))
        for face in ["ArialMT","ChalkboardSE-Regular","Pen"] {
            for cap in [22,42,68] {
                var cases=[(String,String,String)]()
                for t in tests {for style in ["straight","drift","narrow"] {cases.append((t,style,"number"))}}
                for t in controls {cases.append((t,"straight","control"))}
                for t in ["1-2","2-3","A-B","1-23","12-34"] {cases.append((t,"ratio","control"))}
                for style in ["diagonal","distant","parallel"] {cases.append(("1234",style,"control"))}
                if CommandLine.arguments.contains("--ovals") {
                    cases.removeAll()
                    for t in ["O","o","0","0000","OOO","ooo","OoO","O20","20O","2O26","9O2781","2o26","2OO6","2oo6","1O1","1o1","10O1","OO7","I0I","l0l","OIL","look","FOOD","book","POOL","2.26","2·26","2.0","0.02","2Ocm","2kg","2/26","200V"] {
                        cases.append((t,"straight","control"))
                    }
                    for style in ["slim","thin"] {
                        for t in ["2O26","2o26","7OO3","O892","9O2781","4O5","1O1","1o1","10O1","2O6","OIL","look"] {
                            cases.append((t,style,"control"))
                        }
                    }
                    for t in ["4027","802","305","6049","2005","29004","6708","502013","41001","1073","4210","0816"] {
                        cases.append((t,"straight","number"))
                    }
                }
                if CommandLine.arguments.contains("--tight") {
                    cases.removeAll()
                    for t in ["902781","90271","2085","4057","702367","70981","309123"] {
                        cases.append((t,"straight","number"))
                    }
                    for style in ["straight","slim","thin"] {
                        for t in ["2O26","2o26","9O2781","9o2781","3O9123","3o9123","7O2367","7o2367","2OO6","7OO3","1O1","1o1","10O1","OIL"] {
                            cases.append((t,style,"control"))
                        }
                    }
                    for t in ["look","1.025","2/261","3·1020"] {cases.append((t,"straight","control"))}
                }
                for (s,style,group) in cases {
                    var sheet=Specimen(face:face,cap:cap)
                    try sheet.write(s,style:style)
                    if style=="parallel" {try sheet.write("5678",x:342,style:style)}
                    let g=sheet.page
                    let result=try await engine.parse(g)
                    let items=Array(result.rows.joined()),parts=items.flatMap{CharacterLayout.glyphs($0,on:g)}
                    func bounds(_ v:Fragment)->CGRect {v.frame.applying(.init(scaleX:CGFloat(g.width),y:CGFloat(g.height)))}
                    let vertical=items.count==1 && items[0].vertical==true && items[0].kind == .text && items[0].text==s
                    let placed=parts.count==s.count && zip(parts,zip(sheet.marks,s)).allSatisfy{f,m in
                        let r=bounds(f)
                        return f.kind == .text && f.value==String(m.1) && r.contains(CGPoint(x:m.0.cx,y:m.0.cy))
                    }
                    let rotated=items.contains{f in
                        f.kind != .ink && f.vertical != true && sheet.marks.filter{bounds(f).contains(CGPoint(x:$0.cx,y:$0.cy))}.count>=2
                    }
                    let trace=items.map{f in (f.kind == .ink ? "?":f.kind == .formula ? "$":f.vertical==true ? "↓":"→")+f.value}.joined(separator:"|")
                    var values=[face,String(cap),style,s,group,vertical ? "1":"0",placed ? "1":"0",rotated ? "1":"0",String(items.count),String(items.filter{$0.kind == .ink}.count),result.plain,trace]
                    if reviews {values.append(String(parts.filter{$0.showCheck}.count))}
                    print(values.map{$0.replacingOccurrences(of:"\n",with:"~").replacingOccurrences(of:"\t",with:" ")}.joined(separator:"\t"))
                }
                fflush(stdout)
            }
        }
    }
}

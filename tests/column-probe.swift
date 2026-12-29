// PageEngine.parse() → CharacterLayout.glyphs() with no hand-authored OCR labels.
// Run "zsh tests/column-probe.sh" to make glyphs and run this from a source build.
import Foundation
private struct Labels: Decodable {let faces:[String],text:String}
private struct Marker {
    let letter:String
    let region:Box
}
private struct Example {
    var name:String
    var ink=Gray(450,535)
    var expected=[[Marker]]()
    var vertical=true
    mutating func add(_ text:String,glyphs:[String:Gray],x:Int,y:Int,size:Int=63,gap:Int=11,jitter:Int=0,driftPerGlyph:Int=0) throws {
        var marks=[Marker]()
        var advance=0
        for (i,ch) in text.enumerated() {
            guard let bitmap=glyphs[String(ch)] else {throw InkError.problem("Missing test letter "+String(ch))}
            let scale=Double(size+[0,-jitter/2,jitter,1][i%4])/Double(max(bitmap.width,bitmap.height))
            let w=Int((Double(bitmap.width)*scale).rounded()), h=Int((Double(bitmap.height)*scale).rounded())
            let g=try bitmap.resized(w,h)
            let drift=[0,jitter,-jitter/2,jitter/2][i%4]+driftPerGlyph*i
            let px=x+(vertical ? (size-w)/2+drift:advance)
            let py=y+(vertical ? advance:(size-h)/2+drift)
            precondition(px>=0 && py>=0 && px+w<ink.width && py+h<ink.height)
            for j in 0..<h {for k in 0..<w {
                let p=(py+j)*ink.width+px+k
                ink.pixels[p]=min(ink.pixels[p],g.pixels[j*w+k])
            }}
            marks.append(Marker(letter:String(ch),region:Box(px,py,px+w,py+h)))
            advance+=(vertical ? h:w)+gap
        }
        expected.append(marks)
    }
}
private let root=URL(fileURLWithPath:"tmp/column")
private func fixtures() throws -> [Example] {
    let input=try JSONDecoder().decode(Labels.self,from:Data(contentsOf:root.appendingPathComponent("characters.json")))
    var result=[Example](),idx=0
    for face in input.faces {
        var glyphs=[String:Gray]()
        for ch in input.text {
            idx+=1
            let bitmap=try Gray.decode(Data(contentsOf:root.appendingPathComponent(String(format:"glyph-%02d.png",idx))))
            glyphs[String(ch)]=bitmap.crop(bitmap.inkBox(below:185)!)
        }
        for (style,size,gap,jitter) in [("wide",66,13,0),("close",58,1,3),("touch",62,-2,3),("small",39,6,2)] {
            for words in ["物理","加速度","动量守恒"] {
                var e=Example(name:face+"-"+style+"-"+words)
                try e.add(words,glyphs:glyphs,x:101,y:32,size:size,gap:gap,jitter:jitter)
                result.append(e)
            }
            for (caseName,a,b,shift) in [("two","物理","加速度",0),("four","动量守恒","加速度",0),("offset","加速度","动量守恒",size/2)] {
                var e=Example(name:face+"-"+style+"-"+caseName)
                try e.add(a,glyphs:glyphs,x:60,y:32,size:size,gap:gap,jitter:jitter)
                try e.add(b,glyphs:glyphs,x:60+size+25,y:32+shift,size:size,gap:gap,jitter:jitter)
                result.append(e)
            }
        }
        var control=Example(name:face+"-horizontal",vertical:false)
        try control.add("动量守恒",glyphs:glyphs,x:38,y:40,size:56,gap:9,jitter:1)
        try control.add("加速度",glyphs:glyphs,x:38,y:137,size:56,gap:9,jitter:1)
        result.append(control)
        for (i,group) in [["物理","速度"],["物理","速度","加速"],["加速度","重力场","热力学"]].enumerated() {
            var panel=Example(name:face+"-horizontal-grid-"+String(i),vertical:false)
            for (n,row) in group.enumerated() {try panel.add(row,glyphs:glyphs,x:35,y:40+n*94,size:58,gap:12,jitter:1)}
            result.append(panel)
        }
        for vertical in [true,false] {
            for delta in [-62,-39,-25,25,39,62] {
                for word in ["动量守恒","加速度"] {
                    let offset=delta<0 ? 218:24
                    var skew=Example(name:"diagonal-\(face)-\(vertical)-\(delta)-\(word)",vertical:vertical)
                    try skew.add(word,glyphs:glyphs,x:vertical ? offset:37,y:vertical ? 37:offset,
                                 size:51,gap:12,jitter:1,driftPerGlyph:delta)
                    result.append(skew)
                }
            }
        }
    }
    return result
}
private func point(_ f:Fragment,_ im:Gray) -> Box {
    let w=Double(im.width),h=Double(im.height)
    return Box(Int((f.frame.minX*w).rounded()),Int((f.frame.minY*h).rounded()),Int((f.frame.maxX*w).rounded()),Int((f.frame.maxY*h).rounded()))
}
@main struct ColumnProbe {
    static func main() async throws {
        let engine=PageEngine(assets:URL(fileURLWithPath:"物理板书.swiftpm/Assets"))
        let tests=try fixtures()
        print("case\texact-position\tgrouped\tmatched\texpected\tvertical\tink\twrong-way\tbands\trecognized\tmilliseconds")
        for fixture in tests {
            let img=fixture.ink
            if CommandLine.arguments.contains("--fixtures") {try img.png()?.write(to:root.appendingPathComponent(fixture.name+".png"))}
            let start=Date()
            let p=try await engine.parse(img)
            let elapsed=Int(Date().timeIntervalSince(start)*1000)
            let source=Array(p.rows.joined())
            let gs=source.flatMap{CharacterLayout.glyphs($0,on:img)}
            let wanted=Array(fixture.expected.joined())
            let correct=wanted.filter{a in
                gs.contains { f in
                    let r=point(f,img)
                    let d=max(5,max(a.region.width,a.region.height)/4)
                    return f.kind == .text && f.text==a.letter && abs(r.cx-a.region.cx)<=d && abs(r.cy-a.region.cy)<=d
                }
            }.count
            let wrongAxis=source.filter{f in
                let b=point(f,img)
                if f.kind == .ink {return false}
                if !fixture.vertical && f.vertical==true {return true}
                let inBox=wanted.filter{$0.region.shared(b).area*2>$0.region.area}
                return inBox.count>=2 && (inBox.map{$0.region.cy}.max() ?? 0)-(inBox.map{$0.region.cy}.min() ?? 0)>b.height/3 && f.vertical != true
            }.count
            let misplaced=fixture.name.hasPrefix("diagonal-") ?
                (source.isEmpty ? 1:source.filter{$0.kind != .ink}.count) : wrongAxis
            let recognized=source.map{f in (f.kind == .ink ? "·":f.vertical==true ? "↓":"→")+f.value}.joined(separator:"|")
            let groups=fixture.expected.allSatisfy{column in source.contains{f in f.kind == .text && (f.vertical==true)==fixture.vertical && f.text==column.map{$0.letter}.joined()}}
            let exact=correct==wanted.count && gs.count==wanted.count && misplaced==0
            let nvertical=source.filter{$0.vertical==true}.count
            let nink=source.filter{$0.kind == .ink}.count
            let report=[fixture.name,exact ? "1":"0",groups ? "1":"0",String(correct),String(wanted.count),String(nvertical),String(nink),String(misplaced),String(p.rows.count),recognized,String(elapsed)]
            print(report.joined(separator:"\t"))
            fflush(stdout)
        }
    }
}

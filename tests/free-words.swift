import Foundation
import CoreGraphics
import CoreText

// All ink and labels are synthetic. Recognition receives only a raster.
private struct Face {
    let id:String,han:String,en:String
}
private struct Style {
    let id:String,cap:Int,tracking:Int,space:Int,jitter:Int,vary:Int
    init(_ id:String,_ cap:Int,_ gap:Int,_ space:Int,_ jitter:Int=0,_ vary:Int=0) {
        self.id=id;self.cap=cap;self.tracking=gap;self.space=space;self.jitter=jitter;self.vary=vary
    }
}
private struct Ink {
    var g:Gray
    var expected=[String]()
    var regions=[Box]()
    var vertical:Bool
    init(vertical:Bool,wide:Int=1160,high:Int=1160) {
        self.vertical=vertical;g=Gray(wide,high)
    }
    mutating func put(_ text:String,face:Face,style:Style,origin:(Int,Int)) throws {
        let en=GreekFixtures.font(face.en),han=GreekFixtures.font(face.han)
        let H=GreekFixtures.path("H",en)!.boundingBoxOfPath.height
        var cursor=0,unit:Box?
        for (i,c) in text.enumerated() {
            if c.isWhitespace {cursor+=style.space-style.tracking;continue}
            let cn=String(c).hasHan
            guard let p=GreekFixtures.path(c,cn ? han:en) else {throw InkError.problem("missing glyph "+String(c)+" in "+face.id)}
            let r=p.boundingBoxOfPath
            let sample=try GreekFixtures.raster(p,cap:116)
            let crop=sample.crop(sample.inkBox()!)
            let size=style.cap+[0,style.vary,-style.vary,0,style.vary/2,-style.vary/2][i%6]
            let scale=Double(size)/Double(cn ? max(r.width,r.height):H)
            let w=max(2,Int((r.width*scale).rounded())),h=max(2,Int((r.height*scale).rounded()))
            let shape=try crop.resized(w,h)
            let offset=[0,style.jitter,-style.jitter/2,-style.jitter,style.jitter/2][i%5]
            let dx=vertical ? (style.cap-w)/2+offset:cursor
            let dy=vertical ? cursor:(cn ? (style.cap-h)/2:style.cap-Int((r.maxY*scale).rounded()))+offset
            let x=origin.0+dx,y=origin.1+dy
            let q=Box(x,y,x+w,y+h)
            precondition(g.bounds.shared(q)==q,"out-of-bounds \(q)")
            for j in 0..<h {for k in 0..<w {
                let index=(y+j)*g.width+x+k
                g.pixels[index]=min(g.pixels[index],shape.pixels[j*w+k])
            }}
            unit=unit.map{$0.joined(q)} ?? q
            let varied=style.vary>0 ? [0,style.tracking/2,-style.tracking/3,style.tracking][i%4]:0
            cursor+=(vertical ? h:w)+max(1,style.tracking+varied)
        }
        if let unit {regions.append(unit);expected.append(text)}
    }
    func cropped()->Gray {
        guard let u=regions.first else {return g}
        let q=regions.dropFirst().reduce(u){$0.joined($1)}
        return g.crop(Box(0,0,q.r+22,q.b+24))
    }
}
private func normalized(_ text:String)->String {
    // A space between Chinese and English is optional. A space between English words is not.
    text.replacingRx(#"(?<=[\u3400-\u9fff])\s+"#,"").replacingRx(#"\s+(?=[\u3400-\u9fff])"#,"").replacingRx(#"\s+"#," ")
}
private func check(_ name:String,_ axis:String,_ lang:String,_ source:Ink,engine:PageEngine) async throws {
    let page=source.cropped()
    let start=Date()
    let read=try await engine.parse(page)
    let elapsed=Int(Date().timeIntervalSince(start)*1000)
    let parts=Array(read.rows.joined())
    let expected=source.expected.joined(separator:"|")
    let seen=read.rows.map{row in InkPage.transcription(row)}.joined(separator:"|")
    let content=seen.replacingOccurrences(of:"|",with:"").tight==expected.replacingOccurrences(of:"|",with:"").tight
    let direction=parts.allSatisfy{($0.vertical==true)==source.vertical}
    let typed=parts.allSatisfy{$0.kind == .text}
    let spaces=normalized(seen)==normalized(expected)
    let boxes=parts.map{ f -> Box in
        let r=f.frame.applying(.init(scaleX:CGFloat(page.width),y:CGFloat(page.height)))
        return Box(Int(r.minX.rounded()),Int(r.minY.rounded()),Int(r.maxX.rounded()),Int(r.maxY.rounded()))
    }
    // Every source run must belong to a separate output line or column.
    let geometry=source.regions.allSatisfy{ q in
        let own=boxes.filter { q.shared($0).area>0 }
        guard let a=own.first else {return false}
        let u=own.dropFirst().reduce(a){$0.joined($1)}
        return abs(u.l-q.l)<=3 && abs(u.r-q.r)<=3 && abs(u.t-q.t)<=3 && abs(u.b-q.b)<=3
    }
    let exact=spaces && direction && typed && geometry
    let details=zip(parts,boxes).map{f,b in "\(f.kind.rawValue):\(f.vertical==true ? "v":"h"):\(f.value)@\(b.l),\(b.t),\(b.width),\(b.height)"}.joined(separator:"|")
    print(([name,axis,lang,expected,seen]+[content,direction,typed,spaces,geometry,exact].map{$0 ? "1":"0"}+[String(elapsed),details]).joined(separator:"\t"))
    fflush(stdout)
    if CommandLine.arguments.contains("--images") {
        if let png=page.png() {try png.write(to:URL(fileURLWithPath:"free/images/"+name+".png"))}
    }
}
@main struct FreeWordsProbe {
    static func main() async throws {
        let engine=PageEngine(assets:URL(fileURLWithPath:"物理板书.swiftpm/Assets"))
        var faces=[Face(id:"sans",han:"PingFangSC-Regular",en:"ArialMT"),Face(id:"pen",han:"STHeitiSC-Light",en:"ChalkboardSE-Regular")]
        if CommandLine.arguments.contains("--holdout") {faces=[Face(id:"serif",han:"STKaitiSC-Regular",en:"Georgia")]}
        let styles=[Style("normal",42,5,24),Style("small",25,3,14,2),Style("large",64,7,36,4),
                    Style("loose",42,13,32,2),Style("varied",44,6,28,4,7),Style("tight",38,2,16,1)]
        var hz=[("zh","动量守恒"),("zh","初速度和方向"),("en","Wave"),("en","Initial velocity"),("en","Blue sky"),
                ("mix","物理Wave"),("mix","Heat热量"),("mix","初始速度Initial velocity"),("mix","温度Heat变化")]
        var vt=[("zh","动量守恒"),("zh","加速度"),("en","Wave"),("en","HEAT"),("en","Light"),("en","Velocity"),
                ("mix","物理Wave"),("mix","Heat热量"),("mix","速度Time")]
        if CommandLine.arguments.contains("--holdout") {
            hz=[("zh","地球引力"),("zh","春天百花盛开"),("en","Forest"),("en","Bright summer"),("en","Write a note"),
                ("mix","紫色Violet"),("mix","Water水滴"),("mix","晚安Good night"),("mix","你好Hello朋友")]
            vt=[("zh","地球引力"),("zh","图书馆"),("en","Forest"),("en","DARK"),("en","Liquid"),("en","Reading"),
                ("mix","紫色Blue"),("mix","Tree树木"),("mix","电压Volt")]
        }
        if CommandLine.arguments.contains("--challenge") {
            hz=[("zh","科学实验"),("zh","这是一本书"),("en","Open door"),("en","Here we go"),("en","Sun and moon"),
                ("mix","先说Hello再见"),("mix","中文Apple笔记"),("mix","向前Move forward"),("mix","New York纽约")]
            vt=[("en","wave"),("en","Water"),("en","bright"),("en","Paper"),("en","Quick"),("en","Energy"),
                ("mix","移动Move"),("mix","Hello你好"),("mix","笔记Note"),("mix","Phone手机"),("words","Blue sky"),("words","Free Fall")]
        }
        print("name\taxis\tlang\texpected\tseen\tcontent\taxisOK\ttext\tspacing\tgeometry\texact\tms\tfragments")
        for face in faces {
            for style in styles {
                for vertical in [false,true] {
                    let axis=vertical ? "v":"h"
                    for (lang,label) in vertical ? vt:hz {
                        let name=[face.id,style.id,axis,label].joined(separator:"-")
                        if let filter=ProcessInfo.processInfo.environment["FILTER"],!name.hasRx(filter) {continue}
                        var input=Ink(vertical:vertical)
                        try input.put(label,face:face,style:style,origin:(35,44))
                        try await check(name,axis,lang,input,engine:engine)
                    }
                }
            }
            for vertical in [false,true] {
                for (idx,pair) in [("动量守恒","加速度"),("Wave","Heat"),("温度Heat","物理Wave"),("Light","速度")].enumerated() {
                    let axis=vertical ? "vv":"hh"
                    let name=face.id+"-pair-"+axis+"-"+String(idx)
                    if let filter=ProcessInfo.processInfo.environment["FILTER"],!name.hasRx(filter) {continue}
                    var input=Ink(vertical:vertical)
                    try input.put(pair.0,face:face,style:Style("a",53,6,29,2),origin:(36,45))
                    try input.put(pair.1,face:face,style:Style("b",36,5,20,2),origin:vertical ? (126,63):(61,137))
                    try await check(name,axis,"pair",input,engine:engine)
                }
            }
        }
    }
}

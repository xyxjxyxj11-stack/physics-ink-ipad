// Deterministic unruled handwriting. Run zsh tests/free-equations.zsh [--record | --compare].
// Stroke paths adapted from tests/handmath.py. No fonts, files of handwritten notes or grid.
import Foundation
import CoreGraphics

private typealias Mark=(String,CGFloat,CGFloat,CGFloat)
private typealias Sample=(group:String,target:String,marks:[Mark])
private let traces:[String:[[[CGFloat]]]]=[
    "0":[[[12,0],[0,2,-1,22,4,28],[12,36,20,20,19,9],[18,0,14,-1,10,0]]],
    "1":[[[0,8],[8,0],[6,30]]],
    "2":[[[0,7],[6,-5,22,-1,17,10],[14,17,5,25,0,30],[12,28,17,29,21,29]]],
    "3":[[[0,4],[16,-4,26,4,8,14],[30,12,14,37,0,26]]],
    "4":[[[15,0],[0,21],[23,20]],[[17,10],[17,31]]],
    "=":[[[0,10],[25,9]],[[0,20],[24,20]]],
    "-":[[[0,15],[22,14]]],
    "+":[[[0,14],[23,13]],[[12,2],[11,26]]],
    "×":[[[0,4],[22,26]],[[22,4],[1,26]]],
    "∫":[[[24,-17],[2,-28,22,64,-2,48]]],
    "x":[[[0,4],[19,29]],[[20,2],[0,30]]],
    "X":[[[0,0],[26,32]],[[25,0],[0,32]]],
    "y":[[[1,3],[0,38,13,24,21,1],[19,12,11,57,0,37]]],
    "u":[[[3,0],[-4,30,3,41,20,4],[24,-8,16,27,24,29]]],
    "v":[[[0,2],[4,13,6,24,9,28],[14,19,17,10,23,0]]],
    "V":[[[0,1],[10,32],[27,0]]],
    "U":[[[1,0],[-2,24,1,33,10,33],[23,33,25,25,26,0]]],
    "F":[[[1,31],[3,1],[20,0]],[[4,16],[16,15]]],
    "P":[[[3,1],[1,33]],[[4,2],[31,-6,23,18,3,17]]],
    "p":[[[2,1],[0,41]],[[2,7],[29,-16,27,32,1,24]]],
    "s":[[[18,4],[5,-3,-2,9,11,14],[26,21,12,33,0,26]]],
    "m":[[[2,4],[0,28],[4,7,18,-14,13,27],[19,7,29,-12,26,14],[25,22,24,29,30,27]]],
    "t":[[[12,-3],[9,12,0,40,18,25]],[[0,8],[22,7]]],
    "a":[[[18,6],[7,-6,-4,22,2,26],[10,31,15,16,19,2],[16,12,14,24,19,28]]],
    "d":[[[19,8],[6,0,-4,26,3,28],[15,35,19,9,20,-3],[17,13,14,24,21,29]]],
    "Q":[[[14,1],[-4,0,-4,31,9,32],[21,35,27,0,13,1]],[[12,22],[25,36]]],
    "T":[[[0,0],[25,1]],[[13,2],[12,31]]],
    "√":[[[0,18],[7,15],[15,40],[26,0],[126,-1]]],
    "M":[[[0,32],[2,0],[14,18],[28,1],[29,30]]],
    "h":[[[5,-4],[1,28],[8,-1,20,1,15,23],[15,26,14,30,20,28]]],
    "E":[[[20,1],[3,2],[0,33],[20,32]],[[4,17],[15,16]]],
    "I":[[[0,1],[20,0]],[[10,1],[8,32]],[[1,31],[17,31]]],
    "A":[[[1,30],[13,0],[24,31]],[[6,20],[19,20]]],
    "k":[[[4,1],[0,32]],[[18,10],[2,20],[18,32]]],
    "c":[[[17,4],[-2,-5,-7,37,16,27]]],
    "n":[[[3,3],[0,27],[4,8,24,-18,19,15],[16,28,16,30,23,26]]],
    "i":[[[3,9],[1,27]],[[5,0],[5,1]]],
    "o":[[[9,2],[-2,1,-3,30,7,30],[21,32,26,1,9,2]]],
    "θ":[[[14,0],[2,-2,-3,24,4,29],[14,38,29,0,14,0]],[[3,14],[18,15]]],
    "Δ":[[[3,30],[16,0],[26,29],[2,31]]],
    "π":[[[0,7],[10,1,24,9,29,4]],[[10,6],[5,29]],[[21,6],[18,25,17,31,26,29]]],
    "λ":[[[3,1],[13,-4,10,22,24,31]],[[13,12],[0,30]]],
]
private func pen(_ s:String,_ x:CGFloat=0,_ y:CGFloat=0,_ k:CGFloat=1)->[Mark] {
    var cursor=x
    return s.map {ch in
        let w:CGFloat = ch=="1" ? 14 : ("mMUVXQ".contains(ch) ? 28 : ("=+vA".contains(ch) ? 25:21))
        defer {cursor+=k*(w+7)}
        return (String(ch),cursor,y,k)
    }
}
private func cases()->[Sample] {
    var rows=[Sample]()
    func add(_ group:String,_ value:String,_ marks:[Mark]) {rows.append((group,value,marks))}
    func stack(_ n:String,_ d:String,_ w:CGFloat,_ x:CGFloat=0,_ y:CGFloat=0)->[Mark] {
        let a:CGFloat=n=="1" ? 4:(n.count==1 ? 10:24)
        return [("_",x,y+14,w)]+pen(n,x+w/2-a,y-20,0.85)+pen(d,x+w/2-10,y+24,0.85)
    }
    for word in ["F=ma","F=Ma","F=-ma","P=V-I"] {add("equation",word,pen(word))}
    add("equation","E=mc^2",pen("E=mc")+pen("2",125,-12,0.56))
    for letter in ["v","V","x","X","a","P"] {
        add("script",letter+"_0^2",pen(letter)+pen("0",33,19,0.58)+pen("2",34,-13,0.58))
    }
    for (lhs,n,d) in [("s","P","t"),("s","p","t"),("Q","P","V"),("Q","p","V"),("A","F","P"),("A","F","p"),
                      ("Q","v","t"),("Q","V","t"),("x","2a","t"),("x","2d","t")] {
        add("ratio",lhs+"=\\frac{"+n+"}{"+d+"}",pen(lhs)+pen("=",44)+stack(n,d,58,94))
    }
    for (n,d) in [("1","2"),("F","A"),("2","3"),("V","t")] {
        for width:CGFloat in [31,47] {add("narrow","\\frac{"+n+"}{"+d+"}",stack(n,d,width))}
    }
    add("nested",#"\frac{\frac{1}{2}}{3}"#,stack("1","2",40,20)+[("_",0,60,80)]+pen("3",30,70,0.86))
    add("nested",#"\frac{F}{\frac{2}{3}}"#,pen("F",30,-71)+[("_",0,-30,80)]+stack("2","3",40,20))
    add("nested",#"\frac{\frac{1}{2}}{\frac{3}{4}}"#,stack("1","2",42,20,-48)+[("_",0,14,82)]+stack("3","4",42,20,48))
    add("radical",#"\sqrt{2}"#,pen("√")+pen("2",64,6))
    add("radical",#"\sqrt{x+2}"#,pen("√")+pen("x+2",39,7))
    for (lo,hi,f,v) in [("","","x","x"),("","","X","X"),("0","1","x","x"),("0","T","x","x"),
                        ("2","3","x","t"),("1","2","u","x"),("1","3","3","t"),("","","2","x")] {
        let limits=lo.isEmpty ? "" : "_"+lo+"^"+hi
        let sign=pen("∫")+pen(lo,24,34,0.58)+pen(hi,29,-20,0.58)
        add("integral","\\int"+limits+" "+f+"d"+v,sign+pen(f,54)+pen("d"+v,103))
    }
    for s in ["-","--","=","==","-12","1--2","1-1=0","sin","cos","map","math","ΔP","θ","2π","λ","x2","v0"] {
        add("control",s,pen(s))
    }
    add("control","bar",[("_",10,14,95)])
    add("control","two bars",[("_",10,14,95),("_",10,27,95)])
    add("control","explicit multiplication",pen("∫")+pen("x",50)+pen("×",85)+pen("dx",125))
    add("control","letter limit",pen("∫")+pen("0",24,34,0.6)+pen("θ",28,-20,0.6)+pen("x",52)+pen("dx",103))
    for (lo,hi,f,v) in [("","","X","t"),("","","X","x"),("","","x","X"),("","","u","X"),
                        ("","","2","t"),("","","4","x"),("","","3","X"),("0","T","3","x"),
                        ("0","1","X","x"),("0","T","x","t"),("1","3","2","t"),("2","4","x","x"),
                        ("1","4","X","X"),("0","3","x","X"),("2","3","4","x"),("1","4","u","t")] {
        let limits=lo.isEmpty ? "" : "_"+lo+"^"+hi
        let sign=pen("∫")+pen(lo,24,34,0.58)+pen(hi,29,-20,0.58)
        add("variant","\\int"+limits+" "+f+"d"+v,sign+pen(f,55)+pen("d"+v,109))
    }
    for (f,v) in [("×","dt"),("×","dx"),("×","dX"),("×","at"),("3","at"),("2","ax"),("x","at"),("X","aX"),
                  ("3","da"),("X","Xt"),("u","xd"),("X","tX"),("x","dx2"),("X","dxt")] {
        add("control","ambiguous "+f+v,pen("∫")+pen(f,54)+pen(v,103))
    }
    for (a,v) in [("3","dt"),("X","dX"),("2","dx"),("x","at")] {
        add("control","multiply "+a+v,pen("∫")+pen(a,53)+pen("×",89)+pen(v,129))
    }
    for hi in ["θ","T","A","X"] {
        add("control","foreign "+hi,pen("∫")+pen("0",24,34,0.6)+pen(hi,28,-20,0.6)+pen("x",52)+pen("aX",103))
    }

    return rows
}

private func draw(_ marks:[Mark],style:Int,seed:Int)throws->Gray {
    let w=530,h=410
    var g=Gray(w,h),state=UInt32(seed+31)
    func jitter()->CGFloat {
        state=1664525 &* state &+ 1013904223
        return (CGFloat(state)/CGFloat(UInt32.max)-0.5)*[1.0,1.7,2.0][style]
    }
    try g.pixels.withUnsafeMutableBytes {p in
        guard let c=CGContext(data:p.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,
            space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else {throw InkError.problem("No drawing context")}
        // Core Graphics starts at the lower left. The pen paths use top-down y.
        c.translateBy(x:0,y:CGFloat(h));c.scaleBy(x:1,y:-1)
        c.translateBy(x:CGFloat(28+seed*23%71),y:CGFloat(148+seed*13%34))
        let scale:CGFloat=[1.5,1.05,1.88][style]
        c.scaleBy(x:scale,y:scale)
        c.rotate(by:[0,0.045,-0.052][style])
        c.setLineCap(.round);c.setLineJoin(.round);c.setStrokeColor(gray:0.10,alpha:1)
        for (key,x,y,k) in marks {
            let s:CGFloat=key=="_" ? 1:k
            guard let paths=key=="_" ? [[[0,0],[k,-1]]] : traces[key] else {throw InkError.problem("Missing path "+key)}
            c.saveGState();c.translateBy(x:x+jitter(),y:y+jitter());c.scaleBy(x:s,y:s)
            c.setLineWidth([2.1,2.5,1.9][style]/sqrt(s))
            for stroke in paths {
                c.beginPath()
                for (i,xy) in stroke.enumerated() {
                    func point(_ j:Int)->CGPoint {CGPoint(x:xy[j]-xy[j+1]*[0.02,0.10,0.06][style]+jitter(),y:xy[j+1]+jitter())}
                    if i==0 {c.move(to:point(0))}
                    else if xy.count==2 {c.addLine(to:point(0))}
                    else {c.addCurve(to:point(4),control1:point(0),control2:point(2))}
                }
                c.strokePath()
            }
            c.restoreGState()
        }
    }
    return g
}

private func normalized(_ s:String)->String {
    s.replacingRx(#"\\(?:mathrm|operatorname|text|mathit|mathbf|mathsf)\{([a-zA-Z]+)\}"#,"$1")
     .replacingRx(#"\\(?:left|right|limits|,|;|!)"#,"").replacingOccurrences(of:" ",with:"")
     .replacingRx(#"\\[dt]frac"#,#"\\frac"#)
     .replacingRx(#"([_\^])\{([a-zA-Z0-9])\}"#,"$1$2")
     .replacingRx(#"\^([0-9a-zA-Z])_([0-9a-zA-Z])"#,"_$2^$1")
}
private func preserved(_ g:Gray,_ items:[Fragment])->Bool {
    let clean=PageLayout.clean(g)
    guard let original=clean.inkBox(below:185),!items.isEmpty else {return false}
    let scale=CGAffineTransform(scaleX:CGFloat(g.width),y:CGFloat(g.height))
    var union=CGRect.null
    for part in items {
        let r=part.frame.applying(scale)
        let b=Box(Int(r.minX.rounded()),Int(r.minY.rounded()),Int(r.maxX.rounded()),Int(r.maxY.rounded()))
        guard part.cell==nil,let saved=try? Gray.decode(part.source) else {return false}
        let expected=clean.crop(b,margin:max(2,b.height/10))
        guard saved.width==expected.width,saved.height==expected.height,saved.pixels==expected.pixels else {return false}
        union=union.union(r)
    }
    let r=original.rect
    return [abs(union.minX-r.minX),abs(union.minY-r.minY),abs(union.maxX-r.maxX),abs(union.maxY-r.maxY)].allSatisfy{$0<1.5}
}

@main struct FreeEquationTests {
    static func main() async {
        do {try await run()} catch {print("FAIL",error);exit(1)}
    }
    private static func run() async throws {
        let args=Array(CommandLine.arguments.dropFirst())
        guard args.isEmpty || args==["--record"] || args==["--compare"] else {throw InkError.problem("Expected --record or --compare")}
        let folder=URL(fileURLWithPath:"tmp/free-equations",isDirectory:true)
        let reference=folder.appendingPathComponent("reference.json")
        let prior=args==["--compare"] ? try JSONDecoder().decode([String:String].self,from:Data(contentsOf:reference)) : [:]
        let engine=PageEngine(assets:URL(fileURLWithPath:"物理板书.swiftpm/Assets"))
        var results=[String:String](),count=[String:Int](),correct=[String:Int]()
        var failures=0,gains=0,changes=0
        for style in 0..<3 {
            for (i,sample) in cases().enumerated() {
                let id="\(sample.group)-\(style)-\(i)-\(sample.target)"
                let input=try draw(sample.marks,style:style,seed:100*style+i)
                let page=try await engine.parse(input)
                let parts=Array(page.rows.joined())
                let value=parts.map{$0.kind == .ink ? "[ink]":$0.kind == .text ? "T:"+$0.text:$0.latex}.joined(separator:"|")
                results[id]=value
                count[sample.group,default:0]+=1
                if !preserved(input,parts) {print("INK/FRAME",id,value);failures+=1}
                let target=normalized(sample.target)
                let ok=normalized(value)==target
                if sample.group != "control" && ok {correct[sample.group,default:0]+=1}
                if let old=prior[id],value != old {
                    print("CHANGE",id,old,"→",value)
                    if sample.group=="control" {changes+=1}
                    else if ok && normalized(old) != target {gains+=1}
                    else if !ok && normalized(old)==target {failures+=1}
                }
            }
        }
        if args==["--compare"] && Set(prior.keys) != Set(results.keys) {throw InkError.problem("Incompatible reference cases")}
        // Preserve baseline recording for a direct before/after comparison.
        // A normal run also protects the reviewed hand-drawn cases.
        if args.isEmpty {
            let minimum=["equation":13,"integral":22,"narrow":22,"nested":9,"script":14,"ratio":19,"radical":4,"variant":29]
            for (group,floor) in minimum where correct[group,default:0]<floor {
                print("REGRESSION",group,correct[group,default:0],"expected at least",floor)
                failures+=1
            }
        }
        let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
        let file=args==["--record"] ? reference:folder.appendingPathComponent("latest.json")
        try encoder.encode(results).write(to:file,options:.atomic)
        for group in count.keys.sorted() where group != "control" {print(group,correct[group,default:0],"/",count[group]!)}
        print("samples",results.count,"controls",count["control",default:0],"control changes",changes,"gains",gains,"failures",failures)
        if failures>0 || changes>0 {throw InkError.problem("Review changed controls, lost equations or missing ink")}
    }
}

// Run from the project root on Apple Silicon, macOS 15 or later.
// mkdir -p tmp/quality && swiftc -O -swift-version 5 物理板书.swiftpm/Core/*.swift tests/quality.swift -o tmp/quality/run && tmp/quality/run
// The bundled Trial.png is sufficient. Optional pen_tests.py & formulas.cjs
// fixtures in tmp/lines are also tested unless --bundled-only is passed.
import Foundation

/// Raw, local examples use vector paths, plus the test worksheet from pen_tests.py.
/// The model sees black-on-white pixels only, as it does with the PencilKit layer.
private struct Pen {
    var page=Gray(1000,460)
    var thickness:Double=4.0
    mutating func stroke(_ points:[(Int,Int)]) {
        for (a,b) in zip(points,points.dropFirst()) {
            let len=hypot(Double(b.0-a.0),Double(b.1-a.1)),n=max(1,Int(len*1.5))
            for k in 0...n {
                let t=Double(k)/Double(n),x=Double(a.0)+t*Double(b.0-a.0),y=Double(a.1)+t*Double(b.1-a.1)
                let r=Int(ceil(thickness/2))
                for i in (Int(y)-r)...(Int(y)+r) where i>=0 && i<page.height {
                    for j in (Int(x)-r)...(Int(x)+r) where j>=0 && j<page.width {
                        let s=i*page.width+j, d=hypot(x-Double(j),y-Double(i))
                        let value=UInt8(clamping:Int((d-thickness/2+0.5)*255))
                        page.pixels[s]=min(page.pixels[s],value)
                    }
                }
            }
        }
    }
    mutating func rect(_ x:Int,_ y:Int,_ w:Int,_ h:Int){
        stroke([(x,y),(x+w,y-1),(x+w+1,y+h),(x,y+h),(x,y)])
    }
    mutating func ellipse(_ x:Int,_ y:Int,_ w:Int,_ h:Int) {
        var pts=[(Int,Int)]()
        for i in 0...75 {
            let a=Double(i)*2*Double.pi/75
            pts.append((x+Int(cos(a)*Double(w)),y+Int(sin(a)*Double(h))))
        }
        stroke(pts)
    }
    mutating func paste(_ ink:Gray,_ at:(Int,Int)) {
        for y in 0..<ink.height where at.1+y<page.height {
            for x in 0..<ink.width where at.0+x<page.width {
                let i=(y+at.1)*page.width+(x+at.0)
                page.pixels[i]=min(page.pixels[i],ink.pixels[y*ink.width+x])
            }
        }
    }
    static func samples(_ sheet:Gray) throws -> [(String,Gray)] {
        var f=Pen()
        f.stroke([(32,164),(318,159)])
        f.stroke([(289,141),(318,159),(289,178)])
        var a=Pen()
        a.stroke([(91,330),(86,80),(74,105)])
        a.stroke([(86,80),(99,101)])
        a.stroke([(73,317),(426,320),(401,305)])
        a.stroke([(426,320),(398,336)])
        a.stroke([(93,303),(155,150),(258,152),(389,90)])
        var b=Pen()
        b.rect(123,179,80,61)
        b.stroke([(57,243),(354,243)])
        b.stroke([(162,208),(162,341),(145,320)])
        b.stroke([(162,341),(180,319)])
        b.stroke([(165,205),(367,203),(350,189)])
        b.stroke([(367,203),(349,219)])
        var q=Pen()
        q.rect(50,80,190,174)
        var c=Pen()
        c.ellipse(135,133,82,80)
        var r=Pen()
        r.stroke([(49,153),(110,153),(110,85),(174,85),(174,153),(276,153),(276,329),(153,329)])
        r.stroke([(130,329),(49,329),(49,153)])
        r.stroke([(129,307),(130,351)])
        r.stroke([(153,294),(153,362)])
        let formula=sheet.crop(Box(450,1275,770,1395))
        let hand=formula.crop(formula.inkBox()!)
        var aa=a
        aa.paste(try hand.resized(174,44),(505,145))
        var two=Pen()
        two.paste(try hand.resized(174,44),(50,145))
        two.paste(try hand.resized(174,44),(640,148))
        var s=Pen()
        s.stroke([(92,115),(101,137),(111,162),(126,132),(141,112)])
        s.ellipse(166,162,10,15)
        s.stroke([(154,96),(163,89),(175,92),(173,105),(156,117),(179,115)])
        var t=Pen()
        t.stroke([(92,115),(101,137),(111,162),(126,132),(141,112)])
        t.ellipse(166,162,10,15)
        var u=Pen()
        u.stroke([(92,115),(101,137),(111,162),(126,132),(141,112)])
        u.stroke([(154,96),(163,89),(175,92),(173,105),(156,117),(179,115)])
        var e=Pen()
        e.stroke([(80,95),(40,96),(39,159),(80,157)])
        e.stroke([(41,125),(67,124)])
        e.stroke([(89,135),(88,179)])
        e.stroke([(111,149),(89,162),(111,178)])
        var lineOnly=Pen()
        lineOnly.stroke([(50,120),(563,122)])
        var triangle=Pen()
        triangle.stroke([(63,301),(378,305),(375,139),(61,301)])
        let caption=sheet.crop(Box(79,247,630,316))
        var mixed=Pen()
        mixed.paste(caption,(21,142))
        mixed.paste(try t.page.crop(t.page.inkBox()!).resized(82,67),(594,139))
        var stacked=a
        stacked.paste(try hand.resized(174,44),(505,145))
        stacked.paste(try e.page.crop(e.page.inkBox()!).resized(47,61),(520,226))
        var small=Pen()
        small.paste(try a.page.crop(a.page.inkBox()!).resized(130,96),(120,121))
        var cjk=Pen()
        // 力, in two uneven Pencil-like strokes
        cjk.stroke([(30,160),(83,157),(81,183),(78,196),(69,191)])
        cjk.stroke([(53,142),(52,162),(48,178),(43,186),(29,198)])
        var equation=cjk
        equation.paste(try hand.resized(174,44),(123,145))
        var en=Pen()
        // "Force" written one stroke at a time.
        en.stroke([(35,165),(39,112),(74,110)])
        en.stroke([(35,135),(64,133)])
        en.ellipse(85,148,13,16)
        en.stroke([(110,132),(108,164),(111,146),(118,136),(126,133)])
        en.stroke([(157,136),(150,132),(141,136),(134,151),(135,159),(143,164),(158,157)])
        en.stroke([(169,149),(186,146),(188,138),(182,133),(176,135),(168,145),(165,155),(169,163),(181,164),(193,157)])
        var together=cjk
        together.paste(en.page.crop(en.page.inkBox()!),(123,142))
        together.paste(try hand.resized(180,48),(340,145))
        var trueNabla=s
        trueNabla.stroke([(92,115),(140,112)])
        var boxed=Pen()
        boxed.rect(60,102,310,143)
        boxed.paste(try hand.resized(174,44),(117,152))
        return [("smallChart",small.page),("adjacentRows",stacked.page),("caption",mixed.page),
                ("cjk",cjk.page),("force",en.page),("forceAndLaw",equation.page),("allThree",together.page),
                ("nabla",trueNabla.page),("boxAndLaw",boxed.page),("arrow",f.page),("axes",a.page),("body",b.page),("square",q.page),("circle",c.page),
                ("circuit",r.page),("axesAndLaw",aa.page),("columns",two.page),("v02",s.page),
                ("v0",t.page),("v2",u.page),("Ek",e.page),("underline",lineOnly.page),("triangle",triangle.page)]
    }
}
@main struct QualityProbe {
    /// This is a fixed regression suite, not a handwriting accuracy statistic.
    /// Accept the two plausible forms of the isolated, unlabelled v₀ only
    /// when the review marker is present. Do not make that exception in context.
    static func check(_ name:String,_ page:InkPage) throws {
        let fragments=Array(page.rows.joined())
        let words=fragments.map{ f in f.kind == .ink ? "[ink]" : f.value }
        let positions=fragments.map{$0.frame}
        let valid=positions.allSatisfy{r in r.minX>=0 && r.minY>=0 && r.maxX<=1.00001 && r.maxY<=1.00001 && r.width>0 && r.height>0}
        let speed=#"v_{0}=12\,\mathrm{m}\,\mathrm{s}^{-1}"#
        let kinematics="v^{2}=v_{0}^{2}+2as"
        let gravity=#"g=9.81\,\mathrm{m}\,\mathrm{s}^{-2}"#
        let kinetic=#"E_{k}=\frac{1}{2}mv^{2}"#
        let expected:[String]
        switch name {
        case "smallChart","boxAndLaw","arrow","axes","body","square","circle","circuit","underline","triangle":
            expected=["[ink]"]
        case "adjacentRows":expected=["[ink]","F=ma","E_{k}"]
        case "axesAndLaw":expected=["[ink]","F=ma"]
        case "columns":expected=["F=ma","F=ma"]
        case "caption":expected=["初速度","Initial velocity","v_{0}"]
        case "cjk":expected=["力"]
        case "force":expected=["Force"]
        case "forceAndLaw":expected=["力","F=ma"]
        case "allThree":expected=["力","Force","F=ma"]
        case "nabla":expected=[#"\nabla_{0}^{2}"#]
        case "v02":expected=["v_{0}^{2}"]
        case "v2":expected=["v^{2}"]
        case "v0","h05":
            expected=words.first=="v_{0}" ? ["v_{0}"]:["V_{0}"]
            guard page.reviewCount==1 else {throw InkError.problem("Unmarked ambiguity in "+name)}
        case "Ek":expected=["E_{k}"]
        case "worksheet":
            expected=["匀加速直线运动","Constant acceleration","初速度","Initial velocity",speed,kinematics,
                      "重力加速度",gravity,"动能","Kinetic energy",kinetic,"牛顿第二定律","F=ma"]
            guard page.rows.count==7 else {throw InkError.problem("Lost row in worksheet")}
        case "03-bilingual","04-cursive":expected=["初速度与动能","Initial velocity and kinetic energy"]
        case "01-math","h00","z00":expected=[kinematics]
        case "02-units","h01","z01":expected=[gravity]
        case "h02":expected=[kinetic]
        case "h03","z04":expected=["F=ma"]
        case "h04","z03":expected=[speed]
        case "h06":expected=[#"\mathrm{m}\,\mathrm{s}^{-2}"#]
        case "z02":expected=[#"E_{\mathrm{k}}=\frac{1}{2}mv^{2}"#]
        case "z05":expected=[#"x=x_{0}+v_{0}t+\frac{1}{2}at^{2}"#]
        case "z06":expected=[#"F=G\frac{m_{1}m_{2}}{r^{2}}"#]
        case "z07":expected=["E=mc^{2}"]
        case "z08":expected=[#"\Delta E_{\mathrm{p}}=mg\Delta h"#]
        case "z09":expected=[#"a=\frac{v-u}{t}"#]
        case "z10":expected=["2x+3=5"]
        case "z11":expected=["I_{1}+I_{2}=I_{3}"]
        case "z12":expected=[#"\lambda=\frac{v}{f}"#]
        case "z13":expected=[#"s=ut+\frac{1}{2}at^{2}"#]
        case "z14":expected=["P=I^{2}R"]
        case "z15":expected=[#"v_{\operatorname*{max}}=\omega A"#]
        default:throw InkError.problem("Unknown fixture "+name)
        }
        guard words==expected,valid,!page.truncated,
              fragments.allSatisfy({!$0.source.isEmpty}),
              fragments.allSatisfy({!$0.value.contains("=") || $0.kind == .formula}) else {
            throw InkError.problem("Mismatch in "+name+" – expected "+expected.description+" got "+words.description)
        }
        if name=="columns" || name=="axesAndLaw" {
            guard positions[0].maxX<positions[1].minX,positions[1].minX>=0.50 else {
                throw InkError.problem("Shifted second column in "+name)
            }
        }
    }
    static func main() async throws {
        let base=URL(fileURLWithPath:"物理板书.swiftpm/Assets")
        let engine=PageEngine(assets:base)
        let root=URL(fileURLWithPath:"tmp/quality")
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        let sheet=try Gray.decode(Data(contentsOf:base.appendingPathComponent("Trial.png")))
        var samples=try Pen.samples(sheet)
        samples.append(("worksheet",sheet))
        let lines=CommandLine.arguments.contains("--bundled-only") ? [] : ((try? FileManager.default.contentsOfDirectory(atPath:"tests/fixtures")) ?? [])
        for file in lines.sorted() where file.hasRx(#"^(?:0[1-4]-[a-z]+|h0[0-6]|z(?:0[0-9]|1[0-5]))\.png$"#) {
            let path=URL(fileURLWithPath:"tests/fixtures/"+file)
            samples.append((path.deletingPathExtension().lastPathComponent,try Gray.decode(Data(contentsOf:path))))
        }
        for (name,g) in samples {
            let p=try await engine.parse(g)
            let p2=try await engine.parse(g)
            precondition(p.plain==p2.plain)
            let info=p.rows.map{row in row.map{f in f.kind.rawValue+"〈"+f.value+"〉"+(f.showCheck ? "*":"")}.joined(separator:" ")}.joined(separator:" | ")
            print(name,info)
            if CommandLine.arguments.contains("--save-fixtures") {try g.png()?.write(to:root.appendingPathComponent(name+".png"))}
            try check(name,p)
        }
        print("Passed",samples.count,"synthetic fixtures, repeated with the cache enabled.")
    }
}

import AppKit
import Foundation
import WebKit

/// Standalone geometry and OCR stress test. The ground truth below does not
/// call the app's spelling normalizer or equation library. The only inputs are
/// an in-memory page of explicitly supplied TeX and drawn negative controls.
/// This tests the current local WebKit and recognizer pair, not human accuracy.
@main struct FreeFormulaProbe {
    struct Example {
        let tex:String
        let w:Int, h:Int
        init(_ tex:String,_ w:Int,_ h:Int) {self.tex=tex;self.w=w;self.h=h}
    }
    static let first:[Example]=[
        .init(#"v_{0}^{2}"#,68,69),
        .init(#"V_{O}^{2}"#,72,69),
        .init(#"E=mc^{2}"#,194,56),
        .init(#"F=ma"#,173,43),
        .init(#"E=\frac{\frac{F}{A}}{\frac{\Delta L}{L}}"#,183,139),
        .init(#"E=\frac{FL}{A\Delta L}"#,200,101),
        .init(#"\frac{1}{2}"#,48,97),
        .init(#"\int_{0}^{12}x\,\mathrm{d}x"#,181,96),
        .init(#"\int_{-1}^{2}x^{2}\,\mathrm{d}x"#,225,98),
        .init(#"x=\frac{-b\pm\sqrt{b^2-4ac}}{2a}"#,292,108),
        .init(#"F=G\frac{m_{1}m_{2}}{r^{2}}"#,206,104),
        .init(#"\alpha+\beta=\gamma"#,208,43),
        .init(#"{}^{238}_{92}\mathrm{U}\to{}^{234}_{90}\mathrm{Th}+{}^{4}_{2}\mathrm{He}"#,338,56),
        .init(#"\sum_{i=1}^{n}i"#,122,116),
        .init(#"\sqrt{1+x^2}"#,184,60)
    ]
    static let challengeCases:[Example]=[
        .init(#"U_{O}^{3}"#,79,76),
        .init(#"U_{0}^{3}"#,79,76),
        .init(#"I_{O}"#,57,64),
        .init(#"I_{0}"#,57,64),
        .init(#"a_{2}^{5}"#,76,77),
        .init(#"\sum_{j=1}^{p}j^{3}"#,191,107),
        .init(#"\sum_{r=1}^{N}(2r+1)"#,289,112),
        .init(#"\sum_{i=0}^{b}bi"#,192,111),
        .init(#"\sum_{n=1}^{N}n"#,154,106),
        .init(#"\sum m_{k=0}^{m}k^{2}"#,223,106),
        .init(#"{}^{226}_{88}\mathrm{Ra}\to{}^{222}_{86}\mathrm{Rn}+{}^{4}_{2}\mathrm{He}"#,339,58),
        .init(#"{}^{32}_{15}\mathrm{P}\to{}^{32}_{16}\mathrm{S}+{}^{0}_{-1}\mathrm{e}"#,326,63),
        .init(#"K=\frac{\frac{P}{Q}}{\frac{S}{T}}"#,170,146),
        .init(#"\frac{12}{35}"#,84,110),
        .init(#"T=\frac{2\pi}{\omega}"#,137,102)
    ]
    static let variants:[Example]=[
        .init(#"u_{1}^{3}"#,61,76),
        .init(#"V_{0}^{2}"#,73,66),
        .init(#"E_{k}=\frac{1}{2}mv^{2}"#,213,96),
        .init(#"F=kx"#,141,41),
        .init(#"R=\frac{\frac{a}{b}}{\frac{c}{d}}"#,164,133),
        .init(#"\frac{\Delta x}{\Delta t}"#,86,115),
        .init(#"\frac{7}{9}"#,49,92),
        .init(#"\int_{1}^{3}t^{2}\,\mathrm{d}t"#,204,92),
        .init(#"\int_{0}^{\pi}\sin x\,\mathrm{d}x"#,241,86),
        .init(#"y=\frac{-q+\sqrt{q^2-4pr}}{2p}"#,301,111),
        .init(#"I=\frac{V}{R}"#,135,92),
        .init(#"\lambda=\frac{v}{f}"#,118,94),
        .init(#"{}^{14}_{6}\mathrm{C}\to{}^{14}_{7}\mathrm{N}+{}^{0}_{-1}\mathrm{e}"#,316,59),
        .init(#"\sum_{k=0}^{m}k^{2}"#,165,108),
        .init(#"\sqrt{x^{2}+y^{2}}"#,198,67)
    ]
    static let root=URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
    static let assets=root.appendingPathComponent("物理板书.swiftpm/Assets")
    static let args=Set(CommandLine.arguments.dropFirst())
    static let extended=args.contains("--extended")
    static let challenge=args.contains("--challenge")
    static let writeOnly=args.contains("--emit-only")
    static let out=root.appendingPathComponent("tmp/free-formulas/"+(challenge ? "challenge":extended ? "extended":"main"))
    static let size=CGSize(width:1100,height:940)
    static let scales:[Double]=challenge ? [3,1.5]:extended ? [3,2,1.5]:[3]
    static func verify(_ yes:Bool,_ message:String)throws {
        if !yes {throw InkError.problem(message)}
    }
    // Ignore font choice, TeX spacing and ordering of a single pair of
    // scripts. Never collapse variables, case, signs, O/0 or distinct commands.
    static func key(_ source:String)->String {
        var s=source
        func sub(_ pattern:String,_ replacement:String) {
            s=s.replacingOccurrences(of:pattern,with:replacement,options:.regularExpression)
        }
        sub(#"\\(?:mathrm|mathbf|mathit|mathsf|mathnormal|text)\{([A-Za-z]+)\}"#,"$1")
        sub(#"\\(?:limits|nolimits|left|right|displaystyle|textstyle)(?![A-Za-z])"#,"")
        sub(#"\\[,!;: ]"#,"")
        sub(#"\\[dt]frac(?![A-Za-z])"#,#"\\frac"#)
        sub(#"\\rightarrow(?![A-Za-z])"#,#"\\to"#)
        sub(#"([\^_])([A-Za-z0-9])"#,"$1{$2}")
        sub(#"\^\{([^{}]+)\}_\{([^{}]+)\}"#,"_{$2}^{$1}")
        // Keep TeX control-word boundaries when dropping display whitespace.
        sub(#"\\([A-Za-z]+)\s+"#,#"\\$1|"#)
        return s.filter{!$0.isWhitespace}
    }
    static func region(_ i:Int,_ e:Example)->CGRect {
        let x=CGFloat((i%3)*363)+180,y=CGFloat((i/3)*180)+90
        return CGRect(x:x-CGFloat(e.w)/2,y:y-CGFloat(e.h)/2,width:CGFloat(e.w),height:CGFloat(e.h))
    }
    static func raster(_ pdf:Data)throws->Gray {
        guard let provider=CGDataProvider(data:pdf as CFData),let doc=CGPDFDocument(provider),
              let pg=doc.page(at:1),let g=CGContext(data:nil,width:3300,height:2820,bitsPerComponent:8,
                  bytesPerRow:0,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue)
              else {throw InkError.problem("Cannot rasterize test PDF")}
        g.scaleBy(x:3,y:3)
        g.setFillColor(gray:1,alpha:1);g.fill(.init(origin:.zero,size:size));g.drawPDFPage(pg)
        guard let image=g.makeImage() else {throw InkError.problem("Missing test raster")}
        return try Gray(image:image,maxSide:4000)
    }
    struct Input {
        let id:String,expected:String,image:Gray
        let control:String
        init(_ name:String,_ expected:String,_ image:Gray,_ control:String="") {
            self.id=name;self.expected=expected;self.image=image;self.control=control
        }
    }
    static func line(_ fields:[String])->String {
        fields.map{$0.replacingOccurrences(of:"\t",with:" ").replacingOccurrences(of:"\n",with:" ↵ ")}.joined(separator:"\t")
    }
    static func save(_ rows:[String],_ file:String)throws {
        try (rows.joined(separator:"\n")+"\n").write(to:out.appendingPathComponent(file),atomically:true,encoding:.utf8)
    }
    @MainActor static func page(_ examples:[Example],offset:Int,renderer:InkRenderer,layout:inout [String])async throws->[Input] {
        let items=examples.enumerated().map{ i,e in
            Fragment(kind:.formula,text:e.tex,latex:e.tex,note:"",source:Data(),
              frame:region(i,e).applying(.init(scaleX:1/size.width,y:1/size.height)))
        }
        let p=InkPage(rows:items.map{[$0]})
        let result=try await renderer.render(p,size:size)
        let pdfName=offset==0 ? "original.pdf":"variants.pdf"
        try result.pdf.write(to:out.appendingPathComponent(pdfName))
        try verify(result.failed.isEmpty && result.items.count==items.count,"Known formula failed to render")
        try verify(p.plain==examples.map{"$"+$0.tex+"$"}.joined(separator:"\n"),"Formula copy changed")
        let g=try raster(result.pdf)
        _=try await renderer.web.evaluateJavaScript("document.querySelectorAll('.ink-box').forEach(el=>{el.style.overflow='visible'})")
        let config=WKPDFConfiguration();config.rect=CGRect(origin:.zero,size:size);config.allowTransparentBackground=true
        let full=try raster(try await renderer.web.pdf(configuration:config))
        var inputs=[Input]()
        for (i,e) in examples.enumerated() {
            let a=region(i,e).applying(.init(scaleX:3,y:3)).integral
            let frame=Box(Int(a.minX),Int(a.minY),Int(a.maxX),Int(a.maxY))
            let read=frame.expanded(25,25)
            guard let b=g.inkBox(read),let raw=full.inkBox(read) else {throw InkError.problem("Blank formula \(i+offset)")}
            let clip=max(abs(b.l-raw.l),abs(b.t-raw.t),abs(b.r-raw.r),abs(b.b-raw.b))
            let name=String(format:"f%02d",i+offset)
            let ratio=100*Double(b.height)/Double(frame.height)
            let fields=[name,e.tex,String(e.w),String(e.h),String(b.width),String(b.height),String(format:"%.2f",ratio),String(clip)]
            layout.append(line(fields))
            inputs.append(Input(name,e.tex,g.crop(b,margin:26)))
        }
        return inputs
    }
    // Explicit geometry without any external input files.
    static func negatives()throws->[Input] {
        var items=[Input]()
        func draw(_ id:String,_ control:String,_ block:(CGContext)->Void)throws {
            guard let ctx=CGContext(data:nil,width:560,height:360,bitsPerComponent:8,bytesPerRow:0,
                space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else {throw InkError.problem("Cannot draw control")}
            ctx.setFillColor(gray:1,alpha:1);ctx.fill(CGRect(x:0,y:0,width:560,height:360))
            ctx.setLineWidth(5);ctx.setLineJoin(.round);ctx.setLineCap(.round)
            ctx.setStrokeColor(gray:0,alpha:1);ctx.setFillColor(gray:0,alpha:1)
            block(ctx)
            guard let cg=ctx.makeImage() else {throw InkError.problem("Control raster failed")}
            items.append(Input("n-"+id,"",try Gray(image:cg),control))
        }
        func path(_ g:CGContext,_ xy:CGFloat...) {
            g.beginPath();g.move(to:.init(x:xy[0],y:xy[1]))
            for i in stride(from:2,to:xy.count,by:2) {g.addLine(to:.init(x:xy[i],y:xy[i+1]))}
            g.strokePath()
        }
        func glyph(_ g:CGContext,_ value:String,_ y:CGFloat,_ em:CGFloat=64) {
            let font=NSFont(name:"Helvetica",size:em) ?? NSFont.systemFont(ofSize:em)
            let run=CTLineCreateWithAttributedString(NSAttributedString(string:value,attributes:[.font:font,.foregroundColor:NSColor.black]))
            let bounds=CTLineGetBoundsWithOptions(run,[.useGlyphPathBounds])
            g.textMatrix = .identity;g.textPosition=CGPoint(x:280-bounds.midX,y:y-bounds.midY)
            CTLineDraw(run,g)
        }
        try draw("empty","blank"){_ in}
        try draw("digits-no-rule","noMath"){g in glyph(g,"1",254);glyph(g,"2",106)}
        try draw("letters-no-rule","noMath"){g in glyph(g,"F",258);glyph(g,"A",102)}
        try draw("column","noMath"){g in
            for (i,s) in ["S","P","E","E","D"].enumerated(){glyph(g,s,300-CGFloat(i)*60,51)}
        }
        try draw("subtotal","noFraction"){g in glyph(g,"125",232);path(g,168,180,392,180)}
        try draw("separator","noFraction"){g in path(g,55,180,505,180)}
        try draw("graph","ink"){g in
            path(g,65,312,65,42,501,42);path(g,56,299,65,312,74,299)
            path(g,488,52,501,42,488,32)
            path(g,65,42,148,107,223,95,365,240,485,287)
            for x in stride(from:125,through:425,by:60){path(g,CGFloat(x),36,CGFloat(x),48)}
        }
        try draw("circuit","ink"){g in
            path(g,252,285,90,285,90,72,221,72)
            path(g,302,285,477,285,477,72,338,72)
            path(g,252,236,252,335);path(g,302,256,302,314)
            g.stroke(CGRect(x:221,y:43,width:117,height:58))
        }
        try draw("pendulum","ink"){g in
            path(g,112,310,447,310);path(g,275,310,380,115)
            g.strokeEllipse(in:CGRect(x:365,y:65,width:49,height:49))
            g.setLineDash(phase:0,lengths:[9,12]);path(g,275,300,275,57)
        }
        try draw("incline","ink"){g in
            path(g,62,62,480,62,480,290,62,62)
            path(g,206,141,174,202,252,245,285,184)
            path(g,228,190,228,89);path(g,216,106,228,89,240,106)
        }
        return items
    }
    struct Counts {
        var total=0,correct=0,preserved=0,warning=0,silent=0
        mutating func mark(_ result:String) {
            total+=1
            switch result {
            case "pass":correct+=1
            case "ink":preserved+=1
            case "warn":warning+=1
            default:silent+=1
            }
        }
        var summary:String {"pass \(correct)/\(total)   preserved \(preserved)   flagged errors \(warning)   silent errors \(silent)"}
    }
    @MainActor static func run()async throws->Int32 {
        let valid:Set<String>=["--extended","--challenge","--report","--emit-only"]
        try verify(args.isSubset(of:valid),"Only --extended, --challenge, --report and --emit-only are supported")
        try verify(!(challenge && extended),"Choose either --extended or --challenge")
        try verify(key(#"A\rightarrow{}B"#)==key(#"A\to{}B"#) && key(#"A\leftarrow{}B"#) != key(#"A\to{}B"#),"Arrow normalization failure")
        try verify(key("V_{O}^{2}") != key("V_{0}^{2}") && key("V_{0}^{2}") != key("v_{0}^{2}"),"Case or letter lost")
        try verify(key(#"\frac{F}{A}"#) != key(#"\frac{A}{F}"#) && key(#"\Delta L"#) != key(#"\triangle L"#),"Equation order or symbol lost")
        try verify(key(#"\sum_{i=1}^{n}i"#) == key(#"\sum\limits_{i=1}^{n}i"#) && key("x^2")==key("x^{2}"),"Style normalization failure")
        try verify(key(#"{}^{14}_{6}\mathrm{C}"#)==key(#"{}_{6}^{14}\mathbf{C}"#),"Isotope normalization failure")
        let source=out.appendingPathComponent("source")
        try FileManager.default.createDirectory(at:source,withIntermediateDirectories:true)
        let renderer=InkRenderer(assets:assets)
        var layout=["case\texpected\tboxWidthPt\tboxHeightPt\tinkWidthPx\tinkHeightPx\theightPct\tclipPx"]
        var inputs=try await page(challenge ? challengeCases:first,offset:0,renderer:renderer,layout:&layout)
        if extended {inputs+=try await page(variants,offset:first.count,renderer:renderer,layout:&layout)}
        try save(layout,"layout.tsv")
        let clips=layout.dropFirst().filter{!$0.hasSuffix("\t0")}.count
        print("LAYOUT",inputs.count,"clipped boxes",clips)
        if !challenge {inputs+=try negatives()}
        for input in inputs {
            guard let png=input.image.png() else {throw InkError.problem("PNG encoding failed")}
            try png.write(to:source.appendingPathComponent(input.id+".png"))
        }
        print("SOURCE",source.path);fflush(stdout)
        if writeOnly {return clips==0 ? 0:1}
        let engine=PageEngine(assets:assets)
        var rows=["case\tscale\texpectedOrControl\tresult\tkinds\trows\tparts\tvertical\ttranscription\tnotes"]
        var stats=[String:Counts]()
        for item in inputs {
            for scale in scales {
                let sample=scale==3 ? item.image:try item.image.resized(Int(Double(item.image.width)*scale/3),Int(Double(item.image.height)*scale/3))
                let p=try await engine.parse(sample)
                let fields=Array(p.rows.joined()),printed=fields.filter{$0.kind != .ink}
                let ok:Bool
                let group:String
                if item.control.isEmpty {
                    // A split expression is not an intact formula, even if
                    // concatenating all surviving characters looks plausible.
                    ok=fields.count==1 && fields[0].kind == .formula && key(fields[0].value)==key(item.expected)
                    group=challenge ? "challenge":item.id<"f15" ? "original":"variants"
                } else {
                    group="negative"
                    switch item.control {
                    case "blank":ok=fields.isEmpty
                    case "ink":ok=printed.isEmpty && !fields.isEmpty
                    case "noMath":ok=printed.allSatisfy{$0.kind == .text && $0.text.range(of:#"[=+^_√≈×÷∝≤≥⁰¹²³⁴⁵⁶⁷⁸⁹₀-₉∫∑/½]|\\(?:frac|sqrt)"#,options:.regularExpression)==nil}
                    case "noFraction":ok=printed.allSatisfy{!$0.value.contains("frac") && !$0.value.contains("/")}
                    default:throw InkError.problem("Unknown control")
                    }
                }
                let result=ok ? "pass":printed.isEmpty ? "ink":fields.contains(where:{$0.showCheck}) ? "warn":"silent"
                let bucket=group+"-"+String(scale)
                stats[bucket,default:Counts()].mark(result)
                let values=[item.id,String(scale),item.control.isEmpty ? item.expected:item.control,result,
                    fields.map{$0.kind.rawValue}.joined(separator:","),String(p.rows.count),String(fields.count),
                    String(fields.contains(where:{$0.inColumn})),p.plain,fields.map{$0.note}.filter{!$0.isEmpty}.joined(separator:" | ")]
                rows.append(line(values))
                if result != "pass" {print(rows.last!);fflush(stdout)}
            }
        }
        try save(rows,"results.tsv")
        var summary=["LAYOUT \(layout.count-1)   clipped boxes \(clips)"]
        for name in stats.keys.sorted() {summary.append(name+"   "+stats[name]!.summary)}
        try save(summary,"summary.txt")
        print(summary.joined(separator:"\n"))
        print("REPORT",out.path)
        return args.contains("--report") || (clips==0 && stats.values.allSatisfy{$0.correct==$0.total}) ? 0:1
    }
    @MainActor static func main() {
        let app=NSApplication.shared;app.setActivationPolicy(.accessory)
        Task { @MainActor in do {let status=try await run();exit(status)} catch {print("ERROR",error);exit(2)} }
        app.run()
    }
}

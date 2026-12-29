import Foundation
import AppKit
import WebKit

/// Real WKWebView render with fixed inputs. No recognition is performed.
@main struct InkFitProbe {
    static let sheet = CGSize(width:1194, height:834)
    struct Input {
        let key:String, fragment:Fragment, region:CGRect
        init(_ name:String, _ tex:String, _ x:Int, _ y:Int, _ w:Int, _ h:Int, _ kind:ContentKind = .formula) {
            key=name
            region=CGRect(x:x,y:y,width:w,height:h)
            fragment=Fragment(kind:kind,text:tex,latex:tex,note:"",source:Data(),
                              frame:region.applying(.init(scaleX:1/sheet.width,y:1/sheet.height)))
        }
    }
    static let samples = [
        Input("cn","匀加速直线运动",32,30,187,28,.text),
        Input("en","Constant acceleration",261,30,223,28,.text),
        Input("force","F=ma",531,28,124,29),
        Input("speed",#"v_{0}=12\,\mathrm{m}\,\mathrm{s}^{-1}"#,701,27,216,32),
        Input("gravity",#"g=9.81\,\mathrm{m}\,\mathrm{s}^{-2}"#,941,26,222,35),
        Input("v0","v_{0}",32,103,30,25),
        Input("x2","x^{2}",100,102,27,27),
        Input("ek","E_{k}",165,103,39,25),
        Input("m/s",#"\mathrm{m}\,\mathrm{s}^{-2}"#,247,100,80,32),
        Input("accel","v^2=v_0^2+2as",366,97,192,36),
        Input("x0","x=x_0+v_0t+\\frac{1}{2}at^2",604,97,261,37),
        Input("energy",#"E_{k}=\frac{1}{2}mv^2"#,908,96,154,39),
        Input("p","p=mv",1089,100,75,30),
        Input("E",#"E_{k}=\frac{1}{2}mv^2"#,32,181,183,68),
        Input("wave",#"\lambda=\frac{v}{f}"#,285,186,109,58),
        Input("a",#"a=\frac{v-u}{t}"#,473,181,142,66),
        Input("grav",#"F=G\frac{m_1m_2}{r^2}"#,679,181,223,68),
        Input("period",#"T=2\pi\sqrt{\frac{\ell}{g}}"#,960,181,198,68),
        Input("cap",#"C=\frac{\varepsilon_0 A}{d}"#,32,305,136,35),
        Input("electric",#"E=\frac{1}{4\pi\varepsilon_0}\frac{Q}{r^2}"#,206,300,193,44),
        Input("integral",#"W=\int_{x_1}^{x_2}F(x)\,\mathrm{d}x"#,463,302,207,43),
        Input("sigma",#"\sigma=\sqrt{\frac{\sum_{i=1}^{n}(x_i-\bar{x})^2}{n}}"#,732,291,265,63),
        Input("vec",#"\vec F=m\vec a"#,1045,305,110,36),
        Input("long",#"v^{2}=u^{2}+2as=12^{2}+2\times9.81\times8.4=308.808\,\mathrm{m}^{2}\,\mathrm{s}^{-2}"#,32,403,666,36),
        Input("suv",#"s=ut+\frac{1}{2}at^2"#,760,399,173,43),
        Input("unit",#"a=9.81\,\text{m s}^{-2}"#,988,399,175,43),
        Input("quadratic",#"x=\frac{-b\pm\sqrt{b^2-4ac}}{2a}"#,32,494,249,56),
        Input("angular",#"v_{\max}=\omega A"#,348,502,160,35),
        Input("system",#"\begin{aligned}v&=u+at\\s&=ut+\tfrac{1}{2}at^2\end{aligned}"#,582,479,194,89),
        Input("trig",#"\sin^2\theta+\cos^2\theta=1"#,850,500,283,42),
        Input("solid",#"m_1u_1+m_2u_2=m_1v_1+m_2v_2"#,32,612,351,27),
        Input("res",#"\frac{1}{R}=\frac{1}{R_1}+\frac{1}{R_2}"#,438,611,170,31),
        Input("field",#"B=\frac{\mu_0I}{2\pi r}"#,666,610,103,32),
        Input("cn2","做功与动能",827,614,128,26,.text),
        Input("italic","Kinetic energy",992,615,164,26,.text),
        Input("tight",#"E=mc^2"#,32,696,63,19),
        Input("f1",#"F_1+F_2=F_3"#,120,696,104,19),
        Input("magn",#"F=BIL\sin\theta"#,258,696,117,19),
        Input("cn3","力",397,696,19,19,.text),
        Input("caps","Force",432,696,55,19,.text),
        Input("small",#"F=ma"#,504,696,59,19),
        Input("hf",#"E=hf"#,583,696,49,19),
        Input("sqrt",#"v=\sqrt{2gh}"#,655,696,89,19),
        Input("radian",#"\omega=2\pi f"#,788,696,105,19),
        Input("kin",#"E_k=\frac12mv^2"#,924,694,84,25),
        Input("sin",#"n=\frac{\sin i}{\sin r}"#,1050,693,92,27),
        Input("broken",#"\unknownCommand{a}"#,32,764,101,30),
        Input("empty",#"\boxed{}"#,174,764,50,30),
        Input("phantom",#"\phantom{a}"#,272,764,67,30),
        Input("unicode","�",394,764,36,30),
        Input("square","□",470,764,38,30),
        Input("white",#"\textcolor{white}{12}"#,549,764,59,30),
        Input("emptyRoot",#"\sqrt{}"#,659,764,61,30),
        Input("emptyFrac",#"\frac{}{}"#,777,764,57,30),
        Input("hidden",#"\hspace{1em}"#,894,764,60,30),
        Input("lonely",#"="#,1021,774,22,9),
        Input("last",#"y=x^2"#,1094,765,100,30)
    ]
    static let edges:[Input] = {
        let formulas = [
            "p", "q", "f", "j", "v_{x}", "v_{y}", "g_{0}", "p_{1}", "f_{2}", "F_{\\mathrm{max}}",
            "\\alpha", "\\beta", "\\rho", "\\omega", "\\Delta t", "\\mu_{0}", "\\theta", "\\tau", "\\gamma", "\\varepsilon_0",
            "\\vec{p}", "\\hat{j}", "\\vec{v}_0", "\\bar{x}", "\\dot{x}", "\\ddot{y}", "\\vec{r}(t)", "\\Phi_B", "\\Psi_{0}", "\\Omega",
            "\\pm", "=", "+", "-", "\\times", "\\div", "\\sim", "\\propto", "\\leq", "\\geq",
            "y'","f'(x)","\\sqrt2", "\\sqrt[3]{x}", "\\tfrac{1}{2}", "\\frac12", "\\frac{\\Delta x}{\\Delta t}", "\\frac{d^2x}{dt^2}", "\\frac{1}{\\sqrt{2}}", "\\frac{1}{1+\\frac{1}{x}}",
            "a^2+b^2=c^2","\\int_0^1 x^2 dx","\\int_{-\\infty}^\\infty e^{-x^2}dx","\\sum_{k=1}^nk","P=I^2R","c=f\\lambda","a=-\\omega^2x","B=\\frac{F}{Il}","\\delta=\\theta_2-\\theta_1","\\log_{10} N",
            "g=9.81\\,\\mathrm{m\\,s^{-2}}", "G=6.67\\times10^{-11}", "E=h\\nu", "f=\\frac1T", "E=\\frac12kx^2", "\\Delta p=F\\Delta t","V=IR","F=G\\frac{Mm}{r^2}","P=\\frac{V^2}{R}","\\sin^2\\theta+\\cos^2\\theta=1",
            "力", "做功", "重力加速度", "速度 v", "Friction", "Kinetic energy","friction, g", "Physical", "时间 t", "Alpha / β"
        ]
        return formulas.enumerated().map { i, tex in
            let w:Int = (i>=40 || i%10==9) ? 98 : (i>29 ? 43:47)
            let h:Int = i<30 ? 38 : (i<40 ? 22 : (i<50 ? 66 : 27))
            return Input(String(i),tex,15+117*(i%10),16+100*(i/10),w,h,i>=70 ? .text:.formula)
        }
    }()
    static let bad = ["broken","empty","phantom","unicode","square","white","emptyRoot","emptyFrac","hidden"]
    static func bounds(_ item:Input, _ scale:CGFloat)->Box {
        let b = item.region.applying(.init(scaleX:scale,y:scale))
        return Box(Int(b.minX),Int(b.minY),Int(b.maxX),Int(b.maxY))
    }
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                let dir = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
                let target = dir.appendingPathComponent("tmp/inkfit",isDirectory:true)
                try FileManager.default.createDirectory(at:target,withIntermediateDirectories:true)
                let old = CommandLine.arguments.contains("--v1")
                let raw = CommandLine.arguments.contains("--unclipped")
                let edgeRun = CommandLine.arguments.contains("--edges")
                let prefix = (edgeRun ? "edge-" : "") + (old ? "before":(raw ? "uncropped":"after"))
                let assets = old ? target.appendingPathComponent("v1"):dir.appendingPathComponent("物理板书.swiftpm/Assets")
                let renderer = InkRenderer(assets:assets)
                let samples = edgeRun ? Self.edges : Self.samples
                let page = InkPage(rows:samples.map{[$0.fragment]})
                let start = ProcessInfo.processInfo.systemUptime
                let result = try await renderer.render(page,size:sheet)
                let end = ProcessInfo.processInfo.systemUptime
                let ident = Set(result.items.map{$0.id})
                var reportPDF=result.pdf
                if raw {
                    _=try await renderer.web.evaluateJavaScript("document.querySelectorAll('.ink-box').forEach(el=>{el.style.overflow='visible'})")
                    let full=WKPDFConfiguration()
                    full.rect=CGRect(origin:.zero,size:sheet)
                    full.allowTransparentBackground=true
                    reportPDF=try await renderer.web.pdf(configuration:full)
                }
                try reportPDF.write(to:target.appendingPathComponent(prefix+".pdf"))
                let info = try await renderer.web.evaluateJavaScript(#"""
                JSON.stringify([...document.querySelectorAll('.run')].map((el,i)=>({i,text:el.textContent,rect:el.getBoundingClientRect().toJSON(),style:el.style.cssText,old:el.querySelectorAll('.base .strut').length,modern:el.querySelectorAll('.katex-base > .katex-strut').length,html:i<16?el.outerHTML:''})))
                """#)
                try (info as? String)?.write(to:target.appendingPathComponent(prefix+"-dom.json"),atomically:true,encoding:.utf8)
                let scale:CGFloat=3
                let scaled = CGSize(width:sheet.width*scale,height:sheet.height*scale)
                guard let p=CGDataProvider(data:reportPDF as CFData), let doc=CGPDFDocument(p),
                      let pdf=doc.page(at:1),
                      let ctx=CGContext(data:nil,width:Int(scaled.width),height:Int(scaled.height),
                          bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceGray(),
                          bitmapInfo:CGImageAlphaInfo.none.rawValue) else {exit(2)}
                ctx.scaleBy(x:scale,y:scale)
                ctx.setFillColor(gray:1,alpha:1);ctx.fill(CGRect(origin:.zero,size:sheet))
                ctx.drawPDFPage(pdf)
                guard let raster=ctx.makeImage() else {exit(2)}
                let gray=try Gray(image:raster,maxSide:4096)
                var clips=0,overs=0,n=0,invalid=0,missed=0
                var occupied=[CGFloat](),leftD=[CGFloat](),centerD=[CGFloat]()
                var rows=["key,status,width,height,inkWidth,inkHeight,dx,dy,bleed"]
                for item in samples {
                    let f = bounds(item,scale)
                    let actual=gray.inkBox(f.expanded(20,20),below:202)
                    let ok=ident.contains(item.fragment.id)
                    let valid = !bad.contains(item.key)
                    if !valid {
                        if ok || actual != nil {invalid += 1; print("Invalid output",item.key,"accepted",ok)}
                        continue
                    }
                    n+=1
                    guard let b=actual,ok else {missed+=1;print("Missing",item.key);continue}
                    let bleed=CGFloat(max(0,f.l-b.l,f.t-b.t,b.r-f.r,b.b-f.b))/scale
                    let dx=CGFloat(b.l-f.l)/scale, dy=CGFloat((b.t+b.b)-(f.t+f.b))/(2*scale)
                    if bleed>0.55 {overs+=1}
                    if bleed>2 {clips+=1}
                    occupied.append(CGFloat(b.height)/CGFloat(f.height))
                    leftD.append(abs(dx));centerD.append(abs(dy))
                    let vals=[CGFloat(f.width)/scale,CGFloat(f.height)/scale,CGFloat(b.width)/scale,CGFloat(b.height)/scale,dx,dy,bleed]
                    rows.append(([item.key,"ok"]+vals.map{String(format:"%.2f",Double($0))}).joined(separator:","))
                }
                try rows.joined(separator:"\n").write(to:target.appendingPathComponent(prefix+".csv"),atomically:true,encoding:.utf8)
                let frames=samples.map{[$0.region.minX,$0.region.minY,$0.region.width,$0.region.height]}
                _=try await renderer.web.callAsyncJavaScript(#"""
                for(const [x,y,w,h] of rects) {
                  const frame=document.createElement('div');
                  frame.style.cssText='position:absolute;pointer-events:none;box-sizing:border-box;left:'+x+'px;top:'+y+'px;width:'+w+'px;height:'+h+'px;outline:0.6px solid #9bc3d4;background:#4ca7d608;z-index:9;';
                  document.body.appendChild(frame);
                }
                """#,arguments:["rects":frames],in:nil,contentWorld:.page)
                let config=WKPDFConfiguration()
                config.rect=CGRect(origin:.zero,size:sheet)
                let overlay=try await renderer.web.pdf(configuration:config)
                try overlay.write(to:target.appendingPathComponent(prefix+"-guides.pdf"))
                func median(_ a:[CGFloat])->Double { a.isEmpty ? 0:Double(a.sorted()[a.count/2]) }
                print(prefix,"valid",n,"missing",missed,"invalid painted", invalid,"overflow>0.55pt",overs,"overflow>2pt",clips)
                print(String(format:"time %.0f ms, median ink-height %.1f pct, median dx %.2f pt, dy %.2f pt",(end-start)*1000,100*median(occupied),median(leftD),median(centerD)))
                exit(old || (missed==0 && invalid==0 && overs==0) ? 0:1)
            } catch {print(error);exit(2)}
        }
        app.run()
    }
}

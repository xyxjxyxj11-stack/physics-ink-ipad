import AppKit
import WebKit
import Foundation

/// Exercise the full production Fragment → InkRenderer → WKPDF path.
/// No iPad, credentials or model weights required.
@main enum VerticalWebProbe {
    struct Row {
        let value:String, rect:CGRect
        let vertical:Bool, math:Bool
        init(_ value:String,_ x:Int,_ y:Int,_ w:Int,_ h:Int,vertical:Bool=true,math:Bool=false) {
            self.value=value
            rect=CGRect(x:x,y:y,width:w,height:h)
            self.vertical=vertical
            self.math=math
        }
    }
    static let size=CGSize(width:880,height:552)
    static let rows:[Row]=[
        Row("匀加速直线运动",28,24,48,325),
        Row("重力加速度",110,24,34,193),
        Row("物理Physics",168,24,42,312),
        Row("A2B3C4",248,24,38,204),
        Row("速度v₀",320,24,40,160),
        Row("动\n能\n守\n恒",394,24,40,192),
        Row("T i m e",478,24,34,211),
        Row("力F",543,24,20,52),
        Row("Mfjgpy",595,24,45,212),
        Row("12.05",676,24,30,155),
        Row("x²y₁",744,24,34,169),
        Row("A\u{301}B",808,24,46,110),
        Row("位移",674,243,36,125),
        Row("中A1",736,243,46,111),
        Row("热力学",808,243,18,74),
        Row("动能和势能",25,419,189,37,vertical:false),
        Row("Initial velocity",268,419,219,37,vertical:false),
        Row(#"v^2=v_0^2+2as"#,534,413,239,46,vertical:false,math:true),
        Row(#"E_k=\frac12mv^2"#,533,478,215,56,math:true),
        Row("   ",34,495,18,41),Row("�",79,495,18,41)
    ]
    @MainActor static func run() async throws {
        let root=URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
        let output=root.appendingPathComponent("tmp/vertical-web",isDirectory:true)
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        let renderer=InkRenderer(assets:root.appendingPathComponent("物理板书.swiftpm/Assets"))
        let entries = rows.map { r in
            Fragment(kind:r.math ? .formula : .text,text:r.value,latex:r.value,note:"",source:Data(),
                     frame:r.rect.applying(.init(scaleX:1/size.width,y:1/size.height)),
                     vertical:r.vertical ? true : nil)
        }
        let result = try await renderer.render(InkPage(rows:entries.map{[$0]}),size:size)
        let web = renderer.web
        guard result.failed == Set(entries.suffix(2).map{$0.id.uuidString}),
              result.items.count == 19 else { throw InkError.problem("Unexpected rejection count \(result.failed.count)") }
        let ok = try await web.callAsyncJavaScript(#"""
        const columns=[...document.querySelectorAll('.ink-column')];
        if (columns.length!==expected.length) return 'Incorrect column count: '+columns.length;
        for (const [i,c] of columns.entries()) {
          const letters=[...c.children];
          if (letters.length!==expected[i].length) return 'Incorrect glyph count: '+i;
          let prior=-Infinity;
          for (const [j,g] of letters.entries()) {
            const matrix=new DOMMatrix(g.style.transform);
            if (matrix.a<=0 || Math.abs(matrix.a-matrix.d)>1e-5 || matrix.b!==0 || matrix.c!==0) return 'Rotation or distortion';
            if (g.textContent!==expected[i][j]) return 'Incorrect order: '+i;
            const y=g.getBoundingClientRect().top;
            if (y<=prior) return 'Out of sequence: '+i;
            prior=y;
          }
        }
        return 'pass';
        """#,arguments:["expected":rows.prefix(15).map{$0.value.filter{!$0.isWhitespace}.map(String.init)}],in:nil,contentWorld:.page)
        guard (ok as? String)=="pass" else {throw InkError.problem("Unexpected geometry \(String(describing:ok))")}
        let cfg=WKPDFConfiguration()
        cfg.rect=CGRect(origin:.zero,size:size)
        cfg.allowTransparentBackground=true
        let pdf=result.pdf
        try pdf.write(to:output.appendingPathComponent("vertical.pdf"))
        _=try await web.evaluateJavaScript("document.querySelectorAll('.ink-box').forEach(e=>e.style.overflow='visible')")
        let raw=try await web.pdf(configuration:cfg)
        let scale:CGFloat=3
        func raster(_ data:Data)throws -> Gray {
            guard let p=CGDataProvider(data:data as CFData), let doc=CGPDFDocument(p), let sheet=doc.page(at:1),
                  let ctx=CGContext(data:nil,width:Int(size.width*scale),height:Int(size.height*scale),
                     bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceGray(),
                     bitmapInfo:CGImageAlphaInfo.none.rawValue)
                else { throw InkError.problem("Empty PDF") }
            ctx.scaleBy(x:scale,y:scale)
            ctx.setFillColor(gray:1,alpha:1)
            ctx.fill(CGRect(origin:.zero,size:size))
            ctx.drawPDFPage(sheet)
            guard let raster=ctx.makeImage() else { throw InkError.problem("Unable to rasterize") }
            return try Gray(image:raster,maxSide:4096)
        }
        let original=try raster(pdf), unclipped=try raster(raw)
        let t=CGAffineTransform(scaleX:scale,y:scale)
        var minHeight=1.0
        var maxOffset:CGFloat=0
        for row in rows.prefix(19) {
            let f=row.rect.applying(t)
            let frame=Box(Int(f.minX),Int(f.minY),Int(f.maxX),Int(f.maxY))
            guard let b=original.inkBox(frame,below:190),let natural=unclipped.inkBox(frame.expanded(10,10),below:190)
                else {throw InkError.problem("Missing \(row.value)")}
            guard b==natural else {throw InkError.problem("Clipping \(row.value) \(b) vs \(natural)")}
            if row.vertical && !row.math {
                let occupancy=Double(b.height)/Double(frame.height)
                minHeight=min(occupancy,minHeight)
                let offset=abs(CGFloat(b.cx-frame.cx))/scale
                maxOffset=max(offset,maxOffset)
                guard occupancy>0.90,offset<1.7 else { throw InkError.problem("Misaligned \(row.value), fill \(occupancy), offset \(offset)") }
            }
        }
        _=try await web.evaluateJavaScript("document.querySelectorAll('.ink-box').forEach(e=>e.style.cssText+=';overflow:hidden;outline:0.7px solid #8dbbc6;background:#ccffff15')")
        let guide=try await web.pdf(configuration:cfg)
        try guide.write(to:output.appendingPathComponent("vertical-guides.pdf"))
        print(String(format:"15 vertical, 4 horizontal/math, 2 invalid. No clipped boxes. Minimum vertical occupancy %.1f%%, maximum horizontal center offset %.2f pt.", minHeight*100,Double(maxOffset)))
    }
    @MainActor static func main() {
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {try await run();exit(0)} catch {print(error);exit(1)}
        }
        app.run()
    }
}

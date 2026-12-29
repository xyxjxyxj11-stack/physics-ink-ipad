import Foundation
import WebKit
import CoreText
#if os(iOS)
import UIKit
#endif

enum Assets {
    static var root:URL {
        #if SWIFT_PACKAGE
        let bundle=Bundle.module
        #else
        let bundle=Bundle.main
        #endif
        return (bundle.resourceURL ?? bundle.bundleURL).appendingPathComponent("Assets",isDirectory:true)
    }
    static func userFolder() throws -> URL {
        var dir=try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
            .appendingPathComponent("PhysicsInk",isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        var v=URLResourceValues();v.isExcludedFromBackup=true;try? dir.setResourceValues(v)
        return dir
    }
}

struct RenderResult {
    var pdf:Data
    var items:[Fragment]
    var failed:Set<String>
}
@MainActor final class InkRenderer:NSObject,WKNavigationDelegate {
    let web:WKWebView
    private let root:URL
    private var initialized=false
    private var loadedFont=""
    private var stamp=0
    private var failedLoad:String?
    private(set) var fontLabel="志莽行（备用）"
    private var dataFont:Data?
    private var systemFont=""
    private var fontKey="standard"
    init(assets:URL=Assets.root){
        root=assets.appendingPathComponent("Web",isDirectory:true)
        let cfg=WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        cfg.preferences.javaScriptCanOpenWindowsAutomatically=false
        web=WKWebView(frame:CGRect(x:0,y:0,width:1280,height:1000),configuration:cfg)
        super.init()
        web.navigationDelegate=self
        #if os(iOS)
        web.isOpaque=false;web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.overrideUserInterfaceStyle = .light
        #endif
        detectFont()
    }
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView) {
        initialized=false;loadedFont=""
    }
    func webView(_ webView:WKWebView,didFail navigation:WKNavigation!,withError error:Error){failedLoad=error.localizedDescription}
    func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){failedLoad=error.localizedDescription}
    private func detectFont(){
        #if os(iOS)
        if let folder=try? Assets.userFolder(),let d=try? Data(contentsOf:folder.appendingPathComponent("Chinese.font")),
           let label=try? Self.nameOfFont(d) {
            dataFont=d;fontKey=UUID().uuidString;fontLabel=label
            return
        }
        let names=UIFont.familyNames.flatMap{[$0]+UIFont.fontNames(forFamilyName:$0)}
        let choice=names.first{ name in
            let n=name.lowercased().replacingOccurrences(of:" ",with:"")
            return n.contains("王羲之") || n.contains("wangxizhi") || n.contains("fzwxzxs")
        }
        if let name=choice {systemFont=name;fontKey="sys-"+name;fontLabel=name}
        #endif
    }
    static func nameOfFont(_ d:Data) throws -> String {
        guard d.count<36_000_000,let provider=CGDataProvider(data:d as CFData),
              let font=CGFont(provider),let name=font.fullName as String? else {
            throw InkError.problem("字体无法读取，请使用获授权的单一 TTF 或 OTF 字体文件。")
        }
        let ct=CTFontCreateWithGraphicsFont(font,20,nil,nil)
        var chars=Array("物理力速度".utf16),glyphs=[CGGlyph](repeating:0,count:5)
        _=CTFontGetGlyphsForCharacters(ct,&chars,&glyphs,5)
        guard glyphs.contains(where:{$0>0}) else {throw InkError.problem("这份字体不含常用的中文物理用字。")}
        return name
    }
    func useFont(_ d:Data) async throws {
        let label=try Self.nameOfFont(d)
        try await ready()
        let ok=try await web.callAsyncJavaScript("return await registerType(data, '');",arguments:["data":d.base64EncodedString()],in:nil,contentWorld:.page)
        guard (ok as? Bool)==true else {throw InkError.problem("排版引擎无法加载该字体。")}
        try d.write(to:Assets.userFolder().appendingPathComponent("Chinese.font"), options:.atomic)
        fontKey=UUID().uuidString;loadedFont=fontKey;dataFont=d;systemFont="";fontLabel=label
    }
    private func ready() async throws {
        if !initialized {
            guard FileManager.default.fileExists(atPath:root.appendingPathComponent("index.html").path)
            else {throw InkError.problem("未找到离线排版资源，请使用完整安装包。")}
            initialized=true;failedLoad=nil;loadedFont=""
            web.loadFileURL(root.appendingPathComponent("index.html"),allowingReadAccessTo:root)
        }
        for _ in 0..<220 {
            try Task.checkCancellation()
            if let failedLoad {initialized=false;throw InkError.problem(failedLoad)}
            let ready=(try? await web.evaluateJavaScript("typeof layoutInk === 'function' && typeof katex === 'object'")) as? Bool
            if ready==true { return }
            try await Task.sleep(nanoseconds:35_000_000)
        }
        initialized=false
        throw InkError.problem("本地公式排版引擎未能启动。原稿已保留。")
    }
    func render(_ page:InkPage,size:CGSize) async throws -> RenderResult {
        stamp+=1;let ownStamp=stamp
        try await ready()
        try Task.checkCancellation()
        guard ownStamp==stamp else {throw CancellationError()}
        if loadedFont != fontKey {
            if dataFont != nil || !systemFont.isEmpty {
                do {
                    _=try await web.callAsyncJavaScript("return await registerType(data,name);",
                        arguments:["data":dataFont?.base64EncodedString() ?? "","name":systemFont],in:nil,contentWorld:.page)
                } catch {fontLabel="志莽行（原字体未能加载）"}
            }
            loadedFont=fontKey
        }
        let w=Int(max(480,min(1600,size.width.rounded()))),h=Int((Double(w)*size.height/max(1,size.width)).rounded())
        guard h>=64,h<=4800 else {throw InkError.problem("页面过长，请先裁切需要排版的范围。")}
        web.frame=CGRect(x:0,y:0,width:w,height:h)
        let items=Array(page.rows.joined()).filter{$0.kind != .ink && $0.frame.width>0 && $0.frame.height>0}
        let data:[[String:Any]]=items.map{v in
            ["id":v.id.uuidString,"value":v.value,"math":v.kind == .formula,"vertical":v.vertical ?? false,"slot":v.cell?.slot.rawValue ?? "","color":v.inkColor ?? "","x":v.frame.minX,"y":v.frame.minY,
             "w":v.frame.width,"h":v.frame.height]
        }
        let value=try await web.callAsyncJavaScript("return await layoutInk(items, width, height);",
                                                    arguments:["items":data,"width":w,"height":h],in:nil,contentWorld:.page)
        var failed=Set(value as? [String] ?? [])
        guard ownStamp==stamp else {throw CancellationError()}
        try Task.checkCancellation()
        let c=WKPDFConfiguration(); c.rect=CGRect(x:0,y:0,width:w,height:h); c.allowTransparentBackground=true
        let pdf=try await web.pdf(configuration:c)
        guard ownStamp==stamp else {throw CancellationError()}
        try Task.checkCancellation()
        guard let provider=CGDataProvider(data:pdf as CFData),let doc=CGPDFDocument(provider),let pg=doc.page(at:1) else {
            throw InkError.problem("没有生成可用的排版层，原笔画已保留。")
        }
        // Protect the original if a missing font or a blank WebKit render left a hole.
        if let proof=PDFSheet.raster(pg,size:CGSize(width:w,height:h)),let gray=try? Gray(image:proof) {
            for v in items {
                let b=v.frame.applying(.init(scaleX:CGFloat(gray.width),y:CGFloat(gray.height))).integral
                let q=Box(Int(b.minX),Int(b.minY),Int(b.maxX),Int(b.maxY))
                if gray.inkBox(q,below:214)==nil {failed.insert(v.id.uuidString)}
            }
        }
        return RenderResult(pdf:pdf,items:items.filter{!failed.contains($0.id.uuidString)},failed:failed)
    }
}
enum PDFSheet {
    static func raster(_ page:CGPDFPage,size:CGSize)->CGImage? {
        let w=Int(size.width.rounded()),h=Int(size.height.rounded())
        guard w>=1,h>=1,let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:4*w,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return nil}
        let rect=CGRect(x:0,y:0,width:w,height:h)
        ctx.setFillColor(gray:1,alpha:1);ctx.fill(rect)
        ctx.concatenate(page.getDrawingTransform(.mediaBox,rect:rect,rotate:0,preserveAspectRatio:false))
        ctx.drawPDFPage(page)
        return ctx.makeImage()
    }
}

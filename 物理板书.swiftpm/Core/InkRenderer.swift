import Foundation
import WebKit
import CoreText
#if os(iOS)
import UIKit
#endif

enum Assets {
    static let latinPostScript=NoteFace.standard.id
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
    var personalTypeface:Bool = false
    var projected=[UUID:CGRect]()
    var composites=[PrintSpan]()
}
@MainActor final class InkRenderer:NSObject,WKNavigationDelegate {
    let web:WKWebView
    private let root:URL
    private var initialized=false
    private var scriptsReady=false
    private var loadedFont=""
    private var installingFace=false
    private var stamp=0
    private var failedLoad:String?
    // A new file navigation can start while the previous document still
    // reports readyState == complete, particularly after removing a font.
    private var pendingNavigation:WKNavigation?
    private(set) var fontLabel="志莽行"
    private var dataFont:Data?
    private(set) var chinese:HanFace? = .standard
    var usingPersonal:Bool {chinese==nil && dataFont != nil}
    #if os(iOS)
    private var shelf=FaceShelf()
    private var shelfReadable=true
    var myFaces:[UserFace] {shelf.faces}
    var activeFace:UserFace? {myFaces.first{$0.id==shelf.active}}
    var hasPersonalFont:Bool {!myFaces.isEmpty}
    #endif

    func selectChinese(_ choice:HanFace?) {
        guard let choice else {
            #if os(iOS)
            if !usingPersonal,let face=activeFace { try? selectUserFace(face) }
            #endif
            return
        }
        guard HanFace.all.contains(choice),choice != chinese else {return}
        stamp+=1;chinese=choice;fontKey=choice.id;fontLabel=choice.title;dataFont=nil
    }
    nonisolated static let approvedCopy="UserAuthorizedChinese-v1.font"
    // Process scope only. The web renderer separately loads the same OFL
    // bytes by URL, never a system face selected by family name.
    var naturalEnglish=false {
        didSet {if oldValue != naturalEnglish {stamp+=1}}
    }
    var english=NoteFace.standard {
        didSet {if oldValue != english {stamp += 1}}
    }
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
        NoteFace.standard.register()
        restoreApprovedFont()
    }
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView) {
        initialized=false;scriptsReady=false;loadedFont="";pendingNavigation=nil;failedLoad="本地排版进程已中断，请重试。"
    }
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!) {
        if let navigation,navigation === pendingNavigation {pendingNavigation=nil}
    }
    func webView(_ webView:WKWebView,didFail navigation:WKNavigation!,withError error:Error) {
        if let navigation,navigation === pendingNavigation {pendingNavigation=nil;failedLoad=error.localizedDescription}
    }
    func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error) {
        if let navigation,navigation === pendingNavigation {pendingNavigation=nil;failedLoad=error.localizedDescription}
    }
    private func restoreApprovedFont(){
        #if os(iOS)
        do {
            shelf=try FaceShelf.read(Assets.userFolder())
        } catch {shelfReadable=false}
        #endif
    }
    nonisolated static func permitsLocalFont(_ flags:UInt16) -> Bool {
        // This is a technical rejection filter, never proof of a license.
        // Reject restricted, print-only, bitmap-only and no-subsetting fonts.
        flags == 0 || flags == 0x0008
    }
    // Read only the original OS/2 table. A missing or truncated table must
    // never be replaced by synthetic font metadata with unrestricted defaults.
    nonisolated static func embeddingFlags(_ data:Data) -> UInt16? {
        data.withUnsafeBytes { bytes -> UInt16? in
            guard bytes.count>=12 else {return nil}
            func u16(_ offset:Int)->UInt16 {
                UInt16(bigEndian:bytes.loadUnaligned(fromByteOffset:offset,as:UInt16.self))
            }
            func u32(_ offset:Int)->UInt32 {
                UInt32(bigEndian:bytes.loadUnaligned(fromByteOffset:offset,as:UInt32.self))
            }
            guard u32(0)==0x00010000 || u32(0)==0x4f54544f else {return nil}
            let n=Int(u16(4)),end=12+n*16
            guard n>0,n<=256,end<=bytes.count else {return nil}
            var flags:UInt16?
            for position in stride(from:12,to:end,by:16) where u32(position)==0x4f532f32 {
                let start=Int(u32(position+8)),length=Int(u32(position+12))
                guard flags==nil,start>=end,length>=10,start+length<=bytes.count else {return nil}
                flags=u16(start+8)
            }
            return flags
        }
    }
    nonisolated static func nameOfFont(_ d:Data) throws -> String {
        guard d.count<36_000_000,let flags=embeddingFlags(d),permitsLocalFont(flags) else {
            throw InkError.problem("此字体的嵌入设置受限或无法核对。请使用默认行书，或另选已获授权的单一 TTF 或 OTF 文件。")
        }
        guard let provider=CGDataProvider(data:d as CFData),
              let font=CGFont(provider),let name=font.fullName as String?,!name.isEmpty,name.count<=160 else {
            throw InkError.problem("字体无法读取，请使用获授权的单一 TTF 或 OTF 字体文件。")
        }
        let ct=CTFontCreateWithGraphicsFont(font,20,nil,nil)
        var chars=Array("物理力速度".utf16),glyphs=[CGGlyph](repeating:0,count:5)
        _=CTFontGetGlyphsForCharacters(ct,&chars,&glyphs,5)
        guard glyphs.contains(where:{$0>0}) else {throw InkError.problem("这份字体不含常用的中文物理用字。")}
        return name
    }
    #if os(iOS)
    func selectUserFace(_ face: UserFace) throws {
        guard myFaces.contains(face) else { throw FaceShelf.badData }
        let folder=try Assets.userFolder()
        let data=try face.read(in:folder)
        if shelf.active != face.id {
            var next=shelf;next.active=face.id
            try next.write(folder)
            shelf=next
        }
        stamp+=1;dataFont=data;chinese=nil;fontLabel=face.title;fontKey="personal";loadedFont=""
    }
    func installFonts(_ batch:InputReview) async throws {
        guard shelfReadable else { throw InkError.problem("暂时无法读取个人字体目录，已保留原文件。") }
        guard batch.kind == .font,let item=batch.accepted.first else { throw FaceShelf.badData }
        guard !installingFace else {throw InkError.problem("正在导入字体，请稍候。")}
        let local=try Assets.userFolder(),before=shelf
        let prepared=Task.detached(priority:.userInitiated) {
            let data=try Data(contentsOf:batch.folder.url(item.id),options:.mappedIfSafe)
            guard try Self.nameOfFont(data)==item.title,UserFace.digest(data)==item.digest else {throw FaceShelf.badData}
            try Task.checkCancellation()
            return (data,data.base64EncodedString())
        }
        let (first,encoded)=try await withTaskCancellationHandler(operation:{try await prepared.value},
                                                                 onCancel:{prepared.cancel()})
        try Task.checkCancellation()
        guard !installingFace, before.faces==shelf.faces,before.active==shelf.active else {throw FaceShelf.badData}
        installingFace=true
        defer {installingFace=false}
        stamp+=1
        try await ready()
        do {
            let ok=try await web.callAsyncJavaScript("return await registerType(data);",arguments:["data":encoded],in:nil,contentWorld:.page)
            guard (ok as? Bool)==true else {throw InkError.problem("排版引擎无法加载这款字体。")}
            try Task.checkCancellation()
            let worker=Task.detached(priority:.userInitiated) {try before.installing(batch,in:local)}
            shelf=try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
        } catch {
            stamp+=1;initialized=false;scriptsReady=false;loadedFont=""
            throw error
        }
        stamp+=1;chinese=nil;fontKey="personal";loadedFont=fontKey;dataFont=first;fontLabel=item.title
    }
    func removePersonalFont(_ face: UserFace?=nil) throws {
        guard let face=face ?? activeFace else {return}
        let reset=usingPersonal && face==activeFace
        try shelf.remove(face,in:Assets.userFolder())
        if reset {
            selectChinese(.standard)
            initialized=false;scriptsReady=false;loadedFont=""
        }
    }
    #endif
    func prepareForWriting() async {
        guard !Task.isCancelled else {return}
        try? await ready()
    }
    private func ready() async throws {
        if initialized && scriptsReady && failedLoad==nil {return}
        if !initialized {
            guard FileManager.default.fileExists(atPath:root.appendingPathComponent("index.html").path)
            else {throw InkError.problem("未找到离线排版资源，请使用完整安装包。")}
            initialized=true;scriptsReady=false;failedLoad=nil;loadedFont=""
            pendingNavigation=web.loadFileURL(root.appendingPathComponent("index.html"),allowingReadAccessTo:root)
            if pendingNavigation==nil {initialized=false;throw InkError.problem("本地排版页无法打开。")}
        }
        for _ in 0..<600 {
            try Task.checkCancellation()
            if let failedLoad {initialized=false;throw InkError.problem(failedLoad)}
            if pendingNavigation != nil {
                try await Task.sleep(nanoseconds:12_000_000)
                continue
            }
            let ready=(try? await web.evaluateJavaScript("document.readyState === 'complete' && typeof layoutInk === 'function' && typeof katex === 'object'")) as? Bool
            if ready==true { scriptsReady=true; return }
            try await Task.sleep(nanoseconds:35_000_000)
        }
        initialized=false
        throw InkError.problem("本地公式排版引擎未能启动。原稿已保留。")
    }
    func render(_ page:InkPage,size:CGSize,individual:Bool=false,bands:[FormulaBand]=[]) async throws -> RenderResult {
        guard !installingFace else {throw CancellationError()}
        stamp+=1;let ownStamp=stamp
        try await ready()
        try Task.checkCancellation()
        guard ownStamp==stamp else {throw CancellationError()}
        if loadedFont != fontKey {
            if usingPersonal,let dataFont {
                do {
                    let encoded=await Task.detached(priority:.userInitiated){dataFont.base64EncodedString()}.value
                    try Task.checkCancellation()
                    guard ownStamp==stamp else {throw CancellationError()}
                    loadedFont="loading"
                    let ok=try await web.callAsyncJavaScript("return await registerType(data);",
                        arguments:["data":encoded],in:nil,contentWorld:.page)
                    guard (ok as? Bool)==true else {throw CancellationError()}
                } catch is CancellationError {throw CancellationError()}
                catch {throw InkError.problem("个人字体加载失败，原笔迹已保留。请换用内置字体。")}
            } else if loadedFont=="personal" || loadedFont=="loading" {
                _=try await web.callAsyncJavaScript("return await registerType(null);",arguments:[:],in:nil,contentWorld:.page)
            }
            guard ownStamp==stamp else {throw CancellationError()}
            loadedFont=fontKey
        }
        let w=Int(max(480,min(1600,size.width.rounded()))),h=Int((Double(w)*size.height/max(1,size.width)).rounded())
        guard h>=64,h<=4800 else {throw InkError.problem("页面过长，请先裁切需要排版的范围。")}
        web.frame=CGRect(x:0,y:0,width:w,height:h)
        let layout=PrintLayout(page,natural:naturalEnglish,individual:individual,bands:bands)
        let items=layout.items,data=layout.spans.map(\.payload)
        let rules=layout.composites.flatMap(\.rules)
        let value=try await web.callAsyncJavaScript("return await layoutInk(items, width, height, face, han, personal, true, rules);",
                                                    arguments:["items":data,"width":w,"height":h,"face":english.code,"han":chinese?.code ?? "Z","personal":usingPersonal,"rules":rules],in:nil,contentWorld:.page)
        guard ownStamp==stamp else {throw CancellationError()}
        guard let response=value as? [String:Any],let layoutErrors=response["failed"] as? [String],
              let boxes=response["projections"] as? [String:[Double]] else {
            throw InkError.problem("无法核对排版结果，原笔画已保留。")
        }
        // Fractions are painted per slot, with separate rules. An invalid
        // child should preserve the original stroke, not leave a bar above
        // a missing denominator or remove other intact fractions on the page.
        func missingSlots(_ failed:Set<String>)->InkPage? {
            guard !failed.isEmpty,layout.composites.contains(where:{span in
                span.fraction && span.items.contains{failed.contains($0.id.uuidString)}
            }) else {return nil}
            var partial=page
            for row in partial.rows.indices {
                for col in partial.rows[row].indices where failed.contains(partial.rows[row][col].id.uuidString) {
                    partial.rows[row][col].kind = .ink
                }
            }
            return partial
        }
        let rejectedSlots=Set(layoutErrors)
        if let partial=missingSlots(rejectedSlots) {
            var fresh=try await render(partial,size:size,bands:bands)
            fresh.failed.formUnion(rejectedSlots)
            return fresh
        }
        var projected=[UUID:CGRect]()
        var grouped=Set<UUID>()
        for run in layout.composites {
            guard !layoutErrors.contains(run.id),run.project(boxes[run.id],into:&projected) else {
                // Fall back to independent original fragments, never partial
                // replacements or a missing denominator after a layout error.
                return try await render(page,size:size,individual:true,bands:bands)
            }
            if !run.fraction {grouped.formUnion(run.items.map(\.id))}
        }
        guard ownStamp==stamp else {throw CancellationError()}
        try Task.checkCancellation()
        let c=WKPDFConfiguration(); c.rect=CGRect(x:0,y:0,width:w,height:h); c.allowTransparentBackground=true
        // A font can finish loading just before WebKit paints. Retry a blank
        // region once, keeping the original stroke on any persistent failure.
        for attempt in 0...1 {
            if attempt>0 {try await Task.sleep(nanoseconds:18_000_000)}
            guard ownStamp==stamp else {throw CancellationError()}
            let pdf=try await web.pdf(configuration:c)
            guard ownStamp==stamp else {throw CancellationError()}
            try Task.checkCancellation()
            guard let provider=CGDataProvider(data:pdf as CFData),let doc=CGPDFDocument(provider),let pg=doc.page(at:1),
                  let gray=PDFSheet.proof(pg,width:w,height:h) else {continue}
            var failed=Set(layoutErrors)
            let rejected=failed.count
            for span in layout.composites {
                let b=span.frame.applying(.init(scaleX:CGFloat(gray.width),y:CGFloat(gray.height))).integral
                let q=Box(Int(b.minX),Int(b.minY),Int(b.maxX),Int(b.maxY))
                if gray.inkBox(q,below:214)==nil {
                    if attempt==0 {failed.insert(span.id);continue}
                    return try await render(page,size:size,individual:true,bands:bands)
                }
            }
            for v in items where !grouped.contains(v.id) && !failed.contains(v.id.uuidString) {
                let b=v.frame.applying(.init(scaleX:CGFloat(gray.width),y:CGFloat(gray.height))).integral
                let q=Box(Int(b.minX),Int(b.minY),Int(b.maxX),Int(b.maxY))
                if gray.inkBox(q,below:214)==nil {failed.insert(v.id.uuidString)}
            }
            if failed.count==rejected || attempt==1 {
                if let partial=missingSlots(failed) {
                    var fresh=try await render(partial,size:size,bands:bands)
                    fresh.failed.formUnion(failed)
                    return fresh
                }
                return RenderResult(pdf:pdf,items:items.filter{!failed.contains($0.id.uuidString)},failed:failed,
                                    personalTypeface:usingPersonal || (chinese?.previewOnly==true && items.contains(where:{$0.kind == .text && $0.text.unicodeScalars.contains(where:{(0x3400...0x9fff).contains($0.value)})})),projected:projected,composites:layout.composites)
            }
        }
        throw InkError.problem("无法核对排版层，原笔画已保留。")
    }
}
enum PDFSheet {
    // Only called on a page generated by our offline renderer. Never trust
    // the name of a user-provided face, even if it matches a bundled one.
    private static let bundled=Set(NoteFace.all.map(\.id)+[
        // WebKit emits the 400-weight instance of the Cormorant variable
        // file under this name. Its default SFNT name is the light instance.
        "CormorantGaramond-Italic",
        "ZhiMangXing-Regular","LongCang-Regular","MaShanZheng-Regular","LiuJianMaoCao-Regular",
        "KaTeX_AMS-Regular","KaTeX_Caligraphic-Bold",
        "KaTeX_Caligraphic-Regular","KaTeX_Fraktur-Bold","KaTeX_Fraktur-Regular",
        "KaTeX_Main-Bold","KaTeX_Main-BoldItalic","KaTeX_Main-Italic","KaTeX_Main-Regular",
        "KaTeX_Math-BoldItalic","KaTeX_Math-Italic","KaTeX_SansSerif-Bold",
        "KaTeX_SansSerif-Italic","KaTeX_SansSerif-Regular","KaTeX_Script-Regular",
        "KaTeX_Size1-Regular","KaTeX_Size2-Regular","KaTeX_Size3-Regular",
        "KaTeX_Size4-Regular","KaTeX_Typewriter-Regular"
    ])
    static func canEmbed(_ page:CGPDFPage,personal:Bool)->Bool {
        var resources:CGPDFDictionaryRef?,fonts:CGPDFDictionaryRef?
        guard !personal,let dictionary=page.dictionary,
              CGPDFDictionaryGetDictionary(dictionary,"Resources",&resources),let resources else {return false}
        // Nested objects can introduce a second, uninspected font dictionary.
        for key in ["XObject","Pattern"] {
            var object:CGPDFObjectRef?
            if CGPDFDictionaryGetObject(resources,key,&object) {return false}
        }
        // Plain vector paths, including fraction rules, have no Font entry.
        // Keep their exact edges rather than resampling them as pixels.
        var entry:CGPDFObjectRef?
        if !CGPDFDictionaryGetObject(resources,"Font",&entry) {
            return !CGPDFDictionaryGetObject(resources,"ExtGState",&entry)
        }
        guard CGPDFDictionaryGetDictionary(resources,"Font",&fonts),let fonts,
              CGPDFDictionaryGetCount(fonts)>0 else {return false}
        var valid=true
        CGPDFDictionaryApplyBlock(fonts, { key,_,_ in
            var entry:CGPDFDictionaryRef?,name:UnsafePointer<CChar>?
            guard CGPDFDictionaryGetDictionary(fonts,key,&entry),let entry,
                  CGPDFDictionaryGetName(entry,"BaseFont",&name),let name else {valid=false;return false}
            let label=String(cString:name)
            let parts=label.split(separator:"+",omittingEmptySubsequences:false)
            let subset=parts.count==2 && parts[0].utf8.count==6 && parts[0].utf8.allSatisfy{(65...90).contains($0)}
            guard parts.count==1 || subset,let family=parts.last,bundled.contains(String(family)) else {
                valid=false;return false
            }
            return true
        },nil)
        return valid
    }
    /// Verify that WebKit painted the requested fragments directly into a
    /// single gray channel. The exported vector PDF keeps its original colors.
    static func proof(_ page:CGPDFPage,width:Int,height:Int)->Gray? {
        let rect=CGRect(x:0,y:0,width:width,height:height)
        var gray=Gray(width,height)
        let ok=gray.pixels.withUnsafeMutableBytes { storage -> Bool in
            guard let context=CGContext(data:storage.baseAddress,width:width,height:height,bitsPerComponent:8,
                bytesPerRow:width,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else {return false}
            context.concatenate(page.getDrawingTransform(.mediaBox,rect:rect,rotate:0,preserveAspectRatio:false))
            context.drawPDFPage(page)
            return true
        }
        return ok ? gray:nil
    }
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

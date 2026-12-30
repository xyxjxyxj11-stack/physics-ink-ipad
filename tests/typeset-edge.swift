// Test fonts are the app's own OFL files and one generated CFF fixture.
// Run zsh tests/typeset-edge.zsh, which redirects all writing to a test shelf.
import UIKit
import WebKit

@main @MainActor struct TypeProbe {
    static let size=CGSize(width:960,height:600)
    static let englishBox=Box(30,20,420,108),hanBox=Box(475,20,805,108)
    static let mathBox=Box(35,145,575,252),verticalBox=Box(832,15,914,548)
    static func entry(_ value:String,_ rect:Box,formula:Bool=false,vertical:Bool=false)->Fragment {
        Fragment(kind:formula ? .formula:.text,text:value,latex:value,note:"",source:Data(),
                 frame:rect.rect.applying(.init(scaleX:1/size.width,y:1/size.height)),vertical:vertical ? true:nil)
    }
    static let page:InkPage = {
        let word="Velocity".enumerated().map { offset,ch -> Fragment in
            var f=entry(String(ch),Box(22+offset*89,330,96+offset*89,404))
            f.cell=CellMark(at:CellAddress(row:4,col:offset),slot:.whole)
            return f
        }
        return InkPage(rows:[
            [entry("Initial velocity",englishBox),entry("初速度与动量",hanBox)],
            [entry(#"v_{0}^{2}+\frac{F_{n}}{m}"#,mathBox,formula:true)],
            [entry("物理Force",verticalBox,vertical:true)],word])
    }()
    static func check(_ ok:Bool,_ name:String) throws {
        guard ok else {throw InkError.problem(name)}
        print("PASS",name)
        fflush(stdout)
    }
    static func proof(_ renderer:InkRenderer,personal:Bool) async throws -> Gray {
        let result=try await renderer.render(page,size:size)
        guard result.failed.isEmpty,result.personalTypeface==personal,result.items==Array(page.rows.joined()),
              result.projected.count==8,result.composites.first?.value=="Velocity",
              let data=CGDataProvider(data:result.pdf as CFData),let doc=CGPDFDocument(data),
              let sheet=doc.page(at:1),let pixels=PDFSheet.proof(sheet,width:960,height:600),
              !personal || !PDFSheet.canEmbed(sheet,personal:result.personalTypeface) else {
            throw InkError.problem("Unexpected layout, hit targets or export eligibility")
        }
        var prior:CGFloat=0
        for part in page.rows.last! {
            guard let frame=result.projected[part.id],frame.width>0,frame.minX>=prior-0.001 else {
                throw InkError.problem("Natural word lost letter hit targets")
            }
            prior=frame.maxX
        }
        for box in [englishBox,hanBox,mathBox,verticalBox] {
            guard pixels.inkBox(box,below:185) != nil else {throw InkError.problem("Missing ink")}
        }
        return pixels
    }
    static func run() async throws {
        guard let root=ProcessInfo.processInfo.environment["TYPESET_DIR"],
              try Assets.userFolder().path.hasPrefix(root+"/") else {throw InkError.problem("Storage isolation failed")}
        let web=Assets.root.appendingPathComponent("Web")
        let han=web.appendingPathComponent(HanFace.standard.filename)
        let latin=NoteFace.all[7].url(in:Assets.root)
        let other=NoteFace.all[9].url(in:Assets.root)
        let renderer=InkRenderer()
        renderer.naturalEnglish=true
        for face in NoteFace.all {
            let info=try InkRenderer.inspectFont(Data(contentsOf:face.url(in:Assets.root)))
            guard info.english,!info.title.isEmpty else {throw InkError.problem("Misclassified "+face.code)}
        }
        try check(!(try InkRenderer.inspectFont(Data(contentsOf:han))).english,"12 Latin files and one Han font classified from original bytes")
        do {
            _=try await InputReview.prepare([latin],kind:.font,authorized:false)
            throw InkError.problem("Unauthorized import")
        } catch let error as InkError {try check(error.localizedDescription=="请先确认字体授权。","authorization still required")}
        var rejected=0
        for bad in [CGSize.zero,CGSize(width:960,height:CGFloat.infinity),CGSize(width:CGFloat.nan,height:500),
                    CGSize(width:500,height:CGFloat.greatestFiniteMagnitude)] {
            do {_=try await renderer.render(page,size:bad)}
            catch is InkError {rejected+=1}
        }
        try check(rejected==4,"invalid page sizes reject before converting to PDF pixels")
        let defaults=try await proof(renderer,personal:false)
        let mixed=try await InputReview.prepare([latin,han,other],kind:.font,authorized:true)
        try check(mixed.accepted.map(\.english)==[true,false,true] && mixed.accepted.allSatisfy{$0.preview != nil},"mixed shelf previews")
        try await renderer.installFonts(mixed)
        guard let en=renderer.activeEnglishFace,let zh=renderer.activeFace,
              let en2=renderer.englishFaces.last else {throw InkError.problem("Missing shelf faces")}
        try check(renderer.myFaces.count==3 && renderer.chineseFaces==[zh] && renderer.englishFaces==[en,en2] &&
                  renderer.usingPersonalEnglish && !renderer.usingPersonal && renderer.chinese == .standard,
                  "only the first language activates")
        let first=try await proof(renderer,personal:true)
        try check(first.crop(englishBox).pixels != defaults.crop(englishBox).pixels &&
                  first.crop(hanBox).pixels==defaults.crop(hanBox).pixels &&
                  first.crop(mathBox).pixels==defaults.crop(mathBox).pixels,"Latin-only replacement preserves Han and math pixels")
        renderer.selectChinese(HanFace.all[2])
        let different=try await proof(renderer,personal:true)
        try check(different.crop(hanBox).pixels != first.crop(hanBox).pixels &&
                  different.crop(englishBox).pixels==first.crop(englishBox).pixels,"Han-only replacement preserves personal English")
        try renderer.selectUserFace(zh)
        let dual=try await proof(renderer,personal:true)
        try check(renderer.usingPersonal && renderer.usingPersonalEnglish && dual.pixels==first.pixels,
                  "dual personal faces and original math layout")
        let revisions=try await renderer.web.callAsyncJavaScript("""
            const states=await Promise.all([registerEnglishType(later),registerEnglishType(original)]);
            return states[0]===false && states[1]===true && document.fonts.check('100px RequestedLatin','Velocity');
            """,arguments:["original":try Data(contentsOf:latin).base64EncodedString(),
                           "later":try Data(contentsOf:other).base64EncodedString()],in:nil,contentWorld:.page)
        try check(revisions as? Bool == true,"late font load cannot override the newest choice")
        try renderer.selectUserEnglishFace(en2)
        let changed=try await proof(renderer,personal:true)
        try check(changed.crop(englishBox).pixels != dual.crop(englishBox).pixels &&
                  changed.crop(hanBox).pixels==dual.crop(hanBox).pixels,"second English face remeasures cached cells")
        renderer.webViewWebContentProcessDidTerminate(renderer.web)
        let reloaded=try await proof(renderer,personal:true)
        try check(reloaded.pixels==changed.pixels,"document restart rebinds both font files")
        let restored=InkRenderer()
        try check(restored.activeEnglishFace==en2 && restored.activeFace==zh,"independent shelf selections survive reopening")
        renderer.english = .standard
        let zhOnly=try await proof(renderer,personal:true)
        try check(zhOnly.pixels==defaults.pixels && renderer.usingPersonal && !renderer.usingPersonalEnglish,
                  "selecting the previous bundled fallback exits only personal English")
        try renderer.selectUserEnglishFace(en2)
        try renderer.removePersonalFont(zh)
        let enOnly=try await proof(renderer,personal:true)
        try check(enOnly.pixels==changed.pixels && !renderer.hasPersonalFont && renderer.hasPersonalEnglishFont,
                  "removing Chinese reloads English and preserves raster-only export")
        var coverage=[Int]()
        for weight in PrintWeight.allCases {
            renderer.weight=weight
            let proof=try await proof(renderer,personal:true)
            guard proof.crop(mathBox).pixels==defaults.crop(mathBox).pixels else {throw InkError.problem("Math or scripts changed")}
            coverage.append(proof.crop(englishBox).pixels.reduce(0){$0+255-Int($1)})
        }
        try check(coverage[0]<coverage[1] && coverage[1]<coverage[2],"personal text weight increases without changing scripts")
        renderer.weight = .regular
        try renderer.removePersonalFont(en)
        try renderer.removePersonalFont(en2)
        let otf=URL(fileURLWithPath:root).appendingPathComponent("InkGeometry-Regular.otf")
        let generated=try await InputReview.prepare([otf],kind:.font,authorized:true)
        try check(generated.accepted.first?.english==true && generated.accepted.first?.preview != nil,
                  "synthetic OpenType CFF accepted with English preview")
        try await renderer.installFonts(generated)
        let synthetic=try await proof(renderer,personal:true)
        try check(synthetic.crop(englishBox).pixels != defaults.crop(englishBox).pixels &&
                  synthetic.crop(hanBox).pixels==defaults.crop(hanBox).pixels &&
                  synthetic.crop(mathBox).pixels==defaults.crop(mathBox).pixels,
                  "CFF Latin glyphs appear in WebKit without touching Han or math")
        try renderer.removePersonalFont()
        let end=try await proof(renderer,personal:false)
        try check(renderer.myFaces.isEmpty && !renderer.usingAnyPersonal && end.pixels==defaults.pixels,
                  "removing personal fonts restores exact default rendering")
    }
    static func main() async {
        do {try await run();exit(0)}
        catch {print("FAIL",error.localizedDescription);exit(1)}
    }
}

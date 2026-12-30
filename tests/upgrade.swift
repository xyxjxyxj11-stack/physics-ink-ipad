import Foundation
import PencilKit
import UIKit

// This in-memory store is seeded only from the disposable baseline test. It does
// not require or read any macOS or iPad user settings.
final class UpgradePreferences {
    static let shared=UpgradePreferences()
    var values=[String:Any]()
    func set(_ value:Any,forKey key:String){values[key]=value}
    func register(defaults:[String:Any]){values.merge(defaults){a,_ in a}}
    func string(forKey key:String)->String? {values[key] as? String}
    func double(forKey key:String)->Double {values[key] as? Double ?? 0}
    func bool(forKey key:String)->Bool {values[key] as? Bool ?? false}
}

@main struct UpgradeProbe {
    struct Snapshot:Codable {
        let id:String
        let text:String
        let parts:[Fragment]
        let strokes:Int
        let bands:[FormulaBand]
        let isPDF:Bool
    }
    @MainActor static func main() async {
        do { try await verify(); exit(0) }
        catch {print("FAIL",error.localizedDescription);exit(1)}
    }
    @MainActor static func verify() async throws {
        guard let path=ProcessInfo.processInfo.environment["UPGRADE_TEST"],
              try Assets.userFolder().path.hasPrefix(path+"/") else {throw InkError.problem("Unisolated library")}
        let root=URL(fileURLWithPath:path,isDirectory:true)
        let prefs=root.appendingPathComponent("prefs.json")
        let file=root.appendingPathComponent("baseline.json")
        let archive=root.appendingPathComponent("baseline.physicsink")
        let store=UpgradePreferences.shared
        if FileManager.default.fileExists(atPath:prefs.path) {
            store.values=try JSONSerialization.jsonObject(with:Data(contentsOf:prefs)) as? [String:Any] ?? [:]
        }
        store.set("upgrade",forKey:"checkedBuild")
        #if BASELINE
        store.set("manual",forKey:"pauseStyle")
        #endif
        let model=BoardSession(),p=model.paper
        model.connect()
        func wait() async throws {
            for _ in 0..<900 where model.pending {try await Task.sleep(nanoseconds:40_000_000)}
            if let issue=model.errorMessage {throw InkError.problem(issue)}
            if model.pending {throw InkError.problem("Wait timed out")}
        }
        func check(_ success:Bool,_ reason:String)throws {
            if !success {throw InkError.problem(reason+" "+model.page.plain)}
            print("PASS",reason);fflush(stdout)
        }
        func capture()->Snapshot {
            Snapshot(id:p.pageID,text:model.page.plain,parts:model.page.parts,strokes:p.canvas.drawing.strokes.count,
                     bands:p.bands,isPDF:p.isPDF)
        }
        func enter(_ ink:PKDrawing)async throws {
            p.canvasViewDidBeginUsingTool(p.canvas);p.canvas.drawing=ink
            p.canvasViewDrawingDidChange(p.canvas);p.canvasViewDidEndUsingTool(p.canvas)
            try await wait()
        }
        try await wait()
        #if BASELINE
        try check(!p.hasInk && p.count==1,"previous build starts in a clean transient directory")
        model.delay=0.66;model.cellMode = .physics
        let testFont=Assets.root.appendingPathComponent("Web/ZhiMangXing-Regular.ttf")
        #if FRACTION_UPGRADE
        let selected=try await InputReview.prepare([testFont],kind:.font,authorized:true)
        try await model.renderer.installFonts(selected)
        #else
        try await model.renderer.useFont(Data(contentsOf:testFont),rightsConfirmed:true)
        #endif
        store.set("personal",forKey:"hanNoteFace")
        model.chooseEnglish(NoteFace.all[6]);try await wait()
        let sample=PenFixture.gridSample()
        try await enter(PKDrawing(strokes:Array(sample.strokes.prefix(3))))
        guard var v=model.page.parts.first(where:{$0.cell?.slot == .base}) else {throw InkError.problem("No base")}
        v.kind = .formula;v.latex = #"\nu"#;v.note=""
        model.correct(v);try await wait()
        try check(model.page.parts.count==3 && model.page.plain.contains(#"\nu"#),"previous build stores explicit Greek correction")
        var pages=[capture()]
        p.addPage();try await wait()
        try p.insertBand(FormulaBand(start:.init(row:1,col:1),kind:.integralSign))
        let sign=ScienceInk(narrow:2.5).drawing{$0.row==1 && $0.col==1}
        try await enter(sign)
        p.configureGrid(visible:false)
        try check(model.page.plain.contains(#"\int_{0}^{1}"#),"previous build stores local integral and both limits")
        pages.append(capture())
        let doc=root.appendingPathComponent("source.pdf")
        let out=UIGraphicsPDFRenderer(bounds:CGRect(x:0,y:0,width:1194,height:834))
        try out.pdfData { ctx in
            ctx.beginPage()
            ("Offline upgrade exercise" as NSString).draw(at:CGPoint(x:35,y:42),withAttributes:nil)
        }.write(to:doc)
        try p.importPDF(doc);try await wait()
        try await enter(PenFixture.sample())
        try check(p.isPDF && !p.usesGrid && model.page.plain.contains("F=ma"),"previous build stores unruled annotated PDF")
        pages.append(capture())
        #if FRACTION_UPGRADE
        p.addPage();try await wait()
        for band in FractionPencil.bands {try p.insertBand(band);try await wait()}
        try await enter(FractionPencil.sample())
        try check(FractionStack.groups(model.page,bands:p.bands).map(\.latex)==FractionPencil.latex,
                  "Previous build reads and stores three handwritten fractions")
        guard let eq=InsertLibrary.lookup["NOTE-01"] else {throw PlacedFormula.unavailable}
        try p.prepareFormula(eq);try p.place(at:CGPoint(x:620,y:440))
        try check(p.formulas.count==1,"previous build stores editable insert on the same page")
        pages.append(capture())
        #if EQUATION_UPGRADE
        p.addPage();try await wait()
        for band in FractionPencil.equations {try p.insertBand(band);try await wait()}
        try await enter(FractionPencil.sample(scriptWidth:2.5,leadOffset:-26))
        try check(model.page.parts.count==19 && model.page.parts.filter{$0.value=="="}.count==3,
                  "Previous build stores three sets of labels next to fractions")
        pages.append(capture())
        #endif
        #endif
        p.go(1);try await wait();p.save()
        try p.backup(to:archive)
        try JSONEncoder().encode(pages).write(to:file)
        try JSONSerialization.data(withJSONObject:store.values).write(to:prefs)
        #else
        let pages=try JSONDecoder().decode([Snapshot].self,from:Data(contentsOf:file))
        let firstRun=CommandLine.arguments.contains("--upgrade")
        try check(p.count==(firstRun ? pages.count:pages.count*2) && p.index==1,"selection and page count preserved")
        #if FRACTION_UPGRADE
        let legacy=false
        #else
        let legacy=true
        #endif
        try check(model.renderer.usingPersonal && model.renderer.myFaces.count==1 &&
            model.renderer.activeFace?.legacy==legacy,"previous approved font available with no second import")
        let folder=try Assets.userFolder()
        let bytes=try model.renderer.activeFace?.read(in:folder)
        let released=try Data(contentsOf:Assets.root.appendingPathComponent("Web/ZhiMangXing-Regular.ttf"))
        try check(bytes==released,"original approved font retained byte for byte")
        try check(!model.adaptive && abs(model.delay-0.66)<0.001 && model.englishFace==NoteFace.all[6] &&
            !model.naturalEnglish,"manual timing, English font and one-letter mode preserved")
        func compare(_ offset:Int)async throws {
            for (i,old) in pages.enumerated() {
                p.go(i+offset);try await wait()
                let now=capture()
                try check((old.id==now.id)==(offset==0) && old.text==now.text &&
                    old.strokes==now.strokes && old.bands==now.bands && old.isPDF==now.isPDF,
                    "leaf \(i+offset+1) retains strokes, templates and transcription")
                try check(old.parts.count==now.parts.count && old.parts.allSatisfy{ a in now.parts.contains{
                    $0.id==a.id && $0.cell==a.cell && $0.kind==a.kind && $0.value==a.value &&
                    $0.frame==a.frame && $0.originalFrame==a.originalFrame
                }},"leaf \(i+offset+1) retains locked glyphs, locations and identities")
                try check(i != 1 || !p.gridVisible,"leaf \(i+offset+1) keeps hidden guides")
                #if FRACTION_UPGRADE
                if i==3 {
                    let eq=FractionStack.groups(model.page,bands:p.bands).map(\.latex)
                    let shifted=now.parts.filter{model.visualFrame($0) != $0.frame}
                    try check(eq==FractionPencil.latex && shifted.count==13 && p.formulas.map(\.key)==["NOTE-01"],
                              "Previous fractions use measured print positions, insert and ink remain intact")
                }
                #if EQUATION_UPGRADE
                if i==4 {
                    let eq=FractionExpression.groups(model.page,bands:p.bands)
                    try check(eq.map(\.latex)==FractionPencil.whole &&
                              now.parts.allSatisfy{model.visualFrame($0) != $0.frame},
                              "Whole equations print automatically from unmodified original locks")
                }
                #endif
                #endif
                let data=try p.exportPDF()
                guard let source=CGDataProvider(data:data as CFData),CGPDFDocument(source)?.numberOfPages==1 else {
                    throw InkError.problem("PDF output failed")
                }
            }
        }
        try await compare(0)
        if firstRun {
            let added=try p.restore(from:archive);try await wait()
            try check(added==pages.count && p.count==2*pages.count,"previous build's backup appends all copies without overwriting originals")
        }
        try await compare(pages.count)
        p.go(1);try await wait();p.save()
        try check(model.errorMessage==nil,"no spurious missing-ink or recovery warning")
        #endif
    }
}

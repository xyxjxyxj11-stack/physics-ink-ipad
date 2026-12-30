// Render the real SwiftUI home and UIKit/PencilKit surface in a transient,
// noninteractive Mac Catalyst scene. Never capture another app or the desktop.
import SwiftUI
import UIKit
import PencilKit

enum Testing {
    static let suite="com.testonly.inkpreview."+UUID().uuidString
    static let defaults=UserDefaults(suiteName:suite)!
}

@main final class Probe:NSObject,UIApplicationDelegate {}
final class TestScene:NSObject,UIWindowSceneDelegate {
    func scene(_ scene:UIScene,willConnectTo session:UISceneSession,options connectionOptions:UIScene.ConnectionOptions) {
        guard let active=scene as? UIWindowScene else {exit(2)}
        Task { @MainActor in
            do {try await Self.go(active);exit(0)}
            catch {print("FAIL",error.localizedDescription);exit(1)}
        }
    }
    @MainActor static func go(_ scene:UIWindowScene) async throws {
        guard let path=ProcessInfo.processInfo.environment["TEST_DIR"] else {throw InkError.problem("Missing test folder")}
        let dir=URL(fileURLWithPath:path,isDirectory:true)
        Testing.defaults.set("ui-test",forKey:"checkedBuild")
        defer {Testing.defaults.removePersistentDomain(forName:Testing.suite)}
        guard try Assets.userFolder().path.hasPrefix(dir.path+"/") else {throw InkError.problem("Test data isolation failed")}
        let model=BoardSession(),paper=model.paper
        guard !paper.hasInk,paper.count==1 else {throw InkError.problem("Expected blank test paper")}
        let root=BoardHome(model:model,paper:paper)
            .environment(\.locale,Locale(identifier:"zh-Hans")).preferredColorScheme(.light).tint(.pine)
        let host=UIHostingController(rootView:root)
        let window=UIWindow(windowScene:scene)
        window.frame=CGRect(x:0,y:0,width:1194,height:834)
        let container=UIViewController()
        window.rootViewController=container
        container.addChild(host)
        container.view.addSubview(host.view)
        host.didMove(toParent:container)
        window.alpha=0
        window.isUserInteractionEnabled=false
        window.isHidden=false
        defer {window.isHidden=true}
        let view=host.view!
        view.overrideUserInterfaceStyle = .light
        view.frame=window.bounds
        model.connect()
        func capture(_ name:String,_ w:Int,_ h:Int) async throws {
            let rect=CGRect(x:0,y:0,width:w,height:h)
            window.frame=rect
            view.frame=rect
            let fit=host.sizeThatFits(in:rect.size)
            window.layoutIfNeeded()
            view.setNeedsLayout()
            view.layoutIfNeeded()
            try await Task.sleep(nanoseconds:450_000_000)
            view.setNeedsLayout()
            view.layoutIfNeeded()
            let format=UIGraphicsImageRendererFormat()
            format.scale=1;format.opaque=true
            let image=UIGraphicsImageRenderer(bounds:rect,format:format).image { _ in
                view.drawHierarchy(in:rect,afterScreenUpdates:true)
            }
            guard fit.width<=rect.width+1,fit.height<=rect.height+1,
                  let cg=image.cgImage,let png=image.pngData() else {throw InkError.problem("Invalid layout \(name)")}
            let pixels=try Gray(image:cg)
            func ink(_ b:Box)->Int { pixels.crop(b).pixels.filter{$0<166}.count }
            let top=Int(view.safeAreaInsets.top),footer=h-Int(view.safeAreaInsets.bottom)
            // A blank capture or clipped trailing menu cannot pass a size check alone.
            let leading=ink(Box(0,top,52,top+60))
            let more=ink(Box(w-64,top,w,top+60))
            let add=ink(Box(w-68,footer-46,w,footer))
            let drawn=ink(Box(0,top+64,w,footer-50))
            let hits=[CGPoint(x:w-(w>=900 ? 36:26),y:top+30),CGPoint(x:w-(w>=900 ? 40:28),y:footer-23)]
            let targets=hits.compactMap{view.hitTest($0,with:nil)}
            // These are routing checks, not synthesized touches. SwiftUI handles
            // the lower (+) action through the hosting view in compact layouts.
            let reachable=targets.count==2 && targets.first is UIControl &&
                targets.allSatisfy{!$0.isDescendant(of:paper.canvas)}
            print(name,"paper",paper.size,"edge pixels",leading,more,add,"ink",drawn,"hit targets",reachable)
            try png.write(to:dir.appendingPathComponent(name+".png"))
            fflush(stdout)
            guard leading>20,more>20,add>8,(!paper.hasInk || drawn>30),reachable else {throw InkError.problem("Missing control or empty content at \(w)")}
        }
        func options<V:View>(_ dialog:V,_ name:String,width:Int=386,height:Int=606) async throws {
            let menu=UIHostingController(rootView:dialog.environment(\.locale,Locale(identifier:"zh-Hans")).preferredColorScheme(.light))
            menu.overrideUserInterfaceStyle = .light
            menu.view.overrideUserInterfaceStyle = .light
            container.addChild(menu)
            let box=CGRect(x:0,y:46,width:width,height:height)
            menu.view.frame=box
            container.view.addSubview(menu.view)
            menu.didMove(toParent:container)
            menu.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds:name.hasPrefix("search") ? 1_100_000_000:260_000_000)
            let format=UIGraphicsImageRendererFormat()
            format.scale=ProcessInfo.processInfo.environment["ADDITIONS_UI"]=="1" ? 1:2;format.opaque=true
            let image=UIGraphicsImageRenderer(bounds:menu.view.bounds,format:format).image { _ in
                menu.view.drawHierarchy(in:menu.view.bounds,afterScreenUpdates:true)
            }
            guard let bytes=image.pngData(),let cg=image.cgImage,try Gray(image:cg).inkBox() != nil else {throw InkError.problem("No formula choices")}
            try bytes.write(to:dir.appendingPathComponent("choices-"+name+".png"))
            menu.willMove(toParent:nil);menu.view.removeFromSuperview();menu.removeFromParent()
        }
        let exercises=dir.appendingPathComponent("exercises.physicsink")
        if FileManager.default.fileExists(atPath:exercises.path) {
            func idle() async throws {
                for _ in 0..<480 where model.pending {try await Task.sleep(nanoseconds:42_000_000)}
                if model.pending || model.errorMessage != nil {throw InkError.problem(model.errorMessage ?? model.status)}
            }
            try await idle()
            guard try await paper.restoreInBackground(from:exercises)==2 else {throw InkError.problem("Exercise pair required")}
            let strokes=FractionPencil.sample().strokes
            func translated(_ range:Range<Int>,_ cols:Int,_ rows:Int)->[PKStroke] {
                strokes[range].map { original in
                    var moved=original
                    moved.transform=CGAffineTransform(translationX:CGFloat(cols*52),y:CGFloat(rows*52))
                    return moved
                }
            }
            let writing=[translated(0..<9,3,3),translated(13..<16,-1,1)+translated(9..<13,-1,6)]
            let answers=[[FractionPencil.latex[0]],[FractionPencil.latex[2],FractionPencil.latex[1]]]
            for i in 0...1 {
                paper.go(i+1);try await idle()
                let before=paper.formulas
                guard before.count==1,!paper.hasInk,paper.hasLocalBands,paper.gridVisible,
                      !paper.usesGrid,paper.bands.count==i+1 else {throw InkError.problem("Lost guide or formula")}
                try await capture("exercise-\(i+1)-blank",1194,920)
                paper.canvasViewDidBeginUsingTool(paper.canvas)
                paper.canvas.drawing=PKDrawing(strokes:writing[i])
                paper.canvasViewDrawingDidChange(paper.canvas)
                paper.canvasViewDidEndUsingTool(paper.canvas)
                try await idle()
                let typeset=FractionStack.groups(model.page,bands:paper.bands).map(\.latex)
                print("EXERCISE",i+1,typeset)
                guard typeset==answers[i],paper.formulas==before else {throw InkError.problem("Formula mismatch on restored exercise")}
                try await capture("exercise-\(i+1)-filled",1194,920)
            }
            paper.go(1);try await idle()
            guard FractionStack.groups(model.page,bands:paper.bands).map(\.latex)==answers[0] else {
                throw InkError.problem("Wrong fraction after returning to the first paper")
            }
            print("PASS both restored exercises, all handwritten fractions, editable examples and page turn")
            return
        }
        if ProcessInfo.processInfo.environment["EDGE_UI"]=="1" {
            let sample=dir.appendingPathComponent("120-pages.pdf")
            try UIGraphicsPDFRenderer(bounds:CGRect(x:0,y:0,width:590,height:830)).writePDF(to:sample){ctx in
                for index in 1...120 {
                    ctx.beginPage()
                    ("Practice \(index)" as NSString).draw(at:CGPoint(x:42,y:42),withAttributes:[.font:UIFont.systemFont(ofSize:24)])
                }
            }
            let batch=try await InputReview.prepare([sample],kind:.pdf)
            guard try await paper.appendExamsInBackground(batch)==120 else {throw InkError.problem("PDF not loaded")}
            paper.go(100)
            guard paper.index==100,paper.count==121,paper.document?.page==100 else {throw InkError.problem("PDF not selected")}
            model.controlsExpanded=true
            for width in [320,354,359,360,394,395,419,420,439,440,499,500,519,520,539,540,569,570,619,620,
                          659,660,680,681,740,741,899,900,989,990,1049,1050,1081,1139,1140,1194] {
                try await capture("edge-\(width)",width,550)
            }
            model.select(.lasso)
            try await capture("edge-lasso",320,550)
            model.select(.writing)
            model.toggle(.formula)
            guard paper.placement != nil,model.formulaSwitchOn else {throw InkError.problem("Local formula draft not visible")}
            try await capture("edge-placement",320,550)
            paper.cancelPlacement()
            model.select(.eraser)
            try await capture("edge-eraser",320,550)
            try await options(TypefaceSheet(model:model,tab:.chinese),"edge-han",width:320,height:468)
            try await options(TypefaceSheet(model:model,tab:.english),"edge-en",width:320,height:468)
            try await options(WidthSettings(model:model,paper:paper,kind:.pen),"edge-pen-size",width:264,height:386)
            try await options(WidthSettings(model:model,paper:paper,kind:.eraser),"edge-eraser-size",width:264,height:124)
            print("PASS 43 narrow and boundary scenes, including 120-page PDF placement and lasso")
            return
        }
        if ProcessInfo.processInfo.environment["ADDITIONS_UI"]=="1" {
            let clock=ProcessInfo.processInfo
            let start=clock.systemUptime
            let picker=FormulaBrowser(items:InsertLibrary.entries,inserting:true){_ in}
            print("PICKER prepare ms",(clock.systemUptime-start)*1000)
            try await options(picker,"insert",width:630,height:782)
            try await options(picker,"insert-compact",width:320,height:680)
            try await options(NavigationStack{ChineseChoices(model:model)},"calligraphy",width:458,height:983)
            try await options(NavigationStack{Preferences(model:model,importFont:{_ in})},"prefs10",width:550,height:900)
            for kind in [FormulaBand.Kind.stackedFraction,.compoundFraction] {
                try await options(FormulaOptions(paper:paper,model:model,kind:.constant(kind),variable:.constant(.x),
                                                lengths:.constant([:])),kind.rawValue,width:386,height:648)
            }
            paper.configureGrid(visible:false)
            let centers=[CGPoint(x:288,y:225),CGPoint(x:605,y:225),CGPoint(x:912,y:225),
                         CGPoint(x:288,y:482),CGPoint(x:605,y:482),CGPoint(x:912,y:482)]
            for (i,point) in centers.enumerated() {
                if i==0 {paper.choose(InkSwatch.writing[1])} else if i==1 {paper.choose(InkSwatch.writing[0])}
                try paper.prepareFormula(InsertLibrary.entries[i]);try paper.place(at:point)
            }
            try await capture("insert-paper",1194,834)
            try await options(FormulaInspector(paper:paper,mark:paper.formulas[0]),"inspector",width:518,height:500)
            paper.addPage();paper.configureGrid(visible:true)
            for (x,y,kind) in [(3,3,FormulaBand.Kind.compoundFraction),(9,3,.stackedFraction),(15,3,.fraction)] {
                try paper.insertBand(FormulaBand(start:.init(row:y,col:x),kind:kind,count:2))
            }
            try await capture("fraction-guides",1194,834)
            var files=[URL]()
            for (i,name) in ["WPH11 • Mechanics and Materials","WPH12 • Waves and Electricity","WPH14 • Further Mechanics","WPH11 • 第二份","读取失败"].enumerated() {
                let url=dir.appendingPathComponent(name+".pdf");files.append(url)
                var bytes=UIDocumentSample.handout()
                if i==1 || i==2 {bytes.append(Data("\n% \(i)\n".utf8))}
                if i==4 {bytes=Data("broken".utf8)}
                try bytes.write(to:url)
            }
            let batch=try await InputReview.prepare(files,kind:.pdf)
            try await options(ImportPanel(input:batch){_ in},"exam-batch",width:605,height:755)
            try await options(ImportPanel(input:batch){_ in},"exam-compact",width:320,height:700)
            try paper.appendExams(batch);try await capture("exam-loaded",1194,834)
            guard batch.accepted.count==3,paper.exams.count==3,paper.document?.page==1 else {throw InkError.problem("Batch not opened")}
            print("PASS 12 additional native scenes")
            return
        }
        if FileManager.default.fileExists(atPath:dir.appendingPathComponent("practice.pdf").path) {
            try await PracticeSheet.test(in:dir,session:model) { name in
                try await capture(name,1194,920)
            }
            print("PASS imported practice guide and filled exercise on a native PDF page")
            return
        }
        func sample()async throws {
            paper.canvasViewDidBeginUsingTool(paper.canvas)
            paper.canvas.drawing=PenFixture.gridSample(scriptWidth:2.5)
            paper.canvasViewDrawingDidChange(paper.canvas)
            paper.canvasViewDidEndUsingTool(paper.canvas)
            for _ in 0..<400 where model.pending {try await Task.sleep(nanoseconds:50_000_000)}
            guard model.page.parts.count==14,model.page.parts.allSatisfy({$0.kind != .ink && !$0.note.contains("未能排版")})
                else {throw InkError.problem(model.errorMessage ?? model.status)}
        }
        try await capture("blank",1194,834)
        guard !paper.usesGrid else {throw InkError.problem("New page should accept unruled handwriting")}
        paper.configureGrid(enabled:true)
        model.cellMode = .physics
        try await sample()
        let first=model.page.parts
        guard let v=first.first(where:{$0.value=="v"}) else {throw InkError.problem("Expected v for popup")}
        paper.onFingerTap?(CGPoint(x:v.frame.midX,y:v.frame.midY))
        guard model.quickEdit?.id==v.id else {throw InkError.problem("No editing popup")}
        try await capture("correction",1194,834)
        try await capture("correction-narrow",320,720)
        model.quickEdit=nil
        for (w,h) in [(1194,834),(1081,786),(991,720),(866,680),(834,1194),(701,748),
                      (581,785),(491,738),(416,712),(355,756),(320,720)] {
            try await capture("board-"+String(w),w,h)
            guard first.map(\.id)==model.page.parts.map(\.id),
                  first.map(\.frame)==model.page.parts.map(\.frame),
                  paper.size==CGSize(width:1194,height:834) else {throw InkError.problem("Rotating moved written glyphs")}
        }
        paper.addPage()
        try await capture("portrait-blank",834,1194)
        guard paper.size==CGSize(width:834,height:1194) else {throw InkError.problem("New page did not use portrait layout")}
        try await sample()
        try await capture("portrait",834,1194)
        let portraitPage=model.page
        try await capture("board-395",395,730)
        try await capture("board-464",464,740)
        try await capture("board-540",540,740)
        // Exercise placement, the real picker, and rendering on a new board.
        try await capture("rotated",1194,834)
        paper.addPage()
        model.cellMode = .auto
        let science=ScienceInk(narrow:2.5)
        let offset=CGFloat(5)*paper.gridStep
        for band in ScienceInk.bands.prefix(6) {
            paper.beginPlacement(.add(band))
            guard !paper.canvas.isUserInteractionEnabled else {throw InkError.problem("Tap would draw during placement")}
            try paper.place(at:CGPoint(x:CGFloat(band.start.col)*52+offset+16,y:CGFloat(band.start.row)*52+20))
        }
        guard paper.placement==nil,paper.canvas.isUserInteractionEnabled,paper.bands.count==6,
              !paper.hasInk,try paper.snapshot().inkBox()==nil else {throw InkError.problem("Guide generated ink")}
        try await capture("science-guides",1194,834)
        paper.canvasViewDidBeginUsingTool(paper.canvas)
        paper.canvas.drawing=science.drawing().transformed(using:.init(translationX:offset,y:0))
        paper.canvasViewDrawingDidChange(paper.canvas)
        paper.canvasViewDidEndUsingTool(paper.canvas)
        for _ in 0..<400 where model.pending {try await Task.sleep(nanoseconds:50_000_000)}
        let missed=model.page.parts.filter{$0.kind == .ink || $0.note.contains("未能排版")}
        print("Missing renders",missed.map{[$0.value,$0.note,String(describing:$0.cell)]})
        guard model.page.parts.count==28,missed.isEmpty else {
            throw InkError.problem(model.errorMessage ?? model.status+" "+model.page.plain)
        }
        print("Scientific board",model.page.plain)
        // Each fresh renderer first sees a portrait page with ordinary math,
        // then the larger integral fonts for the first time after rotation.
        // Check the actual PDF proof, not just the recognized string.
        for pass in 1...8 {
            let other=InkRenderer()
            let old=try await other.render(portraitPage,size:CGSize(width:834,height:1194))
            let new=try await other.render(model.page,size:paper.size)
            let same=try await other.render(model.page,size:paper.size)
            guard old.failed.isEmpty,old.items.count==14,new.failed.isEmpty,new.items.count==28,
                  new.items==same.items,same.failed.isEmpty else {
                throw InkError.problem("Missing PDF paint in rotation pass \(pass), \(old.items.count), \(new.items.count), \(same.items.count)")
            }
        }
        print("PASS eight new renderers with portrait, landscape integral and cached redraw")
        try await capture("science",1194,834)
        model.select(.lasso)
        try await capture("science-lasso",1194,834)
        model.select(.writing)
        try await options(NavigationStack{ChineseChoices(model:model)},"chinese",width:490,height:688)
        try await options(RecentTypefaces(model:model),"recent",width:350,height:593)
        for tab in TypefaceTab.allCases {
            try await options(TypefaceSheet(model:model,tab:tab),"font-"+tab.rawValue,width:500,height:690)
        }
        for kind in InkWidth.allCases {
            try await options(WidthSettings(model:model,paper:paper,kind:kind),"width-"+kind.rawValue,width:300,height:kind == .pen ? 288:kind == .eraser ? 124:160)
        }
        for kind in [FormulaBand.Kind.integral,.decay,.fraction,.summation,.condition] {
            try await options(FormulaOptions(paper:paper,model:model,kind:.constant(kind),variable:.constant(.x),
                                            lengths:.constant([:])),kind.rawValue)
        }
        model.controlsExpanded=true
        try await capture("expanded",1194,834)
        paper.addPage()
        for index in [0,6,10] {
            let face=NoteFace.all[index]
            model.chooseEnglish(face)
            try await options(NavigationStack{EnglishChoices(model:model)},"fonts-"+face.code,
                              width:index==6 ? 350:500,height:672)
        }
        model.chooseEnglish(.standard)
        model.toggle(.chinese)
        model.toggle(.integral)
        let start=CellAddress(row:3,col:7)
        try paper.place(at:CGPoint(x:(CGFloat(start.col)+0.4)*52,y:(CGFloat(start.row)+0.3)*52))
        guard model.englishEnabled,!model.chineseEnabled,!model.formulaEnabled,!paper.showsScriptGuides,
              paper.bands.count==1,paper.bands[0].roles==[.integral],
              paper.recognitionGrid.role(start) == .integral,
              paper.recognitionGrid.role(CellAddress(row:3,col:8))==nil else {
            throw InkError.problem("English and integral switches were not independent")
        }
        try await capture("english-integral",1194,834)
        model.controlsExpanded=false
        try await capture("collapsed",1194,834)
        model.controlsExpanded=true
        model.toggle(.formula)
        guard model.formulaEnabled,model.englishEnabled,paper.integralEnabled,paper.showsScriptGuides else {
            throw InkError.problem("Mixed formula and English preferences unavailable")
        }
        try await capture("english-formula",834,1194)
        try await capture("switches-320",320,720)
        model.toggle(.formula)
        model.toggle(.integral)
        model.toggle(.chinese)
        guard paper.bands.isEmpty,!paper.showsScriptGuides,model.cellMode == .auto,model.controlsExpanded else {
            throw InkError.problem("Turning off an integral changed unrelated controls")
        }
        model.controlsExpanded=false
        // Simulated ink and the real correction path, with no access to an
        // existing notebook. Show the natural layout both before and after
        // changing the style. The same logical letters must stay editable.
        paper.addPage()
        model.cellMode = .chinese
        try await capture("han-grid",1194,834)
        model.cellMode = .english
        func settle() async throws {
            for _ in 0..<440 where model.pending {try await Task.sleep(nanoseconds:36_000_000)}
            if model.pending || model.errorMessage != nil {throw InkError.problem(model.errorMessage ?? model.status)}
        }
        func enter(_ value:PKDrawing) async throws {
            paper.canvasViewDidBeginUsingTool(paper.canvas)
            paper.canvas.drawing=value
            paper.canvasViewDrawingDidChange(paper.canvas)
            paper.canvasViewDidEndUsingTool(paper.canvas)
            try await settle()
        }
        let cols=Array(3...9)+Array(11...18)
        let originalLetters=science.practice(cols,row:5)
        try await enter(originalLetters)
        let initialLetters=model.page.parts
        guard initialLetters.count==cols.count else {throw InkError.problem("Missing word cells "+model.page.plain)}
        for (part,ch) in zip(initialLetters,"Initialvelocity") {
            var letter=part
            letter.kind = .text;letter.note="";letter.latex="";letter.text=String(ch)
            model.correct(letter)
            try await settle()
        }
        let text=model.page.parts
        try await capture("english-letters",1194,834)
        model.setNaturalEnglish(true);try await settle()
        try await capture("english-words",1194,834)
        guard text==model.page.parts,paper.handwriting==originalLetters,model.page.plain=="Initial velocity" else {
            throw InkError.problem("Word mode changed text or ink")
        }
        let letter=model.visualFrame(text[8])
        paper.onFingerTap?(CGPoint(x:letter.midX,y:letter.midY))
        guard model.quickEdit?.id==text[8].id else {throw InkError.problem("Incorrect word hit")}
        try await capture("english-edit",1194,834)
        model.quickEdit=nil
        model.setNaturalEnglish(false);try await settle()
        paper.addPage()
        model.cellMode = .physics
        for (row,col,kind,length) in [(3,5,FormulaBand.Kind.fraction,3),(3,10,.vector,1),(3,13,.radical,1),
            (6,5,.derivative,1),(6,8,.secondDerivative,1),(6,11,.summation,1),(6,14,.limit,1),
            (9,5,.overline,2),(9,9,.dot,1),(9,11,.doubleDot,1),(9,14,.condition,1)] {
            try paper.insertBand(FormulaBand(start:.init(row:row,col:col),kind:kind,count:length))
        }
        try await capture("structure-grid",1194,834)
        let row=3,step=paper.gridStep,grid=paper.recognitionGrid,source=PenFixture.gridSample().strokes
        var lines=[PKStroke]()
        func add(_ indices:[Int],_ col:Int,_ slot:CellSlot,_ tone:Int=0){
            let glyph=indices.map{source[$0]}
            let box=PKDrawing(strokes:glyph).bounds
            let frame=grid.frame(.init(row:row,col:col),slot:slot).applying(.init(scaleX:paper.size.width,y:paper.size.height))
            let height=indices == [0] ? step*33/52:box.height/0.85
            let s=min(frame.width*0.85/box.width,frame.height/height)
            let t=CGAffineTransform(a:s,b:0,c:0,d:s,tx:frame.midX-box.midX*s,ty:frame.midY-box.midY*s)
            for item in glyph {
                let path=PKStrokePath(controlPoints:Array(item.path),creationDate:Date(timeIntervalSinceReferenceDate:Double(lines.count)+6000))
                lines.append(PKStroke(ink:PKInk(.pen,color:InkSwatch.writing[tone].color),path:path,transform:t,randomSeed:UInt32(lines.count)+158))
            }
        }
        add([0],5,.upper,1);add([14,15],6,.upper);add([2],7,.upper,1)
        add([2],6,.lower,2);add([0],10,.base,1);add([2],13,.base,2)
        try await enter(PKDrawing(strokes:lines))
        let groups=model.page.rows.flatMap(StructuredNotation.groups)
        print("Pencil templates",model.page.plain)
        guard groups.map(\.latex)==[#"\frac{v+2}{2}"#,#"\vec{v}"#,#"\sqrt{2}"#] else {
            throw InkError.problem("Missing pencil template")
        }
        try await capture("structure-typeset",1194,834)
        model.raw=true
        try await capture("structure-raw",1194,834)
        model.raw=false
        model.cellMode = .auto
        try await settle()
        let lesson=dir.appendingPathComponent("lesson.pdf")
        try UIDocumentSample.handout().write(to:lesson)
        try paper.importPDF(lesson)
        guard let pdf=paper.document,pdf.rows.count==4 else {throw InkError.problem("PDF not ready")}
        let reader=DocumentReader(url:pdf.url)
        let chapters=try await reader.chapters(),paragraphs=try await reader.paragraphs(on:1)
        guard chapters.count==4,paragraphs.count>=4 else {throw InkError.problem("Incomplete PDF navigation")}
        model.browsingPDF=true
        try await capture("pdf-thumbnails",1194,834)
        model.documentTab = .chapters
        try await capture("pdf-chapters",1194,834)
        model.documentTab = .paragraphs
        try await capture("pdf-paragraphs",1194,834)
        let target=paragraphs.first(where:{$0.title.contains("scale")}) ?? paragraphs[2]
        paper.jump(in:pdf.id,page:target.page,area:target.area)
        try await capture("pdf-focus",1194,834)
        try await capture("pdf-narrow",355,720)
        let side=DocumentSidebar(document:pdf,tab:.constant(.chapters),select:{_,_ in},close:{})
        try await options(side.entering("velocity"),"search",width:340,height:620)
        try await options(side.entering("zzmissing"),"search-none",width:312,height:552)
        try await options(testExportView(pdf,"1、3-4"),"pdf-range",width:460,height:420)
        try await options(testExportView(pdf,"3-9"),"pdf-invalid",width:320,height:460)
        model.browsingPDF=false
        paper.fit()
        paper.jump(in:pdf.id,page:1,area:nil)
        try await settle()
        guard !paper.usesGrid else {throw InkError.problem("PDF wrongly switched to a grid")}
        // Original velocity worksheet, one handwritten x² and a local integral.
        let free=PKDrawing(strokes:Array(PenFixture.sample().strokes[2...4]))
            .transformed(using:.init(translationX:440,y:806))
        try await enter(free)
        let beforeLocal=model.page.parts
        try paper.insertBand(ScienceInk.bands[0].at(.init(row:19,col:3)))
        try await settle()
        try await capture("pdf-guide",834,1194)
        let area=science.drawing{$0.row==1}.transformed(using:.init(translationX:104,y:936))
        try await enter(PKDrawing(strokes:free.strokes+area.strokes))
        guard paper.hasLocalBands,beforeLocal.count>0,model.page.parts.count==beforeLocal.count+7,
              model.page.plain.contains(#"\int_{0}^{1}"#),
              beforeLocal.allSatisfy({model.page.parts.contains($0)}) else {
            throw InkError.problem("Mixed handout failed "+model.page.plain)
        }
        print("Mixed handout",model.page.plain)
        try await capture("pdf-local",834,1194)
        print("PASS four independent switches and three PDF browser tabs")
        print("PASS all three English typeface panels")
        print("PASS 11 widths, 14 fixed glyphs, portrait and landscape")
        print("PASS 3 additional threshold widths, guided science board, lasso and five formula options")
    }
}

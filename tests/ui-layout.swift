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
            let hits=[CGPoint(x:w-(w>865 ? 36:26),y:top+30),CGPoint(x:w-(w>865 ? 40:28),y:footer-23)]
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
            try await Task.sleep(nanoseconds:260_000_000)
            let format=UIGraphicsImageRendererFormat()
            format.scale=2;format.opaque=true
            let image=UIGraphicsImageRenderer(bounds:menu.view.bounds,format:format).image { _ in
                menu.view.drawHierarchy(in:menu.view.bounds,afterScreenUpdates:true)
            }
            guard let bytes=image.pngData(),let cg=image.cgImage,try Gray(image:cg).inkBox() != nil else {throw InkError.problem("No formula choices")}
            try bytes.write(to:dir.appendingPathComponent("choices-"+name+".png"))
            menu.willMove(toParent:nil);menu.view.removeFromSuperview();menu.removeFromParent()
        }
        try await options(NavigationStack{ChineseChoices(model:model)},"chinese",width:490,height:688)
        try await options(RecentTypefaces(model:model),"recent",width:350,height:593)
        for kind in [FormulaBand.Kind.integral,.decay] {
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
        print("PASS four independent switches and three PDF browser tabs")
        print("PASS all three English typeface panels")
        print("PASS 11 widths, 14 fixed glyphs, portrait and landscape")
        print("PASS 3 additional threshold widths, guided science board, lasso and two formula options")
    }
}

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
            guard model.page.parts.count==14 else {throw InkError.problem(model.errorMessage ?? model.status)}
        }
        try await capture("blank",1194,834)
        model.cellMode = .physics
        try await sample()
        let first=model.page.parts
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
        print("PASS 11 widths, 14 fixed glyphs, portrait and landscape")
    }
}

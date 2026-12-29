import SwiftUI
import UIKit
import UniformTypeIdentifiers

extension Color {
    static let pine=Color(red:0.045,green:0.345,blue:0.31)
    static let ink=Color(red:0.09,green:0.17,blue:0.22)
    static let mist=Color(red:0.935,green:0.946,blue:0.943)
}

@main struct PhysicsInkApp:App {
    @StateObject private var session=BoardSession()
    var body:some Scene {
        WindowGroup {
            BoardHome(model:session,paper:session.paper)
                .preferredColorScheme(.light).tint(.pine)
                .onOpenURL{file in if file.pathExtension.lowercased()=="pdf" {session.acceptPDF(file)}}
                .onReceive(NotificationCenter.default.publisher(for:UIApplication.didReceiveMemoryWarningNotification)) { _ in session.memoryPressure() }
        }
    }
}

struct ExportFile:Identifiable {
    let id=UUID()
    let location:URL
    init(location:URL){self.location=location}
    init(data:Data,name:String)throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent("export-"+id.uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        location=dir.appendingPathComponent(name+".pdf")
        try data.write(to:location,options:.atomic)
    }
}
struct ShareItem:UIViewControllerRepresentable {
    var file:ExportFile
    func makeUIViewController(context:Context)->UIActivityViewController {
        let c=UIActivityViewController(activityItems:[file.location],applicationActivities:nil)
        let dir=file.location.deletingLastPathComponent()
        c.completionWithItemsHandler={_,_,_,_ in try? FileManager.default.removeItem(at:dir)}
        return c
    }
    func updateUIViewController(_ c:UIActivityViewController,context:Context){}
    static func dismantleUIViewController(_ c:UIActivityViewController,coordinator:()){
        // AirDrop and Save to Files can finish after the sheet closes. Their
        // UIActivity completion handlers own removal of the private export.
    }
}
struct RoundTool:View {
    var name:String
    var symbol:String
    var selected=false
    var action:()->Void
    var body:some View {
        Button(action:action){
            Image(systemName:symbol).font(.system(size:19,weight:.medium)).frame(width:44,height:44)
                .foregroundStyle(selected ? Color.white:.ink)
                .background(selected ? Color.pine:.clear,in:Circle()).contentShape(Circle())
        }.buttonStyle(.plain).accessibilityLabel(name).help(name)
    }
}
enum ImportWhat {case font,pdf,archive}

struct BoardHome:View {
    @ObservedObject var model:BoardSession
    @ObservedObject var paper:Paper
    @Environment(\.scenePhase) private var phase
    @StateObject private var updates=UpdateSettings()
    @State private var support=false
    @State private var smallGrid=false
    @State private var archiveWork:Task<Void,Never>?
    @State private var archiveText=""
    @State private var prefs=false
    @State private var formulas=false
    @State private var review=false
    @State private var goodnotes=false
    @State private var demo=false
    @State private var importing=false
    @State private var kind=ImportWhat.pdf
    @State private var share:ExportFile?
    @State private var position=ScreenPosition()
    private var board:some View {
        GeometryReader { proxy in
            let wide=proxy.size.width>1080
            let regular=proxy.size.width>865
            VStack(spacing:0){
                HStack(spacing:4) {
                    if wide {
                        HStack(spacing:9){
                            Text("v₀").font(.custom("Baskerville-Italic",size:31)).foregroundStyle(Color.pine)
                            Text("物理板书").font(.headline.weight(.semibold))
                        }.padding(.trailing,12)
                    }
                    RoundTool(name:"书写",symbol:"pencil.tip",selected:!model.eraser && !model.marker){model.select(.writing)}
                    RoundTool(name:"记号笔",symbol:"highlighter",selected:model.marker){model.select(.marker)}
                    ToneButton(paper:paper,model:model)
                    RoundTool(name:"橡皮",symbol:"eraser",selected:model.eraser){model.select(.eraser)}
                    if proxy.size.width>410 {Divider().frame(height:22).padding(.horizontal,4)}
                    RoundTool(name:"撤销",symbol:"arrow.uturn.backward"){paper.undo()}.disabled(!paper.canUndo).opacity(paper.canUndo ? 1:0.3)
                    if proxy.size.width>490 {
                        RoundTool(name:"重做",symbol:"arrow.uturn.forward"){paper.redo()}.disabled(!paper.canRedo).opacity(paper.canRedo ? 1:0.3)
                    }
                    Spacer(minLength:0)
                    if proxy.size.width>354 {GridButton(model:model,paper:paper,title:proxy.size.width>700)}
                    if regular {
                        Picker("显示方式",selection:$model.raw) {
                            Text("自动排版").tag(false)
                            Text("原笔迹").tag(true)
                        }.pickerStyle(.segmented).frame(width:195)
                        Spacer(minLength:0)
                    } else if proxy.size.width>415 {
                        RoundTool(name:model.raw ? "显示排版":"显示原笔迹",symbol:model.raw ? "textformat":"pencil.and.outline",selected:model.raw){model.raw.toggle()}
                    }
                    if regular {
                        Button {review=true} label:{
                            Label(model.page.reviewCount>0 ? "核对 \(model.page.reviewCount)":"校对",systemImage:"checklist")
                                .font(.subheadline.weight(.medium)).padding(.horizontal,8).frame(height:42)
                        }.disabled(model.page.empty || model.pending)
                    }
                    if proxy.size.width>990 {
                        RoundTool(name:"爱德思公式库",symbol:"function"){formulas=true}
                    }
                    if proxy.size.width>580 {
                        RoundTool(name:"导出本页 PDF",symbol:"square.and.arrow.up"){export()}.disabled(model.pending)
                    }
                    Menu {
                        if proxy.size.width<=354 {
                            Button("方格与识别",systemImage:"square.grid.3x3"){smallGrid=true}
                        }
                        Button("爱德思物理公式库",systemImage:"function"){formulas=true}
                        Button("导入 PDF 题纸",systemImage:"doc.badge.plus"){pick(.pdf)}
                        Button("新建空白页",systemImage:"plus"){paper.addPage()}
                        Button("导出本页 PDF",systemImage:"square.and.arrow.up"){export()}.disabled(model.pending)
                        if proxy.size.width<=415 {
                            Button(model.raw ? "显示排版":"显示原笔迹",systemImage:"textformat"){model.raw.toggle()}
                        }
                        if !regular {
                            Button("校对识别结果",systemImage:"checklist"){review=true}.disabled(model.page.empty || model.pending)
                            Button("重做",systemImage:"arrow.uturn.forward"){paper.redo()}.disabled(!paper.canRedo)
                        }
                        Divider()
                        Button("查看排版示例",systemImage:"text.viewfinder"){demo=true;goodnotes=true}
                        Button("Goodnotes 并排识别",systemImage:"rectangle.split.2x1"){demo=false;goodnotes=true}
                        Button("适合页面",systemImage:"arrow.down.right.and.arrow.up.left"){paper.fit()}
                        Button("识别未排版笔迹",systemImage:"arrow.clockwise"){model.changed(immediate:true)}.disabled(!paper.hasInk)
                        Button("书写与字体",systemImage:"slider.horizontal.3"){prefs=true}
                        Menu("备份与恢复",systemImage:"externaldrive"){
                            Button("备份全部笔记",systemImage:"arrow.up.doc"){archive(nil)}
                            Button("从备份添加副本",systemImage:"arrow.down.doc"){pick(.archive)}
                        }.disabled(model.pending)
                        Button("更新与反馈",systemImage:"bubble.left.and.text.bubble.right"){support=true}
                    } label:{Image(systemName:"ellipsis.circle").font(.title2).foregroundStyle(Color.ink).frame(width:44,height:44)}
                    .accessibilityLabel("更多")
                }.foregroundStyle(Color.ink).padding(.horizontal,regular ? 14:4).frame(height:60)
                Divider()
                ZStack {
                    Color.mist
                    PaperView(paper:paper)
                    if !paper.hasInk && !paper.isPDF && paper.count==1 {
                        VStack(spacing:12) {
                            Image(systemName:"pencil.and.scribble").font(.system(size:31,weight:.light))
                            Text(model.pencilOnly ? "用 Apple Pencil 直接写":"用手指或 Apple Pencil 直接写").font(.headline.weight(.medium))
                            Text(paper.usesGrid ? "一格一字，横写竖写都可以":"停笔后在原处排版，双指缩放").font(.subheadline)
                        }.foregroundStyle(Color.ink.opacity(0.38)).allowsHitTesting(false)
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
                Divider()
                HStack(spacing:5) {
                    if model.checking {ProgressView().controlSize(.small)}
                    else {Image(systemName:model.raw ? "pencil.and.outline":"checkmark.circle").foregroundStyle(Color.pine)}
                    Text(model.raw ? "原笔迹":model.status).lineLimit(1).font(.footnote).foregroundStyle(.secondary)
                    Spacer(minLength:0)
                    if wide {
                        Text(model.fontLabel+"  ·  Baskerville Italic").lineLimit(1).font(.footnote).foregroundStyle(.secondary)
                        Spacer(minLength:0)
                    }
                    Button {paper.go(paper.index-1)}label:{Image(systemName:"chevron.left").frame(width:36,height:42)}.disabled(paper.index<=0).accessibilityLabel("上一页")
                    Menu {
                        ForEach(0..<paper.count,id:\.self){i in Button("第 \(i+1) 页"){paper.go(i)}}
                    }label:{Text("\(paper.index+1) / \(paper.count)").font(.subheadline.monospacedDigit()).fixedSize().frame(minHeight:42)}
                    Button {paper.go(paper.index+1)}label:{Image(systemName:"chevron.right").frame(width:36,height:42)}.disabled(paper.index+1>=paper.count).accessibilityLabel("下一页")
                    Button {paper.addPage()}label:{Image(systemName:"plus").font(.headline).frame(width:40,height:42)}.accessibilityLabel("新建空白页")
                }.padding(.horizontal,regular ? 20:8).frame(height:46)
            }.background(.white)
        }
    }
    var body:some View {
        board
        .background(TrackWindow{position=$0})
        .disabled(archiveWork != nil)
        .overlay {
            if archiveWork != nil {
                ZStack{
                    Color.black.opacity(0.12).ignoresSafeArea()
                    VStack(spacing:18){
                        ProgressView(archiveText)
                        Button("取消",role:.cancel){archiveWork?.cancel()}
                    }.padding(26).background(.regularMaterial,in:RoundedRectangle(cornerRadius:22))
                }
            }
        }
        .onAppear{updates.activate(true);model.connect()}
        .onChange(of:phase){_,next in
            if next != .active {model.inactive()}
            let idle = next == .background && archiveWork==nil && model.quickEdit==nil &&
                !review && !goodnotes && !importing && share==nil && paper.safeForUpdate()
            updates.activate(!idle)
        }
        .sheet(isPresented:$support){SupportPanel(updates:updates)}
        .sheet(isPresented:$smallGrid){GridOptions(model:model,paper:paper)}
        .sheet(isPresented:$formulas){FormulaBrowser(items:EquationBook.shared.entries)}
        .sheet(isPresented:$prefs) { Preferences(model:model){pick(.font)} }
        .sheet(isPresented:$review) {ReviewList(model:model)}
        .sheet(item:$model.quickEdit){ chosen in
            NavigationStack {
                FragmentEditor(value:chosen,engine:model.engine,apply:model.correct)
                    .toolbar {ToolbarItem(placement:.cancellationAction){Button("取消"){model.quickEdit=nil}}}
            }
        }
        .sheet(item:$share) {ShareItem(file:$0)}
        .fullScreenCover(isPresented:$goodnotes) { Sidecar(position:position,demo:demo,assist:model.assist) }
        .fileImporter(isPresented:$importing,allowedContentTypes:importTypes,onCompletion:handleImport)
        .alert("物理板书",isPresented:Binding(get:{model.errorMessage != nil},set:{if !$0 {model.errorMessage=nil}})){
            Button("知道了",role:.cancel){}
        }message:{Text(model.errorMessage ?? "")}
    }
    private var importTypes:[UTType] {
        switch kind {
        case .pdf:return [.pdf]
        case .archive:return [UTType(filenameExtension:"physicsink") ?? .data]
        case .font:return [.font,UTType(filenameExtension:"ttf") ?? .font,UTType(filenameExtension:"otf") ?? .font]
        }
    }
    private func handleImport(_ result:Result<URL,Error>){
        do {
            let url=try result.get()
            switch kind {
            case .pdf:model.acceptPDF(url)
            case .font:model.importFont(url)
            case .archive:archive(url)
            }
        } catch {
            if (error as NSError).code != NSUserCancelledError {model.errorMessage=error.localizedDescription}
        }
    }
    func pick(_ type:ImportWhat){kind=type;importing=true}
    @MainActor private func archive(_ input:URL?){
        guard archiveWork==nil else {return}
        archiveText=input==nil ? "准备本地备份":"验证备份并追加副本"
        archiveWork=Task { @MainActor in
            defer {archiveWork=nil}
            do {
                if let input {
                    let access=input.startAccessingSecurityScopedResource()
                    defer {if access {input.stopAccessingSecurityScopedResource()}}
                    let count=try await paper.restoreInBackground(from:input)
                    paper.go(paper.count-count)
                    model.status="已追加 \(count) 页，原笔记已保留"
                } else {
                    let folder=FileManager.default.temporaryDirectory.appendingPathComponent("export-"+UUID().uuidString)
                    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
                    do {
                        let date=DateFormatter()
                        date.locale=Locale(identifier:"en_US_POSIX")
                        date.dateFormat="yyyyMMdd-HHmmss"
                        let file=folder.appendingPathComponent("物理板书-"+date.string(from:Date())+".physicsink")
                        try await paper.backupInBackground(to:file)
                        try Task.checkCancellation()
                        share=ExportFile(location:file)
                    } catch {try? FileManager.default.removeItem(at:folder);throw error}
                }
            } catch is CancellationError {model.status="已取消，原笔记已保留"}
            catch {model.errorMessage=error.localizedDescription}
        }
    }
    func export(){
        do {share=try ExportFile(data:paper.exportPDF(),name:"物理板书 · 第 \(paper.index+1) 页")}
        catch {model.errorMessage=error.localizedDescription}
    }
}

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

/// Keep the top-level menu short on a full term of past papers. Small
/// documents still take one tap, with the PDF's own numbering preserved.
private struct PageJumpLinks:View {
    let count:Int
    var exam:[Int:Int]?=nil
    let go:(Int)->Void
    private func links(_ range:Range<Int>,_ keys:[Int]?)->some View {
        ForEach(range,id:\.self) { i in
            let page=keys?[i] ?? i+1
            Button("第 \(page) 页"){go(exam?[page] ?? i)}
        }
    }
    var body:some View {
        let keys=exam?.keys.sorted()
        let total=keys?.count ?? count
        if total<=40 {links(0..<total,keys)}
        else {
            ForEach(Array(stride(from:0,to:total,by:25)),id:\.self) { start in
                let end=min(total,start+25)
                let first=keys?[start] ?? start+1
                let last=keys?[end-1] ?? end
                Menu("第 \(first)–\(last) 页") {links(start..<end,keys)}
            }
        }
    }
}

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
    @State private var typefaces=false
    @State private var detailed:Fragment?
    @State private var formulas=false
    @State private var review=false
    @State private var goodnotes=false
    @State private var demo=false
    @State private var importing=false
    @State private var selection:InputReview?
    @State private var fontRightsConfirmed=false
    @State private var kind=ImportWhat.pdf
    @State private var share:ExportFile?
    @State private var choosingPDFPages = false
    @State private var pdfRequest: PDFExportRequest?
    @State private var position=ScreenPosition()
    private func sidebar(_ document:PaperDocument,compact:Bool)->some View {
        DocumentSidebar(document:document,tab:$model.documentTab) { page,area in
            paper.jump(in:document.id,page:page,area:area)
            if compact {model.browsingPDF=false}
        } close:{
            model.browsingPDF=false
        }.id(document.id)
    }
    private var sheetSurface:some View {
        ZStack {
            Color.mist
            PaperView(paper:paper)
            if !paper.hasInk && !paper.isPDF && paper.count==1 && paper.bands.isEmpty && paper.formulas.isEmpty && paper.placement==nil {
                VStack(spacing:12) {
                    Image(systemName:"pencil.and.scribble").font(.system(size:31,weight:.light))
                    Text(model.pencilOnly ? "用 Apple Pencil 直接写":"用手指或 Apple Pencil 直接写").font(.headline.weight(.medium))
                    Text(model.drawingOnly ? "纯手写，重新打开识别也会保留图形":
                            paper.usesGrid ? "一格一字，横写竖写都可以":"停笔后在原处排版，双指缩放").font(.subheadline)
                }.foregroundStyle(Color.ink.opacity(0.38)).allowsHitTesting(false)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .overlay {
            if let item=model.quickEdit,!model.showingOriginal {
                QuickCorrection(model:model,chosen:item){detailed=$0}.id(item.id)
            }
        }
    }
    @ViewBuilder private func indicator(width: CGFloat) -> some View {
        if let placement=paper.placement {
            Button("取消"){paper.cancelPlacement()}.frame(minWidth:44,minHeight:44)
            switch placement {
            case .add(let value):
                Text(width>590 ? "点左上角放置\(value.kind.title) · \(value.dimensions)" : "点起点 · \(value.dimensions)")
                    .font(.footnote.weight(.medium)).lineLimit(1).foregroundStyle(Color.pine)
            case .equation(let mark):
                Text(width>590 ? "点空白处放置「\(mark.title)」"+(paper.pencilOnly ? "，用手指点公式可编辑":"，在「更多 › 本页公式」编辑") : "点空白处放置公式")
                    .font(.footnote.weight(.medium)).lineLimit(1).foregroundStyle(Color.pine)
            case .remove:
                Text(width>590 ? "点要移除的空公式格，撤销可恢复":"点空公式格").font(.footnote).lineLimit(1)
            }
        } else if model.lasso {
            Button("完成"){model.select(.writing)}.fontWeight(.semibold).frame(minWidth:44,minHeight:44)
            Text(paper.lassoNotice ?? (width>590 ? "圈选原笔迹并拖动，完成后显示排版" : "圈选拖动")).font(.footnote).lineLimit(1)
        } else {
            if model.checking {ProgressView().controlSize(.small)}
            else if width>455 {Image(systemName:model.raw ? "pencil.and.outline":"checkmark.circle").foregroundStyle(Color.pine)}
            if width>390 {
                Text(model.editingOriginal ? "擦除原笔迹，切回书写恢复排版":model.raw ? "原笔迹":model.drawingOnly ? "纯手写，保留图形":model.status)
                    .lineLimit(1).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
    private var board:some View {
        GeometryReader { proxy in
            let wide=proxy.size.width>1080
            let regular=proxy.size.width>865
            let compact=proxy.size.width<760
            VStack(spacing:0){
                HStack(spacing:proxy.size.width<=354 ? 0:4) {
                    if wide {
                        HStack(spacing:9){
                            Text("v₀").font(.custom(Assets.latinPostScript,size:28)).foregroundStyle(Color.pine)
                            Text("物理板书").font(.headline.weight(.semibold))
                        }.padding(.trailing,12)
                    }
                    RoundTool(name:"书写",symbol:"pencil.tip",selected:!model.eraser && !model.marker && !model.lasso){model.select(.writing)}
                    RoundTool(name:"记号笔",symbol:"highlighter",selected:model.marker){model.select(.marker)}
                    ToneButton(paper:paper,model:model)
                    RoundTool(name:"橡皮",symbol:"eraser",selected:model.eraser){model.select(.eraser)}
                    RoundTool(name:"套索",symbol:"lasso",selected:model.lasso){model.select(model.lasso ? .writing:.lasso)}
                    if proxy.size.width>442 {Divider().frame(height:22).padding(.horizontal,4)}
                    if proxy.size.width>394 {
                        RoundTool(name:"撤销",symbol:"arrow.uturn.backward"){paper.undo()}.disabled(!paper.canUndo).opacity(paper.canUndo ? 1:0.3)
                    }
                    if proxy.size.width>539 {
                        RoundTool(name:"重做",symbol:"arrow.uturn.forward"){paper.redo()}.disabled(!paper.canRedo).opacity(paper.canRedo ? 1:0.3)
                    }
                    Spacer(minLength:0)
                    GridButton(model:model,paper:paper,title:proxy.size.width>740)
                    if regular {
                        Picker("显示方式",selection:Binding(get:{model.showingOriginal},set:{
                            if model.editingOriginal {model.select(.writing)}
                            model.raw=$0
                        })) {
                            Text("自动排版").tag(false)
                            Text("原笔迹").tag(true)
                        }.pickerStyle(.segmented).frame(width:195)
                        Spacer(minLength:0)
                    } else if proxy.size.width>463 {
                        RoundTool(name:model.showingOriginal ? "显示排版":"显示原笔迹",symbol:model.showingOriginal ? "textformat":"pencil.and.outline",selected:model.showingOriginal){
                            if model.editingOriginal {model.select(.writing);model.raw=false} else {model.raw.toggle()}
                        }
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
                    if proxy.size.width>630 {
                        RoundTool(name:paper.document == nil ? "导出本页 PDF" : "导出 PDF",symbol:"square.and.arrow.up"){export()}.disabled(model.pending)
                    }
                    Menu {
                        if proxy.size.width<=394 {
                            Button("撤销",systemImage:"arrow.uturn.backward"){paper.undo()}.disabled(!paper.canUndo)
                        }
                        if proxy.size.width<=394 {
                            Button("方格与识别",systemImage:"square.grid.3x3"){smallGrid=true}
                        }
                        Button("插入物理公式",systemImage:"function"){formulas=true}
                        if !paper.formulas.isEmpty {
                            Menu("本页公式",systemImage:"list.bullet.rectangle") {
                                ForEach(Array(paper.formulas.enumerated()),id:\.element.id) { index,mark in
                                    Button("\(index + 1)  \(mark.title)") {
                                        paper.cancelPlacement()
                                        paper.formulaSelection=mark
                                    }
                                }
                            }
                        }
                        Button("导入 PDF 试卷（可多选）",systemImage:"doc.badge.plus"){pick(.pdf)}.disabled(model.pending)
                        Button("新建空白页",systemImage:"plus"){paper.addPage()}
                        Button("添加一页试写",systemImage:"square.and.pencil"){
                            do {try paper.addPracticePage()}
                            catch {model.errorMessage=error.localizedDescription}
                        }.disabled(model.pending)
                        Button(paper.document == nil ? "导出本页 PDF" : "导出 PDF",systemImage:"square.and.arrow.up"){export()}.disabled(model.pending)
                        if proxy.size.width<=463 {
                            Button(model.showingOriginal ? "显示排版":"显示原笔迹",systemImage:"textformat"){
                                if model.editingOriginal {model.select(.writing);model.raw=false} else {model.raw.toggle()}
                            }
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
                if model.controlsExpanded {
                    RecognitionStrip(model:model,paper:paper,width:proxy.size.width)
                    Divider()
                }
                HStack(spacing:0) {
                    if model.browsingPDF,!compact,let doc=paper.document {
                        sidebar(doc,compact:false).frame(width:min(320,proxy.size.width*0.35))
                        Divider()
                    }
                    sheetSurface
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
                .overlay(alignment:.leading) {
                    if model.browsingPDF,compact,let doc=paper.document {
                        ZStack(alignment:.leading) {
                            Color.black.opacity(0.13).onTapGesture {model.browsingPDF=false}
                            sidebar(doc,compact:true).frame(width:min(314,proxy.size.width-36))
                        }
                    }
                }
                Divider()
                HStack(spacing:5) {
                    if paper.document != nil {
                        Button {model.browsingPDF.toggle()} label:{
                            HStack(spacing:6) {
                                Image(systemName:"sidebar.left")
                                if proxy.size.width>560 {Text("PDF 浏览").font(.subheadline.weight(.medium))}
                            }.foregroundStyle(Color.pine).frame(minWidth:44,minHeight:44)
                        }.accessibilityLabel(model.browsingPDF ? "收起 PDF 浏览":"浏览和搜索 PDF")
                    }
                    indicator(width:proxy.size.width)
                    Spacer(minLength:0)
                    if proxy.size.width>=540 {
                        Button {typefaces=true} label:{
                            HStack(spacing:6) {
                                if wide {Text(model.fontLabel+"  ·  "+model.englishFace.title).lineLimit(1).font(.footnote)}
                                else if proxy.size.width>750 {Text(model.englishFace.title).lineLimit(1).font(.footnote)}
                                else {Image(systemName:"textformat")}
                                Image(systemName:"chevron.up").font(.caption2)
                            }.foregroundStyle(Color.pine).frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                        }.accessibilityLabel("快速切换字体").accessibilityValue(model.englishFace.title)
                            .popover(isPresented:$typefaces,arrowEdge:.bottom){RecentTypefaces(model:model)}
                        Spacer(minLength:0)
                    }
                    Button {paper.go(paper.index-1)}label:{Image(systemName:"chevron.left").frame(width:36,height:42)}.disabled(paper.index<=0).accessibilityLabel("上一页")
                    Menu {
                        if !paper.exams.isEmpty {
                            Section("切换试卷") {
                                ForEach(paper.exams) { exam in
                                    Button {
                                        paper.go(exam.start)
                                    } label: {
                                        let title="\(exam.title) · \(exam.length) 页"
                                        if exam.id==paper.document?.id {Label(title,systemImage:"checkmark")}
                                        else {Text(title)}
                                    }
                                }
                            }
                            if let current=paper.document {
                                Menu("本卷页码") {
                                    PageJumpLinks(count:current.rows.count,exam:current.rows,go:paper.go)
                                }
                            }
                            Menu("全部页码") {pageLinks}
                        } else {pageLinks}
                    }label:{Text("\(paper.index+1) / \(paper.count)").font(.subheadline.monospacedDigit()).fixedSize().frame(minHeight:42)}
                    Button {paper.go(paper.index+1)}label:{Image(systemName:"chevron.right").frame(width:36,height:42)}.disabled(paper.index+1>=paper.count).accessibilityLabel("下一页")
                    Button {paper.addPage()}label:{Image(systemName:"plus").font(.headline).frame(width:40,height:42)}.accessibilityLabel("新建空白页")
                }.padding(.horizontal,regular ? 20:8).frame(height:46)
            }.background(.white)
        }
    }
    private var pageLinks:some View {
        PageJumpLinks(count:paper.count,go:paper.go)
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
        .onAppear{
            paper.onInsertedFormula=FormulaBrowser.remember
            updates.activate(true)
            model.connect()
        }
        .onChange(of:paper.document?.id){_,_ in model.documentTab = .thumbnails}
        .onChange(of:phase){_,next in
            if next != .active {model.inactive()}
            let idle = next == .background && archiveWork==nil && model.quickEdit==nil && detailed==nil && !typefaces &&
                !review && !goodnotes && !importing && selection==nil && paper.formulaSelection==nil && !formulas && !choosingPDFPages && share==nil && paper.safeForUpdate()
            updates.activate(!idle)
        }
        .sheet(isPresented:$support){SupportPanel(updates:updates)}
        .sheet(isPresented:$smallGrid){GridOptions(model:model,paper:paper)}
        .sheet(isPresented:$formulas) {
            FormulaBrowser(items:InsertLibrary.entries,inserting:true) {entry in
                model.select(.writing)
                do {try paper.prepareFormula(entry)}
                catch {model.errorMessage=error.localizedDescription}
            }
        }
        .sheet(item:$paper.formulaSelection) { mark in
            FormulaInspector(paper:paper,mark:mark)
                .presentationDetents([.height(500),.large])
        }
        .sheet(isPresented:$prefs) { Preferences(model:model){ confirmed in
            if confirmed {fontRightsConfirmed=true;pick(.font)}
        } }
        .sheet(isPresented:$review) {ReviewList(model:model)}
        .sheet(item:$detailed){ chosen in
            NavigationStack {
                FragmentEditor(value:chosen,engine:model.engine,apply:model.correct)
                    .toolbar {ToolbarItem(placement:.cancellationAction){Button("取消"){detailed=nil}}}
            }
        }
        .sheet(isPresented: $choosingPDFPages, onDismiss: startPDFExport) {
            if let document = paper.document {
                PDFExportPicker(document: document, raw: model.showingOriginal) { pdfRequest = $0 }
                    .id(document.id).presentationDetents([.medium, .large])
            }
        }
        .sheet(item:$share) {ShareItem(file:$0)}
        .fullScreenCover(isPresented:$goodnotes) { Sidecar(position:position,demo:demo,assist:model.assist) }
        .sheet(item:$selection) { staged in
            ImportPanel(input:staged,existingPages:paper.count,existingBytes:paper.totalPDFBytes) { batch in
                if batch.kind == .font {try await model.importFonts(batch)}
                else {try saveExams(batch)}
            }
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:importTypes,allowsMultipleSelection:kind != .archive,
                      onCompletion:handleImport,onCancellation:{fontRightsConfirmed=false})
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
    @MainActor private func saveExams(_ batch:InputReview)throws {
        let count = try paper.appendExams(batch)
        model.status="已添加 \(batch.accepted.count) 份试卷，共 \(count) 页"
    }
    @MainActor private func stageSelection(_ urls:[URL],kind:LocalInput,authorized:Bool){
        guard archiveWork==nil else {return}
        let known=kind == .pdf ? paper.knownPDFs:Set(model.renderer.myFaces.map(\.id))
        archiveText="正在读取文件"
        archiveWork=Task { @MainActor in
            defer {archiveWork=nil}
            do {
                let batch=try await InputReview.prepare(urls,kind:kind,known:known,authorized:authorized){ n,total in
                    await MainActor.run { archiveText="正在读取 \(n) / \(total)" }
                }
                try Task.checkCancellation()
                if batch.canSkipReview {try saveExams(batch)}
                else {selection=batch}
            } catch is CancellationError {model.status="已取消，原笔记已保留"}
            catch {model.errorMessage=error.localizedDescription}
        }
    }
    private func handleImport(_ result:Result<[URL],Error>){
        defer {fontRightsConfirmed=false}
        do {
            let urls=try result.get()
            guard let url=urls.first else {return}
            switch kind {
            case .pdf:stageSelection(urls,kind:.pdf,authorized:false)
            case .font:stageSelection(urls,kind:.font,authorized:fontRightsConfirmed)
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
        guard !model.pending, archiveWork == nil else { return }
        if paper.document != nil {
            pdfRequest = nil
            choosingPDFPages = true
            return
        }
        do {share=try ExportFile(data:paper.exportPDF(),name:"物理板书 · 第 \(paper.index+1) 页")}
        catch {model.errorMessage=error.localizedDescription}
    }

    @MainActor private func startPDFExport() {
        guard let request = pdfRequest else { return }
        pdfRequest = nil
        guard request.document == paper.document, !model.pending, archiveWork == nil else {
            model.errorMessage = "页面已有变化，请重新选取要导出的页码。"
            return
        }
        archiveText = "正在导出 PDF"
        archiveWork = Task { @MainActor in
            defer { archiveWork = nil }
            do {
                let output = try await paper.exportPDFPages(in: request.document.id, pages: request.pages,
                    raw: request.raw, render: model.renderer.renderExistingPDFInk) { done, total in
                        if done == 1 || done == total || done % max(1, total / 100) == 0 {
                            archiveText = "正在导出 \(done) / \(total) 页"
                        }
                    }
                if Task.isCancelled {
                    try? FileManager.default.removeItem(at: output.url.deletingLastPathComponent())
                    return
                }
                if output.fallbackPages > 0 {
                    model.status = "\(output.fallbackPages) 页有未排版内容，已保留原笔迹"
                }
                share = ExportFile(location: output.url)
            } catch is CancellationError {
                model.status = "已取消导出"
            } catch {
                model.errorMessage = error.localizedDescription
            }
        }
    }
}

private struct PDFExportRequest {
    let document: PaperDocument
    let pages: [Int]
    let raw: Bool
}

private struct PDFExportPicker: View {
    enum Scope: String, CaseIterable {
        case current = "当前页", chosen = "指定页", whole = "整份"
    }
    let document: PaperDocument
    let raw: Bool
    let submit: (PDFExportRequest) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var scope = Scope.current
    @State private var input = ""

    private var pages: [Int]? {
        switch scope {
        case .current: return [document.page]
        case .chosen: return try? DocumentPages.parse(input, in: document)
        case .whole: return document.rows.keys.sorted()
        }
    }
    var body: some View {
        let chosen = pages
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("第 \(document.page) 页，共 \(document.rows.count) 页")
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    Picker("导出范围", selection: $scope) {
                        ForEach(Scope.allCases, id: \.self) { option in Text(option.rawValue).tag(option) }
                    }.pickerStyle(.segmented)
                    if scope == .chosen {
                        TextField("输入 PDF 页码，如 1、3-5", text: $input)
                            .keyboardType(.numbersAndPunctuation).autocorrectionDisabled()
                            .padding(12).background(Color.mist, in: RoundedRectangle(cornerRadius: 10))
                            .accessibilityLabel("要导出的 PDF 页码")
                        if !input.isEmpty && chosen == nil {
                            Text("请核对页码和范围。页码以原 PDF 为准。")
                                .font(.footnote).foregroundStyle(Color.red)
                        } else {
                            Text("按 PDF 原顺序导出，重复页码只取一次。").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Label(raw ? "导出原笔迹和标记" : "导出已有排版、原笔迹和标记", systemImage: "doc.on.doc")
                        .font(.subheadline).foregroundStyle(Color.pine)
                    Text("原题纸和笔记保持不变。辅助格线不会导出。")
                        .font(.footnote).foregroundStyle(.secondary)
                }.padding(22).frame(maxWidth: 580, alignment: .leading)
            }
            .navigationTitle("导出 PDF").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(chosen.map { "导出 \($0.count) 页" } ?? "导出") {
                        guard let chosen else { return }
                        submit(PDFExportRequest(document: document, pages: chosen, raw: raw))
                        dismiss()
                    }.fontWeight(.semibold).foregroundStyle(chosen == nil ? Color.secondary : Color.pine)
                        .disabled(chosen == nil)
                }
            }
        }.tint(Color.pine)
    }
}

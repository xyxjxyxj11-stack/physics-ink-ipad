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
                .background(selected ? Color.pine:.clear,in:Circle()).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(selected ? .isSelected:[]).help(name)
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
    @State private var fontPanel:TypefaceTab?
    @State private var sizePanel:InkWidth?
    @State private var detailed:Fragment?
    @State private var formulas=false
    @State private var review=false
    @State private var goodnotes=false
    @State private var demo=false
    @State private var importing=false
    @State private var selection:InputReview?
    @State private var fontRightsConfirmed=false
    @State private var backupRangePicker=false
    @State private var backupRange:Range<Int>?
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
    private func sheetSurface(showTitle:Bool)->some View {
        ZStack {
            Color.mist
            PaperView(paper:paper)
            if !paper.hasInk && !paper.isPDF && paper.count==1 && paper.bands.isEmpty && paper.formulas.isEmpty && paper.placement==nil {
                VStack(spacing:12) {
                    if showTitle && !paper.usesGrid {
                        CalligraphyTitle(width:178).foregroundStyle(Color.pine).padding(.bottom,5)
                    } else {
                        Image(systemName:"pencil.and.scribble").font(.system(size:31,weight:.light))
                    }
                    Text(model.pencilOnly ? "用 Apple Pencil 直接写":"用手指或 Apple Pencil 直接写").font(.headline.weight(.medium))
                    Text(model.drawingOnly ? "纯手写，重新打开识别也会保留图形":
                            paper.usesGrid ? "一格一字，横写竖写都可以":"停笔后按笔迹大小原位排版").font(.subheadline)
                }.foregroundStyle(Color.ink.opacity(0.68)).allowsHitTesting(false)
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
                let status=model.editingOriginal ? "擦原笔迹，换笔恢复排版":model.raw ? "原笔迹":model.drawingOnly ? "纯手写，保留图形":model.status
                ViewThatFits(in:.horizontal) {
                    Text(status).fixedSize(horizontal:true,vertical:false)
                    Text(model.pending ? "识别中":model.showingOriginal ? "原笔迹":paper.hasInk ? "有笔迹":"可书写")
                        .fixedSize(horizontal:true,vertical:false)
                    Color.clear.frame(width:1,height:1)
                }.lineLimit(1).font(.footnote).foregroundStyle(.secondary).accessibilityLabel(status)
            }
        }
    }
    private var board:some View {
        GeometryReader { proxy in
            let wide=proxy.size.width>=1140
            let regular=proxy.size.width>=900
            let compact=proxy.size.width<760
            VStack(spacing:0){
                HStack(spacing:proxy.size.width<=394 ? 0:4) {
                    if wide {
                        HStack(spacing:9){
                            GammaBadge(side:32)
                            CalligraphyTitle(width:108).foregroundStyle(Color.pine)
                        }.padding(.trailing,12)
                    }
                    InkTools(model:model,paper:paper,panel:$sizePanel,width:proxy.size.width)
                    if proxy.size.width>=500 {Divider().frame(height:22).padding(.horizontal,4)}
                    if proxy.size.width>=440 {
                        RoundTool(name:"撤销",symbol:"arrow.uturn.backward"){paper.undo()}.disabled(!paper.canUndo).opacity(paper.canUndo ? 1:0.3)
                    }
                    if proxy.size.width>=570 {
                        RoundTool(name:"重做",symbol:"arrow.uturn.forward"){paper.redo()}.disabled(!paper.canRedo).opacity(paper.canRedo ? 1:0.3)
                    }
                    Spacer(minLength:0)
                    if proxy.size.width>=360 {
                        GridButton(model:model,paper:paper,title:proxy.size.width>740 && (!regular || proxy.size.width>=990))
                    }
                    if regular {
                        Picker("显示方式",selection:Binding(get:{model.showingOriginal},set:{
                            if model.editingOriginal {model.select(.writing)}
                            model.raw=$0
                        })) {
                            Text("自动排版").tag(false)
                            Text("原笔迹").tag(true)
                        }.pickerStyle(.segmented).frame(width:proxy.size.width<980 ? 165:195)
                        Spacer(minLength:0)
                    } else if proxy.size.width>=520 {
                        RoundTool(name:model.showingOriginal ? "显示排版":"显示原笔迹",symbol:model.showingOriginal ? "textformat":"pencil.and.outline",selected:model.showingOriginal){
                            if model.editingOriginal {model.select(.writing);model.raw=false} else {model.raw.toggle()}
                        }
                    }
                    if regular {
                        Button {review=true} label:{
                            Label(model.page.reviewCount>0 ? "核对 \(model.page.reviewCount)":"校对",systemImage:"checklist")
                                .font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal,8).frame(height:42)
                        }.disabled(model.page.empty || model.pending)
                    }
                    if proxy.size.width>=1050 {
                        RoundTool(name:"爱德思公式库",symbol:"function"){formulas=true}
                    }
                    if proxy.size.width>=660 {
                        RoundTool(name:paper.document == nil ? "导出本页 PDF" : "导出 PDF",symbol:"square.and.arrow.up"){export()}.disabled(model.pending)
                    }
                    Menu {
                        Button("中文字体",systemImage:"textformat"){fontPanel = .chinese}
                        Button("英文字体",systemImage:"textformat.abc"){fontPanel = .english}
                        Menu("笔画粗细与橡皮",systemImage:"slider.horizontal.3"){
                            ForEach(InkWidth.allCases){kind in
                                Button(kind.title){
                                    model.select(kind.tool)
                                    sizePanel=kind
                                }
                            }
                        }
                        if proxy.size.width<440 {
                            Button("撤销",systemImage:"arrow.uturn.backward"){paper.undo()}.disabled(!paper.canUndo)
                        }
                        Button("书写与识别",systemImage:"slider.horizontal.3"){smallGrid=true}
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
                        if proxy.size.width<520 {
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
                            Button("按页备份",systemImage:"doc.on.doc"){backupRangePicker=true}
                            Button("从备份添加副本",systemImage:"arrow.down.doc"){pick(.archive)}
                        }.disabled(model.pending)
                        Button("更新与反馈",systemImage:"bubble.left.and.text.bubble.right"){support=true}
                    } label:{Image(systemName:"ellipsis.circle").font(.title2).foregroundStyle(Color.ink).frame(width:44,height:44)}
                    .accessibilityLabel("更多")
                }.foregroundStyle(Color.ink).padding(.horizontal,regular ? 14:4).frame(height:60)
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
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
                    sheetSurface(showTitle:!wide)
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
                if paper.placement != nil || model.lasso {
                    HStack(spacing:8) {
                        indicator(width:proxy.size.width)
                        Spacer(minLength:0)
                    }.padding(.horizontal,10).frame(minHeight:44)
                        .background(Color.mist)
                }
                footer(width:proxy.size.width)
            }.background(.white)
        }
    }
    private func footer(width:CGFloat)->some View {
        let tight=width<420
        let compactGrid=width<620 || (paper.document != nil && width<740)
        return HStack(spacing:width<580 ? 0:4) {
            if width<360 {GridButton(model:model,paper:paper,title:false)}
            if paper.document != nil {
                Button {model.browsingPDF.toggle()} label:{
                    HStack(spacing:6) {
                        Image(systemName:"sidebar.left")
                        if width>680 {Text("PDF 浏览").font(.subheadline.weight(.medium)).lineLimit(1)}
                    }.foregroundStyle(Color.pine).frame(minWidth:44,minHeight:44)
                }.accessibilityLabel(model.browsingPDF ? "收起 PDF 浏览":"浏览和搜索 PDF")
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .fixedSize()
            }
            // At 320 pt a PDF needs both sidebar and recognition buttons.
            // “更多 → 书写与识别” still opens the same controls there.
            if (paper.usesGrid || paper.hasLocalBands) && (width>=360 || paper.document == nil) {
                GridSizeButton(paper:paper,compact:compactGrid).fixedSize()
            }
            if width>=620 && paper.placement==nil && !model.lasso {
                indicator(width:width).dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
            Spacer(minLength:0)
            TypefaceButtons(model:model,width:width,selection:$fontPanel)
                .frame(maxWidth:width<540 ? (width<360 ? 136:166):width<=1080 ? 214:428)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .layoutPriority(1)
            Spacer(minLength:0)
            if !tight {pageButton(back:true)}
            Menu {
                if tight {
                    Button("上一页",systemImage:"chevron.left"){paper.go(paper.index-1)}.disabled(paper.index<=0)
                    Button("下一页",systemImage:"chevron.right"){paper.go(paper.index+1)}.disabled(paper.index+1>=paper.count)
                    Divider()
                }
                if !paper.exams.isEmpty {
                    Section("切换试卷") {
                        ForEach(paper.exams) { exam in
                            Button {paper.go(exam.start)} label:{
                                let title="\(exam.title) · \(exam.length) 页"
                                if exam.id==paper.document?.id {Label(title,systemImage:"checkmark")}
                                else {Text(title)}
                            }
                        }
                    }
                    if let current=paper.document {
                        Menu("本卷页码") {PageJumpLinks(count:current.rows.count,exam:current.rows,go:paper.go)}
                    }
                    Menu("全部页码") {pageLinks}
                } else {pageLinks}
            } label:{
                ViewThatFits(in:.horizontal) {
                    Text("\(paper.index+1) / \(paper.count)").fixedSize()
                    VStack(spacing:1) {
                        Text("\(paper.index+1)").fixedSize()
                        Image(systemName:"chevron.down").font(.system(size:9,weight:.semibold))
                    }
                    Image(systemName:"doc.text")
                }.font(.subheadline.monospacedDigit()).frame(minWidth:44,maxWidth:width<360 ? 44:width<580 ? 68:104,minHeight:44)
            }.accessibilityLabel("第 \(paper.index+1) 页，共 \(paper.count) 页，跳转页面")
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
            if !tight {pageButton(back:false)}
            Button {paper.addPage()}label:{Image(systemName:"plus").font(.headline).frame(width:44,height:44)}
                .accessibilityLabel("新建空白页")
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }.padding(.horizontal,width>=900 ? 20:4).frame(height:46)
    }
    private func pageButton(back:Bool)->some View {
        Button {paper.go(paper.index+(back ? -1:1))} label:{
            Image(systemName:back ? "chevron.left":"chevron.right").frame(width:44,height:44)
        }.disabled(back ? paper.index<=0:paper.index+1>=paper.count)
            .accessibilityLabel(back ? "上一页":"下一页")
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
    private var pageLinks:some View {
        PageJumpLinks(count:paper.count,go:paper.go)
    }
    var body:some View {
        board
        .background(TrackWindow{position=$0})
        .onOpenURL { file in
            guard file.pathExtension.lowercased()=="pdf" else {return}
            guard archiveWork == nil,!importing,selection==nil,share==nil else {
                model.errorMessage="正在处理其他文件，请稍后重新打开这份 PDF。"
                return
            }
            stageSelection([file],kind:.pdf,authorized:false)
        }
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
            let idle = next == .background && !backupRangePicker && !fontRightsConfirmed && archiveWork==nil && model.quickEdit==nil && detailed==nil && fontPanel==nil && sizePanel==nil &&
                !review && !goodnotes && !importing && selection==nil && paper.formulaSelection==nil && !formulas && !choosingPDFPages && share==nil && paper.safeForUpdate()
            updates.activate(!idle)
        }
        .sheet(item:$fontPanel,onDismiss:beginFontImportIfAuthorized){tab in
            TypefaceSheet(model:model,tab:tab,importFont:{fontRightsConfirmed=true})
        }
        .sheet(isPresented:$backupRangePicker,onDismiss:{
            guard let chosen=backupRange else {return}
            backupRange=nil
            archive(nil,pages:chosen)
        }){
            BackupRangePicker(paper:paper){backupRange=$0}
                .presentationDetents([.medium,.large])
        }
        .sheet(isPresented:$support){SupportPanel(updates:updates)}
        .sheet(isPresented:$smallGrid){GridOptions(model:model,paper:paper)}
        .sheet(isPresented:$formulas) {
            FormulaBrowser(items:InsertLibrary.entries,inserting:true) {entry in
                model.prepareTemplate()
                do {try paper.prepareFormula(entry)}
                catch {model.errorMessage=error.localizedDescription}
            }
        }
        .sheet(item:$paper.formulaSelection) { mark in
            FormulaInspector(paper:paper,mark:mark)
                .presentationDetents([.height(500),.large])
        }
        .sheet(isPresented:$prefs,onDismiss:beginFontImportIfAuthorized) {
            Preferences(model:model){fontRightsConfirmed=$0}
        }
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
                else {try await saveExams(batch)}
            }
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:importTypes,allowsMultipleSelection:kind != .archive,
                      onCompletion:handleImport,onCancellation:{fontRightsConfirmed=false})
        .alert("书圣模拟器",isPresented:Binding(get:{model.errorMessage != nil},set:{if !$0 {model.errorMessage=nil}})){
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
    private func beginFontImportIfAuthorized() {
        guard fontRightsConfirmed else {return}
        pick(.font)
    }
    @MainActor private func saveExams(_ batch:InputReview) async throws {
        let count = try await paper.appendExamsInBackground(batch)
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
                if batch.canSkipReview && !batch.exceedsBackupLimit(existingPages:paper.count,existingBytes:Int64(paper.totalPDFBytes)) {
                    archiveText="正在核对并保存试卷"
                    try await saveExams(batch)
                } else {selection=batch}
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
    @MainActor private func archive(_ input:URL?,pages:Range<Int>?=nil){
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
                        let part=pages.map { "-第\($0.lowerBound+1)-\($0.upperBound)页" } ?? ""
                        let file=folder.appendingPathComponent("书圣模拟器-"+date.string(from:Date())+part+".physicsink")
                        try await paper.backupInBackground(to:file,pages:pages)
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
        do {share=try ExportFile(data:paper.exportPDF(),name:"书圣模拟器 · 第 \(paper.index+1) 页")}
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

private struct BackupRangePicker:View {
    @ObservedObject var paper:Paper
    let submit:(Range<Int>)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var start=""
    @State private var end=""

    private var range:Range<Int>? {
        guard let first=Int(start),let last=Int(end),first>=1,first<=last,last<=paper.count,last-first<2048 else {return nil}
        return (first-1)..<last
    }
    var body:some View {
        NavigationStack {
            Form {
                Section("按底部笔记页码选取，整本共 \(paper.count) 页") {
                    HStack {
                        Text("起始页")
                        TextField("起始页",text:$start).multilineTextAlignment(.trailing).keyboardType(.numberPad)
                    }
                    HStack {
                        Text("结束页")
                        TextField("结束页",text:$end).multilineTextAlignment(.trailing).keyboardType(.numberPad)
                    }
                    if let doc=paper.document,let first=doc.rows.values.min(),let last=doc.rows.values.max() {
                        Button("选择当前试卷所在的第 \(first+1)–\(last+1) 页"){
                            start=String(first+1);end=String(last+1)
                        }
                    }
                    if range == nil {
                        Text("请填写有效的连续页码，每份最多 2,048 页。").foregroundStyle(Color.red)
                    }
                }
                Section {
                    Text("仅保留所选页的手写和校对。选中试卷中的任意一页，都会附上整份原 PDF。分段备份请用第 14 版或更新版本恢复。")
                    Text("常规备份上限为 256 MiB。单独备份一卷时，原 PDF 最大 512 MiB，另留至少 64 MiB 给笔迹、校对和目录等内容。")
                    Text("只想把选定题目发给别人时，请使用「导出 PDF」。")
                }.font(.subheadline).foregroundStyle(.secondary)
            }
            .navigationTitle("按页备份").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {Button("取消"){dismiss()}}
                ToolbarItem(placement:.confirmationAction) {
                    Button("备份"){if let range {submit(range);dismiss()}}.disabled(range==nil)
                }
            }
        }.tint(Color.pine).onAppear {
            if start.isEmpty && end.isEmpty {start=String(paper.index+1);end=start}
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
                    Text("原 PDF 第 \(document.page) 页 · 已收录 \(document.rows.count) 页")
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

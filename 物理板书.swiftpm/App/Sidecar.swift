import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// One completed page in memory. Full-display buffers never reach this view.
@MainActor private struct SidePage {
    let original: UIImage
    let composed: UIImage
    let result: RenderResult?
    let text: String
    let caption: String
    let incomplete: Bool

    init(source: Gray, output: RenderResult?, page: InkPage) throws {
        guard let bitmap = source.image() else { throw InkError.problem("无法读取原稿。") }
        let image = UIImage(cgImage: bitmap)
        let rect = CGRect(origin: .zero, size: image.size)
        original = image
        result = output
        let accepted = Set((output?.items ?? []).map(\.id))
        let warnings = page.rows.joined().filter { accepted.contains($0.id) && $0.showCheck }.count
        let retained = page.rows.joined().count - accepted.count
        incomplete = retained>0 || page.truncated || (page.outsideGrid ?? 0)>0
        text = page.rows.map { row in
            row.filter {accepted.contains($0.id)}.map(\.copied).joined(separator:" ")
        }.filter {!$0.isEmpty}.joined(separator:"\n")
        var summary = [accepted.isEmpty ? "保留原稿" : "已排版 \(accepted.count) 处"]
        if warnings > 0 { summary.append("建议核对 \(warnings) 处") }
        if retained > 0 { summary.append("保留 \(retained) 处笔迹") }
        if page.truncated { summary.append("页面较密，部分保留原稿") }
        caption = summary.joined(separator:"  ·  ")
        guard let output, !accepted.isEmpty else { composed = image; return }
        guard let sheet = Self.layer(output) else { throw InkError.problem("排版未完成，原稿已保留。") }
        let format = UIGraphicsImageRendererFormat()
        format.opaque = true
        format.scale = 1
        composed = UIGraphicsImageRenderer(size:image.size,format:format).image { context in
            Self.draw(image, in:rect, items:output.items, layer:sheet, context:context.cgContext)
        }
    }

    private static func layer(_ output: RenderResult) -> CGPDFPage? {
        guard let data = CGDataProvider(data:output.pdf as CFData),
              let doc = CGPDFDocument(data) else { return nil }
        return doc.page(at:1)
    }

    private static func draw(_ source: UIImage, in rect: CGRect, items: [Fragment],
                             layer: CGPDFPage, context: CGContext) {
        source.draw(in: rect)
        context.saveGState()
        context.setFillColor(UIColor.white.cgColor)
        let scale = CGAffineTransform(scaleX:rect.width,y:rect.height)
        // Failed formula runs and diagrams are excluded by InkRenderer.
        for item in items {
            context.fill(item.frame.applying(scale).integral.intersection(rect))
        }
        context.translateBy(x:0,y:rect.height)
        context.scaleBy(x:1,y:-1)
        context.concatenate(layer.getDrawingTransform(.mediaBox,rect:rect,rotate:0,preserveAspectRatio:false))
        context.drawPDFPage(layer)
        context.restoreGState()
    }

    func export() throws -> ExportFile {
        let frame = CGRect(origin:.zero,size:original.size)
        guard let result, !result.items.isEmpty, let layer = Self.layer(result)
        else { throw InkError.problem("这页暂时没有排版内容。") }
        let data = UIGraphicsPDFRenderer(bounds:frame).pdfData { ctx in
            ctx.beginPage()
            if PDFSheet.canEmbed(layer,personal:result.personalTypeface) {
                Self.draw(original,in:frame,items:result.items,layer:layer,context:ctx.cgContext)
            } else {
                composed.draw(in:frame)
            }
        }
        return try ExportFile(data:data,name:"书圣模拟器 · 排版稿")
    }
}

@MainActor private final class SideReader: ObservableObject {
    @Published var page: SidePage?
    @Published var note = ""
    @Published var busy = false
    @Published var error = ""
    private let engine = PageEngine(assets:Assets.root)
    // A side-by-side reader lives for one presentation. Capture the
    // same local type settings as the board once, before its first page.
    private lazy var renderer:InkRenderer = {
        let result=InkRenderer()
        let prefs=UserDefaults.standard
        result.weight=PrintWeight(rawValue:prefs.string(forKey:"typesetWeight") ?? "") ?? .regular
        result.english=NoteFace.named(prefs.string(forKey:"englishNoteFace"))
        if prefs.bool(forKey:"usePersonalEnglish"),let face=result.activeEnglishFace {
            try? result.selectUserEnglishFace(face)
        }
        if let saved=prefs.string(forKey:"hanNoteFace") {
            result.selectChinese(saved=="personal" && result.hasPersonalFont ? nil:HanFace.named(saved) ?? .standard)
        } else if result.activeFace?.legacy == true {result.selectChinese(nil)}
        return result
    }()
    private var work: Task<Void,Never>?
    private var sequence = 0

    func cancel(clear: Bool = false) {
        sequence += 1
        work?.cancel()
        work = nil
        busy = false
        note = ""
        if clear {
            page = nil
            let engine = engine
            Task { await engine.release() }
        }
    }

    func load(_ file: URL, assist: Bool) {
        cancel()
        do {
            let scoped = file.startAccessingSecurityScopedResource()
            defer { if scoped { file.stopAccessingSecurityScopedResource() } }
            let bytes = try file.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
            guard bytes < 64_000_000 else { throw InkError.problem("请选择小于 64 MB 的图片。") }
            let image = try Gray.decode(Data(contentsOf:file,options:.mappedIfSafe))
            page = nil
            process(image, assist:assist, paused:false)
        } catch { self.error = error.localizedDescription }
    }

    func process(_ image: Gray, assist: Bool, paused: Bool) {
        cancel()
        let current = sequence
        busy = true
        note = paused ? "等待停笔" : "正在本机识别"
        work = Task { [weak self] in
            guard let self else { return }
            do {
                if paused { try await Task.sleep(nanoseconds:650_000_000) }
                try Task.checkCancellation()
                note = "正在本机识别"
                let recognized = try await engine.parse(image,assist:assist)
                try Task.checkCancellation()
                var rendered: RenderResult?
                if recognized.rows.joined().contains(where:{$0.kind != .ink}) {
                    rendered = try await renderer.render(recognized,size:CGSize(width:image.width,height:image.height))
                }
                try Task.checkCancellation()
                guard sequence == current else { return }
                page = try SidePage(source:image,output:rendered,page:recognized)
                note = ""
            } catch is CancellationError {
                if sequence == current { note = "" }
            } catch {
                guard sequence == current, !Task.isCancelled else { return }
                page = try? SidePage(source:image,output:nil,page:InkPage(rows:[]))
                note = error.localizedDescription
            }
            if sequence == current { busy = false; work = nil }
        }
    }
}

private struct SidePreview: View {
    let image: UIImage
    @State private var scale: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1
    var body: some View {
        GeometryReader { proxy in
            let size = image.size
            let fit = min(max(1,proxy.size.width-28)/size.width,max(1,proxy.size.height-28)/size.height)
            let zoom = min(5,max(1,scale * pinch))
            ScrollView([.horizontal,.vertical]) {
                Image(uiImage:image)
                    .resizable()
                    .frame(width:size.width*fit*zoom,height:size.height*fit*zoom)
                    .shadow(color:.black.opacity(0.09),radius:5,y:2)
                    .padding(14)
                    .frame(minWidth:proxy.size.width,minHeight:proxy.size.height)
                    .accessibilityLabel("笔记预览，可双指放大")
                    .onTapGesture(count:2) { scale = scale > 1.01 ? 1 : 2.2 }
            }
            .simultaneousGesture(MagnifyGesture()
                .updating($pinch) { value, state, _ in state = value.magnification }
                .onEnded { scale = min(5,max(1,scale * $0.magnification)) })
        }
    }
}

struct Sidecar: View {
    let position: ScreenPosition
    let demo: Bool
    let assist: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @StateObject private var reader = SideReader()
    @StateObject private var live = LiveSession()
    @State private var measured: ScreenPosition?
    @State private var raw = false
    @State private var importing = false
    @State private var share: ExportFile?
    @State private var loaded = false
    @State private var partialText:String?
    private var region: SplitArea? {
        let geometry = measured ?? position
        return SplitArea.beside(window:geometry.app,screen:geometry.display)
    }
    private var sharing: Bool { live.active || live.starting }
    private var guidance: String {
        if !live.available { return "连续识别需要 iPadOS 27，可先导入笔记截图。" }
        guard let region else { return "把 Goodnotes 和书圣模拟器并排放在屏幕两侧，或导入笔记截图。" }
        let side = region.isLeft ? "左侧" : "右侧"
        return "确认\(side)是 Goodnotes。系统会共享整个屏幕，仅在本机识别\(side)区域，不录音。请先隐藏其他内容和通知。"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing:0) {
                if demo {
                    Text("用随附样张在本机实时排版。切换原稿，对照中英文和上下标。")
                        .font(.footnote).foregroundStyle(.secondary).padding(.horizontal).padding(.vertical,8)
                } else { controls }
                Divider()
                ZStack {
                    Color.mist
                    if let page = reader.page {
                        SidePreview(image:raw ? page.original : page.composed)
                    } else if reader.busy {
                        ProgressView().controlSize(.large)
                    } else {
                        VStack(spacing:12) {
                            Image(systemName:"rectangle.split.2x1").font(.system(size:36,weight:.light))
                            Text("识别结果会出现在这里").font(.headline)
                            Text("Goodnotes 原页保持不变，可把排版稿分享到 Goodnotes。")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }.foregroundStyle(Color.ink).multilineTextAlignment(.center).padding(22)
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
                Divider()
                if reader.page != nil {
                    Picker("对照",selection:$raw) {
                        Text("排版稿").tag(false)
                        Text("原稿").tag(true)
                    }.pickerStyle(.segmented).frame(maxWidth:285).padding(.top,12)
                }
                HStack(spacing:8) {
                    if reader.busy { ProgressView().controlSize(.small) }
                    Text(reader.note.isEmpty ? reader.page?.caption ?? "仅在本机处理" : reader.note)
                        .font(.footnote).foregroundStyle(.secondary)
                }.padding(10)
            }
            .navigationTitle(demo ? "排版示例" : "并排识别")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button("完成") { leave(); dismiss() }
                }
                ToolbarItem(placement:.primaryAction) {
                    if let page = reader.page {
                        Menu {
                            Button("分享排版 PDF",systemImage:"doc") {
                                stopForExport()
                                do { share = try page.export() }
                                catch { reader.error = error.localizedDescription }
                            }
                            Button("复制排版图片",systemImage:"photo.on.rectangle") {
                                guard let png = page.composed.pngData() else {return}
                                copy(png,type:.png,message:"已复制排版图片，可在 Goodnotes 粘贴")
                            }
                            Button("复制文字和 LaTeX",systemImage:"doc.on.doc") {
                                if page.incomplete {
                                    stopForExport()
                                    partialText=page.text
                                } else {copy(page.text,type:.utf8PlainText,message:"已复制文字和公式")}
                            }
                        } label: {
                            Image(systemName:"square.and.arrow.up").accessibilityLabel("分享排版稿")
                        }.disabled(reader.busy || page.text.isEmpty)
                    }
                }
            }
        }
        .tint(.pine)
        .background(TrackWindow { updated in
            let previous = measured ?? position
            measured = updated
            if updated != previous && sharing {
                live.stop("窗口大小变化，请重新确认相邻窗口。")
                reader.cancel(clear:true)
            }
        })
        .onAppear {
            if demo && !loaded {
                loaded = true
                reader.load(Assets.root.appendingPathComponent("Trial.png"),assist:assist)
            }
        }
        .onChange(of:phase) { _, next in
            if next == .background && sharing {
                live.stop("应用进入后台，共享已停止。")
                reader.cancel(clear:true)
            }
        }
        .onDisappear { partialText=nil;leave() }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.image]) { result in
            do {
                let selected = try result.get()
                raw = false
                live.info = ""
                reader.load(selected,assist:assist)
            } catch {
                if (error as NSError).code != NSUserCancelledError { reader.error = error.localizedDescription }
            }
        }
        .sheet(item:$share) { ShareItem(file:$0) }
        .alert("这页还有手写内容",isPresented:Binding(get:{partialText != nil},set:{if !$0 {partialText=nil}}),
               presenting:partialText){ text in
            Button("取消",role:.cancel){}
            Button("只复制已识别部分"){copy(text,type:.utf8PlainText,message:"已复制已识别的文字和公式")}
        } message:{ _ in
            Text("未排版的笔迹不会复制为文字，可能缺少上下标或积分限。复制排版图片可保留原样。")
        }
        .alert("书圣模拟器",isPresented:Binding(get:{!reader.error.isEmpty},set:{if !$0 {reader.error = ""}})) {
            Button("知道了",role:.cancel) { }
        } message: { Text(reader.error) }
    }

    private var controls: some View {
        VStack(spacing:10) {
            Text(sharing ? live.info : guidance)
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal:false,vertical:true)
            if !sharing && !live.info.isEmpty {
                Text(live.info).font(.footnote).foregroundStyle(Color.pine)
            }
            HStack(spacing:12) {
                if sharing {
                    Button("停止共享",systemImage:"stop.circle",role:.destructive) {
                        live.stop()
                    }.buttonStyle(.borderedProminent)
                } else {
                    Button("开始共享",systemImage:"rectangle.inset.filled.and.person.filled") {
                        guard let region else { return }
                        reader.cancel(clear:true)
                        raw = false
                        let assist = self.assist
                        live.start(region) { [weak target = reader] image in
                            target?.process(image,assist:assist,paused:true)
                        }
                    }.buttonStyle(.borderedProminent).disabled(region == nil || !live.available)
                    Button("导入截图",systemImage:"photo") { importing = true }.buttonStyle(.bordered)
                }
            }.font(.subheadline)
        }.padding(.horizontal,12).padding(.vertical,10)
    }

    private func copy(_ content: Any, type: UTType, message: String) {
        stopForExport()
        UIPasteboard.general.setItems([[type.identifier:content]],options:[
            .localOnly:true, .expirationDate:Date().addingTimeInterval(300)])
        reader.note = message
    }
    private func stopForExport() {
        if sharing { live.stop("共享已停止，可以导出本页。") }
    }
    private func leave() {
        if sharing { live.stop() }
        reader.cancel(clear:true)
    }
}

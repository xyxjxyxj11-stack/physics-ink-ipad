import SwiftUI
import UIKit

/// One flat list for a selection from Files. Only the checked items are
/// committed. Invalid inputs remain visible with their own reason.
struct ImportPanel: View {
    @State var input: InputReview
    var existingPages: Int = 0
    var existingBytes: Int = 0
    let commit: (InputReview) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var working = false
    @State private var error: String?
    @State private var sorting = false

    private var isPDF: Bool { input.kind == .pdf }
    private var total: Int { input.accepted.count }
    private var summary: String {
        isPDF ? "已选 \(total) 份 · \(input.totalPages) 页" : "已选 \(total) 款"
    }
    private var backupSummary: String? {
        switch input.backupNotice(existingPages:existingPages, existingBytes:Int64(existingBytes)) {
        case .originals(let separate, let unavailable):
            // A single item's detailed notice appears directly under its name.
            guard input.files.count > 1 else { return nil }
            var notes = [String]()
            if separate > 0 { notes.append("\(separate) 份需单独备份") }
            if unavailable > 0 { notes.append("\(unavailable) 份无法做可编辑备份") }
            return notes.joined(separator:"，") + "。请查看卷名下方的提示。"
        case .pageCount:
            return "整本将超过 2,048 页。可减少勾选，或用「按页备份」分卷保存。"
        case .combinedSize:
            return "原 PDF 合计达到 255 MiB，目录和笔迹还要占用空间。常规备份上限为 256 MiB，可用「按页备份」分卷保存。"
        case nil: return nil
        }
    }
    private var warningColor: Color { Color(red:0.60,green:0.26,blue:0.02) }
    private var summaryLabel: some View {
        Text(summary).font(.subheadline.weight(.semibold)).foregroundStyle(Color.pine)
    }
    private var actions: some View {
        HStack(spacing: 8) {
            Menu {
                Button("按名称排列",systemImage:"textformat.abc") {
                    input.files.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                }
                Button("全选可用项",systemImage:"checkmark.circle") { chooseAll(true) }
                Button("全部不选",systemImage:"circle") { chooseAll(false) }
            } label: { Image(systemName:"ellipsis.circle").frame(width:44,height:44) }
            .accessibilityLabel("排序与多选")
            Button(sorting ? "完成":"调整顺序") { sorting.toggle() }.font(.subheadline)
                .frame(minWidth:44,minHeight:44)
        }
    }
    var body: some View {
        NavigationStack {
            VStack(spacing:0) {
                VStack(alignment:.leading, spacing:4) {
                    if input.files.count > 1 {
                        ViewThatFits(in:.horizontal) {
                            HStack {
                                summaryLabel.fixedSize()
                                Spacer(minLength:8)
                                actions.fixedSize()
                            }
                            VStack(alignment:.leading, spacing:0) {
                                summaryLabel
                                actions
                            }
                        }
                    } else {
                        summaryLabel.frame(minHeight:44)
                    }
                    if let backupSummary {
                        Label(backupSummary,systemImage:"exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(warningColor)
                            .fixedSize(horizontal:false,vertical:true)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,20)
                List {
                    Section {
                        ForEach(input.files) { entry in
                            if entry.valid && !sorting {
                                Button {
                                    guard let i=input.files.firstIndex(where:{$0.id == entry.id}) else {return}
                                    input.files[i].selected.toggle()
                                } label: { line(entry) }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(entry.selected ? .isSelected:[])
                            } else { line(entry) }
                        }.onMove { input.files.move(fromOffsets:$0,toOffset:$1) }
                    } footer: {
                        Text(isPDF ? "每份试卷单独保留页码和目录。点底部页码可以换卷。重复的试卷可勾选再做一遍。":"个人字体只保存在这台设备上。导入后启用第一款勾选的字体，其他字体可在「中文字体」或「英文字体」中切换。")
                            .foregroundStyle(Color.ink.opacity(0.71))
                    }
                }.listStyle(.insetGrouped)
                    .contentMargins(.top,12,for:.scrollContent)
                    .environment(\.editMode,.constant(sorting ? .active : .inactive))
                    .scrollContentBackground(.hidden)
                if working { ProgressView("正在保存").padding(.bottom,16) }
            }.background(Color.mist)
                .navigationTitle(isPDF ? "导入试卷":"导入个人字体")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) {Button("取消"){dismiss()}.disabled(working)}
                    ToolbarItem(placement:.topBarTrailing) {
                        Button("导入") {
                            guard !working else {return}
                            working=true
                            Task { @MainActor in
                                defer {working=false}
                                do {try await commit(input);dismiss()}
                                catch {self.error=error.localizedDescription}
                            }
                        }.fontWeight(.semibold).tint(.pine).disabled(working || total==0)
                    }
                }.disabled(working)
                .interactiveDismissDisabled(working)
                .alert("导入未完成",isPresented:Binding(get:{error != nil},set:{if !$0 {error=nil}})){
                    Button("知道了",role:.cancel){}
                } message: { Text(error ?? "") }
        }.tint(.pine)
    }
    private func chooseAll(_ enabled: Bool) {
        for i in input.files.indices where input.files[i].valid {input.files[i].selected=enabled}
    }
    private func line(_ item: InputFile) -> some View {
        VStack(alignment:.leading,spacing:8) {
            fileSummary(item)
            if isPDF, let advice=item.backupAdvice {
                VStack(alignment:.leading,spacing:4) {
                    Label(advice == .separate ? "需单独备份" : "超过 512 MiB，无法做可编辑备份",
                          systemImage:"exclamationmark.triangle.fill")
                        .font(.footnote.weight(.semibold)).foregroundStyle(warningColor)
                    Text(advice == .separate
                         ? "单独选择这份试卷或其中几页备份。备份仍附整份原 PDF，其他内容最多 64 MiB。请用新版恢复。"
                         : "只备一页也会附上整份原 PDF。请保留原件，建议先拆分再导入。若继续导入，写完可按页导出 PDF。")
                        .font(.footnote).foregroundStyle(Color.ink)
                }.fixedSize(horizontal:false,vertical:true)
            }
        }.contentShape(Rectangle()).padding(.vertical,4)
    }
    private func fileSize(_ item: InputFile) -> String {
        guard item.bytes >= 1_048_576 else {
            return ByteCountFormatter.string(fromByteCount:Int64(item.bytes),countStyle:.file)
        }
        // Do not round a PDF one byte over the maximum down to "512.0 MiB".
        let mib = Double(item.bytes) / 1_048_576
        let shown = (mib * 10).rounded() / 10
        if item.bytes > PDFBackupAdvice.originalLimit, shown == 512 { return "> 512 MiB" }
        if item.bytes < PDFBackupAdvice.reviewBytes, shown == 255 { return "< 255 MiB" }
        return String(format:"%.1f MiB",shown)
    }
    private func fileSummary(_ item: InputFile) -> some View {
        HStack(spacing:12) {
            if !sorting {
                Image(systemName:item.valid ? (item.selected ? "checkmark.circle.fill":"circle"):"exclamationmark.triangle")
                    .foregroundStyle(item.valid ? Color.pine:Color.orange).font(.system(size:21))
            }
            if isPDF,let data=item.preview,let picture=UIImage(data:data) {
                Image(uiImage:picture).resizable().scaledToFit().frame(width:46,height:58)
                    .overlay(RoundedRectangle(cornerRadius:3).stroke(Color.ink.opacity(0.12))).accessibilityHidden(true)
            }
            VStack(alignment:.leading,spacing:5) {
                Text(isPDF || !item.valid || item.title.isEmpty ? item.name:item.title).font(.subheadline.weight(.medium)).foregroundStyle(Color.ink)
                    .fixedSize(horizontal:false,vertical:true)
                if !isPDF,let data=item.preview,let picture=UIImage(data:data) {
                    HStack(spacing:6) {
                        Text(item.english ? "英文":"中文").font(.caption.weight(.medium)).foregroundStyle(Color.pine).fixedSize()
                        Image(uiImage:picture).resizable().scaledToFit().frame(maxWidth:134,maxHeight:36).accessibilityHidden(true)
                    }
                }
                if let reason=item.issue {Text(reason).font(.caption).foregroundStyle(Color.ink.opacity(0.78)).fixedSize(horizontal:false,vertical:true)}
                else if isPDF {
                    Text("\(item.pages) 页 · "+fileSize(item)+(item.repeated ? " · 重复试卷":""))
                        .font(.caption).foregroundStyle(Color.ink.opacity(0.71))
                        .fixedSize(horizontal:false,vertical:true)
                } else {Text(item.name).font(.caption).foregroundStyle(Color.ink.opacity(0.71)).fixedSize(horizontal:false,vertical:true)}
            }.frame(maxWidth:.infinity,alignment:.leading)
        }
    }
}

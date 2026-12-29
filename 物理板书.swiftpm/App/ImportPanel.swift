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
    private var largeBook: Bool {
        isPDF && (input.totalPages + existingPages > 2048 ||
            input.accepted.reduce(0){$0 + $1.bytes} > 256 * 1_048_576 - existingBytes)
    }
    var body: some View {
        NavigationStack {
            VStack(spacing:0) {
                HStack {
                    Text(summary).font(.subheadline.weight(.semibold)).foregroundStyle(Color.pine)
                    Spacer()
                    if input.files.count > 1 {
                        Menu {
                            Button("按名称排列",systemImage:"textformat.abc") {
                                input.files.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                            }
                            Button("全选可用项",systemImage:"checkmark.circle") { chooseAll(true) }
                            Button("全部不选",systemImage:"circle") { chooseAll(false) }
                        } label: { Image(systemName:"ellipsis.circle").frame(width:44,height:44) }
                        .accessibilityLabel("排序与多选")
                        Button(sorting ? "完成":"调整顺序") { sorting.toggle() }.font(.subheadline)
                            .frame(minHeight:44)
                    }
                }.padding(.horizontal,20)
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
                        VStack(alignment:.leading,spacing:8) {
                            Text(isPDF ? "每份试卷单独保留页码和目录。点底部页码可以换卷。重复的试卷可勾选再做一遍。":"个人字体只保存在这台设备上。导入后可在「中文字体」中切换。")
                            if largeBook {Text("导入后整本将超过可编辑备份限制（2,048 页或 256 MB）。请留好已有备份，或减少勾选。").foregroundStyle(.orange)}
                        }.foregroundStyle(Color.ink.opacity(0.71))
                    }
                }.listStyle(.insetGrouped)
                    .environment(\.editMode,.constant(sorting ? .active : .inactive))
                    .scrollContentBackground(.hidden)
                if working { ProgressView("正在保存").padding(.bottom,16) }
            }.background(Color.mist)
                .navigationTitle(isPDF ? "导入试卷":"导入个人字体")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) {Button("取消"){dismiss()}}
                    ToolbarItem(placement:.topBarTrailing) {
                        Button("导入") {
                            guard !working else {return}
                            working=true
                            Task { @MainActor in
                                defer {working=false}
                                do {try await commit(input);dismiss()}
                                catch {self.error=error.localizedDescription}
                            }
                        }.fontWeight(.semibold).tint(.pine).disabled(total==0)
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
                Text(isPDF || item.title.isEmpty ? item.name:item.title).font(.subheadline.weight(.medium)).foregroundStyle(Color.ink)
                    .lineLimit(2).truncationMode(.middle)
                if !isPDF,let data=item.preview,let picture=UIImage(data:data) {
                    Image(uiImage:picture).resizable().scaledToFit().frame(maxWidth:134,maxHeight:36).accessibilityHidden(true)
                }
                if let reason=item.issue {Text(reason).font(.caption).foregroundStyle(Color.ink.opacity(0.78))}
                else if isPDF {
                    Text("\(item.pages) 页 · "+ByteCountFormatter.string(fromByteCount:Int64(item.bytes),countStyle:.file)+(item.repeated ? " · 重复试卷":""))
                        .font(.caption).foregroundStyle(Color.ink.opacity(0.71))
                } else {Text(item.name).font(.caption).foregroundStyle(Color.ink.opacity(0.71)).lineLimit(1).truncationMode(.middle)}
            }
            Spacer(minLength:0)
        }.contentShape(Rectangle()).padding(.vertical,4)
    }
}

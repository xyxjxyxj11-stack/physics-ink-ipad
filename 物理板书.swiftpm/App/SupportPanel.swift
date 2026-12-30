import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor final class UpdateSettings:ObservableObject {
    let release:ReleaseInfo
    private let store:UserDefaults
    private let root:URL
    @Published private(set) var automatic:Bool
    @Published private(set) var request:UUID?
    @Published private(set) var warning:String?
    private(set) var busy=true
    private var lastRequest:Double=0
    init(release:ReleaseInfo = .current,store:UserDefaults = .standard,root:URL = .documentsDirectory) {
        self.release=release
        self.store=store
        self.root=root
        automatic=store.object(forKey:"usbAutomatic") == nil || store.bool(forKey:"usbAutomatic")
        if release.personal, release.build > 0, store.integer(forKey:"requestedBuild")==release.build {
            request=UUID(uuidString:store.string(forKey:"updateRequest") ?? "")
            lastRequest=store.double(forKey:"requestedAt")
        }
        if !requestValid(at:Date()) {clearRequest()}
    }
    func activate(_ inUse:Bool) {
        busy=inUse
        publish()
    }
    func change(_ enabled:Bool){
        automatic=enabled
        store.set(enabled,forKey:"usbAutomatic")
        if !enabled {clearRequest()}
        publish()
    }
    func checkOnce() {
        guard release.personal, release.build > 0 else {return}
        request=UUID();lastRequest=Date().timeIntervalSince1970
        store.set(request?.uuidString,forKey:"updateRequest")
        store.set(lastRequest,forKey:"requestedAt")
        store.set(release.build,forKey:"requestedBuild")
        publish()
    }
    func cancel() {clearRequest();publish()}
    private func requestValid(at date:Date)->Bool {
        request != nil && lastRequest.isFinite && lastRequest > 0 &&
            (0..<86400).contains(date.timeIntervalSince1970-lastRequest)
    }
    private func clearRequest() {
        request=nil;lastRequest=0
        store.removeObject(forKey:"updateRequest")
        store.removeObject(forKey:"requestedAt")
        store.removeObject(forKey:"requestedBuild")
    }
    private func publish() {
        guard release.personal,release.build>0 else {return}
        let now=Date()
        if request != nil && !requestValid(at:now) {clearRequest()}
        do {
            try UpdateNotice(build:release.build,automatic:automatic,active:busy,request:request,date:now,
                             requestedAt:lastRequest).publish(in:root)
            warning=nil
        } catch {
            warning="未能保存更新状态。请先关闭 Mac 更新器，检查可用空间后重试。"
        }
    }
}

struct SupportPanel:View {
    @ObservedObject var updates:UpdateSettings
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing:16) {
                        Text("v₀").font(.custom(Assets.latinPostScript,size:36)).foregroundStyle(.white)
                            .frame(width:64,height:64).background(Color.pine,in:RoundedRectangle(cornerRadius:16))
                        VStack(alignment:.leading,spacing:4){
                            Text("书圣模拟器").font(.headline)
                            Text("版本 "+updates.release.display+(updates.release.personal ? " · 个人签名版":""))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical,4)
                    NavigationLink {
                        FeedbackView(release:updates.release)
                    } label:{Label("意见反馈",systemImage:"bubble.left.and.text.bubble.right")}
                }
                if updates.release.personal {
                    Section {
                        Toggle("连接 Mac 后自动更新",isOn:Binding(get:{updates.automatic},set:updates.change))
                        if updates.request != nil {
                            Label(updates.warning == nil ? "已请求检查，等待 Mac 处理":"更新请求待保存",systemImage:"clock")
                            Button("取消本次请求"){updates.cancel()}
                        } else {
                            Button("请求检查并安装新版",systemImage:"arrow.down.circle"){updates.checkOnce()}
                        }
                        if let warning=updates.warning {
                            Text(warning).foregroundStyle(.red).font(.footnote)
                            Button("重试保存更新状态"){updates.activate(updates.busy)}
                        }
                    } header:{Text("应用更新")}
                    footer:{
                        Text("打开 Mac 上的「书圣模拟器更新器」，连接并解锁 iPad，回到主屏幕。更新器仅在应用退到后台后安装已发布的新版本。单次请求 24 小时内有效。写字时无需 Mac 或网络。")
                    }
                } else {
                    Section("应用更新"){
                        Text("请通过安装来源获取更新。App Store 版本的自动更新由系统设置管理。")
                            .font(.subheadline)
                    }
                }
                Section("使用帮助"){
                    NavigationLink("字体、笔画粗细和公式写法"){WritingGuide()}
                    NavigationLink("本机数据与隐私"){PrivacyDetails()}
                    NavigationLink("离线资源与许可"){LicensesView()}
                }
            }.navigationTitle("更新与反馈").navigationBarTitleDisplayMode(.inline)
                .toolbar {ToolbarItem(placement:.confirmationAction){Button("完成"){dismiss()}}}
        }.tint(Color.pine)
    }
}
private struct FeedbackView:View {
    let release:ReleaseInfo
    @Environment(\.openURL) private var openURL
    @AppStorage("feedbackTopic") private var topic=FeedbackTopic.math
    @AppStorage("feedbackDraft") private var text=""
    @State private var state=""
    @State private var confirm=false
    private var message:FeedbackText {FeedbackText(topic:topic,text:text,version:release)}
    var body:some View {
        Form {
            Section {
                Picker("问题类型",selection:$topic){
                    ForEach(FeedbackTopic.allCases){v in Text(v.rawValue).tag(v)}
                }
                TextField("例如，我写了 v₀，右下角的 0 变成了字母 O。",text:$text,axis:.vertical)
                    .lineLimit(5...12).textInputAutocapitalization(.never)
                    .onChange(of:text){_,value in
                        state=""
                        if value.count>FeedbackText.limit {text=String(value.prefix(FeedbackText.limit))}
                    }
                HStack{
                    Text("已保存在本机").foregroundStyle(.secondary)
                    Spacer()
                    Text("\(text.count) / \(FeedbackText.limit)").foregroundStyle(.secondary).monospacedDigit()
                }.font(.footnote)
            } header:{Text("描述问题或建议")}
            footer:{Text("仅包含你写下的文字、问题类型和应用版本。不会附上截图、笔记或设备标识。请省略学生姓名和其他个人信息。")}
            Section {
                if release.personal {
                    Button("复制内容并打开 GitHub",systemImage:"arrow.up.right.square"){
                        guard let url=message.issueURL,message.valid else {return}
                        copy()
                        openURL(url){ok in
                            if !ok {state="已复制。暂时无法打开 GitHub，联网后可以再试。"}
                        }
                    }.disabled(!message.valid)
                }
                ShareLink(item:message.body,subject:Text(message.subject)){
                    Label("通过其他应用分享",systemImage:"square.and.arrow.up")
                }.disabled(!message.valid)
                Button("复制反馈",systemImage:"doc.on.doc"){copy()}.disabled(!message.valid)
                if !state.isEmpty {Text(state).font(.footnote).foregroundStyle(.secondary)}
            } header:{Text("发送方式")}
            footer:{
                Text(release.personal ? "GitHub 反馈公开可见。粘贴前请删去姓名、笔记和设备信息。可以先离线保存草稿。":"通过系统分享菜单自行选择收件人，应用不会自动发送。")
            }
            if !text.isEmpty {
                Button("清空草稿",role:.destructive){confirm=true}
                    .confirmationDialog("要删除本机的反馈草稿吗？",isPresented:$confirm,titleVisibility:.visible){
                        Button("清空草稿",role:.destructive){text="";state=""}
                        Button("取消",role:.cancel){}
                    }
            }
        }.navigationTitle("意见反馈").navigationBarTitleDisplayMode(.inline)
            .onChange(of:topic){_,_ in state=""}
    }
    private func copy(){
        UIPasteboard.general.setItems([[UTType.plainText.identifier:message.body]],
            options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(300)])
        state="已复制，五分钟内可粘贴。"
    }
}
private struct WritingGuide:View {
    var body:some View {
        List {
            Section("字体与粗细"){
                Text("点画布底部的「中文字体」或「英文字体」，看样字并点选。面板底部可以调整字重、导入已授权的字体。右上角「更多」也有两个字体入口。")
                Text("点工具栏的「粗细」或「大小」，也可以再点一次已选中的工具。橡皮的五个圆从左到右逐渐增大。")
            }
            Section("方格笔记"){
                Text("一格一个字，从左到右或从上到下书写。斜排或穿过格线的部分会保留手写。格线只在书写时辅助定位。")
                Text("主符号稍靠左。把 2 写在右上，把 0 写在右下，就能排出 v₀²。已经排好的格子也能补角标。")
                Text("点九宫格可展开中文、英文、公式和 ∫。分屏很窄时，九宫格在左下角。开 ∫ 后，点空格放一个积分号，右上写上限、右下写下限。等积分号排好再补上下限也可以。需要微分或化学式时点「模板」。")
                Text("写 ν、ρ、ω 时可在「方格」里勾选「优先识别希腊字母」。写完后关闭。手指点排好的字可核对或替换。")
            }
            Section("写公式和英文"){
                Text("点「更多 → 插入物理公式」，选好后点题纸空白处。用手指点公式可移动、缩放或更换。允许手指书写时，用「更多 → 本页公式」编辑。")
                Text("点「x² 模板 → 分数」手写。两行分式上写分子、下写分母。杨氏模量选「复合」，四行依次写 F、A、ΔL、L₀。每个字母一格，末行 0 写在 L 右下角。")
                Text("写整式时，在分式紧邻的左边两格写 E 和 =，让等号对着中间横线。写齐后整条式子一起排版，点字母或角标可单独校对。只写分式也可以。")
                Text("求和上写上限、下写下限。导数上写函数、下写自变量。")
                Text("写核素时左上写质量数，左下写原子序数。反应条件写在箭头的上半格。")
                Text("想连起来写英文，在「英文字体」选「自然词距」。空一格分词，空两格分栏。用手指点字母校对，套索或橡皮会在需要时显示原笔迹。")
            }
            Section("上课时"){
                Text("记号笔可以在字上标重点。去掉最后一笔时，对应符号才会消失。选择「原笔迹」可对照还没擦掉的笔画。")
                Text("在题纸或无格页上，点「x² 模板」放置局部公式格。旁边的推导照常自由写，格线可在方格设置里隐藏。")
                Text("从「更多 → 导入 PDF 试卷」一次选择多份，在导入前勾选、排序。点底部页码按卷名切换。重复试卷可以再勾选一份重做。")
                Text("点「PDF 浏览」搜索章节和正文。无文字层的扫描页可按需在本机识别。导出可选当前页、指定页或整份。")
            }
        }.navigationTitle("书写提示")
    }
}
private struct PrivacyDetails:View {
    var body:some View {
        List {
            Section("笔记留在本机"){
                Text("文字和公式由本机识别。原笔迹、导入的题纸、校对、排版和字体保存在应用内。应用没有广告、行为追踪或远程识别服务。")
                Text("个人字形仅从你主动改过的单个字学习。少量统计保存在本机，可在「书写与字体」关闭或清除。扫描题纸的识别结果仅在本机会话中使用。")
                Text("启用并排识别时，需通过系统选择共享范围。图像用于本机识别，不采集声音。用完请停止共享。")
            }
            Section("你决定何时分享"){
                Text("反馈草稿可在意见反馈页清空。应用不会自动发送反馈。导出和分享的副本由你选择的位置或接收方管理。")
                Text("个人签名版可通过已配对的 Mac 检查更新。更新器只读取版本、更新意愿和前后台状态，不读取笔记或反馈。访问 GitHub 时适用其隐私规则。")
            }
            Section("备份与删除"){
                Text("应用会在本机保存笔迹、目录和校对记录的恢复副本。损坏时会尽可能保留原件，并提示你核对页码和内容。题纸原文件仍需要单独备份。")
                Text("在「更多」里可以把笔记备份到自选位置。备份包含本地笔迹和题纸，未单独加密。删除应用会删除本机应用数据，删除前请先检查备份。")
            }
        }.navigationTitle("本机数据与隐私")
    }
}
private struct LicensesView:View {
    var body:some View {
        List {
            Text("公式参考 Pearson Edexcel IAL Physics 2018 Issue 3 和 WPH15/01 公式表。题名及检索词独立整理。其他课程与课堂延伸另列。本应用与考试局无隶属关系。")
            Text("文字识别采用 PP-OCRv6，公式识别采用 PP-FormulaNet Plus-S，均以 Core ML 运行。KaTeX 排版程序使用 MIT 许可。")
            Text("志莽行、龙藏体、马善政楷书、流江毛笔草体、12 款英文和 KaTeX 数学字体随附 SIL 开放字体许可 1.1。个人字体和原 PDF 内字体适用各自许可。")
            Text("灵飞清楷、宣和瘦金和东坡行书使用作者原版文件，汉字按文鼎公众授权，西文源自 DejaVu Serif，适用 Bitstream Vera 与公有领域声明。可依所附许可复制、修改和再分发，字体不提供担保。导出时不嵌入这些字库。")
            DisclosureGroup("取得原版字体") {
                Link("灵飞清楷",destination:URL(string:"https://github.com/gradetwo/lingfei/blob/13cf70776f943e89b60128e9e84eb0d28422a80d/fonts/woff2/LingfeiQingkai-Regular.woff2")!)
                Link("宣和瘦金",destination:URL(string:"https://github.com/gradetwo/shoujin/blob/e45e7db697791dfa6bec240eea33d0193905580a/fonts/woff2/XuanheShoujin-Text.woff2")!)
                Link("东坡行书",destination:URL(string:"https://github.com/gradetwo/sushi/blob/795a6e66f9317797747d463e086a69d83f02cdb4/fonts/woff2/DongpoXingshu-Regular.woff2")!)
            }
            Text("字体文件沿用其原许可，应用条款不额外限制许可赋予的权利。")
            ForEach(notices,id:\.self){ item in
                NavigationLink {
                    ScrollView {
                        Text((try? String(contentsOf:Assets.root.appendingPathComponent(item),encoding:.utf8)) ?? "许可文件暂时不可用。")
                            .font(.footnote).textSelection(.enabled).padding()
                    }.navigationTitle("资源许可").navigationBarTitleDisplayMode(.inline)
                } label:{Text(URL(fileURLWithPath:item).lastPathComponent)}
            }
        }.navigationTitle("离线资源与许可")
    }
    private var notices:[String] {
        ["Licenses/KaTeX-Fonts-OFL.txt","Licenses/KaTeX-LICENSE.txt"] +
        (HanFace.licenses+NoteFace.licenses).map{"Licenses/"+$0} + ["Text/NOTICE.txt","Text/LICENSE-PaddleOCR.txt"]
    }
}

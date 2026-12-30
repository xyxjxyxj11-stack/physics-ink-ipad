import SwiftUI

struct AuthorizedFontImport:View {
    let title:String
    let confirm:()->Void
    @State private var asking=false
    var body:some View {
        Button {asking=true} label:{
            Label(title,systemImage:"plus.circle").frame(minHeight:44)
        }
        .alert("确认字体使用范围",isPresented:$asking) {
            Button("我有授权，选择文件",action:confirm)
            Button("取消",role:.cancel){}
        } message:{
            Text("可多选中文和英文的 TTF、OTF 文件。请确认每款字体均获准在本应用中加载、排版和导出。授课、公开分享或商用也需要相应授权。")
        }
    }
}

struct Preferences:View {
    @ObservedObject var model:BoardSession
    var importFont:(Bool)->Void
    @State private var confirmClear=false
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("仅用 Apple Pencil 书写",isOn:$model.pencilOnly)
                    Toggle("跟随书写速度排版",isOn:$model.adaptive)
                    if model.adaptive {
                        Text("自动等待约 0.2–0.4 秒。多笔字还没写完就排版时，可关闭此项并延长等待。")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        HStack {
                            Text("停笔等待")
                            Slider(value:$model.delay,in:0.20...2.5,step:0.05)
                            Text("\(model.delay,specifier:"%.2f") 秒").monospacedDigit()
                        }
                    }
                    Toggle("爱德思公式与术语辅助校正",isOn:$model.assist)
                } footer:{Text("比对 IAL 公式与术语，帮助区分速度 v、电压 V 和下标。一次在相邻格写下四到十二个汉字时，会参考字形候选判断物理术语。改动的字会标记供核对。")}
                Section {
                    NavigationLink {
                        ChineseChoices(model:model)
                    } label:{
                        LabeledContent("中文字体"){
                            Text(model.fontLabel).foregroundStyle(Color.pine).lineLimit(1).minimumScaleFactor(0.74)
                        }
                    }
                    NavigationLink {
                        EnglishChoices(model:model)
                    } label:{
                        LabeledContent("英文字体"){
                            Text(model.englishLabel).foregroundStyle(Color.pine).lineLimit(1).minimumScaleFactor(0.74)
                        }
                    }
                    WeightChoice(model:model)
                    LabeledContent("物理公式",value:"KaTeX 数学字体")
                    AuthorizedFontImport(title:"导入已授权的中英文字体（可多选）") {
                        importFont(true)
                        dismiss()
                    }
                } header:{Text("排版字体")}
                footer:{Text("\(HanFace.all.count) 款中文和 \(NoteFace.all.count) 款英文字体可免费离线使用。个人字体不进备份。使用灵飞、瘦金、东坡或个人字体的排版层导出为图像。")}
                Section {
                    Toggle("从我的改字中学习",isOn:$model.learnLocally)
                    Button("清除字形记录（\(model.learnedCount)）",role:.destructive){confirmClear=true}
                        .alert("清除本机字形记录？",isPresented:$confirmClear){
                            Button("清除",role:.destructive){model.clearLearning()}
                            Button("取消",role:.cancel){}
                        } message:{Text("笔记、已改好的字和原笔迹都保留。")}
                } header:{Text("个人字形")}
                footer:{Text("同类易混字有至少三次一致的改字记录后，新笔迹才会参考你的写法，并标记供核对。仅在本机存少量笔形统计，不存原图或整词，不进备份。关闭后停止学习和使用记录。")}
                Section("上课时使用"){
                    if model.paper.usesGrid {
                        Text("每格写一个字或主符号。右上放指数，右下放下标。")
                    } else {
                        Text("横写或竖写都可以。停笔后，文字和公式会尽量按原笔迹的大小和位置排好。看不清的部分会保留原笔迹。")
                    }
                    Text("局部擦除时，已排好的字留在原位。擦掉最后一笔才会删除对应的字或角标。")
                    Text("点识别按钮，勾选中文、英文、公式或 ∫。分屏很窄时，按钮在左下角。只开 ∫ 时点纸面放一个积分号格。完整积分、微分、化学式和核衰变在“模板”中。提示不会导出。")
                    Text("用套索圈选原笔迹并拖动，点“完成”回到排版。")
                    Text("记号笔只作标注。书写和记号笔的颜色分别保存。")
                    Text("用 Apple Pencil 写完后，手指点一下排版结果就能改字、改角标或保留原笔迹。开启手指书写时，点「校对」，窄屏时从「更多」进入。")
                    Text("从「更多」可一次导入多份 PDF 试卷。只识别新增的手写，原题保持原样。选“原笔迹”可以随时对照。")
                    Text("本机自动保存原笔迹。需要在 Goodnotes 查看时，点分享导出当前页的 PDF。")
                    Text("识别模型和排版字体随应用提供，笔记不会被上传。请定期导出重要笔记，卸载会删除本地数据。")
                }.font(.subheadline).foregroundStyle(.secondary)
            }.navigationTitle("书写与字体").navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for:.navigationBar)
            .toolbar{ToolbarItem(placement:.confirmationAction){Button("完成"){dismiss()}}}
        }
    }
}
struct ReviewList:View {
    @ObservedObject var model:BoardSession
    @State private var copyingPartial=false
    private func copyText(){
        let text=model.page.plain(bands:model.paper.bands)
        if !text.isEmpty {UIPasteboard.general.string=text}
    }
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack {
            List {
                if model.page.reviewCount>0 {
                    Section("建议核对"){ ForEach(model.page.parts.filter{$0.showCheck}){v in row(v)} }
                }
                Section("已排版或保留"){ForEach(model.page.parts.filter{!$0.showCheck}){v in row(v)}}
            }.navigationTitle("校对本页").navigationBarTitleDisplayMode(.inline)
                .toolbar{
                    ToolbarItem(placement:.cancellationAction){Button("完成"){dismiss()}}
                    ToolbarItem(placement:.primaryAction){
                        Button("复制文字与 LaTeX"){
                            if model.page.incompleteTranscription {copyingPartial=true}
                            else {copyText()}
                        }.disabled(model.page.plain.isEmpty || model.pending)
                    }
                }
                .alert("这页有内容需要核对",isPresented:$copyingPartial){
                    Button("返回核对",role:.cancel){}
                    Button("只复制已识别部分"){copyText()}
                } message:{
                    Text("部分笔迹或公式未能排版。复制的文字和 LaTeX 可能缺少上下标、积分限或含有无效指令。请先核对，或导出 PDF 保留原样。")
                }
        }
    }
    func row(_ v:Fragment)->some View {
        NavigationLink {FragmentEditor(value:v,engine:model.engine,apply:model.correct)}
        label:{
            VStack(alignment:.leading,spacing:8){
                InkThumb(data:v.source)
                Text(v.kind == .ink ? "保留原笔迹":v.value).lineLimit(3).font(.body)
                if v.showCheck {Label(v.note,systemImage:"exclamationmark.circle").font(.caption).foregroundStyle(.orange)}
            }.padding(.vertical,4)
        }.disabled(model.pending)
    }
}
struct InkThumb:View {
    let data:Data
    var body:some View {
        if let image=UIImage(data:data){
            Image(uiImage:image).resizable().interpolation(.high).scaledToFit().frame(maxWidth:.infinity,maxHeight:64,alignment:.leading).accessibilityLabel("原笔迹")
        }
    }
}
struct FragmentEditor:View {
    @State var value:Fragment
    let engine:PageEngine
    var apply:(Fragment)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var library=false
    @State private var greek=false
    @State private var working=false
    @State private var problem=""
    var body:some View {
        Form {
            Section("原笔迹"){
                InkThumb(data:value.source)
                if value.showCheck {Text(value.note).font(.footnote).foregroundStyle(.orange)}
            }
            Section {
                if value.cell == nil {
                    Button("从爱德思公式库选取",systemImage:"function"){library=true}.disabled(working)
                }
                Button("选择希腊字母",systemImage:"character.book.closed"){greek=true}.disabled(working)
                Picker("排版方式",selection:$value.kind){
                    Text("文字").tag(ContentKind.text)
                    Text("公式").tag(ContentKind.formula)
                    Text("留笔迹").tag(ContentKind.ink)
                }.pickerStyle(.segmented)
                if value.kind != .ink {
                    TextField("识别内容",text:value.kind == .formula ? $value.latex:$value.text,axis:.vertical)
                        .font(.system(.body,design:value.kind == .formula ? .monospaced:.default))
                        .autocorrectionDisabled().textInputAutocapitalization(.never).lineLimit(2...8)
                    if value.kind == .formula {
                        if value.latex.hasRx(#"^[a-zA-Z][_\^]"#),let first=value.latex.first {
                            let opposite=first.isUppercase ? first.lowercased():first.uppercased()
                            Button("把 \(String(first)) 改成 \(opposite)"){value.latex=opposite+value.latex.dropFirst()}
                        }
                        ScrollView(.horizontal,showsIndicators:false){
                            HStack{ForEach(["_{0}","_{k}","^{2}","^{-1}","^{-2}",#"\Delta "#,#"\frac{}{}"#],id:\.self){token in
                                Button(token){value.latex+=token}.buttonStyle(.bordered).font(.system(.footnote,design:.monospaced))
                            }}
                        }
                    }
                    Button("恢复这一处原笔迹",systemImage:"pencil.and.outline"){value.kind = .ink;value.note="";apply(value);dismiss()}
                    Button {reread()}label:{HStack{Text("按当前类型重新识别");if working {ProgressView()}}}.disabled(working)
                    if !problem.isEmpty {Text(problem).font(.footnote).foregroundStyle(.red)}
                }
            } footer:{Text("公式可用 LaTeX 输入。选择“留笔迹”可以让图示或这一处手写保持原样。")}
        }.navigationTitle("修改这一处").navigationBarTitleDisplayMode(.inline)
            .toolbar {ToolbarItem(placement:.confirmationAction){
                Button("应用"){value.note="";apply(value);dismiss()}
                    .disabled(working || (value.kind != .ink && value.value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty))
            }}
            .sheet(isPresented:$greek) {
                GreekPalette { command in
                    if value.cell != nil || value.kind != .formula {value.latex=command}
                    else {value.latex+=command+" "}
                    value.kind = .formula
                }
            }
            .sheet(isPresented:$library){
                FormulaBrowser(items:ranked){entry in
                    value.latex=entry.tex;value.kind = .formula;value.note=""
                }
            }
            .onChange(of:value.kind){_,kind in if kind != .ink && value.value.isEmpty {reread()}}
    }
    private var ranked:[EquationEntry] {
        let rows=EquationBook.shared.entries
        let candidates=Self.suggestionIndex.suggestions(value.value)
        let sorted=candidates.compactMap{key in rows.first(where:{$0.id==key})}
        return sorted+rows.filter{!candidates.contains($0.id)}
    }
    private static let suggestionIndex=EquationIndex(EquationBook.shared)
    func reread(){
        let kind=value.kind
        guard !working,kind != .ink else {return}
        working=true;problem=""
        Task {
            defer {working=false}
            do {
                let result=try await engine.reread(value.source,kind:kind)
                if kind != value.kind {return}
                if result.isEmpty {problem="暂时无法读出，请保留笔迹或手工修改。"}
                else if kind == .formula {value.latex=result} else {value.text=result}
            }catch {problem=error.localizedDescription}
        }
    }
}

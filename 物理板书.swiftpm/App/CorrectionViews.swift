import SwiftUI

struct Preferences:View {
    @ObservedObject var model:BoardSession
    var importFont:()->Void
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("仅用 Apple Pencil 书写",isOn:$model.pencilOnly)
                    HStack {
                        Text("停笔等待")
                        Slider(value:$model.delay,in:0.45...2.5,step:0.05)
                        Text("\(model.delay,specifier:"%.2f") 秒").monospacedDigit()
                    }
                    Toggle("爱德思公式辅助校正",isOn:$model.assist)
                } footer:{Text("随笔迹比对 IAL 公式与常用写法，帮助区分速度 v、电压 V 和下标。可能影响含义的改动会标记供核对。")}
                Section {
                    LabeledContent("中文",value:model.fontLabel)
                    LabeledContent("英文"){Text("Baskerville Italic").font(.custom("Baskerville-Italic",size:22))}
                    LabeledContent("物理公式",value:"KaTeX 数学字体")
                    Button("导入本地中文字体",systemImage:"textformat"){dismiss();Task {try? await Task.sleep(nanoseconds:440_000_000);importFont()}}
                } footer:{Text("有获授权的王羲之行书 TTF 或 OTF 时，可在这里导入。字体只保存在本机应用内，缺字自动回退。")}
                Section("上课时使用"){
                    Text("每格只写一个字或主符号。右上放指数，右下放下标。擦掉最后一笔才会删除对应的字或角标。")
                    Text("记号笔只作标注。书写和记号笔的颜色分别保存。")
                    Text("用 Apple Pencil 写完后，手指点一下排版结果就能改字、改角标或保留原笔迹。开启手指书写时，从顶部“校对”进入。")
                    Text("在“更多”中导入 PDF 题纸。书写时只识别新写的笔迹，题目和原图保持原样。选“原笔迹”可以随时对照。")
                    Text("本机自动保存原笔迹。需要在 Goodnotes 查看时，点分享导出当前页的 PDF。")
                    Text("识别模型和排版字体随应用提供，笔记不会被上传。请定期导出重要笔记，卸载会删除本地数据。")
                }.font(.subheadline).foregroundStyle(.secondary)
            }.navigationTitle("书写与字体").navigationBarTitleDisplayMode(.inline)
            .toolbar{ToolbarItem(placement:.confirmationAction){Button("完成"){dismiss()}}}
        }
    }
}
struct ReviewList:View {
    @ObservedObject var model:BoardSession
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
                    ToolbarItem(placement:.primaryAction){Button("复制文字与 LaTeX"){UIPasteboard.general.string=model.page.plain}.disabled(model.page.plain.isEmpty)}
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

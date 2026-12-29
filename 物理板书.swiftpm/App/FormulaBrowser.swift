import SwiftUI
import UIKit
import UniformTypeIdentifiers

private enum AtlasIndex {
    static let labels = [
        "NOTE":"分式常用写法", "U1":"力学与材料", "U2":"波与电学", "U4":"进阶力学与电磁学",
        "U5":"热学、核物理与天体物理", "LAB":"实验与数据处理",
        "EXT":"拓展公式", "IG":"International GCSE", "UK":"英国 A Level", "DATA":"物理常量"
    ]
    static let shortLabels = [
        "NOTE":"常用分式", "LAB":"实验", "EXT":"拓展", "IG":"IGCSE", "UK":"英国 A Level", "DATA":"常量"
    ]
    static let symbols: [Character:String] = [
        "α":"alpha","β":"beta","γ":"gamma","δ":"delta","ε":"epsilon","η":"eta",
        "θ":"theta","κ":"kappa","λ":"lambda","μ":"mu","ν":"nu","ξ":"xi","π":"pi",
        "ρ":"rho","σ":"sigma","τ":"tau","φ":"phi","χ":"chi","ψ":"psi","ω":"omega",
        "−":"-","－":"-","×":"*","·":"*","√":"sqrt","∝":"propto","∞":"infty"
    ]

    static func key(_ text: String) -> String {
        var key = ""
        for c in text.precomposedStringWithCompatibilityMapping.lowercased() {
            if c.isWhitespace || "\\{}_^,;~$".contains(c) { continue }
            if let symbol = symbols[c] { key.append(symbol) } else { key.append(c) }
        }
        return key
    }

    struct Field {
        let entry: EquationEntry
        let words: String
        let math: String
        init(_ entry: EquationEntry) {
            self.entry = entry
            let parts = [entry.zh,entry.en,entry.topic,entry.unit,labels[entry.unit] ?? ""] + entry.aliases
            words = parts.map(AtlasIndex.key).joined(separator:" ")
            var expression = entry.tex
            for command in ["\\mathrm","\\text","\\left","\\right","\\displaystyle","\\dfrac","\\tfrac"] {
                expression = expression.replacingOccurrences(of:command,with:command.hasSuffix("frac") ? "\\frac" : "")
            }
            math = AtlasIndex.key(expression)
        }
        func contains(_ term: String) -> Bool {
            math.contains(term) || words.contains(term)
        }
    }
}

@MainActor struct FormulaBrowser: View {
    private let fields: [AtlasIndex.Field]
    private let units: [String]
    private static let allFields=InsertLibrary.entries.map(AtlasIndex.Field.init)
    let inserting:Bool
    let choose: ((EquationEntry) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var unit = ""
    @State private var query = ""
    @State private var copied = ""
    @State private var recent=[String]()
    @FocusState private var focused: Bool

    init(items: [EquationEntry], inserting:Bool=false, choose: ((EquationEntry) -> Void)? = nil) {
        self.inserting=inserting
        fields = inserting ? Self.allFields:items.map(AtlasIndex.Field.init)
        var found = Set<String>()
        units = [""] + items.map(\.unit).filter { !$0.isEmpty && found.insert($0).inserted }
        self.choose = choose
        let keys=UserDefaults.standard.stringArray(forKey:"recentEquations") ?? []
        _recent=State(initialValue:inserting ? keys.filter{InsertLibrary.lookup[$0] != nil}:[])
    }

    private var results: [EquationEntry] {
        let terms = query.split(whereSeparator: { $0.isWhitespace }).map { AtlasIndex.key(String($0)) }.filter { !$0.isEmpty }
        let source=unit=="RECENT" ? recent.compactMap{ key in fields.first{$0.entry.id==key}}:fields
        return source.compactMap { field in
            guard unit.isEmpty || unit=="RECENT" || field.entry.unit == unit else { return nil }
            return terms.allSatisfy(field.contains) ? field.entry : nil
        }
    }

    private var search: some View {
        HStack(spacing:9) {
            Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
            TextField("搜名称、公式或符号",text:$query)
                .focused($focused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { focused = false }
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary)
                }.accessibilityLabel("清空搜索")
            }
        }.padding(.horizontal,14).frame(minHeight:44)
            .background(Color.mist,in:RoundedRectangle(cornerRadius:13))
            .padding(.horizontal,16)
    }

    private var filters: some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:7) {
                ForEach(recent.isEmpty ? units:["","RECENT"]+Array(units.dropFirst()),id:\.self) { code in
                    let selected = unit == code
                    let label = code.isEmpty ? "全部" : code=="RECENT" ? "最近" : AtlasIndex.shortLabels[code] ?? code
                    Button {
                        unit = code
                        focused = false
                    } label: {
                        Text(label).font(.subheadline.weight(.medium)).fixedSize()
                            .padding(.horizontal,13).frame(minHeight:33)
                            .foregroundStyle(selected ? Color.white : .ink)
                            .background(selected ? Color.pine : .mist,in:Capsule())
                            .frame(minHeight:44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label+" "+(AtlasIndex.labels[code] ?? ""))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }.padding(.horizontal,16)
        }
    }

    var body: some View {
        let list = results
        NavigationStack {
            VStack(spacing:0) {
                search.padding(.top,6)
                filters.padding(.vertical,4)
                HStack {
                    Text(inserting ? "选公式，再点纸面放置" : choose == nil ? "轻点公式复制 LaTeX" : "轻点公式替换当前公式")
                    Spacer()
                    Text("\(list.count) 项").monospacedDigit()
                }.font(.footnote).foregroundStyle(.secondary).padding(.horizontal,18).padding(.bottom,11)
                Divider()
                ZStack {
                    Color.mist
                    if list.isEmpty {
                        ContentUnavailableView {
                            Label("没有匹配的公式",systemImage:"magnifyingglass")
                        } description: { Text("试试“动能”、velocity 或 λ") }
                        actions: {
                            Button("查看全部") { unit = ""; query = ""; focused = false }
                        }
                    } else {
                        ScrollView {
                            LazyVGrid(columns:[GridItem(.adaptive(minimum:239,maximum:396),spacing:12)],spacing:12) {
                                ForEach(list){entry in card(entry)}
                            }.padding(16)
                        }.scrollDismissesKeyboard(.immediately).id(unit)
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
            .background(.white)
            .navigationTitle(inserting ? "插入公式" : choose == nil ? "Edexcel 物理公式" : "选择公式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button(choose == nil ? "完成" : "取消") { dismiss() }
                }
            }
        }
        .tint(.pine)
        .overlay(alignment:.bottom) {
            if !copied.isEmpty {
                Label("已复制「\(copied)」",systemImage:"checkmark.circle.fill")
                    .font(.subheadline.weight(.medium)).lineLimit(2)
                    .foregroundStyle(.white).padding(.horizontal,16).padding(.vertical,11)
                    .background(Color.pine,in:Capsule()).padding(18)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .task(id:copied) {
            guard !copied.isEmpty else { return }
            do { try await Task.sleep(nanoseconds:1_650_000_000) } catch { return }
            withAnimation { copied = "" }
        }
    }

    static func remember(_ key:String) {
        let store=UserDefaults.standard
        let previous=store.stringArray(forKey:"recentEquations") ?? []
        let next=Array(([key]+previous.filter{$0 != key}).prefix(12))
        store.set(next,forKey:"recentEquations")
    }
    private func use(_ entry: EquationEntry) {
        focused=false
        if let choose {
            choose(entry)
            dismiss()
        } else {copy(entry)}
    }
    private func copy(_ entry:EquationEntry) {
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier:entry.tex]],options:[.localOnly:true])
        withAnimation {copied=entry.zh}
        UIAccessibility.post(notification:.announcement,argument:"公式已复制")
    }
    @ViewBuilder private func preview(_ entry:EquationEntry)->some View {
        if FormulaArt.available(entry.id,tone:InkSwatch.writing[0].id) {
            let crop=InsertLibrary.source(entry.id,tone:InkSwatch.writing[0].id)?.crop ?? .zero
            PlatePreview(key:entry.id,tone:InkSwatch.writing[0].id)
                .frame(width:min(194,crop.width*0.73),height:min(80,crop.height*0.73))
                .frame(maxWidth:.infinity).frame(height:82)
        } else {
            Text(entry.tex).font(.caption.monospaced()).foregroundStyle(Color.ink)
                .frame(maxWidth:.infinity,minHeight:82,alignment:.leading)
        }
    }
    private func actions(_ entry:EquationEntry)->some View {
        HStack(spacing:0) {
            Button {use(entry)} label:{
                HStack(spacing:6) {
                    Text(AtlasIndex.shortLabels[entry.unit] ?? entry.unit)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Label(inserting ? "插入" : choose == nil ? "复制" : "替换",
                          systemImage:inserting ? "plus" : choose == nil ? "doc.on.doc":"arrow.triangle.2.circlepath")
                        .font(.subheadline.weight(.medium)).foregroundStyle(Color.pine)
                }.frame(minHeight:44).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if choose != nil {
                Button {copy(entry)} label:{
                    Image(systemName:"doc.on.doc").font(.subheadline).frame(width:44,height:44)
                }.accessibilityLabel("复制"+entry.zh+"的 LaTeX")
            }
        }.padding(.leading,14).padding(.trailing,choose == nil ? 14:2)
    }
    private func card(_ entry:EquationEntry)->some View {
        VStack(spacing:0) {
            Button {use(entry)} label:{
                VStack(alignment:.leading,spacing:4) {
                    Text(entry.zh).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
                        .lineLimit(2).fixedSize(horizontal:false,vertical:true)
                    Text(entry.en).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    preview(entry)
                }.padding(.horizontal,14).padding(.top,14).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel(entry.zh+"，"+entry.en+"，"+entry.tex)
                .accessibilityHint(inserting ? "点两下放置公式":"点两下选择")
            actions(entry)
        }.background(.white,in:RoundedRectangle(cornerRadius:15))
            .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(Color.ink.opacity(0.085),lineWidth:0.75))
    }
}

private struct PlatePreview:UIViewRepresentable {
    let key:String
    let tone:String
    func makeUIView(context:Context)->FormulaImage {FormulaImage(frame:.zero)}
    func updateUIView(_ view:FormulaImage,context:Context){view.configure(key,tone)}
}

struct FormulaInspector:View {
    @ObservedObject var paper:Paper
    let original:PlacedFormula
    @State private var draft:PlacedFormula
    @State private var changing=false
    @State private var message:String?
    @State private var copied=false
    @Environment(\.dismiss) private var dismiss
    init(paper:Paper,mark:PlacedFormula){
        self.paper=paper;original=mark;_draft=State(initialValue:mark)
    }
    private func perform(_ edit:()throws->Void){
        do {
            guard paper.formulas.contains(original) else {dismiss();return}
            try edit()
            dismiss()
        } catch {message=error.localizedDescription}
    }
    private func resize(_ scale:CGFloat) {
        do {draft=try draft.scaled(scale,in:paper.size);message=nil}
        catch {message=error.localizedDescription}
    }
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(spacing:16) {
                    PlatePreview(key:draft.key,tone:draft.tone)
                        .frame(height:min(158,max(44,draft.frame.height))).frame(maxWidth:draft.frame.width)
                        .accessibilityLabel(draft.tex)
                    HStack(spacing:10) {
                        Button {resize(1/1.18)} label:{Image(systemName:"minus").frame(width:44,height:44)}.accessibilityLabel("缩小公式")
                        Text("\(Int((draft.frame.width/original.frame.width*100).rounded()))%")
                            .font(.body.monospacedDigit()).frame(minWidth:64)
                        Button {resize(1.18)} label:{Image(systemName:"plus").frame(width:44,height:44)}.accessibilityLabel("放大公式")
                    }
                    HStack(spacing:2) {
                        ForEach(InkSwatch.writing){tone in
                            Button {draft.tone=tone.id} label:{
                                Circle().fill(Color(uiColor:tone.color)).frame(width:28,height:28)
                                    .overlay {if tone.id==draft.tone {Image(systemName:"checkmark").font(.caption.bold()).foregroundStyle(.white)}}
                                    .frame(width:44,height:44)
                            }.accessibilityLabel(tone.name).accessibilityAddTraits(tone.id==draft.tone ? .isSelected:[])
                        }
                    }
                    if let message {Text(message).font(.footnote).foregroundStyle(.red)}
                    LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:8) {
                        Button {perform{paper.beginPlacement(.equation(draft))}} label:{
                            Label("移动",systemImage:"arrow.up.and.down.and.arrow.left.and.right").frame(maxWidth:.infinity,minHeight:36)
                        }
                        Button {changing=true} label:{Label("更换公式",systemImage:"function").frame(maxWidth:.infinity,minHeight:36)}
                        Button {
                            UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier:draft.tex]],options:[.localOnly:true])
                            copied=true
                        } label:{Label(copied ? "已复制":"复制 LaTeX",systemImage:copied ? "checkmark":"doc.on.doc").frame(maxWidth:.infinity,minHeight:36)}
                        Button(role:.destructive) {perform{try paper.deleteFormula(original)}} label:{
                            Label("删除",systemImage:"trash").frame(maxWidth:.infinity,minHeight:36)
                        }.tint(.red)
                    }.buttonStyle(.bordered)
                }.padding(.horizontal,22).padding(.vertical,16).frame(maxWidth:480)
            }
            .navigationTitle(draft.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction){Button("取消"){dismiss()}}
                ToolbarItem(placement:.topBarTrailing){Button("完成"){perform{try paper.saveFormula(draft)}}.fontWeight(.semibold)}
            }
            .sheet(isPresented:$changing) {
                FormulaBrowser(items:InsertLibrary.entries){entry in
                    do {
                        draft=try PlacedFormula(entry,tone:draft.tone,step:paper.gridStep,limit:paper.size,replacing:draft)
                        copied=false;message=nil
                    } catch {message=error.localizedDescription}
                }
            }
        }.tint(.pine)
    }
}

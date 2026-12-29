import SwiftUI
import WebKit
import UniformTypeIdentifiers

private enum AtlasIndex {
    static let labels = [
        "U1":"力学与材料", "U2":"波与电学", "U4":"进阶力学与电磁学",
        "U5":"热学、核物理与天体物理", "LAB":"实验与数据处理",
        "EXT":"拓展公式", "IG":"International GCSE", "UK":"英国 A Level", "DATA":"物理常量"
    ]
    static let shortLabels = [
        "LAB":"实验", "EXT":"拓展", "IG":"IGCSE", "UK":"英国 A Level", "DATA":"常量"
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
    let choose: ((EquationEntry) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var unit = ""
    @State private var query = ""
    @State private var copied = ""
    @State private var fallback = false
    @FocusState private var focused: Bool

    init(items: [EquationEntry], choose: ((EquationEntry) -> Void)? = nil) {
        fields = items.map(AtlasIndex.Field.init)
        var found = Set<String>()
        units = [""] + items.map(\.unit).filter { !$0.isEmpty && found.insert($0).inserted }
        self.choose = choose
    }

    private var results: [EquationEntry] {
        let terms = query.split(whereSeparator: { $0.isWhitespace }).map { AtlasIndex.key(String($0)) }.filter { !$0.isEmpty }
        return fields.compactMap { field in
            guard unit.isEmpty || field.entry.unit == unit else { return nil }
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
                ForEach(units,id:\.self) { code in
                    let selected = unit == code
                    let label = code.isEmpty ? "全部" : AtlasIndex.shortLabels[code] ?? code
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
                    .accessibilityLabel(code.isEmpty ? "全部" : code+" "+(AtlasIndex.labels[code] ?? ""))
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
                    Text(choose == nil ? "轻点公式复制 LaTeX" : "轻点公式替换当前识别结果")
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
                    } else if fallback {
                        fallbackList(list)
                    } else {
                        AtlasView(rows:list,replacing:choose != nil,action:use,failed:{fallback = true})
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
            .background(.white)
            .navigationTitle(choose == nil ? "Edexcel 物理公式" : "选择正确的公式")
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

    private func use(_ entry: EquationEntry) {
        focused = false
        if let choose {
            choose(entry)
            dismiss()
        } else {
            UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier:entry.tex]],
                                           options:[.localOnly:true])
            withAnimation { copied = entry.zh }
            UIAccessibility.post(notification:.announcement,argument:"公式已复制")
        }
    }

    // A WebKit process termination must not block correcting a handwritten line.
    private func fallbackList(_ rows: [EquationEntry]) -> some View {
        List {
            Text("公式预览暂不可用，下面显示 LaTeX。").font(.footnote).foregroundStyle(.secondary)
            ForEach(rows) { entry in
                Button { use(entry) } label: {
                    VStack(alignment:.leading,spacing:6) {
                        Text(entry.unit+"  ·  "+entry.zh).font(.headline).foregroundStyle(Color.ink)
                        Text(entry.en).font(.footnote).foregroundStyle(.secondary)
                        Text(entry.tex).font(.body.monospaced())
                    }
                }
            }
        }
    }
}

/// A single local WebKit process lays out the complete filtered collection.
/// Neither user queries nor drawing data cross this interface.
@MainActor private struct AtlasView: UIViewRepresentable {
    let rows: [EquationEntry]
    let replacing: Bool
    let action: (EquationEntry) -> Void
    let failed: () -> Void
    static let directory = Assets.root.appendingPathComponent("Web",isDirectory:true)
    static let page = directory.appendingPathComponent("atlas.html")

    func makeCoordinator() -> Bridge { Bridge() }
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.userContentController.add(context.coordinator,name:"equationTap")
        let view = WKWebView(frame:.zero,configuration:config)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.overrideUserInterfaceStyle = .light
        view.scrollView.backgroundColor = .clear
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.scrollView.keyboardDismissMode = .onDrag
        view.allowsLinkPreview = false
        view.loadFileURL(Self.page,allowingReadAccessTo:Self.directory)
        return view
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        context.coordinator.update(self,web:web)
    }
    static func dismantleUIView(_ web: WKWebView, coordinator: Bridge) {
        coordinator.current = nil
        web.configuration.userContentController.removeScriptMessageHandler(forName:"equationTap")
        web.navigationDelegate = nil
        web.stopLoading()
    }

    @MainActor final class Bridge: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var current: AtlasView?
        private var ready = false
        private var ticket = 0

        func update(_ next: AtlasView, web: WKWebView) {
            let changed = current?.rows.map(\.id) != next.rows.map(\.id) || current?.replacing != next.replacing
            current = next
            if changed && ready { paint(web) }
        }
        private func valid(_ url: URL?) -> Bool {
            guard let url, url.isFileURL else { return false }
            return url.standardizedFileURL.path == AtlasView.page.standardizedFileURL.path
        }
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let local = valid(navigationAction.request.url) && navigationAction.targetFrame?.isMainFrame == true
            decisionHandler(local ? .allow : .cancel)
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard valid(webView.url) else { current?.failed(); return }
            ready = true
            paint(webView)
        }
        private func paint(_ web: WKWebView) {
            guard let current else { return }
            ticket += 1
            let token = ticket
            let encoded = current.rows.map { row in
                ["id":row.id,"zh":row.zh,"en":row.en,"tex":row.tex,"unit":row.unit,
                 "topic":row.topic,"label":AtlasIndex.labels[row.unit] ?? row.unit]
            }
            let replacing = current.replacing
            Task { @MainActor [weak self, weak web] in
                guard let web, self?.ticket == token else { return }
                do {
                    _ = try await web.callAsyncJavaScript("paintAtlas(rows, replacing, token); return true;",
                        arguments:["rows":encoded,"replacing":replacing,"token":token],
                        in:nil,contentWorld:.page)
                } catch {
                    if let self, token == self.ticket { self.current?.failed() }
                }
            }
        }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let current, message.name == "equationTap", message.frameInfo.isMainFrame,
                  valid(message.webView?.url), let body = message.body as? [String:Any],
                  let token = body["token"] as? Int, ticket == token,
                  let id = body["id"] as? String,
                  let row = current.rows.first(where:{$0.id == id}) else { return }
            current.action(row)
        }
        func webView(_ webView: WKWebView,didFail navigation: WKNavigation!,withError error: Error) {
            current?.failed()
        }
        func webView(_ webView: WKWebView,didFailProvisionalNavigation navigation: WKNavigation!,withError error: Error) {
            current?.failed()
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { current?.failed() }
    }
}

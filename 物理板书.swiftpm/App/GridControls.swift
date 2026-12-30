import SwiftUI

struct ToneButton: View {
    @ObservedObject var paper: Paper
    @ObservedObject var model: BoardSession
    @State private var show = false
    private var palette: [InkSwatch] { model.marker ? InkSwatch.markers : InkSwatch.writing }
    private var title: String { model.marker ? "记号笔颜色" : "书写颜色" }
    private var swatches: some View {
        ForEach(palette) { item in
            let selected = item == paper.tone
            Button {
                if model.eraser || model.lasso { model.select(.writing) }
                paper.choose(item)
                show = false
            } label: {
                Circle().fill(Color(uiColor: item.color))
                    .overlay(Circle().stroke(Color.ink.opacity(0.2), lineWidth: 1))
                    .overlay {
                        if selected {
                            Image(systemName: "checkmark").font(.system(size: 16, weight: .bold))
                                .foregroundStyle(model.marker ? Color.ink : Color.white)
                        }
                    }.frame(width: 34, height: 34).frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(item.name).accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
    var body: some View {
        Button { show.toggle() } label: {
            Circle().fill(Color(uiColor: paper.tone.color)).frame(width: 22, height: 22)
                .overlay(Circle().stroke(Color.ink.opacity(0.2), lineWidth: 0.8))
                .padding(3).overlay(Circle().stroke(.secondary.opacity(0.4), lineWidth: 1))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(title).accessibilityValue(paper.tone.name)
        .accessibilityHint(model.eraser || model.lasso ? "选色后切回书写笔" : "点按更换颜色")
        .popover(isPresented: $show, arrowEdge: .top) { chooser.presentationCompactAdaptation(.popover) }
    }
    private var chooser: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 2) { swatches }.fixedSize()
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(44), spacing: 8), count: 3)) { swatches }
            }
        }.padding(12).frame(idealWidth: 298)
    }
}

struct GridButton: View {
    @ObservedObject var model: BoardSession
    @ObservedObject var paper: Paper
    let title: Bool
    private var summary: String {
        if model.formulaSwitchOn && !model.formulaEnabled { return "公式" }
        if model.sketchOnly {return paper.integralEnabled ? "积分":"手写"}
        if !paper.usesGrid { return paper.hasLocalBands ? "局部" : "自由写" }
        if model.formulaSwitchOn { return model.cellMode == .greek ? "希腊" : model.mixedScripts ? "混合" : "公式" }
        return model.cellMode == .auto ? "中英" : model.cellMode.label
    }
    private var spokenSummary: String {
        var names = [String]()
        if model.chineseEnabled { names.append("中文") }
        if model.englishEnabled { names.append("英文") }
        if model.formulaSwitchOn { names.append(model.cellMode == .greek ? "希腊字母" : "公式") }
        if paper.integralEnabled { names.append("积分号") }
        return names.isEmpty ? "纯手写" : names.joined(separator: "、")
    }
    var body: some View {
        Button { model.controlsExpanded.toggle() } label: {
            HStack(spacing: 5) {
                Image(systemName: paper.usesGrid ? "square.grid.3x3":"pencil.and.scribble").font(.system(size: 18, weight: .medium))
                if title {
                    Text(summary).font(.subheadline.weight(.medium)).fixedSize()
                    Image(systemName: model.controlsExpanded ? "chevron.up" : "chevron.down").font(.caption2.bold())
                }
            }
            .foregroundStyle(model.controlsExpanded ? Color.white : Color.pine)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .padding(.horizontal, title ? 10 : 0).frame(minWidth: 44, minHeight: 44)
            .background(model.controlsExpanded ? Color.pine : (title ? Color.pine.opacity(0.075) : .clear), in: Capsule())
            .contentShape(Rectangle())
        }.accessibilityLabel(model.controlsExpanded ? "收起识别开关" : "展开识别开关")
            .accessibilityValue(spokenSummary)
            .accessibilityHint("展开中文、英文、公式和积分选项")
            .accessibilityShowsLargeContentViewer { Text("识别 · " + spokenSummary) }
    }
}

/// The only extra toolbar is opt-in. The checkboxes also fit in compact
/// split view, with templates and paper settings one tap away.
struct RecognitionStrip: View {
    @ObservedObject var model: BoardSession
    @ObservedObject var paper: Paper
    let width: CGFloat
    @State private var choosing = false
    @State private var settings = false
    @State private var template = FormulaBand.Kind.math
    @State private var variable = FormulaBand.Variable.x
    @State private var lengths = [FormulaBand.Kind:Int]()
    @Environment(\.dynamicTypeSize) private var textSize
    private var narrow: Bool { width < 495 }
    private var expanded: Bool { textSize.isAccessibilitySize || (textSize > .xLarge && width < 410) }

    private func check(_ title: String, value: Bool, action: BoardSession.RecognitionSwitch) -> some View {
        Button { model.toggle(action) } label: {
            HStack(spacing: narrow ? 2 : 6) {
                Image(systemName: value ? "checkmark.square.fill" : "square")
                    .font(narrow && !expanded ? .footnote.weight(.semibold) : .body.weight(.medium))
                Text(title).font(action == .integral ? .system(.title, design: .serif) :
                    (narrow && !expanded ? Font.footnote : .subheadline).weight(.medium))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(minWidth: 44, maxWidth: expanded ? .infinity : narrow ? 59 : 94, minHeight: 44)
            .foregroundStyle(value ? Color.pine : Color.ink.opacity(0.76))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(action == .integral ? "积分号" : title)
            .accessibilityValue(value ? "已勾选" : "未勾选")
            .accessibilityHint(action == .formula && !paper.usesGrid && !model.formulaEnabled ?
                (value ? "取消放置局部公式格" : "常用公式可直接写。点按后在纸面放置局部公式格。") : "")
            .accessibilityAddTraits(value ? .isSelected : [])
    }
    @ViewBuilder private var buttons: some View {
        check("中文", value: model.chineseEnabled, action: .chinese)
        check("英文", value: model.englishEnabled, action: .english)
        check("公式", value: model.formulaSwitchOn, action: .formula)
        check("∫", value: paper.integralEnabled, action: .integral)
        if !narrow && !expanded { Divider().frame(height: 19) }
        Button { choosing = true } label: {
            HStack(spacing: 5) {
                Text("x²").font(.custom(Assets.latinPostScript, size: 21))
                if width > 610 && !expanded { Text("模板").font(.subheadline.weight(.medium)) }
            }.padding(.horizontal, narrow ? 0 : 7).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }.accessibilityLabel("公式、化学和核衰变模板")
            .popover(isPresented: $choosing, arrowEdge: .top) {
                FormulaOptions(paper: paper, model: model, kind: $template, variable: $variable, lengths: $lengths)
                    .frame(idealWidth: 386, idealHeight: template == .compoundFraction || template == .stackedFraction ? 668 : 600)
                    .presentationCompactAdaptation(.popover)
            }
        Button { settings = true } label: {
            HStack(spacing: 5) {
                if width < 360 {
                    Text("设置").font(.footnote.weight(.semibold))
                } else {
                    Image(systemName: "slider.horizontal.3").font(.body.weight(.medium))
                    if width > 680 && !expanded { Text("设置").font(.subheadline.weight(.medium)) }
                }
            }.padding(.horizontal, narrow ? 0 : 7).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }.accessibilityLabel("书写方式与识别设置")
            .popover(isPresented: $settings, arrowEdge: .top) {
                GridOptions(model: model, paper: paper).frame(idealWidth: 374, idealHeight: 568)
                    .presentationCompactAdaptation(.popover)
            }
    }
    var body: some View {
        Group {
            if expanded {
                let count = width >= 840 ? 6 : width < 400 && textSize > .accessibility2 ? 2 : 3
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: count), spacing: 2) {
                    buttons
                }
            } else {
                HStack(spacing: narrow ? 0 : 6) {
                    if width > 825 {
                        Text("识别").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                            .padding(.trailing, 10)
                    }
                    buttons
                }
            }
        }.frame(maxWidth: .infinity, minHeight: 50).foregroundStyle(Color.pine)
            .background(Color.pine.opacity(0.025))
    }
}

struct GridSizeButton: View {
    @ObservedObject var paper: Paper
    let compact: Bool
    @State private var showing = false

    var body: some View {
        Button { showing.toggle() } label: {
            HStack(spacing: 4) {
                Text("格子")
                if !compact {
                    Text("\(Int(paper.gridStep))").monospacedDigit()
                    Image(systemName: "chevron.up").font(.caption2)
                }
            }
            .font(.subheadline.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .lineLimit(1).minimumScaleFactor(0.85)
            .frame(width: compact ? 40 : 86, height: 32)
            .foregroundStyle(showing ? Color.white : Color.pine)
            .background(showing ? Color.pine : Color.pine.opacity(0.075), in: RoundedRectangle(cornerRadius: 9))
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).help("调整格子大小")
            .accessibilityIdentifier("grid.size")
            .accessibilityLabel("格子大小").accessibilityValue("\(Int(paper.gridStep)) 点")
            .accessibilityHint("调整新格子的大小")
            .accessibilityShowsLargeContentViewer { Text("格子大小 · \(Int(paper.gridStep)) 点") }
            .popover(isPresented: $showing, arrowEdge: .bottom) {
                GridSizePopover(paper: paper).presentationCompactAdaptation(.popover)
            }
    }
}

struct GridSizePopover: View {
    @ObservedObject var paper: Paper
    var body: some View {
        ViewThatFits(in: .vertical) {
            controls.fixedSize(horizontal: false, vertical: true)
            ScrollView { controls }.scrollBounceBehavior(.basedOnSize)
        }.frame(idealWidth: 332)
    }
    private var controls: some View {
        GridSizeControls(paper: paper, quick: true).padding(16)
    }
}

/// A drag only previews the ruling. Discrete changes (including VoiceOver)
/// commit immediately, and an interrupted drag leaves the saved size intact.
struct GridSizeControls: View {
    @ObservedObject var paper: Paper
    var quick = false
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.scenePhase) private var phase
    @State private var draft: CGFloat?
    private var step: CGFloat { draft ?? paper.gridStep }
    private var summary: String {
        if paper.usesGrid {
            return paper.gridVisible ? "只调空白处的新格，文字、公式和 PDF 保持原位。" : "格线已隐藏，大小只影响空白处的新格。"
        }
        let mode = paper.hasLocalBands ? "已有公式格保持原位。" : "当前为自由书写。"
        return mode + (paper.gridVisible ? "只调新放的公式格。" : "只调新放的公式格，格线已隐藏。")
    }
    private func apply(_ value: CGFloat) {
        if value != paper.gridStep { paper.configureGrid(step: value) }
    }
    private var sliderValue: Binding<CGFloat> {
        Binding(get: { step }, set: { value in
            guard draft != nil else { apply(value); return }
            guard value != draft else { return }
            draft = value
            paper.previewGrid(step: value)
        })
    }
    private func endPreview(commit: Bool) {
        guard let value = draft else { return }
        draft = nil
        if commit { apply(value) }
        paper.previewGrid(step: nil)
    }
    private func increment(_ delta: CGFloat) -> some View {
        let larger = delta > 0
        let unavailable = draft != nil || !(32...96).contains(step + delta)
        return Button { apply(step + delta) } label: {
            Image(systemName: larger ? "plus" : "minus")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.pine)
                .frame(width: 34, height: 34).background(Color.pine.opacity(0.075), in: Circle())
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }.accessibilityLabel(larger ? "放大格子" : "缩小格子")
            .accessibilityValue("\(Int(step)) 点")
            .accessibilityIdentifier(larger ? "grid.larger" : "grid.smaller")
            .disabled(unavailable).opacity(unavailable ? 0.35 : 1)
    }
    var body: some View {
        let heading = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: 5) {
            heading {
                Text("格子大小").font(.headline).accessibilityAddTraits(.isHeader)
                Text("\(Int(step)) 点").font(.headline.monospacedDigit()).foregroundStyle(Color.pine)
                if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
                Button { apply(52) } label: {
                    Text("恢复默认").font(.subheadline.weight(.medium)).foregroundStyle(Color.pine)
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }.accessibilityLabel("恢复默认 52 点").accessibilityIdentifier("grid.reset")
                    .disabled(step == 52 || draft != nil).opacity(step == 52 || draft != nil ? 0.45 : 1)
            }
            HStack(spacing: 6) {
                increment(-4)
                Slider(value: sliderValue, in: 32...96, step: 4) { editing in
                    if editing { draft = paper.gridStep }
                    else { endPreview(commit: true) }
                }
                .frame(minHeight: 44)
                .accessibilityLabel("格子大小").accessibilityValue("\(Int(step)) 点")
                .accessibilityIdentifier("grid.slider")
                increment(4)
            }
            Text(summary).font(.footnote).foregroundStyle(Color.ink.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
            if quick && !paper.gridVisible {
                Button { paper.configureGrid(visible: true) } label: {
                    Text("显示格线").foregroundStyle(Color.pine).frame(minHeight: 44).contentShape(Rectangle())
                }.disabled(draft != nil)
            }
        }.foregroundStyle(Color.ink).tint(Color.pine)
            .onDisappear { endPreview(commit: false) }
            .onChange(of: paper.index) { _, _ in endPreview(commit: false) }
            .onChange(of: phase) { _, next in if next != .active { endPreview(commit: false) } }
    }
}

struct GridOptions:View {
    @ObservedObject var model:BoardSession
    @ObservedObject var paper:Paper
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    private var modeInfo:String {
        if model.sketchOnly {
            return paper.integralEnabled ? "只识别积分号格，其他位置保留手写。" : "当前为纯手写。重新打开识别后，已画的图形仍保留原笔迹。"
        }
        if model.mixedScripts { return "文字按格识别，公式指数写右上，下标写右下。" }
        switch model.cellMode {
        case .auto:return "一格一个字，横写或竖写。斜排和越线的内容保留原笔迹。"
        case .physics:return "一格一个主符号。指数写右上，下标写右下，可以稍后补。"
        case .greek:return "优先识别希腊字母。关闭后恢复之前的勾选。"
        case .chinese:return "一格一个汉字。适合写“一、二、十”等容易看成运算符的字。"
        case .english:return "逐格写英文字母。当前英文使用 "+model.englishLabel+"。"
        }
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:15) {
                HStack {
                    Text("书写与识别").font(.headline)
                    Spacer()
                    Button { dismiss() } label: {
                        Text("完成").fontWeight(.semibold).fixedSize().frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                    }
                }
                if !paper.usesGrid {
                    Label("自由书写",systemImage:"pencil.and.scribble").font(.headline)
                    Text("中英文、数字和常用公式可以直接写。停笔后按原位置和大小排版。需要角标提示时，点「公式」放一个局部辅助格。")
                        .font(.subheadline).foregroundStyle(Color.ink.opacity(0.75))
                }
                if paper.canChangeGrid {
                    Toggle("按格识别",isOn:Binding(get:{paper.usesGrid},set:{paper.configureGrid(enabled:$0)}))
                        .accessibilityIdentifier("grid.enabled")
                } else if !paper.usesGrid && !paper.hasLocalBands {
                    Text("要切换整页书写方式，请在新建空白页时选择。")
                        .font(.footnote).foregroundStyle(Color.ink.opacity(0.75))
                }
                if paper.usesGrid || paper.hasLocalBands {
                    GridSizeControls(paper: paper)
                    Divider()
                    Toggle("优先识别希腊字母",isOn:Binding(get:{model.cellMode == .greek},set:{model.preferGreek($0)}))
                }
                if paper.hasLocalBands {
                    Toggle("显示局部公式格",isOn:Binding(get:{paper.gridVisible},set:{paper.configureGrid(visible:$0)}))
                    Text("只在放过模板的地方按格识别。隐藏小框后位置仍然保留，其他地方照常自由书写。")
                        .font(.footnote).foregroundStyle(Color.ink.opacity(0.75))
                }
                if paper.usesGrid {
                    let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 14))
                    layout {
                        ScriptSample()
                        Text(modeInfo)
                            .font(.subheadline).foregroundStyle(Color.ink.opacity(0.75)).fixedSize(horizontal:false,vertical:true)
                    }
                    Toggle("显示浅色格线",isOn:Binding(get:{paper.gridVisible},set:{paper.configureGrid(visible:$0)}))
                    if paper.gridVisible {
                        Toggle("英文书写辅助线",isOn:$model.guideLines)
                        Text("仅在单独开启英文识别时显示。辅助线不会导出。")
                            .font(.footnote).foregroundStyle(Color.ink.opacity(0.75))
                    } else {
                        Text("隐藏后仍按格识别。格线不会导出。").font(.footnote).foregroundStyle(Color.ink.opacity(0.75))
                    }
                }
                Divider()
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text("整页缩放").fixedSize()
                        Spacer(minLength: 0)
                        zoomButtons.fixedSize()
                    }
                    VStack(alignment: .leading) {
                        Text("整页缩放")
                        zoomButtons.frame(maxWidth: .infinity)
                    }
                }
                Text("双指缩放整页时，纸张和笔迹会一起缩放。")
                    .font(.footnote).foregroundStyle(Color.ink.opacity(0.75))
            }.padding(20).font(.body).foregroundStyle(Color.ink)
        }.tint(Color.pine)
    }
    private var zoomButtons: some View {
        HStack(spacing: 6) {
            Button { paper.zoom(by: 0.8) } label: {
                Image(systemName: "minus").frame(width:44,height:44).contentShape(Rectangle())
            }.accessibilityLabel("缩小纸面")
            Button { paper.fit() } label: {
                Text("适合页面").font(.subheadline).frame(minWidth:44,minHeight:44).contentShape(Rectangle())
            }
            Button { paper.zoom(by: 1.25) } label: {
                Image(systemName: "plus").frame(width:44,height:44).contentShape(Rectangle())
            }.accessibilityLabel("放大纸面")
        }
    }
}
private struct ScriptSample:View {
    var body:some View {
        ZStack(alignment:.topLeading) {
            Rectangle().stroke(.secondary.opacity(0.4),lineWidth:0.8)
            Path {p in
                for y:CGFloat in [0,78] {
                    p.move(to:CGPoint(x:51,y:y))
                    p.addLine(to:CGPoint(x:51,y:y==0 ? 31:47))
                    p.addLine(to:CGPoint(x:78,y:y==0 ? 31:47))
                }
            }.stroke(.secondary.opacity(0.28),lineWidth:0.7)
            Text("v").font(.custom(Assets.latinPostScript,fixedSize:48)).position(x:29,y:37)
            Text("2").font(.system(size:22,design:.serif)).position(x:64,y:15)
            Text("0").font(.system(size:22,design:.serif)).position(x:64,y:62)
        }.frame(width:78,height:78).foregroundStyle(Color.pine).background(Color.pine.opacity(0.025))
         .accessibilityElement(children:.ignore).accessibilityLabel("示例。v 在主格，右上角写二，右下角写零。")
    }
}

struct GreekPalette:View {
    let select:(String)->Void
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    ForEach([0,24,48],id:\.self){ start in
                        Text(start==0 ? "小写":start==24 ? "大写":"常用变体").font(.headline)
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:52),spacing:7)],spacing:7) {
                            ForEach(start..<min(start+24,GreekSymbols.palette.count),id:\.self){ index in
                                let letter=GreekSymbols.palette[index]
                                Button {select(letter.tex);dismiss()} label:{
                                    Text(letter.symbol).font(.system(size:27,design:.serif))
                                        .frame(maxWidth:.infinity,minHeight:50)
                                        .background(Color.pine.opacity(0.065),in:RoundedRectangle(cornerRadius:10))
                                }.accessibilityLabel(letter.tex.replacingOccurrences(of:"\\",with:""))
                            }
                        }
                    }
                }.padding(20)
            }.navigationTitle("希腊字母").navigationBarTitleDisplayMode(.inline)
                .toolbar {ToolbarItem(placement:.cancellationAction){Button("取消"){dismiss()}}}
        }.tint(.pine)
    }
}

extension InkWidth {
    var tool: BoardSession.Tool {
        switch self {
        case .pen: return .writing
        case .marker: return .marker
        case .eraser: return .eraser
        }
    }
    fileprivate func name(for value: CGFloat) -> String {
        if self == .eraser { return String(format: "%g 点", Double(value)) }
        let names = ["极细","细","中","粗","极粗"]
        guard let index = widths.firstIndex(of: value), names.indices.contains(index) else {
            return String(format: "%g 点", Double(value))
        }
        return names[index]
    }
}

struct InkTools: View {
    @ObservedObject var model: BoardSession
    @ObservedObject var paper: Paper
    @Binding var panel: InkWidth?
    var width: CGFloat
    private var selected: InkWidth? {
        if model.lasso || paper.placement != nil { return nil }
        return model.eraser ? .eraser : model.marker ? .marker : .pen
    }
    private func adjust(_ kind: InkWidth) {
        if selected != kind { model.select(kind.tool) }
        panel = kind
    }
    private func tool(_ kind: InkWidth, _ title: String, _ symbol: String) -> some View {
        let active = selected == kind
        return RoundTool(name: title, symbol: symbol, selected: active) {
            if active { adjust(kind) }
            else { model.select(kind.tool) }
        }.overlay(alignment: .bottom) {
            if active {
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white).padding(.bottom, 3).allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityValue(kind.name(for: paper.width(kind)))
        .accessibilityHint(active ? "点按调整" + kind.title : "选中后再点按可调整" + kind.title)
        .accessibilityAction(named: Text("调整" + kind.title)) { adjust(kind) }
    }
    private var sizeButton: some View {
        let kind = selected ?? .pen
        let value = paper.width(kind)
        let label = kind.name(for: value)
        return Button { adjust(kind) } label: {
            VStack(spacing: 1) {
                Text(kind == .eraser ? "大小" : "粗细").font(.subheadline.weight(.semibold))
                HStack(spacing: 2) {
                    if kind == .eraser {
                        let diameter = 4 + value * 0.19
                        Circle().strokeBorder(Color.pine, lineWidth: 1.3)
                            .background(Color.pine.opacity(0.12), in: Circle())
                            .frame(width: diameter, height: diameter)
                            .accessibilityHidden(true)
                    } else {Text(label).font(.caption)}
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
            }
            .lineLimit(1).minimumScaleFactor(0.76)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .frame(width: 44, height: 44)
            .foregroundStyle(Color.pine).contentShape(Rectangle())
        }.buttonStyle(.plain).help(kind.title)
            .accessibilityLabel(kind.title)
            .accessibilityValue(kind == .eraser ? label : label + "，" + String(format: "%g 点", Double(value)))
            .accessibilityShowsLargeContentViewer { Text(kind == .eraser ? kind.title : kind.title + " · " + label) }
    }
    var body: some View {
        // Six non-overlapping 44-point targets even in the smallest split.
        HStack(spacing: width <= 394 ? 0 : 4) {
            tool(.pen, "书写", "pencil.tip")
            tool(.marker, "记号笔", "highlighter")
            ToneButton(paper: paper, model: model)
            tool(.eraser, "橡皮", "eraser")
            RoundTool(name: "套索", symbol: "lasso", selected: model.lasso) {
                model.select(model.lasso ? .writing : .lasso)
            }
            sizeButton
        }.popover(item: $panel, arrowEdge: .top) { kind in
            WidthSettings(model: model, paper: paper, kind: kind)
                .presentationCompactAdaptation(.popover)
        }
    }
}

/// The selected weight changes printed text only, independently of the pen.
struct WeightChoice: View {
    @ObservedObject var model: BoardSession
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("中英文排版字重").font(.subheadline.weight(.semibold))
            HStack(spacing: 4) {
                ForEach(PrintWeight.allCases, id: \.self) { weight in
                    let on = model.printWeight == weight
                    Button { model.chooseWeight(weight) } label: {
                        Text(weight.rawValue)
                            .font(.subheadline.weight(weight == .bold ? .bold : weight == .medium ? .medium : .regular))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(on ? Color.pine : Color.ink)
                            .background(on ? Color.pine.opacity(0.08) : Color.mist, in: RoundedRectangle(cornerRadius: 11))
                            .overlay { if on { RoundedRectangle(cornerRadius: 11).strokeBorder(Color.pine, lineWidth: 1.6) } }
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("排版字重，" + weight.rawValue)
                        .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }
}

struct WidthSettings: View {
    @ObservedObject var model: BoardSession
    @ObservedObject var paper: Paper
    let kind: InkWidth
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .caption) private var choiceWidth: CGFloat = 38

    @ViewBuilder private func sample(_ value: CGFloat) -> some View {
        switch kind {
        case .eraser:
            Circle().strokeBorder(Color.pine, lineWidth: 1.5)
                .background(Color.pine.opacity(0.09), in: Circle())
                .frame(width: value * 0.55, height: value * 0.55)
        case .pen:
            Capsule().fill(Color(uiColor: paper.writingTone.color)).frame(width: 30, height: value * 1.5)
        case .marker:
            RoundedRectangle(cornerRadius: 3).fill(Color(uiColor: paper.markerTone.color))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.ink.opacity(0.22), lineWidth: 0.8))
                .frame(width: 29, height: value * 0.7)
        }
    }
    private func option(_ value: CGFloat) -> some View {
        let on = paper.width(kind) == value
        let label = kind.name(for: value)
        return Button { paper.chooseWidth(value, for: kind) } label: {
            VStack(spacing: 2) {
                sample(value).frame(width: 40, height: 38)
                if kind != .eraser {
                    Text(label).font(.caption.weight(on ? .bold : .medium))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }.padding(.vertical, 5).frame(maxWidth: .infinity, minHeight: kind == .eraser ? 52 : 70)
                .foregroundStyle(on ? Color.pine : Color.ink)
                .background(on ? Color.pine.opacity(0.08) : Color.mist, in: RoundedRectangle(cornerRadius: 11))
                .overlay { if on { RoundedRectangle(cornerRadius: 11).strokeBorder(Color.pine, lineWidth: 1.6) } }
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(kind == .eraser ? kind.title : kind.title + "，" + label)
            .accessibilityValue(String(format: "%g 点", Double(value)))
            .accessibilityAddTraits(on ? .isSelected : [])
    }
    private var options: some View {
        ForEach(Array(kind.widths.enumerated()), id: \.offset) { _, value in option(value) }
    }
    private var panelHeight: CGFloat {
        if kind == .eraser { return textSize.isAccessibilitySize ? 178 : 124 }
        if kind == .pen { return textSize > .xLarge ? 450 : 288 }
        return textSize > .xLarge ? 275 : 146
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(kind.title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                Button { dismiss() } label: {
                    Text("完成").fontWeight(.medium).fixedSize().frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
            }.padding(.horizontal, 12).padding(.top, 4)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    // Fit all five choices in one row whenever their tap targets fit.
                    let itemWidth: CGFloat = kind == .eraser ? 44 : max(44, choiceWidth)
                    let columns = Array(repeating: GridItem(.flexible(minimum: 44), spacing: 4), count: kind.widths.count)
                    ViewThatFits(in: .horizontal) {
                        LazyVGrid(columns: columns) { options }
                            .frame(minWidth: itemWidth * CGFloat(columns.count) + 4 * CGFloat(columns.count - 1))
                        if kind == .eraser {
                            HStack(spacing: 0) { options }.frame(minWidth: 44 * CGFloat(columns.count))
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: max(60, itemWidth)), spacing: 4)], spacing: 5) { options }
                    }
                    if kind == .pen {
                        Divider()
                        WeightChoice(model: model)
                        Text("粗细只影响新笔画。字重会更新已排版的中英文，公式保持原样。")
                            .font(.footnote).foregroundStyle(Color.ink.opacity(0.75))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }.padding(.horizontal, kind == .eraser ? 6 : 12).padding(.bottom, 12)
            }.scrollBounceBehavior(.basedOnSize)
        }.tint(Color.pine).foregroundStyle(Color.ink)
            .frame(idealWidth: 302, maxWidth: textSize.isAccessibilitySize ? 390 : 320,
                   idealHeight: panelHeight, maxHeight: panelHeight)
    }
}

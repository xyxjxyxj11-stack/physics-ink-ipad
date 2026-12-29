import SwiftUI

struct ToneButton:View {
    @ObservedObject var paper:Paper
    @ObservedObject var model:BoardSession
    @State private var show=false
    private var palette:[InkSwatch] {model.marker ? InkSwatch.markers:InkSwatch.writing}
    var body:some View {
        Button {show.toggle()} label:{
            Circle().fill(Color(uiColor:paper.tone.color)).frame(width:22,height:22)
                .overlay(Circle().stroke(Color.primary.opacity(0.12),lineWidth:0.8))
                .padding(3).overlay(Circle().stroke(.secondary.opacity(0.4),lineWidth:1))
                .frame(width:44,height:44).contentShape(Circle())
        }
        .accessibilityLabel(model.marker ? "记号笔颜色":"书写颜色").accessibilityValue(paper.tone.name)
        .popover(isPresented:$show,arrowEdge:.top) {
            VStack(alignment:.leading,spacing:10) {
                Text(model.marker ? "记号笔颜色":"书写颜色").font(.headline)
                HStack(spacing:2){
                    ForEach(palette){ item in
                        Button {
                            if model.eraser || model.lasso {model.select(.writing)}
                            paper.choose(item);show=false
                        } label:{
                            Circle().fill(Color(uiColor:item.color))
                                .overlay(Circle().stroke(.primary.opacity(0.09),lineWidth:1))
                                .overlay {
                                    if item==paper.tone {
                                        Image(systemName:"checkmark").font(.system(size:16,weight:.bold))
                                            .foregroundStyle(model.marker ? Color.ink:Color.white)
                                    }
                                }.frame(width:34,height:34).frame(width:44,height:44)
                        }.accessibilityLabel(item.name).accessibilityAddTraits(item==paper.tone ? .isSelected:[])
                    }
                }
            }.padding(16).presentationCompactAdaptation(.popover)
        }
    }
}

struct GridButton: View {
    @ObservedObject var model: BoardSession
    @ObservedObject var paper: Paper
    let title: Bool
    private var summary: String {
        if model.sketchOnly {return paper.integralEnabled ? "积分":"手写"}
        if !paper.usesGrid { return paper.hasLocalBands ? "局部" : "纸张" }
        if model.formulaEnabled { return model.cellMode == .greek ? "希腊" : "公式" }
        return model.cellMode == .auto ? "中英" : model.cellMode.label
    }
    var body: some View {
        Button { model.controlsExpanded.toggle() } label: {
            HStack(spacing: 5) {
                Image(systemName: "square.grid.3x3").font(.system(size: 18, weight: .medium))
                if title {
                    Text(summary).font(.subheadline.weight(.medium))
                    Image(systemName: model.controlsExpanded ? "chevron.up" : "chevron.down").font(.caption2.bold())
                }
            }
            .foregroundStyle(model.controlsExpanded ? Color.white : Color.pine)
            .padding(.horizontal, title ? 10 : 0).frame(minWidth: 44, minHeight: 44)
            .background(model.controlsExpanded ? Color.pine : (title ? Color.pine.opacity(0.075) : .clear), in: Capsule())
        }.accessibilityLabel(model.controlsExpanded ? "收起识别开关" : "展开识别开关").accessibilityValue(summary)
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
    private var narrow: Bool { width < 495 }
    private func check(_ title: String, value: Bool, action: BoardSession.RecognitionSwitch) -> some View {
        Button { model.toggle(action) } label: {
            HStack(spacing: narrow ? 2 : 6) {
                Image(systemName: value ? "checkmark.square.fill" : "square")
                    .font(.system(size: narrow ? 14:17,weight:.medium))
                Text(title).font(action == .integral ? .system(size:24,design:.serif) :
                    .system(size:narrow ? 13:15,weight:.medium)).lineLimit(1).minimumScaleFactor(0.76)
            }
            .frame(minWidth:44,maxWidth:narrow ? 59:94,minHeight:44)
            .foregroundStyle(value ? Color.pine : Color.ink.opacity(0.68))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(action == .integral ? "积分号" : title)
            .accessibilityValue(value ? "已勾选":"未勾选")
            .accessibilityAddTraits(value ? .isSelected:[])
    }
    var body: some View {
        HStack(spacing: narrow ? 0:6) {
            if width>825 {
                Text("识别").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                    .padding(.trailing,10)
            }
            check("中文",value:model.chineseEnabled,action:.chinese)
            check("英文",value:model.englishEnabled,action:.english)
            check("公式",value:model.formulaEnabled,action:.formula)
            check("∫",value:paper.integralEnabled,action:.integral)
            if !narrow {Divider().frame(height:19)}
            Button {choosing=true} label:{
                HStack(spacing:5) {
                    Text("x²").font(.custom(Assets.latinPostScript,size:21))
                    if width>610 {Text("模板").font(.subheadline.weight(.medium))}
                }.fixedSize().padding(.horizontal,narrow ? 0:7).frame(minWidth:44,minHeight:44)
            }.accessibilityLabel("公式、化学和核衰变模板")
                .popover(isPresented:$choosing,arrowEdge:.top) {
                    FormulaOptions(paper:paper,model:model,kind:$template,variable:$variable,lengths:$lengths)
                        .frame(idealWidth:386,idealHeight:template == .compoundFraction || template == .stackedFraction ? 668:600).presentationCompactAdaptation(.popover)
                }
            Button {settings=true} label:{
                HStack(spacing:5) {
                    Image(systemName:"slider.horizontal.3").font(.system(size:18))
                    if width>680 {Text("方格").font(.subheadline.weight(.medium))}
                }.fixedSize().padding(.horizontal,narrow ? 0:7).frame(minWidth:44,minHeight:44)
            }.accessibilityLabel("方格和希腊字母设置")
                .popover(isPresented:$settings,arrowEdge:.top) {
                    GridOptions(model:model,paper:paper).frame(idealWidth:374,idealHeight:474)
                        .presentationCompactAdaptation(.popover)
                }
        }.frame(maxWidth:.infinity,minHeight:50).foregroundStyle(Color.pine)
            .background(Color.pine.opacity(0.025))
    }
}

struct GridOptions:View {
    @ObservedObject var model:BoardSession
    @ObservedObject var paper:Paper
    @Environment(\.dismiss) private var dismiss
    private var modeInfo:String {
        switch model.cellMode {
        case .auto:return "一格一个字，横写或竖写。斜排和越线的内容保留原笔迹。"
        case .physics:return "一格一个主符号。指数写右上，下标写右下，可以稍后补。"
        case .greek:return "优先识别希腊字母。关闭后恢复之前的勾选。"
        case .chinese:return "一格一个汉字。适合写“一、二、十”等容易看成运算符的字。"
        case .english:return "逐格写英文字母。当前英文使用 "+model.englishFace.title+"。"
        }
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:15) {
                HStack {
                    Text("方格与识别").font(.headline)
                    Spacer()
                    Button("完成"){dismiss()}.fontWeight(.semibold)
                }
                if paper.usesGrid || paper.hasLocalBands {
                    Toggle("优先识别希腊字母",isOn:Binding(get:{model.cellMode == .greek},set:{model.preferGreek($0)}))
                }
                if paper.hasLocalBands {
                    Toggle("显示局部公式格",isOn:Binding(get:{paper.gridVisible},set:{paper.configureGrid(visible:$0)}))
                    Text("只在放过模板的地方按格识别。隐藏小框后位置仍然保留，其他地方照常自由书写。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if paper.usesGrid {
                    HStack(spacing:14) {
                        ScriptSample()
                        Text(model.sketchOnly ? "关闭所有识别开关即可画图。重新打开后，图形仍是原笔迹。":modeInfo)
                            .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    }
                    Toggle("显示浅色格线",isOn:Binding(get:{paper.gridVisible},set:{paper.configureGrid(visible:$0)}))
                    if paper.gridVisible {
                        Toggle("中文田字格与英文辅助线",isOn:$model.guideLines)
                        Text("单独开中文或英文时显示。开公式时只显示角标小框。辅助线不会导出。")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Text("隐藏后仍按格识别。格线不会导出。").font(.footnote).foregroundStyle(.secondary)
                    }
                    Divider()
                    if paper.canChangeGrid {
                        HStack {
                            Text("方格大小")
                            Slider(value:Binding(get:{Double(paper.gridStep)},set:{paper.configureGrid(step:CGFloat($0))}),in:32...96,step:4)
                            Text("\(Int(paper.gridStep))").monospacedDigit().frame(width:30)
                        }
                    }
                }
                HStack(spacing:8){
                    Text("整页缩放")
                    Spacer()
                    Button {paper.zoom(by:0.8)}label:{Image(systemName:"minus").frame(width:44,height:44)}
                        .accessibilityLabel("缩小纸面")
                    Button("适合页面"){paper.fit()}.font(.subheadline)
                    Button {paper.zoom(by:1.25)}label:{Image(systemName:"plus").frame(width:44,height:44)}
                        .accessibilityLabel("放大纸面")
                }
                if !paper.canChangeGrid {
                    Text("双指可以一起缩放纸张和笔迹。新建空白页时可以重新选择格距。")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Toggle("按格识别",isOn:Binding(get:{paper.usesGrid},set:{paper.configureGrid(enabled:$0)}))
                    if !paper.usesGrid {
                        Text("适合在题纸上写多行推导。需要角标时，点「x² 模板」在局部放格。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }.padding(20).font(.body).foregroundStyle(Color.ink)
        }.tint(Color.pine)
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
            Text("v").font(.custom(Assets.latinPostScript,size:48)).position(x:29,y:37)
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

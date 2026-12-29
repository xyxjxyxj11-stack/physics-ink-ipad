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
                            if model.eraser {model.select(.writing)}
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

struct GridButton:View {
    @ObservedObject var model:BoardSession
    @ObservedObject var paper:Paper
    @State private var showing=false
    let title:Bool
    var body:some View {
        Button {showing.toggle()} label:{
            HStack(spacing:6) {
                Image(systemName:"square.grid.3x3").font(.system(size:19,weight:.medium))
                if title {
                    Text(paper.usesGrid ? model.cellMode.label:"纸张").font(.subheadline.weight(.medium))
                    Image(systemName:"chevron.down").font(.caption2.bold())
                }
            }
            .foregroundStyle(paper.usesGrid ? Color.pine:Color.ink)
            .padding(.horizontal,title ? 9:0).frame(minWidth:44,minHeight:44)
            .background(paper.usesGrid && title ? Color.pine.opacity(0.075):.clear,in:Capsule())
        }.accessibilityLabel("方格与识别").accessibilityValue(paper.usesGrid ? model.cellMode.label:"无格")
        .popover(isPresented:$showing,arrowEdge:.top) {
            GridOptions(model:model,paper:paper)
                .frame(idealWidth:374,idealHeight:495).presentationCompactAdaptation(.popover)
        }
    }
}

private struct GridOptions:View {
    @ObservedObject var model:BoardSession
    @ObservedObject var paper:Paper
    @Environment(\.dismiss) private var dismiss
    private var modeInfo:String {
        switch model.cellMode {
        case .auto:return "一格一个字，横写或竖写。斜排和越线的内容保留原笔迹。"
        case .physics:return "一格一个主符号。指数写右上，下标写右下，可以稍后补。"
        case .greek:return "优先识别希腊字母。写完后切回自动，避免把 v 当作 ν。"
        case .chinese:return "一格一个汉字。适合写“一、二、十”等容易看成运算符的字。"
        case .english:return "逐格写英文字母。英文采用 Baskerville Italic。"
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
                if paper.usesGrid {
                    Picker("识别偏好",selection:$model.cellMode) {
                        ForEach(CellMode.allCases){m in Text(m.label).tag(m)}
                    }.pickerStyle(.segmented)
                    HStack(spacing:14) {
                        ScriptSample()
                        Text(modeInfo).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    }
                    Toggle("显示浅色格线",isOn:Binding(get:{paper.gridVisible},set:{paper.configureGrid(visible:$0)}))
                    Text("隐藏后仍按格识别。格线不会导出。").font(.footnote).foregroundStyle(.secondary)
                    Divider()
                    if !paper.hasInk {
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
                if paper.hasInk {
                    Text("双指可以一起缩放纸张和笔迹。新建空白页时可以重新选择格距。")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Toggle("按格识别",isOn:Binding(get:{paper.usesGrid},set:{paper.configureGrid(enabled:$0)}))
                    if !paper.usesGrid {
                        Text("适合在题纸上书写分式和多行推导。只排水平和竖直的文字。")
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
            Text("v").font(.custom("Baskerville-Italic",size:51)).position(x:29,y:37)
            Text("2").font(.custom("Baskerville",size:22)).position(x:64,y:15)
            Text("0").font(.custom("Baskerville",size:22)).position(x:64,y:62)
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

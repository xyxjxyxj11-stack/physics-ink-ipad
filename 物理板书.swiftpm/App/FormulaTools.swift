import SwiftUI

extension FormulaBand.Kind {
    var title: String {
        switch self {
        case .math: return "普通公式"
        case .integral: return "积分"
        case .integralSign: return "积分号"
        case .differential: return "微分"
        case .partial: return "偏微分"
        case .chemistry: return "化学式"
        case .reaction: return "反应式"
        case .isotope: return "核素"
        case .decay: return "核衰变"
        case .fraction: return "分数"
        case .stackedFraction:return "两行分式"
        case .compoundFraction:return "复合分式"
        case .radical: return "根号"
        case .vector: return "向量"
        case .overline: return "上横线"
        case .derivative: return "一阶导"
        case .secondDerivative: return "二阶导"
        case .summation: return "求和"
        case .limit: return "极限"
        case .dot: return "单点"
        case .doubleDot: return "双点"
        case .condition: return "反应条件"
        }
    }
    var symbol: String {
        switch self {
        case .math: return "v₀²"
        case .integral, .integralSign: return "∫"
        case .differential: return "d"
        case .partial: return "∂"
        case .chemistry: return "H₂O"
        case .reaction: return "→"
        case .isotope: return "⁴₂He"
        case .decay: return "α"
        case .fraction,.stackedFraction,.compoundFraction: return "a⁄b"
        case .radical: return "√x"
        case .vector: return "v⃗"
        case .overline: return "x̅"
        case .derivative: return "dy⁄dx"
        case .secondDerivative: return "d²y⁄dx²"
        case .summation: return "∑"
        case .limit: return "lim"
        case .dot: return "ẋ"
        case .doubleDot: return "ẍ"
        case .condition: return "⟶"
        }
    }
    var guidance: String {
        switch self {
        case .math: return "左边写主符号，右上写指数，右下写下标。可以先写角标。"
        case .integral: return "第一格写 ∫，右上写上限，右下写下限。中间写被积式，末尾两格写微分。"
        case .integralSign: return "只放一个积分号，右上写上限，右下写下限。"
        case .differential, .partial: return "首格写微分符号，第二格写变量。选「自写」可写 y、u 等其他变量。"
        case .chemistry: return "每格写一个元素或系数。右下写原子数，右上写电荷，例 Ca²⁺。"
        case .reaction: return "中格写 →。系数和加号各占一格，元素右下写原子数，右上写电荷。"
        case .isotope: return "左上写质量数 A，左下写原子序数 Z。右格写元素或粒子，如 He。"
        case .decay: return "左上写质量数，左下写原子序数，右格写元素或粒子。第 3 格写 →，第 6 格写 +。"
        case .stackedFraction:return "上行写分子，下行写分母。每格右上写指数、右下写下标。分数线自动生成，不用画横线。"
        case .compoundFraction:return "杨氏模量从上到下写 F、A、ΔL、L₀。Δ、L 各占一格，0 写在末行 L 的右下角。"
        case .fraction: return "上半格写分子，下半格写分母。每个字母、数字或运算符占半格。两边都写好后，分数线随连续写入的格子延长。"
        case .radical: return "在根号下每格写一个符号，横线会随连续写入的内容延长。不必另画根号。"
        case .vector: return "在箭头下写一个变量，排版后保留向量箭头。"
        case .overline: return "每格写一个符号，连续写入的内容共用一条上横线。"
        case .derivative: return "上半格写函数，下半格写自变量。例如上写 y、下写 x，排成 dy/dx。"
        case .secondDerivative: return "上半格写函数，下半格写自变量。例如上写 y、下写 x，排成 d²y/dx²。"
        case .summation: return "中间写 ∑，上框写上限，下框写下限。下限可写 1 或 i=1。"
        case .limit: return "在 lim 下方左框写变量，右框写趋近值。例如左写 x、右写 0，表示 x 趋近 0。"
        case .dot: return "在提示点下写变量，排成带一点的时间导数。"
        case .doubleDot: return "在提示点下写变量，排成带两点的时间导数。"
        case .condition: return "下半格写反应箭头，上半格写条件，例如加热、Δ 或 Pt。"
        }
    }
    var hasVariable: Bool { self == .integral || self == .differential || self == .partial }
    var countLabel: String? {
        switch self {
        case .math, .chemistry, .fraction, .radical, .overline: return "格数"
        case .stackedFraction, .compoundFraction: return "每行格数"
        case .integral: return "被积式格数"
        case .reaction: return "箭头每侧格数"
        default: return nil
        }
    }
    func capacity(columns: Int) -> Int {
        switch self {
        case .integral: return columns - 3
        case .integralSign, .vector, .dot, .doubleDot, .derivative, .secondDerivative,
             .summation, .limit, .condition: return columns >= 1 ? 1 : 0
        case .reaction: return (columns - 1) / 2
        case .math, .chemistry, .fraction, .stackedFraction, .compoundFraction, .radical, .overline: return columns
        case .decay: return columns >= 8 ? 1 : 0
        default: return columns >= 2 ? 1 : 0
        }
    }
}

private enum FormulaCategory:String,CaseIterable {
    case common="常用",calculus="微积分",chemistry="化学与核"
    var choices:[FormulaBand.Kind] {
        switch self {
        case .common:return [.math,.fraction,.radical,.vector,.overline,.dot,.doubleDot]
        case .calculus:return [.integral,.differential,.partial,.summation,.derivative,.secondDerivative,.limit]
        case .chemistry:return [.chemistry,.reaction,.condition,.isotope,.decay]
        }
    }
}

struct FormulaOptions: View {
    @ObservedObject var paper: Paper
    @ObservedObject var model: BoardSession
    @Binding var kind: FormulaBand.Kind
    @Binding var variable: FormulaBand.Variable
    @Binding var lengths: [FormulaBand.Kind: Int]
    @Environment(\.dismiss) private var dismiss

    private var capacity: Int { kind.capacity(columns: paper.recognitionGrid.cols) }
    private var category:FormulaCategory {
        if kind == .integralSign {return .calculus}
        return FormulaCategory.allCases.first{$0.choices.contains(kind)} ?? .common
    }
    private var length: Int {
        let initial:Int
        switch kind {
        case .integral,.overline:initial=1
        case .fraction,.radical:initial=3
        case .stackedFraction,.compoundFraction:initial=2
        case .reaction:initial=5
        default:initial=4
        }
        return max(1, min(lengths[kind] ?? initial, capacity))
    }
    private var band: FormulaBand {
        FormulaBand(start: CellAddress(row: 0, col: 0), kind: kind, count: length, variable: variable)
    }
    private func start(_ intent: Paper.Placement) {
        if case .add = intent {model.prepareTemplate()} else {model.select(.writing)}
        paper.beginPlacement(intent)
        dismiss()
    }
    private var fraction:Bool {kind == .fraction || kind == .stackedFraction || kind == .compoundFraction}
    private func choice(_ item: FormulaBand.Kind) -> some View {
        let selected=item == .fraction ? fraction:kind==item
        return Button {
            if item == .fraction {if !fraction {kind = .stackedFraction}}
            else {kind = item}
        } label: {
            VStack(spacing: 1) {
                if item == .fraction {
                    VStack(spacing:0) {
                        Text("a")
                        Rectangle().frame(width:17,height:1)
                        Text("b")
                    }.font(.system(size:11,weight:.medium,design:.serif).italic()).frame(height:27)
                        .accessibilityHidden(true)
                } else {
                    Text(item.symbol).font(.system(size:23,design:.serif))
                        .lineLimit(1).minimumScaleFactor(0.6).frame(height:27)
                }
                Text(item.title).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(selected ? Color.white : Color.pine)
            .background(selected ? Color.pine : Color.pine.opacity(0.06), in: RoundedRectangle(cornerRadius: 11))
        }.buttonStyle(.plain).accessibilityLabel(item.title)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: fraction ? 10:14) {
                HStack {
                    Text("公式格").font(.headline)
                    Spacer()
                    Button("取消") { dismiss() }.frame(minHeight: 44)
                }
                Picker("公式类别",selection:Binding(get:{category},set:{ group in
                    if let first=group.choices.first {kind=first}
                })) {
                    ForEach(FormulaCategory.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:4),spacing:6) {
                    ForEach(category.choices,id:\.self) { item in choice(item) }
                }
                if fraction {
                    Picker("分式布局",selection:$kind) {
                        Text("紧凑").tag(FormulaBand.Kind.fraction)
                        Text("两行").tag(FormulaBand.Kind.stackedFraction)
                        Text("复合").tag(FormulaBand.Kind.compoundFraction)
                    }.pickerStyle(.segmented)
                }
                if kind.hasVariable {
                    let prefix = kind == .partial ? "∂" : "d"
                    Picker("变量", selection: $variable) {
                        Text(prefix + "x").tag(FormulaBand.Variable.x)
                        Text(prefix + "t").tag(FormulaBand.Variable.t)
                        Text(prefix + " 自写").tag(FormulaBand.Variable.custom)
                    }.pickerStyle(.segmented)
                }
                if let title = kind.countLabel, capacity > 0 {
                    HStack(spacing: 0) {
                        Text(title).font(.subheadline)
                        Spacer()
                        Button { lengths[kind] = length - 1 } label: {
                            Image(systemName: "minus").frame(width: 44, height: 44)
                        }.disabled(length <= 1).accessibilityLabel("减少一格")
                        Text("\(length)").font(.headline.monospacedDigit()).frame(minWidth: 29)
                        Button { lengths[kind] = length + 1 } label: {
                            Image(systemName: "plus").frame(width: 44, height: 44)
                        }.disabled(length >= capacity).accessibilityLabel("增加一格")
                    }
                }
                if band.rows>1 {
                    FractionDiagram(band:band).frame(height:band.rows==4 ? 116:82)
                } else {BandDiagram(band:band).frame(height:56)}
                Text(kind.guidance).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                if !paper.usesGrid {
                    Toggle("显示局部公式格",isOn:Binding(get:{paper.gridVisible},set:{paper.configureGrid(visible:$0)}))
                        .font(.subheadline)
                    Text(paper.gridVisible ? "点空白处放置，仅此段按格识别。其他位置照常自由书写。" :
                         "已隐藏模板线。模板内仍按格识别，其他位置照常自由书写。")
                        .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }
                if capacity < 1 || paper.recognitionGrid.rows<band.rows {
                    Text("本页剩余格数不够，请缩短公式格或调小格距。").font(.footnote).foregroundStyle(.secondary)
                } else {
                    Button { start(.add(band)) } label: {
                        Text("选起点放置  ·  \(band.dimensions)").font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.borderedProminent)
                }
                if paper.bands.contains(where: { !$0.isRetainedSign }) {
                    Button("移除一段空公式格") { start(.remove) }.frame(maxWidth: .infinity, minHeight: 44)
                }
                if paper.usesGrid {
                    Text("从左上角放置。浅色符号是书写提示，写了才排版。其他位置照常写。")
                        .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }.padding(.horizontal, 18).padding(.vertical, 12)
        }.tint(.pine)
    }
}

/// A preview of the actual paper geometry, independent of drawing or OCR.
private struct BandDiagram: View {
    let band: FormulaBand

    var body: some View {
        GeometryReader { view in
            let roles = band.roles
            let step = min(view.size.height - 2, (view.size.width - 2) / CGFloat(max(1, roles.count)))
            HStack(spacing: 0) {
                ForEach(roles.indices, id: \.self) { n in
                    let role = roles[n]
                    ZStack(alignment: .topLeading) {
                        Color.pine.opacity(0.045)
                        Path { path in
                            for line in role.guideLines {
                                guard let start=line.first else {continue}
                                path.move(to:CGPoint(x:step*start.x,y:step*start.y))
                                for point in line.dropFirst() {path.addLine(to:CGPoint(x:step*point.x,y:step*point.y))}
                            }
                        }.stroke(Color.pine.opacity(0.72),lineWidth:1.1)
                        if let label=role.accent {
                            Text(label.text).font(.system(size:step*label.frame.height*0.86,design:.serif))
                                .foregroundStyle(Color.pine)
                                .frame(width:step*label.frame.width,height:step*label.frame.height)
                                .offset(x:step*label.frame.minX,y:step*label.frame.minY)
                        }
                        ForEach(role.slots, id: \.self) { slot in
                            let box = role.unit(slot)
                            ZStack {
                                if slot.isScript || role == .limit {
                                    Rectangle().fill(.white).overlay(Rectangle().stroke(Color.pine.opacity(0.42), lineWidth: 0.7))
                                }
                                if let value = role.hint(slot) {
                                    Text(value).font(.system(size:step * box.height * 0.82,design:.serif))
                                        .lineLimit(1).minimumScaleFactor(0.42)
                                        .foregroundStyle(Color.pine)
                                }
                            }.frame(width: step * box.width, height: step * box.height)
                                .offset(x: step * box.minX, y: step * box.minY)
                        }
                    }.frame(width: step, height: step)
                        .overlay(Rectangle().strokeBorder(Color.pine.opacity(0.32), lineWidth: 0.6))
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.accessibilityHidden(true)
    }
}

/// A small worked layout in the picker only. Nothing here is saved or read
/// as ink. Every corner uses exactly the same geometry as the paper.
private struct FractionDiagram: View {
    let band:FormulaBand
    var body:some View {
        Canvas {context,size in
            let rows=band.rows,cols=band.roles.count
            let d=min((size.width-2)/CGFloat(max(1,cols)),(size.height-2)/CGFloat(rows))
            let width=CGFloat(cols)*d
            context.translateBy(x:(size.width-width)/2,y:1)
            let scale=CGAffineTransform(scaleX:d,y:d)
            let samples=rows==2 ? (cols>1 ? [["m","v"],["r"]]:[["v"],["r"]]) :
                (cols>1 ? [["F"],["A"],["Δ","L"],["L"]]:[["F"],["A"],["x"],["L"]])
            for y in 0..<rows {
                for x in 0..<cols {
                    let cell=CGRect(x:x,y:y,width:1,height:1).applying(scale)
                    context.fill(Path(cell),with:.color(Color.pine.opacity(0.045)))
                    context.stroke(Path(cell),with:.color(Color.pine.opacity(0.27)),lineWidth:0.65)
                    for slot in FormulaRole.math.slots {
                        let box=FormulaRole.math.unit(slot).applying(scale).offsetBy(dx:cell.minX,dy:cell.minY)
                        if slot.isScript {
                            context.fill(Path(box),with:.color(.white))
                            context.stroke(Path(box),with:.color(Color.pine.opacity(0.44)),lineWidth:0.7)
                        }
                        guard x<samples[y].count else {continue}
                        let base=samples[y][x]
                        let glyph=slot == .base ? base:slot == .upper && base=="v" ? "2":slot == .lower && y==3 ? "0":""
                        guard !glyph.isEmpty else {continue}
                        let text=Text(glyph).font(.system(size:box.height*0.94,design:.serif)).foregroundColor(.pine)
                        context.draw(text,at:CGPoint(x:box.midX,y:box.midY))
                    }
                }
            }
            for n in band.separators {
                let inset=d*band.inset(at:n)
                var line=Path()
                line.move(to:CGPoint(x:inset,y:CGFloat(n)*d))
                line.addLine(to:CGPoint(x:width-inset,y:CGFloat(n)*d))
                context.stroke(line,with:.color(.pine),lineWidth:rows==4 && n==2 ? 2.2:1.15)
            }
        }.accessibilityHidden(true)
    }
}

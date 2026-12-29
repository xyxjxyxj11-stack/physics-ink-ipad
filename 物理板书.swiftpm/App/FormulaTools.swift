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
        }
    }
    var hasVariable: Bool { self == .integral || self == .differential || self == .partial }
    var countLabel: String? {
        switch self {
        case .math, .chemistry: return "格数"
        case .integral: return "被积式格数"
        case .reaction: return "箭头每侧格数"
        default: return nil
        }
    }
    func capacity(columns: Int) -> Int {
        switch self {
        case .integral: return columns - 3
        case .integralSign: return columns >= 1 ? 1 : 0
        case .reaction: return (columns - 1) / 2
        case .math, .chemistry: return columns
        case .decay: return columns >= 8 ? 1 : 0
        default: return columns >= 2 ? 1 : 0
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
    private var length: Int {
        let initial = kind == .integral ? 1 : kind == .reaction ? 5 : 4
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
    private func choice(_ item: FormulaBand.Kind) -> some View {
        Button {
            kind = item
        } label: {
            VStack(spacing: 1) {
                Text(item.symbol).font(.system(size:23,design:.serif)).frame(height: 26)
                Text(item.title).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(kind == item ? Color.white : Color.pine)
            .background(kind == item ? Color.pine : Color.pine.opacity(0.06), in: RoundedRectangle(cornerRadius: 11))
        }.buttonStyle(.plain).accessibilityLabel(item.title)
            .accessibilityAddTraits(kind == item ? .isSelected : [])
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("公式格").font(.headline)
                    Spacer()
                    Button("取消") { dismiss() }.frame(minHeight: 44)
                }
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        choice(.math); choice(.integral); choice(.differential); choice(.partial)
                    }
                    HStack(spacing: 6) {
                        choice(.chemistry); choice(.reaction); choice(.isotope); choice(.decay)
                    }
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
                BandDiagram(band: band).frame(height: 56)
                Text(kind.guidance).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                if !paper.usesGrid && paper.hasInk {
                    Text("这页已按无格方式书写。请在新空白页使用公式格。").font(.footnote).foregroundStyle(.secondary)
                } else if capacity < 1 {
                    Text("本页宽度不够，请缩小空白页的格距。").font(.footnote).foregroundStyle(.secondary)
                } else {
                    Button { start(.add(band)) } label: {
                        Text("选起点放置  ·  \(band.roles.count) 格").font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.borderedProminent)
                }
                if paper.bands.contains(where: { !$0.isRetainedSign }) {
                    Button("移除一段空公式格") { start(.remove) }.frame(maxWidth: .infinity, minHeight: 44)
                }
                Text("沿一行向右放置。浅色符号是书写提示，写了才排版。其他位置照常写。")
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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
                        ForEach(role.slots, id: \.self) { slot in
                            let box = role.unit(slot)
                            ZStack {
                                if slot.isScript {
                                    Rectangle().fill(.white).overlay(Rectangle().stroke(Color.pine.opacity(0.42), lineWidth: 0.7))
                                }
                                if let value = role.hint(slot) {
                                    Text(value).font(.system(size:step * box.height * 0.82,design:.serif))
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

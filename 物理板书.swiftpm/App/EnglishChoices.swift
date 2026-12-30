import SwiftUI

struct EnglishSample: View {
    let face: NoteFace
    @ScaledMetric private var size: CGFloat
    init(_ face: NoteFace, size: CGFloat) {
        self.face = face
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }
    var body: some View {
        Text("Initial velocity").font(face.sample(at: size).map { Font($0) } ?? .body)
    }
}

struct EnglishChoices: View {
    @ObservedObject var model: BoardSession
    @State private var group: Int
    @Environment(\.dynamicTypeSize) private var textSize
    private static let groupSize = 4
    private static func groupIndex(_ face: NoteFace) -> Int {
        (NoteFace.all.firstIndex(of: face) ?? 0) / groupSize
    }
    init(model: BoardSession) {
        self.model = model
        _group = State(initialValue: Self.groupIndex(model.englishFace))
    }
    private var pickers: some View {
        Group {
            if model.paper.usesGrid {
                Picker("英文排版", selection: Binding(get: { model.naturalEnglish }, set: { model.setNaturalEnglish($0) })) {
                    Text("一格一字").tag(false)
                    Text("自然词距").tag(true)
                }
            }
            Picker("字形", selection: $group) {
                ForEach(NoteFace.groups.indices, id: \.self) { index in
                    Text(NoteFace.groups[index]).tag(index)
                }
            }
        }
    }
    private var spacingNote: some View {
        Text(model.paper.usesGrid ? "空一格分词。增删字母会重排整个单词。要固定每个字母的位置，请选「一格一字」。":"照常写英文。换字体会保留原笔迹的位置和大小。")
            .font(.footnote).foregroundStyle(Color.ink.opacity(0.75))
            .fixedSize(horizontal: false, vertical: true)
    }
    var body: some View {
        let personal = model.renderer.usingPersonalEnglish ? model.renderer.activeEnglishFace : nil
        VStack(spacing: 0) {
            if textSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) {
                    pickers.pickerStyle(.menu).frame(minHeight: 44)
                }.padding(.horizontal, 18)
            } else {
                VStack(spacing: 10) { pickers.pickerStyle(.segmented) }
                    .padding(.horizontal, 18).padding(.vertical, 12)
            }
            if model.naturalEnglish && !textSize.isAccessibilitySize {
                spacingNote.padding(.horizontal, 18).padding(.bottom, 10).frame(maxWidth: 640, alignment: .leading)
            }
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if model.naturalEnglish && textSize.isAccessibilitySize {
                            spacingNote.id("natural-spacing")
                        }
                        ForEach(Array(NoteFace.all.dropFirst(Self.groupSize * group).prefix(Self.groupSize))) { face in
                            row(face).id(face.id)
                        }
                        PersonalFontChoices(model: model, faces: model.renderer.englishFaces, selected: personal)
                        if !model.naturalEnglish {
                            Text(model.paper.usesGrid ? "一格一个字母，原位对齐。自然词距适合连笔花体。":"英文按原笔迹大小排版。更换英文字体不会改动中文。")
                                .font(.footnote).foregroundStyle(Color.ink.opacity(0.75))
                                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                        }
                    }.padding(.horizontal, 18).padding(.bottom, 20)
                        .frame(maxWidth: 640, alignment: .leading).frame(maxWidth: .infinity)
                }
                .onAppear {
                    if !model.naturalEnglish || !textSize.isAccessibilitySize {
                        scroll.scrollTo(personal?.id ?? model.englishFace.id)
                    }
                }
                .onChange(of: model.naturalEnglish) { _, enabled in
                    if enabled && textSize.isAccessibilitySize { scroll.scrollTo("natural-spacing", anchor: .top) }
                }
                // A recent choice can come from another group while this list
                // stays mounted underneath the popover.
                .onChange(of: model.englishFace) { _, face in
                    let next = Self.groupIndex(face)
                    if next == group { scroll.scrollTo(face.id) }
                    else { group = next }
                }
                .onChange(of: group) { _, index in
                    if index == Self.groupIndex(model.englishFace) && personal == nil {
                        scroll.scrollTo(model.englishFace.id)
                    } else if let first = NoteFace.all.dropFirst(index * Self.groupSize).first {
                        scroll.scrollTo(first.id, anchor: .top)
                    }
                }
            }
        }.background(Color.mist)
            .navigationTitle("英文字体").navigationBarTitleDisplayMode(.inline)
    }
    private func row(_ face: NoteFace) -> some View {
        let selected = !model.renderer.usingPersonalEnglish && face == model.englishFace
        return Button { model.chooseEnglish(face) } label: {
            VStack(alignment: .leading, spacing: 6) {
                FaceChoiceTitle(code: face.code, title: face.title, hint: face.hint, selected: selected)
                EnglishSample(face, size: group == 2 ? 34 : 29)
                    .lineLimit(1).minimumScaleFactor(0.38).frame(minHeight: 42, alignment: .leading)
            }.foregroundStyle(Color.ink).padding(.horizontal, 16).padding(.vertical, 13)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(selected ? Color.pine.opacity(0.048) : .white, in: RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(
                    selected ? Color.pine : Color.ink.opacity(0.09), lineWidth: selected ? 1.6 : 0.6))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(face.code + "，" + face.title + "，" + face.hint)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

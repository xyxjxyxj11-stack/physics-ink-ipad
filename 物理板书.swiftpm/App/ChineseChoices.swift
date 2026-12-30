import SwiftUI

/// Both languages use the same tap target and selected state. Give the hint
/// a second line before forcing a long family name into an ellipsis.
struct FaceChoiceTitle: View {
    var code: String? = nil
    let title: String
    let hint: String
    let selected: Bool

    private var name: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let code {
                Text(code).font(.caption.monospaced().bold()).foregroundStyle(Color.pine)
            }
            Text(title).font(.subheadline.weight(.medium))
        }
    }
    private var detail: some View {
        Text(hint).font(.caption).foregroundStyle(Color.ink.opacity(0.75))
    }
    var body: some View {
        HStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { name; detail }.fixedSize()
                VStack(alignment: .leading, spacing: 3) { name; detail }
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if selected {
                Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(Color.pine)
            }
        }
    }
}

struct PersonalFontChoices: View {
    @ObservedObject var model: BoardSession
    let faces: [UserFace]
    let selected: UserFace?
    @State private var removing: UserFace?

    var body: some View {
        if !faces.isEmpty {
            Text("个人字体").font(.subheadline.weight(.medium)).foregroundStyle(Color.ink)
                .padding(.top, 8).accessibilityAddTraits(.isHeader)
            ForEach(faces) { face in
                let active = face == selected
                HStack(spacing: 4) {
                    Button { model.usePersonalFace(face) } label: {
                        HStack {
                            Text(face.title).multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            if active { Image(systemName: "checkmark.circle.fill") }
                        }.padding(.vertical, 6).frame(minHeight: 52).contentShape(Rectangle())
                    }.accessibilityLabel(face.title).accessibilityAddTraits(active ? .isSelected : [])
                    Button { removing = face } label: {
                        Image(systemName: "trash").frame(width: 44, height: 44)
                            .foregroundStyle(Color.ink.opacity(0.75)).contentShape(Rectangle())
                    }.accessibilityLabel("移除" + face.title)
                }.buttonStyle(.plain).foregroundStyle(Color.pine).padding(.leading, 16).padding(.trailing, 6)
                    .background(.white, in: RoundedRectangle(cornerRadius: 15))
                    .id(face.id)
            }
            .alert(item: $removing) { face in
                Alert(title: Text("移除「\(face.title)」的本机副本？"),
                      message: Text(face == selected
                          ? "原文件和笔迹都会保留。将改用「" + (face.english == true ? model.englishFace.title : HanFace.standard.title) + "」。"
                          : "原文件、笔迹和当前字体都会保留。"),
                      primaryButton: .destructive(Text("移除")) { model.removePersonalFont(face) },
                      secondaryButton: .cancel(Text("取消")))
            }
        }
    }
}

struct ChineseChoices: View {
    @ObservedObject var model: BoardSession
    // Seven small bundled samples, shared across tab switches. Keep full
    // Chinese fonts out of the picker and let the renderer load the chosen one.
    private static let samples = HanFace.all.reduce(into: [String: UIImage]()) { images, face in
        images[face.code] = UIImage(contentsOfFile: face.sample.path)
    }
    var body: some View {
        let personal = model.renderer.usingPersonal ? model.renderer.activeFace : nil
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(HanFace.all) { face in
                        let selected = model.renderer.chinese == face
                        Button { model.chooseChinese(face) } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                FaceChoiceTitle(title: face.title, hint: face.hint, selected: selected)
                                Group {
                                    if let image = Self.samples[face.code] {
                                        Image(uiImage: image).renderingMode(.template)
                                            .resizable().scaledToFit().accessibilityHidden(true)
                                    } else {
                                        Text("初速度与动量守恒").font(.title2).lineLimit(1).minimumScaleFactor(0.5)
                                    }
                                }.frame(maxWidth: 268, maxHeight: 42, alignment: .leading).frame(height: 42)
                            }.foregroundStyle(Color.ink).padding(.horizontal, 16).padding(.vertical, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(selected ? Color.pine.opacity(0.048) : .white, in: RoundedRectangle(cornerRadius: 15))
                                .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(
                                    selected ? Color.pine : Color.ink.opacity(0.09), lineWidth: selected ? 1.6 : 0.6))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(face.title + "，" + face.hint)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .id(face.id)
                    }
                    PersonalFontChoices(model: model, faces: model.renderer.chineseFaces, selected: personal)
                    Text("切换中文字体会更新已排版的中文，原笔迹和公式保持不变。")
                        .font(.footnote).foregroundStyle(Color.ink.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                }.padding(18).frame(maxWidth: 640, alignment: .leading).frame(maxWidth: .infinity)
            }.onAppear {
                if let id = personal?.id ?? model.renderer.chinese?.id { scroll.scrollTo(id) }
            }
        }.background(Color.mist)
            .navigationTitle("中文字体").navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.mist, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }
}

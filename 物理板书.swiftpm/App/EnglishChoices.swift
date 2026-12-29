import SwiftUI

struct EnglishSample:View {
    let face:NoteFace
    @ScaledMetric private var size:CGFloat
    init(_ face:NoteFace,size:CGFloat) {
        self.face=face
        _size=ScaledMetric(wrappedValue:size,relativeTo:.body)
    }
    var body:some View {
        Text("Initial velocity").font(face.sample(at:size).map {Font($0)} ?? .body)
    }
}

struct EnglishChoices: View {
    @ObservedObject var model: BoardSession
    @State private var group=0
    @State private var ready=false

    var body: some View {
        VStack(spacing:0) {
            Picker("英文排版",selection:Binding(get:{model.naturalEnglish},set:{model.setNaturalEnglish($0)})) {
                Text("一格一字").tag(false)
                Text("自然词距").tag(true)
            }.pickerStyle(.segmented).padding(.horizontal,18).padding(.top,12)
            Picker("字形", selection:$group) {
                ForEach(NoteFace.groups.indices,id:\.self) { index in
                    Text(NoteFace.groups[index]).tag(index)
                }
            }.pickerStyle(.segmented).padding(.horizontal,18).padding(.vertical,12)
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    if ready {
                        ForEach(Array(NoteFace.all.dropFirst(4*group).prefix(4))) { face in
                            row(face)
                        }
                    }
                    Text(model.naturalEnglish ? "同一行相邻的同色字母按单词排版。空一格分词，仍可点选每个字母。":"一格一个字母，原位对齐。自然词距适合连笔花体。")
                        .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        .padding(.top,6)
                }.padding(.horizontal,18).padding(.bottom,20)
                    .frame(maxWidth:640,alignment:.leading).frame(maxWidth:.infinity)
            }
        }.background(Color.mist)
        .navigationTitle("英文字体").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            group=(NoteFace.all.firstIndex(of:model.englishFace) ?? 0)/4
            ready=true
        }
    }
    private func row(_ face:NoteFace)->some View {
        let selected=face==model.englishFace
        return Button {model.chooseEnglish(face)} label:{
            VStack(alignment:.leading,spacing:6) {
                HStack(spacing:7) {
                    Text(face.code).font(.caption.monospaced().bold()).foregroundStyle(Color.pine)
                    Text(face.title).font(.subheadline.weight(.medium)).foregroundStyle(Color.ink)
                        .lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength:3)
                    if selected {
                        Image(systemName:"checkmark.circle.fill").font(.system(size:20)).foregroundStyle(Color.pine)
                    } else {
                        Text(face.hint).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                EnglishSample(face,size:group==2 ? 34:29)
                    .lineLimit(1).minimumScaleFactor(0.72).foregroundStyle(Color.ink)
                    .frame(minHeight:42,alignment:.leading)
            }.padding(.horizontal,16).padding(.vertical,13).frame(maxWidth:.infinity,alignment:.leading)
                .background(selected ? Color.pine.opacity(0.048):Color.white,in:RoundedRectangle(cornerRadius:15))
                .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(
                    selected ? Color.pine:Color.ink.opacity(0.09),lineWidth:selected ? 1.6:0.6))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(face.title+"，"+face.hint)
            .accessibilityAddTraits(selected ? .isSelected:[])
    }
}

import SwiftUI

struct ChineseChoices: View {
    @ObservedObject var model: BoardSession
    @State private var ready=false
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:10){
                if ready {
                    ForEach(HanFace.all) {face in
                        let selected=model.renderer.chinese==face
                        Button {model.chooseChinese(face)} label:{
                            VStack(alignment:.leading,spacing:7){
                                HStack {
                                    Text(face.title).font(.subheadline.weight(.medium))
                                    Text(face.hint).font(.caption).foregroundStyle(.secondary)
                                    Spacer(minLength:0)
                                    if selected {
                                        Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.pine).font(.system(size:20))
                                    }
                                }
                                Text("初速度与动量守恒").font(.custom(face.id,size:32))
                                    .lineLimit(1).minimumScaleFactor(0.72)
                                    .frame(minHeight:42)
                            }.foregroundStyle(Color.ink).padding(.horizontal,16).padding(.vertical,12)
                                .frame(maxWidth:.infinity,alignment:.leading)
                                .background(selected ? Color.pine.opacity(0.048):.white,in:RoundedRectangle(cornerRadius:15))
                                .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(
                                    selected ? Color.pine:Color.ink.opacity(0.09),lineWidth:selected ? 1.6:0.6))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(face.title+"，"+face.hint)
                            .accessibilityAddTraits(selected ? .isSelected:[])
                    }
                }
                if let name=model.renderer.personalName {
                    Button {model.chooseChinese(nil)} label:{
                        HStack {
                            Label(name,systemImage:"textformat").lineLimit(1)
                            Spacer()
                            if model.renderer.usingPersonal {Image(systemName:"checkmark.circle.fill")}
                        }.padding(14).frame(minHeight:52)
                            .background(.white,in:RoundedRectangle(cornerRadius:15))
                    }.foregroundStyle(Color.pine)
                }
                Text("四款内置字体都可免费离线使用。切换只改变中文外观，原笔迹和公式不动。")
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true).padding(.top,8)
            }.padding(18).frame(maxWidth:640,alignment:.leading).frame(maxWidth:.infinity)
        }.background(Color.mist)
            .navigationTitle("中文字体").navigationBarTitleDisplayMode(.inline)
            .onAppear {HanFace.preparePreviews();ready=true}
    }
}

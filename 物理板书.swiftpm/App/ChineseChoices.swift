import SwiftUI

struct ChineseChoices: View {
    @ObservedObject var model: BoardSession
    @State private var samples=[String:UIImage]()
    @State private var removing: UserFace?
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:10){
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
                            Group {
                                if let image=samples[face.code] {
                                    Image(uiImage:image).renderingMode(.template)
                                        .resizable().scaledToFit().accessibilityHidden(true)
                                } else {
                                    Text("初速度与动量守恒").font(.title2)
                                }
                            }.frame(maxWidth:268,maxHeight:42,alignment:.leading).frame(height:42)
                        }.foregroundStyle(Color.ink).padding(.horizontal,16).padding(.vertical,12)
                            .frame(maxWidth:.infinity,alignment:.leading)
                            .background(selected ? Color.pine.opacity(0.048):.white,in:RoundedRectangle(cornerRadius:15))
                            .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(
                                selected ? Color.pine:Color.ink.opacity(0.09),lineWidth:selected ? 1.6:0.6))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(face.title+"，"+face.hint)
                        .accessibilityAddTraits(selected ? .isSelected:[])
                }
                if model.renderer.hasPersonalFont {
                    Text("个人字体").font(.subheadline.weight(.medium)).padding(.top,8)
                    ForEach(model.renderer.myFaces) {face in
                        let selected=model.renderer.usingPersonal && face==model.renderer.activeFace
                        HStack(spacing:4) {
                            Button {model.usePersonalFace(face)} label:{
                                HStack {
                                    Label(face.title,systemImage:"textformat").lineLimit(2)
                                    Spacer()
                                    if selected {Image(systemName:"checkmark.circle.fill")}
                                }.frame(minHeight:52).contentShape(Rectangle())
                            }.accessibilityAddTraits(selected ? .isSelected:[])
                            Button {removing=face} label:{
                                Image(systemName:"trash").frame(width:44,height:44).foregroundStyle(.secondary)
                            }.accessibilityLabel("移除"+face.title)
                        }.foregroundStyle(Color.pine).padding(.horizontal,14)
                            .background(.white,in:RoundedRectangle(cornerRadius:15))
                    }
                }
                Text("内置字体都可免费离线使用。切换只改变中文外观，原笔迹和公式不动。")
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true).padding(.top,8)
            }.padding(18).frame(maxWidth:640,alignment:.leading).frame(maxWidth:.infinity)
        }.background(Color.mist)
            .navigationTitle("中文字体").navigationBarTitleDisplayMode(.inline)
            .onAppear {
                guard samples.isEmpty else {return}
                var loaded=[String:UIImage]()
                for face in HanFace.all {loaded[face.code]=UIImage(contentsOfFile:face.sample.path)}
                samples=loaded
            }
            .alert(item:$removing){face in
                Alert(title:Text("移除「\(face.title)」的本机副本？"),
                      message:Text("保留原文件和所有笔迹。如果正在使用这款字体，将恢复志莽行。"),
                      primaryButton:.destructive(Text("移除")){model.removePersonalFont(face)},
                      secondaryButton:.cancel(Text("取消")))
            }
    }
}

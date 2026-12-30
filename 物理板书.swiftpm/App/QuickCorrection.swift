import SwiftUI

/// Local to the paper viewport. All buttons stay reachable next to an edge,
/// even when a PDF sidebar or narrow split reduces the available width.
struct QuickCorrection:View {
    @ObservedObject var model:BoardSession
    let chosen:Fragment
    let advanced:(Fragment)->Void
    @State private var projected:CGRect?

    private func apply(_ value:Fragment) {
        model.quickEdit=nil
        model.correct(value)
    }
    var body:some View {
        GeometryReader { bounds in
            let choices=QuickChoice.suggestions(for:chosen,among:model.page.parts,grid:model.paper.recognitionGrid)
            let anchor=projected ?? model.paper.editorAnchor(for:model.visualFrame(chosen))
            let proposed=CGFloat(choices.count*46+112)
            let width=min(max(1,bounds.size.width-14),proposed)
            let x=min(bounds.size.width-7-width/2,max(7+width/2,anchor.midX))
            let y=anchor.minY>=75 ? anchor.minY-41:anchor.maxY+41
            ZStack(alignment:.topLeading){
                RoundedRectangle(cornerRadius:5)
                    .strokeBorder(Color.pine.opacity(0.48),lineWidth:1)
                    .background(Color.pine.opacity(0.052),in:RoundedRectangle(cornerRadius:5))
                    .frame(width:max(8,anchor.width+6),height:max(8,anchor.height+6))
                    .position(x:anchor.midX,y:anchor.midY)
                    .allowsHitTesting(false)
                HStack(spacing:0){
                    if !choices.isEmpty {
                        ScrollView(.horizontal,showsIndicators:false) {
                            HStack(spacing:2){
                                ForEach(choices) { option in
                                    let same=option.fragment.value==chosen.value && option.fragment.cell==chosen.cell
                                    Button {apply(option.fragment)} label:{
                                        Text(option.label)
                                            .font(option.label.hasHan ? .subheadline:.system(size:23,design:.serif))
                                            .frame(width:44,height:44)
                                            .foregroundStyle(same ? .white:Color.ink)
                                            .background(same ? Color.pine:.clear,in:RoundedRectangle(cornerRadius:10))
                                    }.accessibilityLabel(option.spoken)
                                        .accessibilityAddTraits(same ? .isSelected:[])
                                }
                            }
                        }.frame(maxWidth:.infinity)
                        Divider().frame(height:24)
                    }
                    Button {
                        var v=chosen
                        v.kind = .ink; v.note=""
                        apply(v)
                    } label:{Text("原稿").font(.subheadline).frame(width:52,height:44)}
                    .accessibilityLabel("保留原笔迹")
                    Button {
                        model.quickEdit=nil
                        advanced(chosen)
                    } label:{Image(systemName:"ellipsis.circle").font(.system(size:21)).frame(width:44,height:44)}
                        .accessibilityLabel("完整校对")
                }.buttonStyle(.plain).foregroundStyle(Color.pine)
                    .padding(6).frame(width:width,height:56)
                    .background(.white,in:RoundedRectangle(cornerRadius:15))
                    .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(Color.ink.opacity(0.12),lineWidth:0.6))
                    .shadow(color:Color.ink.opacity(0.14),radius:12,x:0,y:4)
                    .position(x:x,y:max(32,min(bounds.size.height-32,y)))
            }
            .task(id:bounds.size) {
                // UIKit fits the scroll view after SwiftUI proposes the new
                // split width. Reproject after that layout pass.
                await Task.yield()
                guard !Task.isCancelled else {return}
                projected=model.paper.editorAnchor(for:model.visualFrame(chosen))
            }
        }.accessibilityAction(.escape){model.quickEdit=nil}
    }
}

struct RecentTypefaces:View {
    @ObservedObject var model:BoardSession
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack {
            VStack(spacing:0){
                ForEach(model.recentEnglish) { face in
                    Button {model.chooseEnglish(face);dismiss()} label:{
                        HStack(spacing:11){
                            Text(face.code).font(.caption.monospaced().bold()).foregroundStyle(Color.pine)
                            VStack(alignment:.leading,spacing:3) {
                                Text(face.title).font(.caption).foregroundStyle(.secondary)
                                EnglishSample(face,size:25)
                                    .lineLimit(1).minimumScaleFactor(0.68)
                            }
                            Spacer(minLength:1)
                            if model.englishFace==face {Image(systemName:"checkmark").foregroundStyle(Color.pine)}
                        }.frame(maxWidth:.infinity,minHeight:70,alignment:.leading)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(face.title)
                    Divider()
                }
                NavigationLink {EnglishChoices(model:model)} label:{
                    HStack {
                        Text("全部英文字体").font(.subheadline)
                        Spacer()
                        Image(systemName:"chevron.right").font(.footnote)
                    }.frame(minHeight:48).contentShape(Rectangle())
                }
                Spacer(minLength:0)
            }.padding(.horizontal,18).foregroundStyle(Color.ink)
                .navigationTitle("最近使用").navigationBarTitleDisplayMode(.inline)
        }.tint(Color.pine).presentationCompactAdaptation(.popover)
            .frame(idealWidth:360,idealHeight:634)
    }
}

enum TypefaceTab:String,Identifiable,CaseIterable {
    case chinese="中文字体", english="英文字体"
    var id:String {rawValue}
}

/// Keep the language name visible even when the face name is too long to fit.
struct TypefaceButtons:View {
    @ObservedObject var model:BoardSession
    let width:CGFloat
    @Binding var selection:TypefaceTab?
    private func choice(_ tab:TypefaceTab,face:String)->some View {
        Button {selection=tab} label:{
            HStack(spacing:4) {
                Text(width>=540 ? tab.rawValue:"字体").font(.subheadline.weight(.semibold)).fixedSize()
                if width>1080 {
                    Text(face).lineLimit(1).font(.footnote).truncationMode(.middle)
                }
                Image(systemName:"chevron.up").font(.caption2)
            }.padding(.horizontal,width>=540 ? 6:1)
                .frame(minWidth:44,maxWidth:width>1080 ? (tab == .chinese ? 177:275):nil,minHeight:44)
                .contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(Color.pine)
            .accessibilityLabel(width>=540 ? tab.rawValue:"中英文字体")
            .accessibilityValue(width>=540 ? face:model.fontLabel+"、"+model.englishFace.title)
    }
    var body:some View {
        HStack(spacing:2) {
            choice(.chinese,face:model.fontLabel)
            if width>=540 {
                Divider().frame(height:16)
                choice(.english,face:model.englishFace.title)
            }
        }
    }
}

struct TypefaceSheet:View {
    @ObservedObject var model:BoardSession
    @State var tab:TypefaceTab
    @State private var recent=false
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack {
            VStack(spacing:0) {
                Picker("字体",selection:$tab){
                    ForEach(TypefaceTab.allCases){lang in Text(lang.rawValue).tag(lang)}
                }.pickerStyle(.segmented).padding(.horizontal,18).padding(.vertical,8)
                switch tab {
                case .chinese: ChineseChoices(model:model)
                case .english: EnglishChoices(model:model)
                }
            }
            .navigationTitle("字体").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if tab == .english {
                    ToolbarItem(placement:.topBarLeading){
                        Button("最近使用"){recent=true}
                            .popover(isPresented:$recent){RecentTypefaces(model:model)}
                    }
                }
                ToolbarItem(placement:.topBarTrailing){Button("完成"){dismiss()}.fontWeight(.medium).foregroundStyle(Color.pine)}
            }
        }.tint(Color.pine)
    }
}

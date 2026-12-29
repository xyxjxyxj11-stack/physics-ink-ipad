import Foundation
import CoreText

/// Only reviewed files from the application bundle may enter the English
/// picker. The stored preference is the PostScript name, never a font file.
struct NoteFace: Identifiable, Hashable, Sendable {
    let code:String
    let id:String
    let title:String
    let hint:String
    static let all:[Self] = [
        Self(code:"A",id:"LibreBaskerville-Italic",title:"Libre Baskerville Italic",hint:"古典斜体"),
        Self(code:"B",id:"EBGaramond-Italic",title:"EB Garamond Italic",hint:"书卷斜体"),
        Self(code:"C",id:"CormorantGaramond-LightItalic",title:"Cormorant Garamond Italic",hint:"细长斜体"),
        Self(code:"D",id:"PlayfairDisplay-Italic",title:"Playfair Display Italic",hint:"高对比斜体"),
        Self(code:"E",id:"LibreBaskerville-Regular",title:"Libre Baskerville",hint:"古典正体"),
        Self(code:"F",id:"Lora-Regular",title:"Lora",hint:"柔和衬线"),
        Self(code:"G",id:"AtkinsonHyperlegible-Regular",title:"Atkinson Hyperlegible",hint:"易辨字形"),
        Self(code:"H",id:"IBMPlexMono-Regular",title:"IBM Plex Mono",hint:"等宽"),
        Self(code:"I",id:"Kalam-Regular",title:"Kalam",hint:"手写印刷体"),
        Self(code:"J",id:"Caveat-Regular",title:"Caveat",hint:"随手笔记"),
        Self(code:"K",id:"DancingScript-Regular",title:"Dancing Script",hint:"流畅连笔"),
        Self(code:"L",id:"Allura-Regular",title:"Allura",hint:"书法花体"),
    ]
    static let standard=all[0]
    static let groups=["古典斜体","正体与等宽","手写与花体"]
    static func named(_ id:String?) -> Self { all.first{$0.id==id} ?? standard }
    static let licenses=Set(all.map {String($0.id.prefix(while:{$0 != "-"}))+"-OFL.txt"}).sorted()

    func url(in root:URL) -> URL {
        root.appendingPathComponent("Web/"+id+".ttf")
    }
    @MainActor func register() {
        let file=url(in:Assets.root)
        guard !Self.active.contains(id),FileManager.default.fileExists(atPath:file.path) else {return}
        if CTFontManagerRegisterFontsForURL(file as CFURL,.process,nil) {
            Self.active.insert(id)
        }
    }
    @MainActor private static var active=Set<String>()
    // The picker shows at most four families at a time. Read their graphic
    // faces directly, without registering every family for the entire process.
    // The editor keeps using the same PostScript IDs and local WebKit fonts.
    @MainActor private static let samples:NSCache<NSString,CGFont> = {
        let cache=NSCache<NSString,CGFont>()
        cache.countLimit=4
        return cache
    }()
    @MainActor func sample(at size:CGFloat)->CTFont? {
        let key=id as NSString
        let graphic:CGFont
        if let hit=Self.samples.object(forKey:key) {graphic=hit}
        else {
            guard let provider=CGDataProvider(url:url(in:Assets.root) as CFURL),
                  let face=CGFont(provider),face.postScriptName as String? == id else {return nil}
            Self.samples.setObject(face,forKey:key)
            graphic=face
        }
        return CTFontCreateWithGraphicsFont(graphic,size,nil,nil)
    }
}

/// IDs come from name table 6 of the unmodified release fonts. The names
/// here also serve as the complete set of on-device choices.
struct HanFace: Identifiable, Hashable, Sendable {
    let code:String
    let id:String
    let title:String
    let hint:String
    static let all=[
        Self(code:"Z",id:"ZhiMangXing-Regular",title:"志莽行",hint:"流畅行书"),
        Self(code:"L",id:"LongCang-Regular",title:"龙藏体",hint:"轻松手写"),
        Self(code:"M",id:"MaShanZheng-Regular",title:"马善政楷书",hint:"工整楷书"),
        Self(code:"C",id:"LiuJianMaoCao-Regular",title:"流江毛笔草体",hint:"草书连笔"),
        Self(code:"Q",id:"LingfeiQingkai-Regular",title:"灵飞清楷",hint:"清秀小楷",previewOnly:true),
        Self(code:"S",id:"XuanheShoujin-Text",title:"宣和瘦金",hint:"瘦金正文",previewOnly:true),
        Self(code:"D",id:"DongpoXingshu-Regular",title:"东坡行书",hint:"浑厚行书",previewOnly:true)
    ]
    static let standard=all[0]
    static func named(_ id:String?) -> Self? {all.first{$0.id==id}}
    let previewOnly:Bool
    init(code:String,id:String,title:String,hint:String,previewOnly:Bool=false) {
        self.code=code;self.id=id;self.title=title;self.hint=hint;self.previewOnly=previewOnly
    }
    var filename:String {id+(previewOnly ? ".woff2" : code=="Z" ? ".ttf" : ".woff")}
    static let licenses=all.filter{!$0.previewOnly}.map{String($0.id.prefix(while:{$0 != "-"}))+"-OFL.txt"} +
        ["ARPHICPL.TXT","DejaVu-LICENSE.txt","LingfeiQingkai-LICENSE.txt","XuanheShoujin-LICENSE.txt","DongpoXingshu-LICENSE.txt"]
    // A small neutral sample keeps seven complete Chinese fonts out of
    // the picker process. The actual note is rendered from the original face.
    var sample:URL {Assets.root.appendingPathComponent("TypeSamples/Han-"+code+".png")}
}

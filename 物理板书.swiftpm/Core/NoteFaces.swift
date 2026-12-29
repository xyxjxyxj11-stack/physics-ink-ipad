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
    @MainActor static func preparePreviews() {for face in all {face.register()}}
}

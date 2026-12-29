// Run with "swift tools/han-previews.swift" from the repository root.
// Render this fixed UI sample once with Core Text. The actual notebook still
// uses each complete offline font. No screenshot, user file or network input.
import Foundation
import CoreText
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let assets=URL(fileURLWithPath:"物理板书.swiftpm/Assets",isDirectory:true)
let dir=assets.appendingPathComponent("TypeSamples",isDirectory:true)
// --live measures the cost of registering and drawing all seven samples at
// runtime. --measure fully decodes their ready-to-display PNG counterparts.
// Neither measurement path writes into the application bundle.
let live=CommandLine.arguments.contains("--live")
let measure=CommandLine.arguments.contains("--measure")
precondition(!(live && measure))
let text="初速度与动量守恒"
let fonts=[("Z","ZhiMangXing-Regular.ttf"),("L","LongCang-Regular.woff"),
           ("M","MaShanZheng-Regular.woff"),("C","LiuJianMaoCao-Regular.woff"),
           ("Q","LingfeiQingkai-Regular.woff2"),("S","XuanheShoujin-Text.woff2"),
           ("D","DongpoXingshu-Regular.woff2")]
let width=804,height=126
let started=ProcessInfo.processInfo.systemUptime
if !measure && !live { try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true) }
var rendered=[CGImage]()
for (code,file) in fonts {
    try autoreleasepool {
        let url=dir.appendingPathComponent("Han-"+code+".png")
        if measure {
            let opts=[kCGImageSourceShouldCacheImmediately:true] as CFDictionary
            guard let src=CGImageSourceCreateWithURL(url as CFURL,nil),
                  let img=CGImageSourceCreateImageAtIndex(src,0,opts),
                  img.width==width,img.height==height else {fatalError("Missing preview "+file)}
            rendered.append(img)
            return
        }
        let source=assets.appendingPathComponent("Web/"+file)
        let name=source.deletingPathExtension().lastPathComponent
        let font:CTFont
        if live {
            guard CTFontManagerRegisterFontsForURL(source as CFURL,.process,nil)
                else {fatalError("Cannot register "+file)}
            font=CTFontCreateWithName(name as CFString,96,nil)
        } else {
            guard let descriptors=CTFontManagerCreateFontDescriptorsFromURL(source as CFURL) as? [CTFontDescriptor],
                  descriptors.count==1 else {fatalError("Unreadable face "+file)}
            font=CTFontCreateWithFontDescriptor(descriptors[0],96,nil)
        }
        let original=CTFontCopyPostScriptName(font) as String
        var characters=Array(text.utf16), glyphs=[CGGlyph](repeating:0,count:characters.count)
        guard original==name, CTFontGetGlyphsForCharacters(font,&characters,&glyphs,characters.count)
        else {fatalError("No substitutions allowed in "+file)}
        let attributes=[NSAttributedString.Key(kCTFontAttributeName as String):font]
        let line=CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:attributes))
        let r=CTLineGetBoundsWithOptions(line,[.useGlyphPathBounds])
        guard r.width<Double(width)-4,r.height<Double(height)-4,r.width>0,r.height>0,
              let ctx=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
                    space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
              else {fatalError("Sample exceeds canvas "+file)}
        ctx.setShouldSmoothFonts(false)
        ctx.setShouldAntialias(true)
        ctx.textPosition=CGPoint(x:6-r.minX,y:Double(height)/2-r.midY)
        CTLineDraw(line,ctx)
        guard let image=ctx.makeImage() else {fatalError("No sample "+file)}
        if live {rendered.append(image);return}
        guard let target=CGImageDestinationCreateWithURL(url as CFURL,UTType.png.identifier as CFString,1,nil)
            else {fatalError("Cannot prepare "+file)}
        CGImageDestinationAddImage(target,image,nil)
        guard CGImageDestinationFinalize(target) else {fatalError("Cannot write "+file)}
        print(code,file,try Data(contentsOf:url).count)
    }
}
let ms=(ProcessInfo.processInfo.systemUptime-started)*1000
precondition(rendered.count == (measure || live ? fonts.count:0))
print(String(format:"Seven samples %@ %.2f ms",measure ? "decoded":live ? "rendered":"prepared",ms))

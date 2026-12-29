import Foundation
import CoreText
import CoreGraphics

// Synthetic characters only, no student ink or captured notes. Some fonts also supply
// local outline references. Keep font, pen and held-out results separate.
struct GreekSample:Codable {
    let source:String, expected:String, image:Data
    let formula:String, f:Float, least:Float, text:String, t:Float, minimum:Float
    init(source:String,expected:String,ink:Gray,formula:Reading,text:Reading) throws {
        self.source=source; self.expected=expected;self.image=ink.png()!
        self.formula=formula.value; f=formula.score; least=formula.lowest
        self.text=text.value; t=text.score; minimum=text.lowest
    }
}
enum GreekFixtures {
    static let main="αβγδεζηθικλμνξοπρστυφχψωΑΒΓΔΕΖΗΘΙΚΛΜΝΞΟΠΡΣΤΥΦΧΨΩϵϑϖϱςϕϰ"
    static let latin="abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
    static let fonts=["Georgia-Italic","Palatino-Italic","Verdana","CourierNewPSMT","HelveticaNeue-Medium","Arial-ItalicMT","STIXGeneral-Italic","Baskerville-Italic","ChalkboardSE-Regular","BradleyHandITCTT-Bold","TimesNewRomanPS-ItalicMT","ArialMT","HelveticaNeue","STIXTwoMath-Regular","Georgia"]
    static func path(_ c:Character,_ font:CTFont)->CGPath? {
        var ch=String(c).utf16.first!, glyph:CGGlyph=0
        guard CTFontGetGlyphsForCharacters(font,&ch,&glyph,1),glyph != 0 else {return nil}
        return CTFontCreatePathForGlyph(font,glyph,nil)
    }
    static func font(_ name:String)->CTFont {CTFontCreateWithName(name as CFString,84,nil)}
    static func raster(_ path:CGPath, cap:CGFloat=48, skew:CGFloat=0, stroke:CGFloat=0)throws->Gray{
        let box=path.boundingBoxOfPath
        guard let ctx=CGContext(data:nil,width:180,height:180,bitsPerComponent:8,bytesPerRow:180,
                                space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else {
            throw InkError.problem("Cannot create test canvas.")
        }
        ctx.setFillColor(gray:1,alpha:1)
        ctx.fill(CGRect(x:0,y:0,width:180,height:180))
        ctx.translateBy(x:90,y:90)
        let scale=cap/max(box.width,box.height)
        ctx.scaleBy(x:scale,y:scale)
        ctx.concatenate(.init(a:1,b:0,c:skew,d:1,tx:0,ty:0))
        ctx.translateBy(x:-box.midX,y:-box.midY)
        ctx.setFillColor(gray:0,alpha:1)
        ctx.setStrokeColor(gray:0,alpha:1)
        ctx.addPath(path)
        if stroke>0 {
            ctx.setLineWidth(stroke/scale);ctx.setLineCap(.round);ctx.setLineJoin(.round);ctx.strokePath()
        } else {ctx.fillPath()}
        let page=try Gray(image:ctx.makeImage()!)
        guard let b=page.inkBox() else {throw InkError.problem("No ink")}
        return page.crop(b,margin:max(2,b.height/10))
    }
}
#if GENERATE_GREEK
@main struct GreekGenerator {
    static func main()throws{
        if CommandLine.arguments.contains("--fonts"){
            for name in GreekFixtures.fonts {
                let f=GreekFixtures.font(name)
                let ok=GreekFixtures.main.filter{GreekFixtures.path($0,f) != nil}
                print(name, "→",CTFontCopyPostScriptName(f),ok.count,ok)
            }
            return
        }
        let base=URL(fileURLWithPath:"物理板书.swiftpm/Assets")
        let equation=try FormulaReader(base), words=try LineReader(base)
        var entries=[GreekSample]()
        func run(_ font:String,_ letter:String,_ g:Gray)throws {
            let eq=try equation.read(g),txt=try words.read(g)
            let entry=try GreekSample(source:font,expected:letter,ink:g,formula:eq,text:txt)
            entries.append(entry)
            print([font,letter,eq.value,String(format:"%.3f",eq.score),txt.value,String(format:"%.3f",txt.score)].joined(separator:"\t"))
        }
        for (index,name) in CommandLine.arguments.dropFirst().enumerated() {
            let f=GreekFixtures.font(name)
            guard CTFontCopyPostScriptName(f) as String == name else {continue}
            for c in GreekFixtures.main+GreekFixtures.latin {
                guard let shape=GreekFixtures.path(c,f) else {continue}
                try autoreleasepool {
                    let cap:CGFloat=[43,55,37,24,46,48,36,42][index%8]
                    let skew:CGFloat=[0,-0.09,0.07,0,0.14,0.03,-0.1,0.05][index%8]
                    try run(name,String(c),GreekFixtures.raster(shape,cap:cap,skew:skew))
                }
            }
            fflush(stdout)
        }
        if CommandLine.arguments.contains("--pen") {
            for (name,size,skew,width) in [("pen",52.0,0.0,3.6),("small",23.0,-0.09,2.35),("slant",40.0,0.18,2.8)] {
                for ch in GreekPen.paths.keys.sorted() {
                    try run(name,ch,GreekFixtures.raster(GreekPen.shape(ch),cap:size,skew:skew,stroke:width))
                }
            }
        }
        let file = CommandLine.arguments.contains("--pen") ? "tmp/greek/strokes.json" : "tmp/greek/samples.json"
        try JSONEncoder().encode(entries).write(to:URL(fileURLWithPath:file),options:.atomic)
    }
}
#endif

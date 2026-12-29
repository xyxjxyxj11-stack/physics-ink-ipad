import AppKit
import CoreText

// Resolve the reviewed OFL asset directly. No installed font may replace it.
let asset=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("物理板书.swiftpm/Assets/Web/LibreBaskerville-Italic.ttf")
let source=CGFont(CGDataProvider(url:asset as CFURL)!)!
precondition(source.postScriptName as String? == "LibreBaskerville-Italic")
let font=CTFontCreateWithGraphicsFont(source,720,nil,nil)
let n=1024
let box=CGRect(x:0,y:0,width:n,height:n)
let cs=CGColorSpace(name:CGColorSpace.sRGB)!
let ctx=CGContext(data:nil,width:n,height:n,bitsPerComponent:8,bytesPerRow:n*4,space:cs,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
let colors=[CGColor(srgbRed:0.015,green:0.17,blue:0.205,alpha:1),CGColor(srgbRed:0.025,green:0.39,blue:0.325,alpha:1)]
let ramp=CGGradient(colorsSpace:cs,colors:colors as CFArray,locations:[0,1])!
ctx.drawLinearGradient(ramp,start:CGPoint(x:851,y:5),end:CGPoint(x:174,y:978),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
let paper=CGColor(srgbRed:1,green:0.983,blue:0.913,alpha:1)
let gold=CGColor(srgbRed:0.99,green:0.79,blue:0.414,alpha:1)
ctx.setLineWidth(3);ctx.setStrokeColor(paper.copy(alpha:0.06)!)
for i in stride(from:32,through:1024,by:96) {
    ctx.move(to:.init(x:i,y:0));ctx.addLine(to:.init(x:i,y:1024))
    ctx.move(to:.init(x:0,y:i));ctx.addLine(to:.init(x:1024,y:i))
}
ctx.strokePath()
func letter(_ s:String,_ x:CGFloat,_ y:CGFloat,_ h:CGFloat,_ color:CGColor) {
    var ch=s.utf16.first!,glyph:CGGlyph=0
    CTFontGetGlyphsForCharacters(font,&ch,&glyph,1)
    let path=CTFontCreatePathForGlyph(font,glyph,nil)!
    let b=path.boundingBoxOfPath
    ctx.saveGState();ctx.translateBy(x:x,y:y)
    ctx.scaleBy(x:h/b.height,y:h/b.height)
    ctx.translateBy(x:-b.midX,y:-b.midY)
    ctx.setFillColor(color);ctx.addPath(path);ctx.fillPath();ctx.restoreGState()
}
letter("v",409,559,439,paper)
letter("0",713,331,216,gold)
ctx.setStrokeColor(gold);ctx.setLineCap(.round);ctx.setLineJoin(.round);ctx.setLineWidth(25)
ctx.move(to:.init(x:242,y:216));ctx.addCurve(to:.init(x:570,y:257),control1:.init(x:350,y:254),control2:.init(x:475,y:264));ctx.strokePath()
let url=URL(fileURLWithPath:CommandLine.arguments[1])
let target=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!
CGImageDestinationAddImage(target,ctx.makeImage()!,nil)
precondition(CGImageDestinationFinalize(target))

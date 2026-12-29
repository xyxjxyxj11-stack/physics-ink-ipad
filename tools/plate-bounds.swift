// After formula-plates.cjs, measure the actual printed extents on every page.
// Run in the repository root. Coordinates in the index are in PDF user space.
import Foundation
import CoreGraphics
struct Geometry:Codable {
    let id:String
    let tex:String
    let crop:CGRect
}
struct Index:Codable {
    let tones:[String]
    let plates:[Geometry]
}
let base=URL(fileURLWithPath:CommandLine.arguments.count>1 ? CommandLine.arguments[1] : "tmp/formula-plates")
let source=try JSONSerialization.jsonObject(with:Data(contentsOf:base.appendingPathComponent("layout.json"))) as! [String:Any]
let tones=source["tones"] as! [String]
let boxes=source["boxes"] as! [[Any]]
let document=CGPDFDocument(base.appendingPathComponent("FormulaPlates.pdf") as CFURL)!
precondition(document.numberOfPages==tones.count*boxes.count)
let scale=2, w=936*scale,h=288*scale
let reference=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:4*w,
    space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
reference.scaleBy(x:CGFloat(scale),y:CGFloat(scale))
let area=CGRect(x:0,y:0,width:936,height:288)
func scan(_ n:Int,_ color:String) -> CGRect {
    let page=document.page(at:n)!
    precondition(page.getBoxRect(.mediaBox)==area)
    reference.clear(area)
    reference.saveGState()
    reference.drawPDFPage(page)
    reference.restoreGState()
    let pixels=reference.data!.assumingMemoryBound(to:UInt8.self)
    var x0=w,x1 = -1,y0=h,y1 = -1,matches=0
    let rgb=Int(color.dropFirst(),radix:16)!
    let r=rgb>>16,g=(rgb>>8)&255,b=rgb&255
    for y in 0..<h {
        for x in 0..<w {
            let i=4*(y*w+x)
            if pixels[i+3]<5 {continue}
            x0=min(x,x0);x1=max(x,x1);y0=min(y,y0);y1=max(y,y1)
            if pixels[i+3]==255 {
                let e=abs(Int(pixels[i])-r)+abs(Int(pixels[i+1])-g)+abs(Int(pixels[i+2])-b)
                if e<=9 {matches+=1}
            }
        }
    }
    precondition(x1>x0 && y1>y0 && matches>20,"Missing or wrong ink on \(n)")
    let transform=CGAffineTransform(scaleX:1/CGFloat(scale),y:1/CGFloat(scale))
    let crop=CGRect(x:x0,y:h-y1-1,width:x1+1-x0,height:y1+1-y0).applying(transform)
    precondition(area.contains(crop.insetBy(dx:-4,dy:-4)),"Clipped page \(n)")
    return crop
}
var plates=[Geometry]()
for (i,box) in boxes.enumerated(){
    let id=box[0] as! String,tex=box[1] as! String
    var crop=CGRect.null
    for (j,tone) in tones.enumerated(){
        let b=scan(i*tones.count+j+1,tone)
        precondition(crop.isNull || crop.insetBy(dx:-2,dy:-2).contains(b),"Inconsistent \(id)")
        crop=crop.union(b)
    }
    plates.append(Geometry(id:id,tex:tex,crop:crop.insetBy(dx:-3,dy:-3)))
}
let encoder=JSONEncoder()
encoder.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
try encoder.encode(Index(tones:tones,plates:plates)).write(to:base.appendingPathComponent("FormulaPlates.json"))
print("Verified \(plates.count) formulas and \(document.numberOfPages) transparent, unclipped, correctly colored vector plates.")

import UIKit
import PencilKit

// The centre column is a real WebKit PDF from model-recognized PencilKit
// ink. Compare the actual rule and ink extent against the shipped vector
// inserts, including the superscript and subscript, at the same grid pitch.
@MainActor enum FractionParity {
    static func prove(_ result:RenderResult,ink:PKDrawing,in folder:URL,whole:Bool=false)throws {
        guard let source=CGDataProvider(data:result.pdf as CFData),let doc=CGPDFDocument(source),
              let page=doc.page(at:1) else {throw InkError.problem("Missing handwritten fraction PDF")}
        let size=FractionPencil.size,step=FractionPencil.step
        let sheet=CGRect(x:0,y:0,width:whole ? 804:704,height:526)
        let raw:CGFloat=whole ? 223:211,printed:CGFloat=whole ? 456:384,insert:CGFloat=whole ? 684:589
        let extra=whole ? 2:0
        let areas=(whole ? FractionPencil.equations:FractionPencil.bands).map{band in
            CGRect(x:CGFloat(band.start.col-extra)*step,y:CGFloat(band.start.row)*step,
                   width:CGFloat(band.count+extra)*step,height:CGFloat(band.rows)*step)
        }
        let keys=["NOTE-01","NOTE-04","U4-05"]
        let labels=["杨氏模量","向心力","向心加速度"]
        let mid:[CGFloat]=[164,332,456]
        let inserts=try keys.map{key -> PlacedFormula in
            guard let entry=InsertLibrary.lookup[key] else {throw PlacedFormula.unavailable}
            return try PlacedFormula(entry,tone:"#1954BE",step:step,limit:sheet.size)
        }
        func draw(_ positions:[CGFloat])throws->(Data,Gray) {
            var drawn=0
            let pdf=UIGraphicsPDFRenderer(bounds:sheet).pdfData { context in
                context.beginPage()
                let g=context.cgContext
                let teal=UIColor(red:0.08,green:0.31,blue:0.29,alpha:1)
                let dark=UIColor(red:0.09,green:0.15,blue:0.20,alpha:1)
                let pale=UIColor(red:0.938,green:0.967,blue:0.958,alpha:1)
                func label(_ text:String,_ x:CGFloat,_ y:CGFloat,_ weight:UIFont.Weight,_ color:UIColor) {
                    let attributes:[NSAttributedString.Key:Any]=[.font:UIFont.systemFont(ofSize:15,weight:weight),.foregroundColor:color]
                    let s=(text as NSString).size(withAttributes:attributes)
                    (text as NSString).draw(at:CGPoint(x:x-s.width/2,y:y-s.height/2),withAttributes:attributes)
                }
                g.setFillColor(UIColor.white.cgColor);g.fill(sheet)
                g.setFillColor(pale.cgColor);g.fill(CGRect(x:0,y:0,width:sheet.width,height:46))
                for (name,x) in [("书圣模拟器",66),("原笔迹",raw),("手写排版",printed),("插入公式",insert)] {
                    label(name,CGFloat(x),23,.semibold,teal)
                }
                for y in [270,396] {
                    g.setFillColor(pale.cgColor);g.fill(CGRect(x:18,y:CGFloat(y),width:sheet.width-36,height:1))
                }
                for i in keys.indices {
                    let area=areas[i], y=mid[i]
                    label(labels[i],66,y,.medium,dark)
                    let original=ink.image(from:area,scale:4)
                    original.draw(in:area.offsetBy(dx:raw-area.midX,dy:y-area.midY))
                    let target=area.offsetBy(dx:printed-area.midX,dy:y-area.midY)
                    g.saveGState()
                    g.clip(to:target)
                    g.translateBy(x:target.minX-area.minX,y:target.minY-area.minY+size.height)
                    g.scaleBy(x:1,y:-1)
                    g.drawPDFPage(page)
                    g.restoreGState()
                    let mark=inserts[i]
                    let frame=mark.centered(at:CGPoint(x:insert,y:positions[i]),in:sheet.size)
                    if FormulaArt.draw(mark.key,tone:mark.tone,in:frame,on:g) {drawn+=1}
                }
            }
            guard drawn==3,let s=CGDataProvider(data:pdf as CFData),let d=CGPDFDocument(s),let rendered=d.page(at:1)
            else {throw InkError.problem("Missing formula art")}
            // getDrawingTransform centres a small page without magnifying it.
            // Explicitly rasterize the verification sheet at five pixels/point.
            var gray=Gray(Int(sheet.width)*5,Int(sheet.height)*5)
            let w=gray.width,h=gray.height
            try gray.pixels.withUnsafeMutableBytes { buffer in
                guard let context=CGContext(data:buffer.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,
                                            space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue)
                else {throw InkError.problem("Cannot rasterize proof")}
                context.scaleBy(x:5,y:5)
                context.drawPDFPage(rendered)
            }
            return (pdf,gray)
        }
        // Longest uninterrupted horizontal stroke near the central math axis.
        // Use one independent scan per column. Never normalize their scale.
        func measure(_ gray:Gray,_ x:Range<Int>,_ y:Int,_ height:Int)throws -> (extent:[Int],axis:Int) {
            var longest=0,start=0,axis=0
            for row in (y-12)*5..<(y+12)*5 {
                var n=0
                for col in x.lowerBound*5..<x.upperBound*5 {
                    n=gray.pixels[row*gray.width+col]<155 ? n+1:0
                    if n>longest {longest=n;start=col+1-n;axis=row}
                }
            }
            guard longest>100,
                  let bounds=gray.inkBox(Box(start-6,(y-height)*5,start+longest+6,(y+height)*5),below:155)
            else {throw InkError.problem("No fraction bar in comparison at \(x)")}
            let thickness=(axis-12...axis+12).reduce(0) { total,row in
                let a=row*gray.width+start+longest/5
                let ink=gray.pixels[a..<(a+longest*3/5)].filter{$0<155}.count
                return total+(ink>longest/2 ? 1:0)
            }
            var extent=[longest,axis-bounds.t,bounds.b-axis,thickness]
            if whole {
                // Read the variable, both strokes of =, and the main bar
                // from PDF pixels. Compare optical gaps independently of
                // the renderer and its reported tap rectangles.
                let first=x.lowerBound*5,top=(y-21)*5,bottom=(y+21)*5
                guard let lhs=gray.inkBox(Box(first,top,start-4,bottom),below:155),
                      let eq=gray.inkBox(Box(lhs.r-138,top,lhs.r,bottom),below:155),
                      let name=gray.inkBox(Box(first,top,eq.l-2,bottom),below:155),
                      eq.width>100,eq.width<137,eq.height<80 else {throw InkError.problem("No separate variable and equals sign")}
                let offset=(eq.b+eq.t)-(axis*2+thickness)
                extent+=[eq.l-name.r,start-eq.r,offset,name.width,eq.width,start+longest-name.l]
            }
            return (extent,axis)
        }
        // Match the insertion point to the math axis for the comparison.
        // Only translation is permitted. Plate sizes and crops stay untouched.
        let (_,preview)=try draw(mid)
        let right=whole ? 580..<793:582..<690
        let middle=whole ? 350..<563:308..<463
        let positions=try mid.map{ y -> CGFloat in
            let axis=try measure(preview,right,Int(y),y==mid[0] ? 101:52).axis
            return y+(y-CGFloat(axis+4)/5)
        }
        let (pdf,gray)=try draw(positions)
        try pdf.write(to:folder.appendingPathComponent(whole ? "equation-parity.pdf":"fraction-parity.pdf"))
        for i in mid.indices {
            let y=Int(mid[i]),h=i==0 ? 101:52
            let a=try measure(gray,middle,y,h).extent,b=try measure(gray,right,y,h).extent
            print(whole ? "EQUATION":"PARITY",keys[i],"5 px per point, width/top/bottom/thickness",a,b)
            if whole {
                guard abs(a[6])<=10,abs(b[6])<=10,
                      [4,5,7,8,9].allSatisfy({abs(a[$0]-b[$0])<=5}) else {
                    throw InkError.problem("Variable / relation spacing or math axis differs "+keys[i])
                }
            }
            guard abs(a[0]-b[0])<=5,abs(a[1]-b[1])<=8,abs(a[2]-b[2])<=8,abs(a[3]-b[3])<=2 else {
                throw InkError.problem("Fraction appearance differs from the shipped insert "+keys[i])
            }
        }
        print("PASS ink and inserted formulas have matching rule widths, thickness and upper/lower extents")
    }
}

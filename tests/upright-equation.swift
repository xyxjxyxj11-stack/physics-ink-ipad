import Foundation
import CoreGraphics
import CoreText

private struct UprightSample {
    var page:Gray
    var boxes=[Box]()
    init(_ text:String,_ face:String="ArialMT",cap:Int=36,step:Int?=nil,sign:Gray?=nil,offset:Int=0) throws {
        let s=step ?? cap*3/2
        page=Gray(cap*4,s*(text.count+1))
        let font=GreekFixtures.font(face),han=GreekFixtures.font("PingFangSC-Regular")
        let reference=GreekFixtures.path("H",font)?.boundingBoxOfPath.height ?? CGFloat(58)
        for (i,ch) in text.enumerated() {
            var image:Gray
            if ch=="=",let sign {image=sign}
            else {
                let isHan=String(ch).hasHan
                guard let path=GreekFixtures.path(ch,isHan ? han:font) else {throw InkError.problem("No glyph "+String(ch))}
                let b=path.boundingBoxOfPath
                let size=CGFloat(cap)*min(1.32,max(b.width,b.height)/reference)
                image=try GreekFixtures.raster(path,cap:size)
            }
            guard let ink=image.inkBox(below:185) else {throw InkError.problem("No sample")}
            let x=page.width/2-ink.width/2+(i==1 ? offset:0)
            let y=(i+1)*s-ink.height/2
            let b=Box(x,y,x+ink.width,y+ink.height)
            page.replace(b,from:image,x:ink.l,y:ink.t)
            boxes.append(b)
        }
    }
    static func pair(_ w:Int,_ h:Int,_ gap:Int,control:String="") -> Gray {
        var g=Gray(w,2*h+gap)
        for y in 0..<g.height {
            for x in 0..<g.width {
                if y<h || y>=h+gap {
                    if control=="二" && y<h && (x<w/7 || x>=w-w/7) {continue}
                    if control=="one" && y<h {continue}
                    if control=="dots" && x%5==0 {continue}
                    g.pixels[y*w+x]=0
                } else {
                    if control=="join" && x==w/2 {g.pixels[y*w+x]=0}
                    if control=="faint" && x==w-1 {g.pixels[y*w+x]=205}
                    if control=="triple" && y==g.height/2 {g.pixels[y*w+x]=0}
                }
            }
        }
        return g
    }
}

// Local synthetic controls. Run with Core/*.swift and tests/greek-fixture.swift.
@main private struct UprightChecks {
    static func main() async throws {
        let root=URL(fileURLWithPath:"物理板书.swiftpm/Assets")
        let engine=PageEngine(assets:root)
        func check(_ pass:Bool,_ label:String) {
            guard pass else {fatalError("Failed "+label)}
            print("PASS "+label)
            fflush(stdout)
        }
        var saved=[Fragment]()
        for (label,face,cap) in [("K=72","ArialMT",36),("A=BC","TimesNewRomanPSMT",52),
                                 ("W=Fd","HelveticaNeue",36),("R=4","ArialMT",22)] {
            let e=try UprightSample(label,face,cap:cap)
            let read=try await engine.parse(e.page)
            let items=read.rows.flatMap{$0}
            let scale=CGAffineTransform(scaleX:1/CGFloat(e.page.width),y:1/CGFloat(e.page.height))
            check(read.rows.count==1 && items.count==label.count && read.plain=="$"+label+"$",
                  "one upright relation "+label)
            check(items.allSatisfy{$0.kind == .formula && $0.vertical==true && $0.columnID != nil &&
                    $0.columnWord != nil && $0.cell==nil && !$0.source.isEmpty} &&
                  Set(items.map(\.columnID)).count==1 && Set(items.map(\.columnWord)).count==1 &&
                  Set(items.map(\.id)).count==items.count && zip(items,e.boxes).allSatisfy{
                    $0.frame==$1.rect.applying(scale)
                  },"original frame and source per upright symbol "+label)
            let restored=try JSONDecoder().decode(InkPage.self,from:JSONEncoder().encode(read))
            let printout=PrintLayout(restored,natural:true)
            check(restored.rows==read.rows && printout.spans.count==items.count &&
                  printout.composites.isEmpty && printout.spans.map(\.frame)==items.map(\.frame),
                  "print keeps each symbol in its column "+label)
            if let first=saved.first {
                check(first.columnID != items.first?.columnID &&
                      InkPage.transcription(saved+items)=="$K=72$ $"+label+"$","separate columns "+label)
            } else {saved=items}
        }
        let pos=try UprightSample("K=72",sign:UprightSample.pair(28,3,7))
        let read=try await engine.parse(pos.page)
        check(read.plain=="$K=72$","two separate drawn rules")
        let disabled=try await engine.parse(pos.page,assist:false)
        check(!disabled.rows.joined().contains{$0.columnWord != nil && $0.kind == .formula},
              "independent of the assistance-off path")
        func reject(_ e:UprightSample,_ name:String) async throws {
            let old=try await engine.parse(e.page)
            check(!old.rows.joined().contains{$0.columnWord != nil && $0.kind == .formula},name)
        }
        // Two tinted, rounded strokes. The upper endpoints may each
        // drift a pixel, but a symmetrically shorter top bar suggests 二.
        func drawn(_ left:Int,_ right:Int,_ rise:Int,_ width:Int=30)throws->Gray {
            let ctx=CGContext(data:nil,width:90,height:90,bitsPerComponent:8,bytesPerRow:360,
                              space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.setFillColor(red:1,green:1,blue:1,alpha:1)
            ctx.fill(CGRect(x:0,y:0,width:90,height:90))
            ctx.setStrokeColor(red:0.08,green:0.20,blue:0.54,alpha:1)
            ctx.setLineWidth(3);ctx.setLineCap(.round)
            for (l,r,y) in [(left,right,40),(0,0,30)] {
                ctx.move(to:CGPoint(x:CGFloat(20+l)+1.5,y:CGFloat(y)+1.5))
                ctx.addLine(to:CGPoint(x:CGFloat(20+width+r)-1.5,y:CGFloat(y+rise)+1.5))
                ctx.strokePath()
            }
            return try Gray(image:ctx.makeImage()!)
        }
        for (l,r,tilt) in [(1,1,0),(1,0,0),(-1,-1,2)] {
            let e=try UprightSample("D=27","AvenirNext-Medium",cap:38,sign:drawn(l,r,tilt))
            let output=try await engine.parse(e.page)
            check(output.plain=="$D=27$" && output.rows.first?.count==4 && output.rows.first?[1].columnID != nil,
                  "slightly shifted two-stroke equality \(l),\(r),\(tilt)")
        }
        try await reject(UprightSample("D=27",cap:38,sign:drawn(1,-1,0)),"shorter top bar like 二")
        try await reject(UprightSample("D=27",cap:38,sign:drawn(4,4,0)),"substantially offset strokes")
        try await reject(UprightSample("Q=CV","Georgia",cap:38,sign:drawn(0,0,0,50)),"long rules beside a descender")
        try await reject(UprightSample("第=章",cap:38,sign:drawn(1,1,0)),"Han with nearly aligned bars")
        for text in ["二","第二章","一二三","甲二乙","A二B","8=8","A=B=C","A-B","=","=X","X="] {
            try await reject(UprightSample(text),"no upright equation for "+text)
        }
        for control in ["one","二","dots","faint","join","triple","wide","apart","shift","near"] {
            let sign=UprightSample.pair(control=="wide" ? 62:28,3,control=="apart" ? 26:7,control:control)
            let e=try UprightSample("K=72",step:control=="near" ? 36:54,sign:sign,offset:control=="shift" ? 12:0)
            try await reject(e,"reject "+control)
        }
        for label in ["I=l","T=ll"] {
            try await reject(UprightSample(label,"TimesNewRomanPSMT",sign:UprightSample.pair(28,3,7)),
                             "ambiguous strokes "+label)
        }
        for step in [30,42] {
            try await reject(UprightSample("X=Y",cap:32,step:step,sign:Gray(48,3,fill:0)),
                             "single fraction rule "+String(step))
        }
        for text in ["物=理","口=口","力=量","人=人","第=章"] {
            try await reject(UprightSample(text,sign:UprightSample.pair(30,3,6)),"Han around two solid bars "+text)
        }
    }
}

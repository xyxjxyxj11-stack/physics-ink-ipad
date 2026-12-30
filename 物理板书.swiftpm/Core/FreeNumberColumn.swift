import Foundation

/// One isolated column of separate, upright digits. Form no hypothesis
/// from two stacked operands or a horizontal rule between them.
enum FreeNumberColumn {
    static func read(_ page:Gray,rows:[Box],reader:LineReader)throws->Fragment? {
        guard let first=rows.first,rows.count<=12 else {return nil}
        let area=rows.dropFirst().reduce(first){$0.joined($1)}
        guard area.width>=9,area.height>2*area.width,area.height<32*area.width,
              page.inkBox(below:185)==area,rows.count>1 || !PageLayout.diagonalLine(page,area) else {return nil}
        // Use physical blank rows. Broad contours can make the ordinary
        // paragraph segmenter join two separate digits as a fraction.
        var marks=[Box](),start:Int?
        for y in area.t...area.b {
            if y<area.b,page.inkBox(Box(area.l,y,area.r,y+1),below:185) != nil {
                if start==nil {start=y}
            } else if let t=start {
                guard marks.count<12,let b=page.inkBox(Box(area.l,t,area.r,y),below:185),
                      b.height>=14,b.width*5>=b.height,b.width*5<=6*b.height else {return nil}
                marks.append(b)
                start=nil
            }
        }
        guard marks.count>=3 else {return nil}
        let h=marks.map(\.height).sorted()[marks.count/2]
        guard marks.allSatisfy({ b in
            b.height*5>=4*h && b.height*5<=6*h && abs(b.cx-area.cx)*7<=h &&
            PageLayout.parts(page,b,gap:0.01)==[b]
        }),zip(marks,marks.dropFirst()).allSatisfy({a,b in
            b.t-a.b>=2 && (b.t-a.b)*5<=2*h
        }) else {return nil}
        // The editor must be able to separate the same physical marks for
        // future corrections or erasure, without assigning any ink twice.
        let slots=CharacterLayout.cells(page,area,count:marks.count,vertical:true)
        var uncertain=slots.count != marks.count || zip(slots,marks).contains{page.inkBox($0,below:185) != $1}
        let gap=max(2,h/7),height=marks.map(\.height).max()!
        var strip=Gray(marks.reduce(gap){$0+$1.width+gap},height+2*gap),x=gap
        for b in marks {
            strip.replace(Box(x,height+gap-b.height,x+b.width,height+gap),from:page,x:b.l,y:b.t)
            x+=b.width+gap
        }
        let reading=try reader.read(strip)
        let digits=reading.value.tight
        guard digits.count==marks.count,reading.score>=0.97,reading.lowest>=0.87,
              digits.allSatisfy({$0.isASCII && $0.isNumber}),Set(digits).count>=2 else {return nil}
        for (b,c) in zip(marks,digits) {
            try Task.checkCancellation()
            let single=try reader.read(page.crop(b,margin:max(3,b.height/9)))
            if PageLayout.uprightRatio(page,b) != nil {
                // A handwritten four can have a full-width crossbar.
                // Beneath it there must be only one narrow stem.
                guard c=="4",single.value=="4",single.score>=0.98,
                      let stem=page.inkBox(Box(b.l,b.b-b.height/4,b.r,b.b),below:185),
                      stem.width*3<=b.width,stem.cx>=b.cx else {return nil}
            }
            if c=="0" {
                guard b.width*5<=b.height*4,!GreekSymbols.letterOval(page,b) else {return nil}
                if single.value=="O",single.score<0.80 {uncertain=true;continue}
            }
            guard single.value==String(c) else {return nil}
            if c=="1" {
                guard single.score>=0.90,let upper=page.inkBox(Box(b.l,b.t,b.r,b.t+b.height/3),below:185),
                      let lower=page.inkBox(Box(b.l,b.t+b.height*2/3,b.r,b.b),below:185),
                      upper.cx-lower.cx<=b.height/7 else {return nil}
            }
            // An independently read zero still needs near-unanimous
            // evidence in context when its individual score is marginal.
            let required:Float = c=="0" && reading.lowest>=0.99 ? 0.65:0.80
            if single.score<required {uncertain=true}
        }
        let source=page.crop(area,margin:max(2,area.height/10)).png() ?? Data()
        let frame=area.rect.applying(.init(scaleX:1/CGFloat(page.width),y:1/CGFloat(page.height)))
        if uncertain {
            return Fragment(kind:.ink,text:"",latex:"",note:"竖排数字不确定，保留原笔迹",
                            source:source,frame:frame,vertical:true)
        }
        return Fragment(kind:.text,text:digits,latex:"",note:"",source:source,frame:frame,vertical:true)
    }
}

import Foundation

struct InkRegion: Sendable {
    let box:Box, row:Int
}

/// All coordinates are in the input page. Empty margins are ignored. A fraction
/// bar and a minus sign live in the same line as the characters around them.
enum PageLayout {
    private static func runs(_ projection:[Int], limit:Int, bridge:Int) -> [Range<Int>] {
        var result=[Range<Int>](),start = -1, end=0
        for i in projection.indices where projection[i]>=limit {
            if start>=0 && i-end > bridge {result.append(start..<end);start = -1}
            if start<0 {start=i}
            end=i+1
        }
        if start>=0 {result.append(start..<end)}
        return result
    }
    private static func spans(_ g:Gray,_ q:Box,horizontal:Bool) -> [Int] {
        var v=[Int](repeating:0,count:horizontal ? q.height : q.width)
        for y in q.t..<q.b {
            let n=y*g.width
            for x in q.l..<q.r where g.pixels[n+x] < 185 { v[horizontal ? y-q.t : x-q.l] += 1 }
        }
        return v
    }
    static func clean(_ src:Gray) -> Gray {
        var g=src.normalized()
        guard g.width>260,g.height>125 else {return g}
        // Remove long faint horizontal and vertical paper guides only, never short fraction bars.
        var rows=[Int](repeating:0,count:g.height),cols=[Int](repeating:0,count:g.width)
        for y in 0..<g.height {
            let i=y*g.width
            for x in 0..<g.width where g.pixels[i+x] < 211 {rows[y]+=1;cols[x]+=1}
        }
        let horizontal=rows.indices.filter{rows[$0]>(g.width*3/4)}
        let vertical=cols.indices.filter{cols[$0]>(g.height*3/4)}
        if horizontal.count < g.height/6 {
            for y in horizontal {
                let i=y*g.width
                for x in 0..<g.width where g.pixels[i+x]>85 {g.pixels[i+x]=255}
            }
        }
        if vertical.count < g.width/6 {
            for x in vertical {
                for y in 0..<g.height where g.pixels[y*g.width+x]>85 {g.pixels[y*g.width+x]=255}
            }
        }
        return g
    }
    // A near-horizontal handwritten bar may not occupy one pixel row.
    // Verify a contiguous x-span in a shallow strip and require marks on both sides.
    static func fractionStroke(_ g:Gray, _ box:Box) -> Bool {
        let half=max(2,box.height/15)
        guard box.width>35,box.height>20 else {return false}
        for y in stride(from:box.t+box.height/3,through:box.b-box.height/3,by:max(1,half/2)) {
            let strip=Box(box.l,y-half,box.r,y+half)
            let limits=runs(spans(g,strip,horizontal:false),limit:1,bridge:1)
            guard limits.contains(where:{$0.count*5>=box.width*4}) else {continue}
            let top=Box(box.l,box.t,box.r,y-half)
            let bottom=Box(box.l,y+half,box.r,box.b)
            guard let a=g.inkBox(top),let b=g.inkBox(bottom),
                  min(a.height,b.height)*5>=box.height,
                  abs(a.cx-b.cx)*4<=box.width else {continue}
            return true
        }
        return false
    }
    /// Re-read a single numerator only when we can isolate an actual bar.
    /// Use the first broad strip so a sloped bar doesn't leak into the crop.
    static func numerator(_ g:Gray)->Gray? {
        guard let box=g.inkBox(below:185) else {return nil}
        let segments=parts(g,box,gap:0.036)
        guard segments.count==3,let q=segments.last,q.height>=32,
              fractionStroke(g,q),equalsColumn(g,segments[1]).count==1 else {return nil}
        let half=max(1,q.height/24)
        var bestWidth=0,bar=q.cy
        for y in (q.t+q.height/3)..<(q.b-q.height/3) {
            let strip=Box(q.l,y-half,q.r,y+half+1)
            let longest=runs(spans(g,strip,horizontal:false),limit:1,bridge:1).map(\.count).max() ?? 0
            if longest>bestWidth {bar=y;bestWidth=longest}
        }
        guard bestWidth*5>=q.width*4,
              let top=g.inkBox(Box(q.l,q.t,q.r,bar-max(2,half/2)),below:185),
              let bottom=g.inkBox(Box(q.l,bar+half+1,q.r,q.b),below:185),
              min(top.height,bottom.height)*4>=q.height,top.width*5<q.width*4,
              abs(top.cx-bottom.cx)*4<=q.width else {return nil}
        return g.crop(top,margin:max(2,top.height/10))
    }
    /// Isolate a simple ratio to the right of a single equals sign. A
    /// descender can touch the bar. Never use that part as letter evidence.
    static func separatedRatio(_ g:Gray)->(left:Box,top:Box?,bottom:Box?)? {
        guard let box=g.inkBox(below:185) else {return nil}
        let columns=parts(g,box,gap:0.036)
        guard columns.count==3,equalsColumn(g,columns[1]).count==1 else {return nil}
        let q=columns[2]
        guard q.height>=36,q.width>=26 else {return nil}
        let bands=runs(spans(g,q,horizontal:true),limit:1,bridge:0)
        guard (2...3).contains(bands.count) else {return nil}
        func bounds(_ range:Range<Int>)->Box? {
            g.inkBox(Box(q.l,q.t+range.lowerBound,q.r,q.t+range.upperBound),below:185)
        }
        guard let top=bounds(bands[0]),let bottom=bounds(bands[bands.count-1]),
              min(top.height,bottom.height)*5>=q.height else {return nil}
        if bands.count==2 {
            guard fractionStroke(g,q),abs(columns[1].cy-q.cy)*5<=q.height,
                  abs(top.cx-bottom.cx)*4<=q.width else {return nil}
            if top.width*5>=q.width*4,top.height*2>=q.height,
               bottom.width*5<q.width*4 {return (columns[0],nil,bottom)}
            if bottom.width*5>=q.width*4,bottom.height*2>=q.height,
               top.width*5<q.width*4 {return (columns[0],top,nil)}
            return nil
        }
        guard let bar=bounds(bands[1]),
              bar.width*5>=q.width*4,bar.height*5<=bar.width,
              abs(bar.cy-q.cy)*5<=q.height,abs(bar.cy-columns[1].cy)*4<=q.height,
              abs(top.cx-bar.cx)*4<=q.width,abs(bottom.cx-bar.cx)*4<=q.width else {return nil}
        return (columns[0],top,bottom)
    }
    /// An equals sign has two short parallel strokes, separated by clear ink-free
    /// space. One x column may contain several such signs in a derivation.
    private static func equalsColumn(_ g:Gray,_ column:Box) -> [Box] {
        guard column.width>=7 else {return []}
        let ys=spans(g,column,horizontal:true)
        let strokes=runs(ys,limit:1,bridge:0)
        var found=[Box](),i=0
        while i+1<strokes.count {
            let a=strokes[i], b=strokes[i+1]
            let h=b.upperBound-a.lowerBound, w=column.width
            if h*5>=w, h*10<=w*9, (b.lowerBound-a.upperBound)*12>=w,
               max(a.count,b.count)*3<=w, min(ys[a].max() ?? 0,ys[b].max() ?? 0)*5>=w*3 {
                found.append(Box(column.l,column.t+a.lowerBound,column.r,column.t+b.upperBound))
                i+=2
            } else { i+=1 }
        }
        return found
    }
    private static func hasEquality(_ g:Gray,_ box:Box) -> Bool {
        guard box.width>=22,box.height>=9 else {return false}
        return parts(g,box,gap:0.01).contains{q in
            q.width*5<=box.width*4 && q.height<=q.width && !equalsColumn(g,q).isEmpty
        }
    }
    /// The word recognizer can flatten a label like F_net into a word.
    /// Require a visible equality for each relation, and dropped, smaller
    /// lettering before it if the left hand side looks like an English word.
    static func hasEqualities(_ g:Gray,_ box:Box,count:Int,requireLabel:Bool)->Bool {
        let columns=parts(g,box,gap:0.01)
        let marks=columns.indices.filter { i in
            let q=columns[i]
            return q.height<=q.width && equalsColumn(g,q).count==1
        }
        guard let index=marks.first,index>0,let last=marks.last,last<columns.count-1,
              marks.count==count else {return false}
        if !requireLabel {return true}
        guard index>=2 else {return false}
        let base=columns[0], tail=columns[index-1]
        return tail.height*4<=base.height*3 && tail.cy>=base.t+base.height*2/3
    }
    static func hasUnitGap(_ g:Gray)->Bool {
        guard let box=g.inkBox(below:185) else {return false}
        let columns=parts(g,box,gap:0.01)
        guard columns.count>=4,let last=columns.last else {return false}
        let prev=columns[columns.count-2]
        let gap=last.l-prev.r, cap=max(prev.height,last.height)
        return min(prev.height,last.height)*2>=cap && gap*7>=cap && gap*2<=cap
    }
    /// Use the height of nearby capitals only on a single baseline. A tall
    /// integral, fraction or exponent is not a case reference for the row.
    static func smallerFinalLetter(_ g:Gray,original:String,candidate:String)->Bool {
        guard let letter=original.last,letter.isUppercase,letter.isASCII,
              original.dropLast()==candidate.dropLast(),candidate.last?.isLowercase==true,
              original.range(of:#"^[a-zA-Z]{1,3}=[a-zA-Z]{2,4}$"#,options:.regularExpression) != nil,
              let box=g.inkBox(below:185) else {return false}
        let items=parts(g,box,gap:0.01)
        guard items.count==original.count,let end=items.last else {return false}
        let capitals=zip(original.dropLast(),items).filter{$0.0.isUppercase}.map{$0.1.height}
        guard let reference=capitals.max(),reference>=24 else {return false}
        return end.height*12<=reference*11
    }
    /// Touching tips can leave no fully white y coordinate. Use a column of
    /// aligned equals signs to recover the individual lines, then move the cut
    /// to a nearby minimum. A dip alone is common inside stacked fractions.
    private static func separateDerivation(_ g:Gray,_ q:Box,_ ys:[Int])->[Box] {
        guard q.height>=34,q.width>=32 else {return [q]}
        var marks=[Box]()
        for part in parts(g,q,gap:0.01) where part.height>part.width && part.width*3<q.width*2 {
            let candidates=equalsColumn(g,part)
            if candidates.count>max(1,marks.count) {marks=candidates}
        }
        guard marks.count>=2,marks.count<=36 else {return [q]}
        var cuts=[q.t]
        for (a,b) in zip(marks,marks.dropFirst()) {
            let distance=b.cy-a.cy
            guard distance*5>=a.width*4, distance<=a.width*4 else {return [q]}
            let mid=(a.cy+b.cy)/2
            let limit=max(1,distance/7)
            let lower=max(a.b,mid-limit),upper=min(b.t,mid+limit)
            guard lower<upper else {return [q]}
            let peak=ys[a.cy..<b.cy].max() ?? 0
            let low=ys[lower..<upper].min() ?? peak
            var cut=low*3<peak ? (ys[lower..<upper].lastIndex(of:low) ?? mid-1)+1 : mid
            // A line like "F = …" is commonly followed by "= …". Keep
            // the tail of F on its own line so it cannot drag the next
            // result's left edge to the start of the previous line.
            if let first=g.inkBox(Box(q.l,a.t,q.r,a.b),below:185),
               let second=g.inkBox(Box(q.l,b.t,q.r,b.b),below:185),
               first.l+a.width/2<second.l,
               let tail=g.inkBox(Box(q.l,lower,second.l-a.width/4,upper),below:185) {
                cut=max(cut,tail.b)
            }
            cuts.append(cut)
        }
        cuts.append(q.b)
        let boxes=zip(cuts,cuts.dropFirst()).compactMap{a,b in
            g.inkBox(Box(q.l,a,q.r,b),below:185)
        }
        guard boxes.count==marks.count,zip(boxes,marks).allSatisfy({band,mark in
            band.height*2>=mark.width && band.width*2>=mark.width*3
        }) else {return [q]}
        return boxes
    }
    static func bands(_ g:Gray) -> [Box] {
        let ys=spans(g,g.bounds,horizontal:true)
        // Retain even one white pixel row. Rejoin only structure verified below
        // (fraction bars and accents), never two complete lines by distance alone.
        let runs0=runs(ys,limit:1,bridge:0)
        var boxes=runs0.compactMap{ g.inkBox(Box(0,$0.lowerBound,g.width,$0.upperBound),below:185) }.filter{$0.area>=6}
        if boxes.count<2 {return boxes.flatMap{separateDerivation(g,$0,ys)}}
        // For a stacked fraction the center row can carry other terms too.
        // Require a solid bar spanning the numerator and the denominator.
        var j=1
        while j+1<boxes.count {
            let top=boxes[j-1],mid=boxes[j],bottom=boxes[j+1]
            let cap=max(8,max(top.height,bottom.height))
            if mid.t-top.b<cap && bottom.t-mid.b<cap && mid.width>cap && abs(top.cx-bottom.cx)<cap {
                let needed=max(top.width,bottom.width)
                var found=false
                for y in mid.t..<mid.b {
                    var run=0
                    for x in mid.l..<mid.r {
                        run=g.pixels[y*g.width+x]<160 ? run+1:0
                        if run>max(12,needed*4/5) && x-run<=min(top.l,bottom.l)+cap/4 && x>=max(top.r,bottom.r)-cap/4 {
                            found=true;break
                        }
                    }
                    if found {break}
                }
                if found {
                    boxes.replaceSubrange(j-1...j+1, with:[top.joined(mid).joined(bottom)])
                    j=max(1,j-1);continue
                }
            }
            j+=1
        }
        let h=boxes.map{$0.height}.sorted()
        let typical=max(12,h[min(h.count-1,Int(Double(h.count)*0.65))])
        var merged=[Box]()
        for box in boxes {
            if let p=merged.last {
                let gap=box.t-p.b
                let small=min(box.height,p.height)
                let large=max(box.height,p.height)
                let sameX = (min(p.r,box.r)-max(p.l,box.l)) > min(p.width,box.width)/3
                let fraction = sameX && (box.width>3*box.height || p.width>3*p.height)
                let accent=small<max(typical/3,large/3)
                let smallGap=gap<=max(2,min(typical/6,large/5)) && small*5<large*2
                // A narrow numerator may be fully separated from a long fraction bar.
                let narrow = p.width<box.width ? p:box
                let wide = p.width<box.width ? box:p
                let inner=narrow.l>=wide.l-4 && narrow.r<=wide.r+4
                var fractionBar=false
                if sameX && inner && gap<=max(5,large/2) && narrow.height*5 < wide.height*4 {
                    let band=min(wide.height,max(3,wide.height/4))
                    let edge=p.width<box.width ? Box(wide.l,wide.t,wide.r,wide.t+band)
                                              : Box(wide.l,wide.b-band,wide.r,wide.b)
                    let strip=Box(narrow.l,edge.t,narrow.r,edge.b)
                    // A sloped bar can span the numerator across several rows.
                    fractionBar=runs(spans(g,strip,horizontal:false),limit:1,bridge:1)
                        .contains{$0.count*10>=narrow.width*9}
                    for y in edge.t..<edge.b {
                        var n=0
                        for x in max(0,narrow.l)..<min(g.width,narrow.r) {
                            n=g.pixels[y*g.width+x]<165 ? n+1:0
                            if n*4>narrow.width*3 { fractionBar=true;break }
                        }
                        if fractionBar {break}
                    }
                }
                let cling=(accent && gap<=max(typical,large)*2/5 && sameX)
                let nearFraction=fraction && gap<=max(6,typical/4) && small<max(typical/2,large/2)
                if !fractionBar && sameX && inner && gap<=max(4,small/3) && narrow.width*2>wide.width
                    && large*10<small*16 && fractionStroke(g,p.joined(box)) {fractionBar=true}
                let joinAccent=smallGap || cling || nearFraction
                let shorter=box.height<p.height ? box:p
                if fractionBar || (joinAccent && !hasEquality(g,shorter)) {
                    merged[merged.count-1]=p.joined(box)
                    continue
                }
            }
            merged.append(box)
        }
        return merged.filter{$0.area>20 && ($0.width>4 || $0.height>6)}.flatMap{separateDerivation(g,$0,ys)}
    }
    static func parts(_ g:Gray,_ line:Box,gap:Double = 0.52) -> [Box] {
        let vector=spans(g,line,horizontal:false)
        let gapWidth=(gap<0.02 ? 0 : max(2,Int(Double(line.height)*gap)))
        return runs(vector,limit:1,bridge:gapWidth).compactMap { span in
            g.inkBox(Box(line.l+span.lowerBound,line.t,line.l+span.upperBound,line.b),below:185)
        }.filter{$0.area>10}
    }
    /// Blank pages and annotated PDFs have no fixed cell addresses. Reject
    /// only clear runs of similar, evenly spaced, diagonally placed glyphs.
    /// A slanted pen nib, fraction bar or raised index is not a writing axis.
    static func diagonalLine(_ g:Gray,_ area:Box)->Bool {
        guard min(area.width,area.height)>=26 else {return false}
        for across in [true,false] {
            let smaller=min(area.width,area.height)
            let v=spans(g,area,horizontal:!across)
            // Bridge the short white seam between radicals within a Han glyph.
            let strips=runs(v,limit:1,bridge:min(6,max(3,smaller/32)))
            guard (3...20).contains(strips.count) else {continue}
            let pieces=strips.compactMap { strip -> Box? in
                let slice=across ? Box(area.l+strip.lowerBound,area.t,area.l+strip.upperBound,area.b)
                                 : Box(area.l,area.t+strip.lowerBound,area.r,area.t+strip.upperBound)
                return g.inkBox(slice,below:185)
            }
            guard let a=pieces.first,let b=pieces.last,pieces.count==strips.count else {continue}
            let typical=pieces.map{max($0.width,$0.height)}.sorted()[pieces.count/2]
            guard typical>=10,pieces.allSatisfy({ q in
                min(q.width,q.height)*3>=typical && max(q.width,q.height)*2<=typical*3
            }) else {continue}
            func along(_ q:Box)->Int {across ? q.cx:q.cy}
            func cross(_ q:Box)->Int {across ? q.cy:q.cx}
            let advance=along(b)-along(a),drift=cross(b)-cross(a)
            guard advance>0,abs(drift)*4>=advance,abs(drift)*5>=typical*3 else {continue}
            let consistent=zip(pieces,pieces.dropFirst()).allSatisfy { left,right in
                let step=along(right)-along(left),rise=cross(right)-cross(left)
                let residual=(cross(right)-cross(a))*advance-(along(right)-along(a))*drift
                return step*2>=typical && step<=typical*2 && rise*drift>0 &&
                    abs(rise)*8>=step && abs(residual)*5<=typical*advance
            }
            if consistent {return true}
        }
        return false
    }
    /// Keep large drawings visible, even if an OCR engine is confident they
    /// look like a single character (axes → 上, a circuit → 中, a circle → O).
    /// Check for long strokes in BOTH directions: a fraction has a long bar too.
    static func isDiagram(_ g:Gray,_ q:Box) -> Bool {
        if q.width>90 && q.height*16<q.width && (spans(g,q,horizontal:true).max() ?? 0)*4>q.width*3 {return true}
        guard q.width>=95, q.height>=32 else {return false}
        let broad=q.width>q.height*4
        guard q.height>=76 || broad else {return false}
        let rows=spans(g,q,horizontal:true)
        let width=(rows.max() ?? 0)*100/q.width
        let pct=rows.reduce(0,+)*1000/q.area
        if broad && q.height<105 && width>76 && pct<155 {return true}
        guard pct<(q.height>=110 ? 170:108), q.height>=76 else {return false}
        if width>=75 {
            let cols=spans(g,q,horizontal:false)
            if (cols.max() ?? 0)*100/q.height>=57 {return true}
        }
        // A wide empty centre with ink around all four edges is an outline.
        if abs(q.width-q.height)*4<max(q.width,q.height),pct<122 {
            let inside=q.expanded(-q.width/4,-q.height/4)
            if g.inkBox(inside,below:185)==nil {return true}
        }
        return false
    }
    /// A genuine central rule can touch one or both letters. Find the
    /// actual solid rows, not the union of several disconnected strokes.
    /// The two resulting crops are hypotheses until both readers agree.
    static func uprightRatio(_ g:Gray,_ box:Box)->(top:Box,bottom:Box)? {
        guard box.width>=24,box.height>=42,box.height*10>=box.width*11,
              box.height<=box.width*3,g.bounds.shared(box)==box else {return nil}
        let upper=box.cy-box.height/9,lower=box.cy+box.height/9
        var start:Int?,end=0
        for y in upper...lower {
            var longest=0,run=0
            for x in box.l..<box.r {
                run=g.pixels[y*g.width+x]<185 ? run+1:0
                longest=max(longest,run)
            }
            if longest*20>=box.width*19 {
                if start != nil && y != end {return nil}
                if start==nil {start=y}
                end=y+1
            }
        }
        guard let start,end-start<=max(3,box.height/12),
              let top=g.inkBox(Box(box.l,box.t,box.r,start),below:185),
              let bottom=g.inkBox(Box(box.l,end,box.r,box.b),below:185),
              min(top.height,bottom.height)*3>=box.height,
              min(top.width,bottom.width)*4>=box.width,
              abs(top.cx-box.cx)*6<=box.width,abs(bottom.cx-box.cx)*6<=box.width else {return nil}
        return (top,bottom)
    }
    /// Only one isolated upright column, with one letter above two short
    /// solid bars and one to four complete operand glyphs below them.
    static func uprightRelation(_ g:Gray,_ box:Box)->[Box]? {
        guard box.width>=12,box.height>2*box.width,box.height<=15*box.width else {return nil}
        let rows=runs(spans(g,box,horizontal:true),limit:1,bridge:0)
        guard (4...7).contains(rows.count) else {return nil}
        var glyphs=rows.compactMap { r in
            g.inkBox(Box(box.l,box.t+r.lowerBound,box.r,box.t+r.upperBound),below:185)
        }
        guard glyphs.count==rows.count else {return nil}
        let a=glyphs[1],b=glyphs[2],sign=a.joined(b),w=sign.width
        let h=glyphs.map(\.height).max() ?? 0
        let gap=b.t-a.b
        // Rounded tips can differ by a pixel. Verify both strokes on their
        // shared span, and reject a shorter upper bar nested inside the lower (二).
        let shared=Box(max(a.l,b.l),sign.t,min(a.r,b.r),sign.b)
        let drift=max(1,w/20)
        let core=shared.width>=16 ? shared.expanded(-1,0):shared
        guard h>=14,w*2>=h,w*10<=11*h,sign.height*4<=3*w,
              abs(a.l-b.l)<=drift,abs(a.r-b.r)<=drift,max(a.height,b.height)*4<=w,
              abs(a.width-b.width)<=drift,!(a.l>b.l && a.r<b.r),
              gap>=max(2,w/12),gap*3<=h,min(a.t-glyphs[0].b,glyphs[3].t-b.b)*2>=3*gap,
              GridReader.parallelBars(g,core,wide:true) else {return nil}
        glyphs.replaceSubrange(1...2,with:[sign])
        for (i,mark) in glyphs.enumerated() where i != 1 {
            guard mark.height*2>=h,mark.width>=max(3,h/12),mark.width*3<=5*mark.height,
                  abs(mark.cx-sign.cx)*6<=h else {return nil}
        }
        let steps=zip(glyphs,glyphs.dropFirst()).map{$1.cy-$0.cy}
        guard let lo=steps.min(),let hi=steps.max(),lo*10>=11*h,hi<=2*h,hi*4<=5*lo,w*5<=4*lo else {return nil}
        return glyphs
    }
    /// A wide projection strip can make parts of several upright letters
    /// look like a fraction rule. Require one separately visible, aligned
    /// glyph per letter before accepting Latin or mixed vertical text.
    static func uprightLetterCount(_ g:Gray,_ box:Box)->Int? {
        guard box.width>=12,box.height>=22,g.bounds.shared(box)==box else {return nil}
        let bands=runs(spans(g,box,horizontal:true),limit:1,bridge:min(2,box.width/22))
        guard (2...48).contains(bands.count) else {return nil}
        var marks=[Box]()
        for band in bands {
            guard let mark=g.inkBox(Box(box.l,box.t+band.lowerBound,box.r,box.t+band.upperBound),below:185) else {return nil}
            // The dot and stem of i / j are one letter. A full-width rule
            // may never be absorbed into the denominator by this exception.
            if let dot=marks.last,dot.width*4<=box.width,dot.height*4<=box.width,
               mark.width*3<=box.width,mark.height>dot.height*2,mark.t-dot.b<=box.width/4,
               abs(mark.cx-dot.cx)<=max(2,box.width/9) {
                marks[marks.count-1]=dot.joined(mark)
            } else {marks.append(mark)}
        }
        guard (2...24).contains(marks.count) else {return nil}
        if marks.count==2,uprightRatio(g,box) != nil {return nil}
        let pitch=Double(box.height)/Double(marks.count)
        guard pitch>=0.66*Double(box.width),pitch<=1.75*Double(box.width) else {return nil}
        for (index,mark) in marks.enumerated() {
            // A separate fraction rule, detached accent or raised index is
            // not a glyph. Its presence invalidates this hypothesis.
            guard Double(mark.height)>pitch*0.42,Double(mark.height)<pitch*1.30,
                  mark.width>=max(2,box.width/13),abs(mark.cx-box.cx)*4<=box.width,
                  abs(Double(mark.cy-box.t)-(Double(index)+0.5)*pitch)<pitch*0.28 else {return nil}
        }
        return marks.count
    }
    /// Hypotheses only. The caller must confirm them with reading-order OCR
    /// before replacing ordinary horizontal bands. A horizontal stroke in 量,
    /// for example, can superficially resemble a fraction rule.
    static func uprightCandidates(_ g:Gray,_ bands:[Box])->[Box] {
        guard var area=bands.first else {return []}
        for b in bands.dropFirst(){area=area.joined(b)}
        guard area.width>=13,area.height>=25,area.height*5>=area.width*3 else {return []}
        let gap=max(4,min(14,min(area.width/5,area.height/13)))
        let result=parts(g,area,gap:Double(gap)/Double(area.height))
        guard (1...5).contains(result.count) else {return []}
        for q in result {
            guard q.width>=13,q.height*10>=q.width*15,q.height<q.width*23 else {return []}
        }
        if result.count==1 {
            let broadRows=bands.filter{$0.width*5 >= area.width*4 && $0.width*2 > $0.height*3}
            if broadRows.count>=2 {return []}
        } else {
            let wide=result.map{$0.width}.max() ?? area.width
            let narrow=result.map{$0.width}.min() ?? 0
            guard narrow*2>=wide else {return []}
            // Prefer conventional rows when the blank horizontal gutters
            // are wider than the spaces between columns.
            let gapBetween=zip(result,result.dropFirst()).map{$1.l-$0.r}.min() ?? 0
            let raw=runs(spans(g,area,horizontal:true),limit:1,bridge:0)
            let lineGap=zip(raw,raw.dropFirst()).map{$1.lowerBound-$0.upperBound}.max() ?? 0
            if lineGap>max(wide/4,gapBetween) {return []}
            // Prefer rows in a square array unless the column gap is wider.
            if !result.contains(where:{$0.height*5>$0.width*12}) {
                let leading=zip(bands,bands.dropFirst()).map{$1.t-$0.b}.max() ?? 0
                guard gapBetween>max(wide/4,leading+2) else {return []}
            }
        }
        return result
    }
    /// X projection separates two worksheets or a graph and its annotation.
    /// Do this before line OCR so a single expression cannot swallow a column.
    static func columns(_ g:Gray,_ row:Box) -> [Box] {
        let candidates=parts(g,row,gap:row.height>=76 ? 0.19:1.8)
        guard candidates.count>1 else {return [row]}
        var result=[Box](), lastWasDiagram=false
        for q in candidates {
            let diagram=row.height>=76 && isDiagram(g,q)
            if !diagram && !lastWasDiagram,let previous=result.last,
               q.l-previous.r < max(row.height*18/10,12) {
                result[result.count-1]=previous.joined(q)
            } else {result.append(q)}
            lastWasDiagram=diagram
        }
        guard result.count>1 else {return [row]}
        // A tall plot can span several lines of calculations next to it.
        // Recover their own baselines after the x projection has separated them.
        guard result.contains(where:{isDiagram(g,$0)}) else {return result}
        return result.flatMap { part -> [Box] in
            guard !isDiagram(g,part),part.height>=76 else {return [part]}
            let rows=bands(g.crop(part))
            guard rows.count>1 else {return [part]}
            return rows.map { Box($0.l+part.l,$0.t+part.t,$0.r+part.l,$0.b+part.t) }
        }
    }
    /// A two-stroke open V is often decoded as √, ∨ or ∇ when written
    /// by itself. Only consider the ambiguity when there is a separate,
    /// smaller elevated/lowered mark on the right. Work at any zoom.
    static func openVWithScript(_ g:Gray)->Bool {
        guard let region=g.inkBox(below:185),region.width*2<region.height*5 else {return false}
        let pieces=parts(g,region,gap:0.012)
        guard pieces.count==2 else {return false}
        let a=pieces[0],b=pieces[1]
        guard a.height>=15, a.width*2>=a.height, a.width*10<=a.height*16,
              b.width*10<=a.width*8, b.l-a.r<a.height/2,
              b.cy>=a.t+a.height*3/4 || b.cy<=a.t+a.height/3 ||
              (b.t<a.t && b.b>a.b && g.inkBox(Box(b.l,a.cy-a.height/9,b.r,a.cy+a.height/9))==nil)
        else {return false}
        let top=Box(a.l,a.t,a.r,a.t+a.height/3)
        let foot=Box(a.l,a.b-a.height/5,a.r,a.b)
        guard let base=g.inkBox(foot),base.width*10<=a.width*6,
              base.cx>a.l+a.width/5,base.cx<a.r-a.width/5 else {return false}
        let strokes=runs(spans(g,top,horizontal:false),limit:1,bridge:1)
        return strokes.count==2 && strokes[1].lowerBound-strokes[0].upperBound >= a.width/6
    }
    static func script(_ g:Gray) -> Bool? {
        guard let box=g.inkBox() else {return nil}
        let pieces=parts(g,box,gap:0.012)
        guard pieces.count == 2 else {return nil}
        let a=pieces[0], b=pieces[1]
        guard b.height * 10 <= a.height*8, b.height * 5 >= a.height, b.l-a.r < a.height/2 else {return nil}
        if b.cy > a.t+3*a.height/4 {return false}
        if b.cy < a.t+a.height/3 {return true}
        return nil
    }
}

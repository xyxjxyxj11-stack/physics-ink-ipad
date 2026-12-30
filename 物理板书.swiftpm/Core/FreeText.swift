import Foundation

/// A short run of separate, upright glyphs can have very different widths.
/// Only reposition the crops for OCR. The bounds and source stay on the page.
enum FreeText {
    private static func marks(_ g:Gray,_ q:Box)->[Box] {
        guard q.width>=12,q.height>2*q.width,q.height<32*q.width else {return []}
        var raw=[Box](),first:Int?
        for y in q.t...q.b {
            if y<q.b && g.inkBox(Box(q.l,y,q.r,y+1),below:185) != nil {
                if first==nil {first=y}
            } else if let start=first {
                guard raw.count<48,let mark=g.inkBox(Box(q.l,start,q.r,y),below:185) else {return []}
                raw.append(mark)
                first=nil
            }
        }
        guard raw.count>=3 else {return []}
        let ref=raw.map(\.height).sorted()[3*raw.count/4]
        guard ref>=12,q.width*2<=ref*5 else {return []}
        var glyphs=[Box]()
        for mark in raw {
            if let upper=glyphs.last {
                // The dot of i or j belongs to its stem. Thin horizontal
                // components within a Han character form a single square.
                let gap=mark.t-upper.b
                let dot=upper.width*3<=ref && upper.height*3<=ref && mark.width*2<=ref &&
                    mark.height>=upper.height*2 && gap*3<=ref && abs(upper.cx-mark.cx)<=max(2,ref/7)
                let strokes=min(mark.width,upper.width)*2>=ref && upper.height*5<=4*upper.width &&
                    gap<=max(2,ref/8) && (mark.b-upper.t)*5<=max(mark.width,upper.width)*6
                if dot || strokes {
                    glyphs[glyphs.count-1]=upper.joined(mark)
                    continue
                }
            }
            glyphs.append(mark)
        }
        guard (3...24).contains(glyphs.count),
              glyphs.allSatisfy({ b in
                  b.height*2>=ref && b.height*2<=ref*3 && b.width>=max(2,ref/12) &&
                  b.width<=b.height*2 && abs(b.cx-q.cx)*4<=max(q.width,ref)
              }),
              zip(glyphs,glyphs.dropFirst()).allSatisfy({($1.t-$0.b)*5<=4*ref}) else {return []}
        return glyphs
    }

    /// Two staggered columns with different lettering sizes can fail the
    /// ordinary width test. Both still need independent column OCR.
    static func staggered(_ page:Gray,_ rows:[Box])->[Box] {
        guard let first=rows.first else {return []}
        let area=rows.dropFirst().reduce(first){$0.joined($1)}
        guard area.height>area.width,area.width>=36 else {return []}
        let parts=PageLayout.parts(page,area,gap:0.10)
        guard parts.count==2,parts[1].l-parts[0].r>=area.width/6,
              abs(parts[0].t-parts[1].t)>=min(parts[0].width,parts[1].width)/3,
              parts.allSatisfy({!marks(page,$0).isEmpty}) else {return []}
        return parts
    }

    static func column(_ g:Gray,_ q:Box,reader:LineReader,prior:String?) throws -> Fragment? {
        if let prior,!prior.allSatisfy({$0.isASCII && $0.isLetter}) {return nil}
        let glyphs=marks(g,q)
        guard let h=glyphs.map(\.height).max(),let first=glyphs.first else {return nil}
        // A vertical word space is a clear outlier in the writer's own
        // spacing, not a fixed number of page or display points.
        let gaps=zip(glyphs,glyphs.dropFirst()).map{$1.t-$0.b}
        let median=gaps.sorted()[gaps.count/2]
        let spaces=Set(gaps.indices.filter{gaps[$0]>2*median && gaps[$0]*5>=2*h}.map{$0+1})
        func result(_ text:String,_ note:String)->Fragment {
            let spaced=text.enumerated().map{(spaces.contains($0.offset) ? " ":"")+String($0.element)}.joined()
            return Fragment(kind:.text,text:spaced,latex:"",note:note,source:g.png() ?? Data(),vertical:true)
        }
        if spaces.isEmpty {
            guard gaps.allSatisfy({$0*2<=h}) else {return nil}
            if let prior {
                guard prior.contains(where:{$0.isLowercase}),prior.count==glyphs.count else {return nil}
                let heights=glyphs.dropFirst().map(\.height).sorted()
                let taller=first.height*10>=heights[heights.count/2]*11
                guard prior.first?.isLowercase==true && taller || prior.dropFirst().contains(where:{$0.isUppercase}) else {return nil}
            }
        } else {
            let bounds=[0]+spaces.sorted()+[glyphs.count]
            guard zip(bounds,bounds.dropFirst()).allSatisfy({$1-$0>=3}) else {return nil}
            if let prior,prior.count==glyphs.count {return result(prior,"核对竖排分词")}
        }
        let gap=max(2,h/10)
        let width=glyphs.reduce(gap){$0+$1.width+gap}+spaces.count*(h/3)
        func read(_ lower:Set<Int>)throws->Reading {
            try Task.checkCancellation()
            let drop=lower.isEmpty ? 0:h/4
            var strip=Gray(width,h+2*gap+drop),x=gap
            for (i,b) in glyphs.enumerated() {
                if spaces.contains(i) {x+=h/3}
                let y=gap+h-b.height+(lower.contains(i) ? drop:0)
                strip.replace(Box(x,y,x+b.width,y+b.height),from:g,x:b.l,y:b.t)
                x+=b.width+gap
            }
            return try reader.read(strip)
        }
        var hit=try read([])
        let letters=Array(hit.value.tight)
        guard letters.count==glyphs.count else {return nil}
        // Moving all ink onto a common baseline can raise a descender.
        // The retry must independently read the complete word.
        if prior==nil,letters.count>=4,hit.lowest<=0.78 || letters.contains("9") ||
            (letters.last?.isUppercase==true && letters.dropLast().last?.isLowercase==true),
           letters.allSatisfy({$0.isASCII && ($0.isLetter || $0=="9")}) {
            let tails=Set(letters.indices.filter { i in
                i>0 && "gpqyj9".contains(letters[i].lowercased()) && glyphs[i].height*5>=4*h &&
                    (letters[i] != "9" || i<letters.count-1 && letters[i-1].isLowercase && letters[i+1].isLowercase)
            })
            if !tails.isEmpty,tails.count*2<letters.count {
                let second=try read(tails)
                let other=Array(second.value.tight)
                if other.count==letters.count,second.score>max(0.96,hit.score),second.lowest>0.88,
                   letters.indices.allSatisfy({i in
                       letters[i]==other[i] || tails.contains(i) && other[i].isLowercase &&
                           (letters[i].lowercased()==String(other[i]) || letters[i]=="9" && other[i]=="g")
                   }) {hit=second}
            }
        }
        let text=hit.value.tight
        guard hit.score>0.93,hit.lowest>0.78,text.hasRx(#"[A-Za-z]{3}"#),
              text.allSatisfy({$0.isASCII && $0.isLetter || String($0).hasHan}) else {return nil}
        if let prior,prior != text {
            let old=Array(prior),new=Array(text)
            guard prior.lowercased()==text.lowercased(),old.count==new.count,
                  hit.score>0.98,hit.lowest>0.90 else {return nil}
            let heights=glyphs.dropFirst().map(\.height).sorted()
            for i in new.indices where old[i] != new[i] {
                if i==0 && new[i].isUppercase && first.height*10>=heights[heights.count/2]*11 {continue}
                if i>0 && new[i].isLowercase && glyphs[i].height*5<=4*first.height && new[0].isUppercase {continue}
                return nil
            }
        }
        return result(text,hit.score<0.98 ? "核对竖排文字":"")
    }

    /// Keep each upright word in its real span. A gap has no source ink
    /// and cannot become one of the letters handed to the locking pass.
    static func words(_ f:Fragment,on g:Gray,in q:Box)->[Fragment] {
        guard f.vertical==true,f.kind == .text,f.text.contains(" "),!f.text.hasMath,
              f.text.hasRx(#"[A-Za-z]{3}"#) else {return [f]}
        let tokens=f.text.split(whereSeparator:\.isWhitespace)
        guard tokens.count>1 else {return [f]}
        let glyphs=marks(g,q)
        guard !glyphs.isEmpty,glyphs.count==f.text.tight.count else {return [f]}
        let scale=CGAffineTransform(scaleX:1/CGFloat(g.width),y:1/CGFloat(g.height))
        var start=0
        return tokens.map { token in
            let end=start+token.count
            let b=glyphs[start..<end].reduce(glyphs[start]){$0.joined($1)}
            start=end
            return Fragment(kind:.text,text:String(token),latex:"",note:f.note,
                            source:g.crop(b,margin:max(2,b.height/10)).png() ?? Data(),
                            frame:b.rect.applying(scale),vertical:true,columnID:f.id)
        }
    }
}

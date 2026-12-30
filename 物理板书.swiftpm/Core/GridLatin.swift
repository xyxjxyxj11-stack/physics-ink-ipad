import Foundation

/// Resolve case only within an ordinary equation. A catalogue match or
/// a high text score cannot on its own replace an operator, number or Greek.
enum GridLatin {
    static func alternate(_ crop:Gray,word:Reading,math:Reading,value:String,tall:Bool)->String? {
        let t=word.value,m=GridReader.shortMath(math.value)
        guard let b=crop.inkBox(below:185) else {return nil}
        // The geometric V fallback can erase the descender of a y even
        // when both readers agreed on a y.
        if value=="v",t=="y",word.score>=0.85 {
            if m=="y",math.score>=0.75 {return "y"}
            if word.score>=0.98,m=="\\",
               GreekSymbols.distinctShape(crop,b,"yYvV",limit:0.13,lead:0.12)=="y" {return "y"}
        }
        // An isolated lower-case q has a long, unclosed descender. Keep
        // digits untouched even if the text reader prefers a letter.
        if value=="Q",t=="q",m=="Q",word.score>=0.97,word.score>math.score,
           let stem=crop.inkBox(Box(b.l,b.b-b.height/5,b.r,b.b),below:185),
           stem.width*3<b.width,(stem.l-b.l)*3>=b.width*2 {return "q"}
        // The text recognizer commonly folds c into C. Keep a full-size
        // C and require an actual lowercase letter from the math model.
        if value=="C",!tall,t=="C",m=="c",math.score>=0.8,word.score>=0.95,
           b.width*10<=b.height*9 {return "c"}
        return nil
    }

    // Preserve supported capitals even if small. A large glyph may be
    // lowered only if its shape strongly supports the requested case.
    static func allowsLowering(_ f:Fragment,tall:Bool)->Bool {
        let upper=f.latex
        guard ["V","U","S","P","X"].contains(upper),
              let crop=try? Gray.decode(f.source),let b=crop.inkBox(below:185) else {return !tall}
        if GreekSymbols.supportsCapital(crop,b,upper) {return false}
        guard tall else {return true}
        // A narrow p can be full-height because of a descender. A
        // straight top-left stem and the isolated lower stroke must agree.
        if upper=="P",b.width*5<=b.height*3,
           let top=crop.inkBox(Box(b.l,b.t,b.r,b.t+b.height/8),below:185),
           let base=crop.inkBox(Box(b.l,b.b-b.height/5,b.r,b.b),below:185),
           let bowl=crop.inkBox(Box(b.l+b.width*3/5,b.t,b.r,b.b),below:185),
           (top.l-b.l)*20<=b.width,(base.r-b.l)*3<=b.width,
           (bowl.b-b.t)*5>=b.height*3,(bowl.b-b.t)*4<=b.height*3 {return true}
        let target=upper.lowercased()
        return GreekSymbols.distinctShape(crop,b,upper+target,limit:0.12,lead:0.07)==target
    }
}

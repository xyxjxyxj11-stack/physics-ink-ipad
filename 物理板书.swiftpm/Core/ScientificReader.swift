import Foundation

/// Only for cells the writer explicitly assigned to a formula band.
/// Every returned token consumes one existing sample. An unreadable symbol
/// stays as ink, and no neighbouring atom, coefficient or charge is inferred.
extension GridReader {
    func scientific(_ ink:Gray,role:FormulaRole,slot:CellSlot,mode:CellMode,tall:Bool) throws -> Answer? {
        guard role.slots.contains(slot),let box=ink.inkBox(below:role == .numbers ? 235:185) else {return nil}
        if slot == .base,let literal=ScientificReader.fixed(role) {return (.formula,literal,"")}
        if let structure=role.structure,[.fraction,.radical,.overline].contains(structure),
           let op=Self.operatorSign(ink,box) {return (.formula,op,"")}
        // Contrast-stretch faint pencil only. Normalizing a solid minus
        // would invert the dark rectangle into a white centre and black rim.
        let faint=role == .numbers && ink.inkBox(below:185)==nil
        let source=faint ? ink.normalized(cleanPaper:false):ink
        let text=try words.read(source),formula=try math.read(source)
        let reader=ScientificReader(ink:source,box:box,ocr:text,math:formula)
        switch role {
        case .numbers:
            return reader.number(charge:false)
        case .element,.chemical:
            if slot.isScript {return reader.number(charge:slot == .upper)}
            if let answer=reader.element(nuclear:role == .element) {return answer}
            guard reader.canRecheckElement else {return nil}
            // Only a low-confidence, already valid spelling is reconsidered.
            // The second read sees the same ink without most of the margin.
            return reader.recheckedElement(try words.read(source.crop(box,margin:1)))
        case .variable:
            if !tall,text.score<0.70,formula.score<0.60,
               let value=reader.recheckedVariable(try words.read(source.crop(box,margin:1))) {
                return value
            }
            return reader.variable(tall:tall)
        case .condition:
            return reader.condition()
        case .derivative,.secondDerivative:
            return reader.variable(tall:tall)
        case .limit:
            if slot == .base {return reader.variable(tall:false)}
            if let limit=reader.limit() {return limit}
            return Self.choose(ink,ocr:text,math:formula,mode:.physics,script:true)
        case .summation:
            if let bound=reader.sumBound() {return bound}
            return Self.choose(ink,ocr:text,math:formula,mode:.physics,script:true)
        case .fraction,.fractionPart,.radical,.radicand,.vector,.overline,.overlinePart,.dot,.doubleDot:
            if role.splitHalves,let sign=reader.sign() {return (.formula,sign,"")}
            if let letter=reader.coordinate(tall:tall) {return letter}
            if role.splitHalves,let letter=reader.compactLatin(tall:tall) {return letter}
            if let limit=reader.limit() {return limit}
            return Self.choose(ink,ocr:text,math:formula,mode:.physics,script:slot.isScript,tall:tall)
        case .integral,.math:
            if role == .integral,slot.isScript,let bound=reader.integralBound() {return bound}
            if slot.isScript,let limit=reader.limit() {return limit}
            if !slot.isScript && mode != .greek,let letter=reader.coordinate(tall:tall) {return letter}
            return Self.choose(ink,ocr:text,math:formula,mode:mode,script:slot.isScript,tall:tall)
        default:
            return nil
        }
    }
}

private struct ScientificReader {
    typealias Answer=GridReader.Answer
    let ink:Gray,box:Box
    let ocr:Reading,math:Reading

    static func fixed(_ role:FormulaRole)->String? {
        switch role {
        case .integral:return #"\int"#
        case .differential:return #"\mathrm{d}"#
        case .partial:return #"\partial"#
        case .x:return "x"
        case .t:return "t"
        case .arrow:return #"\to"#
        case .condition:return #"\to"#
        case .summation:return #"\sum"#
        case .plus:return "+"
        default:return nil
        }
    }
    private static let symbols:Set<String>=Set("""
        H He Li Be B C N O F Ne Na Mg Al Si P S Cl Ar K Ca Sc Ti V Cr Mn Fe Co Ni Cu Zn
        Ga Ge As Se Br Kr Rb Sr Y Zr Nb Mo Tc Ru Rh Pd Ag Cd In Sn Sb Te I Xe Cs Ba
        La Ce Pr Nd Pm Sm Eu Gd Tb Dy Ho Er Tm Yb Lu Hf Ta W Re Os Ir Pt Au Hg
        Tl Pb Bi Po At Rn Fr Ra Ac Th Pa U Np Pu Am Cm Bk Cf Es Fm Md No Lr
        Rf Db Sg Bh Hs Mt Ds Rg Cn Nh Fl Mc Lv Ts Og
        """.split(whereSeparator:{$0.isWhitespace}).map(String.init))

    private func token(_ raw:String)->String {
        let s=raw.precomposedStringWithCompatibilityMapping.tight
            .replacingOccurrences(of:"−",with:"-").replacingOccurrences(of:"–",with:"-")
            .replacingOccurrences(of:"—",with:"-")
        return s.replacingRx(#"^\\(?:mathrm|mathsf|mathit|mathbf|mathcal|text|operatorname)\{([a-zA-Z0-9+-]{1,5})\}$"#,"$1")
    }
    func sign()->String? {
        if let op=GridReader.operatorSign(ink,box),op != "-" {return op=="+" ? "+":nil}
        // The centre line of three adjacent digits may span the width of a
        // dash. Require a single unbroken stroke, not its bounding rectangle.
        if box.width>=5 && box.width>=box.height*2 {
            var run=0
            for x in box.l..<box.r {
                if ink.pixels[box.cy*ink.width+x]<235 {run+=1} else {run=0}
                if run*4>=box.width*3 {return "-"}
            }
        }
        return nil
    }
    private func upright(_ s:String,_ review:Bool=false)->Answer {
        (.formula,"\\mathrm{"+s+"}",review ? "核对元素或粒子符号":"")
    }
    var canRecheckElement:Bool {
        let text=token(ocr.value)
        return Self.symbols.contains(text) && ocr.score>=0.48 &&
            (math.score<0.78 || token(math.value)==text)
    }
    func recheckedElement(_ alternate:Reading)->Answer? {
        let text=token(ocr.value)
        guard canRecheckElement,text==token(alternate.value),alternate.score>=0.61,
              alternate.lowest>=0.40 else {return nil}
        return upright(text,true)
    }
    func element(nuclear:Bool)->Answer? {
        let t=token(ocr.value),m=token(math.value)
        if !nuclear,let op=sign() {return (.formula,op,"")}
        if nuclear {
            if ["n","e","p"].contains(t) && ocr.score>0.65 {return upright(t,t != m)}
            let particles=["α":#"\alpha"#,"β":#"\beta"#,"γ":#"\gamma"#,"ν":#"\nu"#]
            if let greek=particles[t],ocr.score>0.61 {return (.formula,greek,"")}
            if [#"\alpha"#,#"\beta"#,#"\gamma"#].contains(m),math.score>0.85,!Self.symbols.contains(t) {
                return (.formula,m,"核对核粒子符号")
            }
        }
        if Self.symbols.contains(t),ocr.score>=0.60 && ocr.lowest>=0.36 {
            return upright(t,ocr.score<0.88 || (m != t && Self.symbols.contains(m)))
        }
        // Preserve capitalisation. CO is not the element Co, NO is not No.
        if !nuclear,t.count==2,t==m,ocr.score>0.88,math.score>0.72,
           t.allSatisfy({Self.symbols.contains(String($0))}) {return upright(t,true)}
        if t=="0",["O","o",#"\bigcirc"#].contains(m),box.width*10>=box.height*7 {
            return upright("O",true)
        }
        if !nuclear,t.hasRx(#"^[1-9][0-9]{0,2}$"#),ocr.score>=0.73 {
            if t=="1",["l","I","i","|"].contains(m) {return nil}
            return (.formula,t,ocr.score<0.87 ? "核对系数":"")
        }
        if Self.symbols.contains(m),math.score>0.86,
           t.isEmpty || (t.count==m.count && t.lowercased()==m.lowercased() && !t.allSatisfy({$0.isUppercase})) {
            return upright(m,true)
        }
        return nil
    }
    func number(charge:Bool)->Answer? {
        if let op=sign() {return (.formula,op,"")}
        let t=token(ocr.value)
        let m=token(math.value).replacingRx(#"^[_^]\{([0-9+-]+)\}$"#,"$1")
        let pattern=charge ? #"^(?:[+-]?[0-9]{1,3}|[0-9]{1,3}[+-])$"# : #"^[+-]?[0-9]{1,3}$"#
        // Reject a confident over-length number outright. In particular don't
        // accept a shorter digit sequence from the second decoder.
        if t.hasRx(#"[0-9]{4}"#) || m.hasRx(#"[0-9]{4}"#) {return nil}
        if t.hasRx(pattern),ocr.score>0.64,ocr.lowest>0.30 {
            let check=ocr.score<0.88 || (m.hasRx(pattern) && m != t)
            return (.formula,t,check ? "核对数字和正负号":"")
        }
        if m.hasRx(pattern),math.score>0.78,ocr.score<0.7 || t==m {
            return (.formula,m,"核对数字和正负号")
        }
        if let result=GridReader.choose(ink,ocr:ocr,math:math,mode:.physics,script:true),
           result.value=="0",["0","o","O","○","〇","。"].contains(t) {return result}
        return nil
    }
    /// An integral's limit is one editable sample, even when it contains
    /// more than one character. Consume only complete, supported readings.
    /// Never turn a coefficient into a multiple of pi by context alone.
    func integralBound()->Answer? {
        let t=token(ocr.value),m=token(math.value)
        // Preserve a clear n even when a serif joins its strokes at
        // this scale. Never apply this tie-break to an all-digit token.
        if t.hasRx(#"^[+-]?[0-9]{1,3}[nN]$"#),ocr.score>=0.64,ocr.lowest<0.86,
           math.score>=0.72,math.lowest>=0.38 {
            let prefix=String(t.dropLast())
            if (m==prefix+#"\pi"# || m==prefix+#"\Pi"#),let symbol=piAfterNumber(),
               symbol == #"\pi"# || m==prefix+symbol {
                return (.formula,prefix+symbol,"核对积分限与 π、Π、n")
            }
        }
        if ocr.score>=0.86,ocr.lowest>=0.64 {
            if t.hasRx(#"^[+-]?[0-9]{0,3}[πΠ](?:/[1-9][0-9]{0,2})?$"#) {
                let value=t.replacingOccurrences(of:"π",with:#"\pi"#)
                           .replacingOccurrences(of:"Π",with:#"\Pi"#)
                return (.formula,value,value==m ? "":"核对积分限与 π、Π")
            }
            if t.hasRx(#"^(?:[+-][0-9]{0,3}|[0-9]{1,3})[A-Za-z]$"#) {
                return (.formula,t,t==m ? "":"核对积分限的系数和字母")
            }
        }
        // A small horizontal figure eight may read as 8. Require a
        // separate sign and either an infinity read or two side-by-side
        // enclosed spaces. A normal 8 has its spaces one above the other.
        guard t=="-8",ocr.score>=0.65,math.score>=0.65,
              box.width>=2*box.height,box.height>=5 else {return nil}
        for x in (box.l+box.width/6)..<box.cx {
            guard ink.inkBox(Box(x,box.t,x+1,box.b),below:185)==nil,
                  let dash=ink.inkBox(Box(box.l,box.t,x,box.b),below:185),
                  let loop=ink.inkBox(Box(x+1,box.t,box.r,box.b),below:185),
                  dash.width>=3,dash.width>=2*dash.height,
                  loop.width*4>=loop.height*5,loop.height>=2*dash.height,
                  abs(loop.cy-dash.cy)*2<=loop.height,
                  m.hasSuffix(#"\infty"#) || (ocr.lowest<0.9 && m != t && horizontalLoops(loop)) else {continue}
            return (.formula,#"-\infty"#,"核对积分限 −∞ 或 −8")
        }
        return nil
    }
    private func horizontalLoops(_ b:Box)->Bool {
        guard b.width*2>=3*b.height else {return false}
        func dark(_ x:Int,_ y:Int)->Bool {ink.pixels[y*ink.width+x]<185}
        for y in b.t+1..<b.b-1 {
            var runs=[Int]()
            for x in b.l..<b.r where dark(x,y) {
                if x==b.l || !dark(x-1,y) {runs.append(x)}
            }
            guard runs.count==3 else {continue}
            func enclosed(_ x:Int)->Bool {
                !dark(x,y) && (b.t..<y).contains{dark(x,$0)} && (y+1..<b.b).contains{dark(x,$0)}
            }
            if (runs[0]..<runs[1]).contains(where:enclosed),
               (runs[1]..<runs[2]).contains(where:enclosed) {return true}
        }
        return false
    }
    /// Use only when the readers agree on the coefficient but disagree on
    /// the last glyph. A level bar and two separated legs distinguish a
    /// printed pi from an arched n. Compare height with the adjacent digit.
    private func piAfterNumber()->String? {
        guard box.width>=10,box.height>=8 else {return nil}
        func dark(_ x:Int,_ y:Int)->Bool {ink.pixels[y*ink.width+x]<185}
        for x in stride(from:box.r-6,through:box.l+3,by:-1) {
            if (box.t..<box.b).contains(where:{dark(x-1,$0) && dark(x,$0)}) {continue}
            guard let p=ink.inkBox(Box(x,box.t,box.r,box.b),below:185),p.width>=6,
                  p.height*5>=box.height*3,p.b>=box.b-2 else {return nil}
            let cap=(p.l..<p.r).filter{dark($0,p.t)}
            let legs=(p.l..<p.r).filter{dark($0,p.cy)}
            guard let l=cap.first,let r=cap.last,r-l+1==cap.count,cap.count*5>=p.width*4,
                  let a=legs.first,let b=legs.last,a<p.cx,b>p.cx,
                  !dark(p.cx,p.cy),(b-a+1-legs.count)*4>=p.width else {return nil}
            if p.height*6<=box.height*5 {return #"\pi"#}
            return p.height*10>=box.height*9 ? #"\Pi"#:nil
        }
        return nil
    }
    func limit()->Answer? {
        let t=token(ocr.value),m=token(math.value)
        if box.width>box.height,
           [#"\infty"#,#"-\infty"#,#"+\infty"#].contains(m),math.score>0.75 {return (.formula,m,"")}
        if ["∞","-∞","+∞"].contains(t),ocr.score>0.75 {
            return (.formula,t.replacingOccurrences(of:"∞",with:#"\infty"#),"")
        }
        return nil
    }
    func sumBound()->Answer? {
        if let result=limit() {return result}
        let t=token(ocr.value),m=token(math.value)
        // The lower lane can hold a compact assignment such as i=1. A
        // solitary number stays a number: never invent an index or start.
        let pattern=#"^[a-zA-Z]=(?:[a-zA-Z]|[+-]?[0-9]{1,3})$"#
        if t.hasRx(pattern),ocr.score>=0.62 {return (.formula,t,t==m ? "":"核对求和范围")}
        if m.hasRx(pattern),math.score>=0.74 {return (.formula,m,"核对求和范围")}
        return nil
    }
    func condition()->Answer? {
        let t=token(ocr.value),m=token(math.value)
        if t.hasRx(#"^[\u3400-\u9FFF]{1,5}$"#),ocr.score>=0.55 {
            return (.formula,#"\text{\#(t)}"#,ocr.score>0.83 ? "":"核对反应条件")
        }
        if (["Δ","∆","△"].contains(t) && ocr.score>=0.55) ||
            ([#"\Delta"#,#"\triangle"#].contains(m) && math.score>=0.78) {
            return (.formula,#"\Delta"#,"")
        }
        if t.hasRx(#"^[A-Za-z][A-Za-z0-9]{0,6}$"#),ocr.score>=0.69 {
            return (.formula,#"\mathrm{\#(t)}"#,t==m ? "":"核对反应条件")
        }
        if t.hasRx(#"^[0-9]{1,4}(?:°C|℃|K)$"#),ocr.score>=0.69 {
            let value=t.replacingOccurrences(of:"℃",with:"°C")
            return (.formula,#"\text{\#(value)}"#,"核对反应温度")
        }
        return nil
    }
    func coordinate(tall:Bool)->Answer? {
        let t=token(ocr.value),m=token(math.value)
        if ["X","Y","Z"].contains(t),!tall,ocr.score>0.45,
           let name=GreekSymbols.distinctShape(ink,box,t+t.lowercased()) {
            return (.formula,name,name==t && m==t ? "":"核对变量大小写")
        }
        if ["x","y","z"].contains(t) &&
           (ocr.score>0.72 || (ocr.score>0.50 && m.lowercased()==t)) {
            return (.formula,t,ocr.score>0.72 ? "":"核对变量大小写")
        }
        if ["X","Y","Z"].contains(t),ocr.score>0.65,
           !tall || m==t.lowercased() || (t=="X" && m.hasPrefix(#"\times"#)) {
            return (.formula,t.lowercased(),"核对变量大小写")
        }
        return nil
    }
    func compactLatin(tall:Bool)->Answer? {
        // These shapes differ primarily in their x-height. Use this cue
        // only when both sequence readers agree on the letter itself.
        let t=token(ocr.value),m=token(math.value)
        let outline=m == #"\complement"# ? "C":m.uppercased()
        guard !tall,["C","S","U","V","W"].contains(t),t==outline,
              ocr.score>0.65,math.score>0.6 else {return nil}
        return (.formula,t.lowercased(),"核对半格字母大小写")
    }
    /// A weak single-letter read gets one independent crop. A conflicting
    /// letter is accepted only when the outline supports its case and family.
    func recheckedVariable(_ alternate:Reading)->Answer? {
        let candidate=token(alternate.value)
        guard ["X","Y","Z"].contains(candidate),alternate.score>=0.50,
              let value=GreekSymbols.distinctShape(ink,box,candidate+candidate.lowercased(),
                                                   limit:0.35,lead:0.15) else {return nil}
        return (.formula,value,"核对微分变量和大小写")
    }
    func variable(tall:Bool)->Answer? {
        if let v=coordinate(tall:tall) {return v}
        let t=token(ocr.value)
        if !tall,t=="V",token(math.value) == #"\vee"#,GridReader.shapeV(ink,box),
           GreekSymbols.lowercaseV(ink,box) {
            return (.formula,"v","核对微分变量 v 或 V")
        }
        // The d or partial sign already has its own cell. Never emit a second
        // d when the user also wrote the two-letter differential here.
        if t.count==2,let first=t.first,first=="d" || first=="∂",let last=t.last,
           last.isASCII && last.isLetter && ocr.score>=0.78 {
            return (.formula,String(last),"核对微分变量")
        }
        if let v=GridReader.choose(ink,ocr:ocr,math:math,mode:.physics,script:false,tall:tall),
           (v.value.count==1 && v.value.first?.isLetter==true) ||
                GreekSymbols.palette.contains(where:{$0.tex==v.value}) {return v}
        return nil
    }
}

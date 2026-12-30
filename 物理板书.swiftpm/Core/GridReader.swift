import Foundation

struct GridReader {
    let words:LineReader
    let math:FormulaReader
    let library:EquationIndex
    typealias Answer=(kind:ContentKind,value:String,note:String)

    static func shortMath(_ s:String)->String {
        let key=Physics.tidy(s)
            .replacingRx(#"^\\(?:mathit|mathrm|mathbf|text|operatorname)\{([A-Za-z0-9])\}$"#,"$1")
        let replacement=["−":"-","–":"-","—":"-","＝":"=","×":#"\times"#,"±":#"\pm"#,"÷":#"\div"#,"·":#"\cdot"#,
                         "∫":#"\int"#,"∞":#"\infty"#,"∝":#"\propto"#,"√":#"\sqrt{}"#,"≈":#"\approx"#,
                         "＞":">","＜":"<","≤":#"\le"#,"≥":#"\ge"#,"→":#"\to"#,"∂":#"\partial"#]
        return replacement[key] ?? key
    }
    static func recognized(_ s:String,script:Bool)->Bool {
        if s.count==1,let c=s.first,c.isASCII && (c.isLetter || c.isNumber || "+-=.,()[]/<>!%:|".contains(c)) {return true}
        if script && (s.hasRx(#"^[+-]?[0-9]{1,3}$"#) || ["min","max","rms","avg"].contains(s)) {return true}
        return [#"\times"#,#"\pm"#,#"\div"#,#"\cdot"#,#"\int"#,#"\infty"#,#"\propto"#,
                #"\approx"#,#"\le"#,#"\ge"#,#"\to"#,#"\partial"#,#"\sum"#,#"\mp"#,#"\ne"#].contains(s)
    }
    // Slanted bars can overlap in the horizontal projection. The middle
    // columns must contain two separated, parallel runs. Allow unequal
    // endpoints, but reject a vertical join or additional ink at either end.
    static func parallelBars(_ g:Gray,_ box:Box,wide:Bool=false)->Bool {
        let w=box.width
        guard w>=12,box.height>=3,box.shared(g.bounds)==box,
              wide ? box.height*4<=w*5 : box.height*10<=w*9 else {return false}
        // Wide spacing is ambiguous with 二. Both bars must cover every
        // column and have aligned solid cores. A faint connector vetoes it.
        if wide {
            // Lighter joins can sit just outside the dark-pixel crop.
            guard g.inkBox(Box(box.l-w/9,box.cy,box.r+w/9,box.cy+1),below:235)==nil,
                  let a=g.inkBox(Box(box.l,box.t,box.r,box.cy),below:128),
                  let b=g.inkBox(Box(box.l,box.cy,box.r,box.b),below:128),
                  a.l==b.l,a.r==b.r else {return false}
        }
        let inset=wide ? 0:w/9
        var centers=[(Int,Int)](),stroke=0,edge=0
        for x in box.l..<box.r {
            var y=box.t
            func run()->Range<Int> {
                while y<box.b && g.pixels[y*g.width+x]>=185 {y+=1}
                let start=y
                while y<box.b && g.pixels[y*g.width+x]<185 {y+=1}
                return start..<y
            }
            let a=run(),b=run()
            let thickness=max(a.count,b.count)
            guard !a.isEmpty,thickness*3<=w,run().isEmpty else {return false}
            if x<box.l+inset || x>=box.r-inset {edge=max(edge,thickness);continue}
            stroke=max(stroke,thickness)
            let top=a.lowerBound+a.upperBound,bottom=b.lowerBound+b.upperBound
            guard !b.isEmpty,wide || (bottom-top)*8<=w*9,(bottom-top)*3>=w else {return false}
            centers.append((top,bottom)) // twice the centers
        }
        guard edge<=stroke+1,let first=centers.first,let last=centers.last else {return false}
        let span=centers.count-1,dy=last.0-first.0
        guard abs(dy)*5<=span*3,abs(last.1-first.1-dy)<=max(2,w/8) else {return false}
        for (i,p) in centers.enumerated() {
            if abs((p.0-first.0)*span-dy*i)>span*max(1,w/15) ||
               abs((p.1-first.1)*span-dy*i)>span*max(1,w/15) {return false}
        }
        return true
    }
    static func operatorSign(_ g:Gray,_ b:Box)->String? {
        guard b.width>=8,b.height>0,b.shared(g.bounds)==b else {return nil}
        // Sparse dots can span a whole row. Require continuous horizontal
        // coverage, allowing the bar itself to slope within its strip.
        func hasBar(_ strip:Box,vertical:Bool=false)->Bool {
            var run=0
            let along=vertical ? strip.t..<strip.b : strip.l..<strip.r
            let across=vertical ? strip.l..<strip.r : strip.t..<strip.b
            for i in along {
                if across.contains(where:{g.pixels[vertical ? i*g.width+$0:$0*g.width+i]<185}) {run+=1}
                else {run=0}
                if run*4>=(vertical ? b.height:b.width)*3 {return true}
            }
            return false
        }
        if b.width>8,b.height>8,b.height*10>b.width*6,b.height*10<b.width*16 {
            // Two narrow crossing strokes, in a row of mathematical symbols.
            let w=b.width,h=b.height
            let top=g.inkBox(Box(b.l,b.t,b.r,b.t+h/4),below:185)
            let bottom=g.inkBox(Box(b.l,b.b-h/4,b.r,b.b),below:185)
            let left=g.inkBox(Box(b.l,b.t,b.l+w/4,b.b),below:185)
            let right=g.inkBox(Box(b.r-w/4,b.t,b.r,b.b),below:185)
            if let top,let bottom,let left,let right,
               top.width*10<w*4,bottom.width*10<w*4,left.height*10<h*4,right.height*10<h*4,
               abs(top.cx-b.cx)*5<w,abs(bottom.cx-b.cx)*5<w,abs(left.cy-b.cy)*5<h,abs(right.cy-b.cy)*5<h,
               hasBar(b),hasBar(b,vertical:true) {
                return "+"
            }
        }
        if b.height*10<=b.width*9 {
            var ys=[Range<Int>](),start:Int?
            for y in b.t...b.b {
                let active=y<b.b && g.inkBox(Box(b.l,y,b.r,y+1),below:185) != nil
                if active && start==nil {start=y}
                if !active,let s=start {ys.append(s..<y);start=nil}
            }
            if ys.count==2 && ys.allSatisfy({ r in
                guard let line=g.inkBox(Box(b.l,r.lowerBound,b.r,r.upperBound),below:185) else {return false}
                return line.width*4>=3*b.width && line.width>=3*line.height && hasBar(line)
            }) || parallelBars(g,b) {return "="}
        }
        // With unequal pressure the thicker bar of '=' can occupy the
        // middle scan line. Check for both strokes before accepting '-'.
        if b.width>=b.height*3,
           let center=g.inkBox(Box(b.l,b.cy,b.r,b.cy+1),below:185),
           center.width*4>=b.width*3,hasBar(b) {return "-"}
        return nil
    }
    static func shapeV(_ g:Gray,_ b:Box)->Bool {
        guard b.width>=10,b.height>=10,b.width*10>b.height*6,b.width*10<b.height*19 else {return false}
        func span(_ a:Int,_ c:Int)->Box? {g.inkBox(Box(b.l,b.t+b.height*a/10,b.r,b.t+b.height*c/10),below:185)}
        guard let top=span(0,3),let mid=span(4,6),let low=span(8,10) else {return false}
        return top.width*5>=b.width*4 && mid.width*5<=4*b.width && low.width*2<=b.width &&
            low.cx>=b.l+b.width/4 && low.cx<=b.r-b.width/4 &&
            g.inkBox(Box(b.l+b.width*4/10,b.t,b.l+b.width*6/10,b.t+b.height*3/10),below:185)==nil
    }
    /// Only a small attachment gets a numeric prior. A crossbar, tail or
    /// filled centre is evidence for another symbol (theta, Q, 8, etc.).
    private static func ovalIndex(_ g:Gray,_ b:Box)->Bool {
        guard b.width>=5,b.height>=7,b.width*3>=b.height,b.width*4<=b.height*5 else {return false}
        func ink(_ l:Int,_ t:Int,_ r:Int,_ bottom:Int)->Bool {
            let area=Box(b.l+b.width*l/10,b.t+b.height*t/10,b.l+b.width*r/10,b.t+b.height*bottom/10)
            return g.inkBox(area,below:185) != nil
        }
        return !ink(4,4,6,6) && ink(0,3,3,7) && ink(7,3,10,7) &&
               ink(2,0,8,3) && ink(2,7,8,10)
    }
    private static func stemWithBars(_ g:Gray,_ b:Box)->Bool {
        guard b.width>=8,b.height>=10 else {return false}
        func stripe(_ y:Int,_ end:Int)->Box? {g.inkBox(Box(b.l,b.t+b.height*y/10,b.r,b.t+b.height*end/10),below:185)}
        guard let top=stripe(0,2),let mid=stripe(3,7),let base=stripe(8,10) else {return false}
        return top.width*3>=b.width*2 && base.width*3>=b.width*2 &&
               mid.width*3<=b.width && abs(mid.cx-b.cx)*4<=b.width
    }
    private static func slash(_ g:Gray,_ b:Box)->Bool {
        guard b.width>=6,b.width*4>=b.height,b.width<b.height else {return false}
        for i in 0..<4 {
            guard let stripe=g.inkBox(Box(b.l,b.t+b.height*i/4,b.r,b.t+b.height*(i+1)/4),below:185),
                  stripe.width*5<=b.width*3 else {return false}
            let x=b.l+b.width*(7-2*i)/8
            if abs(stripe.cx-x)*5>b.width {return false}
        }
        return true
    }
    private static func greekDetail(_ g:Gray,_ b:Box,_ m:String,_ t:String)->Answer? {
        // A handwritten gamma may look like Y except for a loop at its foot.
        if m=="Y" || t=="Y" {
            var split=0
            for y in (b.t+b.height*7/10)..<b.b {
                var runs=0,wasDark=false
                for x in b.l..<b.r {
                    let dark=g.pixels[y*g.width+x]<185
                    if dark && !wasDark {runs+=1}
                    wasDark=dark
                }
                if runs==2 {split+=1}
            }
            if split>=max(2,b.height/16) {return (.formula,#"\gamma"#,"核对 γ 和 Υ")}
        }
        // Restrict the Chinese homograph to the explicitly selected Greek tool.
        if t=="入",let cap=g.inkBox(Box(b.l,b.t,b.r,b.t+b.height/3),below:185),
           let feet=g.inkBox(Box(b.l,b.t+b.height*2/3,b.r,b.b),below:185),
           cap.width*5<b.width*3,feet.width*4>b.width*3 {
            return (.formula,#"\lambda"#,"核对 λ 和 Λ")
        }
        return nil
    }
    static func choose(_ g:Gray,ocr:Reading,math:Reading,mode:CellMode,script:Bool,tall:Bool=false)->Answer? {
        let m=shortMath(math.value),t=shortMath(ocr.value)
        guard let box=g.inkBox(below:185) else {return nil}
        if mode == .chinese && t.hasHan && t.count==1 && ocr.score>0.20 {
            return (.text,t,ocr.score<0.78 ? "核对汉字":"")
        }
        if mode == .english {
            // Explicit templates and reserved indices take the physics path
            // before choose(). Plain English occupies a full text cell.
            let raw=ocr.value.trimmingCharacters(in:.whitespacesAndNewlines)
            if raw.count==1,let ch=raw.first,ocr.score>=0.45,
               (ch.isASCII && ch.isPunctuation || "‘’“”–—…".contains(ch)) {
                return (.text,raw,ocr.score<0.85 ? "核对英文标点":"")
            }
            if ocr.score>=0.78,raw.contains(where:{!$0.isASCII && $0.isLetter}) {return nil}
        }
        if script && mode != .english && mode != .chinese {
            let round=["0","O","o","○","〇","。","◯","∘",#"\circ"#,#"\bigcirc"#]
            let agrees=round.contains(t) || round.contains(m)
            let contrary=(ocr.score>0.78 && !t.isEmpty && !round.contains(t)) ||
                (math.score>0.78 && !round.contains(m) && (recognized(m,script:true) ||
                    GreekSymbols.palette.contains(where:{$0.tex==m || $0.symbol==m})))
            if agrees && !contrary && ovalIndex(g,box) {
                return (.formula,"0",t=="0" && m=="0" ? "":"核对角标 0、O 或 o")
            }
        }
        if mode != .chinese && mode != .english,let op=operatorSign(g,box){
            return (.formula,op,"")
        }
        if mode == .physics && !script && t=="工" && stemWithBars(g,box) {
            return (.formula,"I","核对电流 I 和汉字工")
        }
        if (mode == .physics || mode == .auto) && !script {
            // Only use the outline as a tie-breaker for the family already
            // suggested by the models. A script, a plain vertical stroke or
            // a clear digit gets no spelling change here.
            if ["1","l","I"].contains(t),t != m,m != "1",
               !recognized(m,script:false) || ["I","l","]"].contains(m),
               let stem=GreekSymbols.distinctShape(g,box,"Il1",lead:0.08),stem != "1" {
                return (.formula,stem,"核对 I、l 或 1")
            }
            if (t=="ρ" || t=="p" && ocr.score<0.9),math.score<0.7 || !recognized(m,script:false) {
                // A straight p projects its stem to the top left. A rounded
                // shoulder slopes away from the stem in a handwritten rho.
                let top=Box(box.l,box.t,box.l+max(1,box.width/12),box.t+box.height/8)
                if g.inkBox(top,below:185)==nil,
                   GreekSymbols.distinctShape(g,box,"ρpP",limit:t=="ρ" ? 0.4:0.3,lead:0.01)=="ρ" {
                    return (.formula,#"\rho"#,"核对 ρ 和 p")
                }
            }
            if ["λ","Λ"].contains(t),ocr.score>0.35,
               GreekSymbols.distinctShape(g,box,"λΛ",lead:0.15)==t {
                return (.formula,t=="Λ" ? #"\Lambda"#:#"\lambda"#,"核对 λ 和 Λ")
            }
            if !tall,(t=="O" && (m=="O" && ocr.score<0.7 || m == #"\bigcirc"# || m=="\\") ||
                       t=="0" && m=="o"),
               GreekSymbols.distinctShape(g,box,"Oo0",lead:0.06)=="o" {
                return (.formula,"o","核对 o、O 或 0")
            }
            if t=="0",m=="O",math.score>=0.80,box.width*5>=box.height*4,
               ovalIndex(g,box),GreekSymbols.letterOval(g,box) {
                return (.formula,"O","核对字母 O 和数字 0")
            }
            // An isolated x is often read as X when the crop hides its
            // original size. Preserve tall marks, multiplication and ties.
            if mode == .physics,!tall,t=="X",["X","\\",#"\mathcal{X}"#,#"\textsf{X}"#].contains(m),
               GreekSymbols.distinctShape(g,box,"xX",limit:0.12,lead:0.08)=="x" {
                return (.formula,"x","核对变量 x 和大写 X")
            }
            if !tall,["U","S"].contains(t),m==t || m=="\\" || m=="\\mathcal{"+t+"}",
               let lower=GreekSymbols.distinctShape(g,box,t+t.lowercased(),limit:t=="U" ? 0.16:0.18),
               lower==t.lowercased() {
                return (.formula,lower,"核对 "+lower+" 与 "+t)
            }
            if !tall,t=="W",["W","w","\\",#"\mathcal{W}"#].contains(m) {
                let wide=box.width*2>=box.height*3
                let threshold:Float=m=="w" ? 0.4:wide ? 0.25:0.14
                if GreekSymbols.distinctShape(g,box,"wWω",limit:threshold,lead:wide ? 0.08:0.04)=="w" {
                    return (.formula,"w","核对 w、W 或 ω")
                }
            }
            if t=="V",m == #"\nabla"#,math.score<0.85,
               g.inkBox(Box(box.l+box.width/3,box.t,box.r-box.width/3,box.t+box.height/5),below:185)==nil,
               GreekSymbols.distinctShape(g,box,"νvV",lead:0.20)=="ν" {
                return (.formula,#"\nu"#,"核对 ν、v 或 V")
            }
            if !tall,t=="V",m == #"\vee"# || m=="V",
               let v=GreekSymbols.distinctShape(g,box,"vV",limit:0.12,lead:0.03),
               v=="v" || m != "V" {
                return (.formula,v,"核对速度 v、电压 V 或频率 ν")
            }
            if !tall,t=="v" && m == #"\mathcal{V}"# || t=="U" && m == #"\upsilon"# && math.score<0.7,
               GreekSymbols.distinctShape(g,box,"vVνυ",lead:0.07)=="v" {
                return (.formula,"v","核对 v、ν 或 υ")
            }
            if !tall,t=="V",m == #"\nu"#,ocr.score>=0.94,ocr.score>math.score+0.05,
               GreekSymbols.distinctShape(g,box,"vV")=="v" {
                return (.formula,"v","核对速度 v 与频率 ν")
            }
            if (m=="/" || t=="1" && ocr.score<0.8),slash(g,box) {
                return (.formula,"/",t=="/" ? "":"核对斜杠和 1")
            }
            if !tall && ((m == #"\mathcal{V}"# && (t=="U" || t=="V")) ||
                         (m == #"\mathcal"# && t=="V")) {
                return (.formula,"v","核对速度 v、电压 V 或频率 ν")
            }
            if t=="V" && ((m=="V" && math.score>=0.90 && ocr.score>=0.9) ||
                (m == #"\vee"# && box.width*8<=box.height*7 && ocr.score>=0.9)) {
                return (.formula,"V",m=="V" ? "":"核对电压 V 和速度 v")
            }
        }
        if mode == .greek && !script,let result=greekDetail(g,box,m,t) {return result}
        if (mode == .greek || mode == .auto || mode == .physics) && !script &&
           t=="π" && m == #"\Pi"# && ocr.score>0.94,
           let middle=g.inkBox(Box(box.l,box.cy,box.r,box.cy+1),below:185),
           let base=g.inkBox(Box(box.l,box.b-box.height/5,box.r,box.b),below:185),
           base.r-middle.r>box.width/10 && abs(base.l-middle.l)<box.width/10 {
            return (.formula,#"\pi"#,"核对 π 和 Π")
        }
        if mode != .chinese && mode != .english, let greek=GreekSymbols.resolve(g,math:math,ocr:ocr,preferGreek:mode == .greek && !script) {
            return (.formula,greek.tex,greek.note)
        }
        if mode == .greek && !script && !(t.first?.isNumber==true || m.first?.isNumber==true) {return nil}
        let useM=recognized(m,script:script),useT=recognized(t,script:script)
        if mode == .auto && t.hasHan && t.count==1 && ocr.score>0.56 && (!useM || math.score<0.68) {
            return (.text,t,ocr.score<0.83 ? "核对汉字":"")
        }
        if mode == .chinese {return nil}
        if script && (t=="0" || m=="0" || (m.lowercased()=="o" && t.lowercased()=="o")) &&
            ["O","o","0","○","〇","。",""].contains(t) && (m=="0" || !useM || m.lowercased()=="o") {
            return (.formula,"0",t=="0" ? "":"核对角标 0 和 o")
        }
        if mode != .english, shapeV(g,box), m != "Y" && t != "Y" {
            return (.formula,((m=="V" || tall) && t=="V") ? "V":"v","核对速度 v、电压 V 或频率 ν")
        }
        var selected="",ambiguous=false
        if useT && useM && t==m {selected=m}
        else if useT && (ocr.score>=0.57 || !useM) && (t.first?.isNumber==true || t.first=="-" || mode == .english) {
            selected=t;ambiguous=ocr.score<0.85 || (useM && m != t)
        } else if useM && math.score>=0.54 && (!useT || math.score>=ocr.score-0.035 || (mode.math && math.score>0.90)) {
            selected=m;ambiguous=math.score<0.90 || (useT && m != t)
        } else if useT && ocr.score>0.39 {
            selected=t;ambiguous=ocr.score<0.92 || (useM && m != t)
        } else if useM && math.score>0.4 {
            selected=m;ambiguous=true
        }
        guard !selected.isEmpty else {return nil}
        if mode == .english {
            guard selected.count==1,let ch=selected.first,ch.isASCII,
                  ch.isLetter || ch.isNumber || ch.isPunctuation || "+=<>".contains(ch) else {return nil}
            return (.text,selected,ambiguous ? "核对英文字符":"")
        }
        if selected=="%" {selected=#"\%"#}
        return (.formula,selected,ambiguous ? "核对符号和大小写":"")
    }
    private func read(_ g:Gray,mode:CellMode,script:Bool,tall:Bool,prior:Reading?=nil,relation:Bool=false)throws->Answer? {
        // In a math cell, choose() gives a clear operator precedence over
        // both models. Resolve that same case before doing two predictions.
        if !script,mode.math,let b=g.inkBox(below:185),let op=Self.operatorSign(g,b) {
            return (.formula,op,"")
        }
        let ocr=try prior ?? words.read(g)
        if !script && mode == .auto && ocr.value.count==1 && ocr.value.hasHan &&
            !"一二十口工人入大于了米又丁八日中".contains(ocr.value) && ocr.score>0.64 {
            return (.text,ocr.value,ocr.score<0.82 ? "核对汉字":"")
        }
        let equation=mode == .chinese ? Reading.empty:try math.read(g)
        let answer=Self.choose(g,ocr:ocr,math:equation,mode:mode,script:script,tall:tall)
        if relation,let answer,answer.kind == .formula,["v","Q","C"].contains(answer.value),
           let target=GridLatin.alternate(g,word:ocr,math:equation,value:answer.value,tall:tall) {
            return (.formula,target,"核对变量 "+target+" 和 "+answer.value)
        }
        return answer
    }
    /// Thin, subpixel-shifted PencilKit strokes can be lighter than the usual
    /// cutoff along a complete arc. Only reconsider a weak, clipped script in
    /// its own lane. Never rescan a body letter, a chemical token or a lock.
    private func faintScript(_ page:Gray,in q:Box,sample:CellGrid.Sample,crop:Gray,first:Answer?,
                             initialValue:Bool,loop:Bool?)throws->(Answer,Box)? {
        let b=sample.box,lower=sample.slot == .lower
        if lower {
            // An explicit v or a length L inside a multi-row fraction can
            // support an initial value. A point label or lone O cannot.
            guard initialValue,loop != false,first?.value=="O" || first?.value=="C" ||
                  (loop==true && first==nil) else {return nil}
        } else {
            guard sample.slot == .upper,b.width*2<b.height,
                  first==nil || (first?.note.isEmpty==false && first?.value.count==1 &&
                     first?.value.first?.isNumber==false && first?.value.first?.isLetter==false) else {return nil}
        }
        guard crop.inkBox(below:90)==nil else {return nil}
        let lane=Box(q.l+q.width*62/100,lower ? q.cy:q.t,q.r,lower ? q.b:q.cy)
        guard let wider=page.inkBox(lane,below:235),wider != b,wider.shared(b)==b,
              wider.l>lane.l,wider.r<lane.r,wider.t>lane.t,wider.b<lane.b,
              wider.height*100<=q.height*42 else {return nil}
        let full=page.crop(wider,margin:max(3,wider.height/9)).normalized(cleanPaper:false)
        if lower {
            guard wider.height*5>=wider.width*6,let ring=full.inkBox(below:185),
                  !GreekSymbols.letterOval(full,ring) else {return nil}
            // A path can be closed even if an arc vanished during rasterization.
            // Only a physically closed, narrow lower index belonging to L can
            // use this route. Still require the complete crop to read O or 0.
            if loop==true {
                let value=try words.read(full).value
                guard value=="O" || value=="0" else {return nil}
                return ((.formula,"0","核对原长下标 0 或 O"),wider)
            }
            guard Self.ovalIndex(full,ring) else {return nil}
            // Reuse the original two model readings. Only their geometric
            // cross-check gets the missing light pixels.
            let text=try words.read(crop)
            guard text.value=="O" || text.value=="0",
                  let answer=Self.choose(full,ocr:text,math:try math.read(crop),mode:.physics,script:true),
                  answer.value=="0" else {return nil}
            return (answer,wider)
        }
        guard wider.width>=2*b.width else {return nil}
        let text=try words.read(full)
        guard text.score>0.95,text.value.count==1,text.value.first?.isNumber==true,
              let answer=Self.choose(full,ocr:text,math:try math.read(full),mode:.physics,script:true),
              answer.value==text.value else {return nil}
        return ((.formula,answer.value,"核对浅色上标"),wider)
    }
    func parse(_ page:Gray,grid:CellGrid,mode:CellMode,locked:Set<CellMark>,assist:Bool) throws -> InkPage {
        let fields=grid.equationFields(page,fixed:locked)
        let labels=Set(fields.map(\.at))
        let scan=grid.scan(page,fixed:locked,fields:fields)
        let regular=labels.isEmpty ? scan.tiles:scan.tiles.filter{!labels.contains($0.at)}
        let grid=grid.resolving(regular,on:page,mathOnly:mode.math)
        let ordinary=regular.filter{grid.role($0.at)==nil}
        let related=GridWords.relationCells(page,tiles:ordinary)
        // Keep word-length thresholds and Han boundaries local to one pitch.
        // Each ordinary tile enters at most one group, with one shared reader.
        let eligible=regular.prefix(180).filter{grid.role($0.at)==nil}
        var hints=[CellAddress:String](),han=Set<CellAddress>()
        for (pitch,group) in Dictionary(grouping:eligible,by:{$0.at.pitch}) where group.count>=4 {
            let found=try GridWords.bilingual(page,grid:grid,tiles:group,reader:words,mode:mode,
                                              related:related.filter{$0.pitch==pitch})
            hints.merge(found.words){_,letter in letter}
            han.formUnion(found.han)
        }
        var list=[Fragment](),skipped=scan.skipped
        var wideSigns=Set<CellAddress>()
        var prose=[CellAddress:Reading]()
        var alternateHan=[CellAddress:String](),possibleLatinA=Set<CellAddress>()
        for tile in scan.tiles.prefix(180) {
            try Task.checkCancellation()
            let out:[Fragment]=try autoreleasepool {
                let role=grid.role(tile.at)
                let pitch=grid.pitch(at:tile.at)
                let contextual:CellMode
                let label=fields.first{$0.at==tile.at}
                if label != nil {contextual = .physics}
                else if let role {contextual = role == .math && mode == .greek ? .greek:.physics}
                else {contextual = mode == .auto && related.contains(tile.at) && !han.contains(tile.at) ? .physics:mode}
                var samples=grid.samples(tile,on:page,mode:contextual)
                let ink=tile.ink,q=tile.box
                if assist,mode == .physics || mode == .auto,role==nil || role == .math,
                   tile.fixed.isEmpty,ink.height*10>ink.width*9,abs(ink.cy-q.cy)*5<=q.height,
                   ink.width*5>=q.width,ink.height*4<=q.height*3,(ink.cx-q.l)*5<=q.width*3,
                   Self.parallelBars(page,ink,wide:true) {
                    if samples.isEmpty,role == .math {samples=[.init(slot:.base,box:ink)]}
                    if samples.count==1,!samples[0].slot.isScript {wideSigns.insert(tile.at)}
                }
                var hint=tile.fixed.isEmpty ? hints[tile.at]:nil
                if hint==nil,tile.fixed.isEmpty,!grid.mixedScripts,
                   contextual == .auto || contextual == .english,samples.map(\.slot)==[.whole] {
                    hint=try GridWords.lowMark(page,tile:tile,near:ordinary,reader:words)
                }
                if hint != nil {samples=[CellGrid.Sample(slot:.whole,box:tile.ink)]}
                var initial:Reading?
                if contextual == .auto && tile.fixed.isEmpty && hint==nil {
                    let all=page.crop(tile.ink,margin:max(3,tile.ink.height/9))
                    let ocr=try words.read(all)
                    if ocr.value.hasHan && ocr.value.count==1 && ocr.score>0.70 && !"一二十口工".contains(ocr.value) {
                        samples=[CellGrid.Sample(slot:.whole,box:tile.ink)]
                    }
                    if samples.count==1 {initial=ocr}
                }
                var parts=[Fragment]()
                for sample in samples {
                    try Task.checkCancellation()
                    var b=sample.box
                    var crop=sample.isolated ?? page.crop(b,margin:max(3,b.height/9))
                    let script=sample.slot.isScript
                    let replacingBase=sample.slot == .base && tile.fixed.contains(where:{$0.isScript})
                    let symbolMode=sample.slot == .base && (contextual == .auto || (replacingBase && contextual != .greek))
                    let type:CellMode=script || symbolMode ? .physics:contextual
                    var answer:Answer?
                    // A capital in a numerator or denominator occupies
                    // about half as much page height as a full-cell letter.
                    let tall=b.height*100>=tile.box.height*(role?.splitHalves == true ? 32:58)
                    if let role {answer=try scientific(crop,role:role,slot:sample.slot,mode:type,tall:tall)}
                    else if let hint {answer=(.text,hint,"")}
                    else {
                        if assist,type == .chinese,sample.slot == .whole {initial=try words.read(crop)}
                        let relation=assist && mode != .greek && type == .physics && label==nil &&
                            tile.fixed.isEmpty && sample.slot == .whole && related.contains(tile.at)
                        answer=try read(crop,mode:type,script:script,tall:tall,prior:initial,relation:relation)
                        if type == .auto,!grid.mixedScripts,sample.slot == .whole,let initial,
                           !related.contains(tile.at),answer?.kind != .text {
                            prose[tile.at]=initial
                        }
                        if assist,type == .physics,mode != .greek,role==nil,label==nil,tile.fixed.isEmpty,
                           sample.slot == .whole,answer?.value == #"\alpha"#,answer?.note.isEmpty==false,
                           related.contains(tile.at) {
                            // Reuse the two cached predictions for this same crop.
                            let text=try words.read(crop),symbol=try math.read(crop)
                            if text.value=="a",text.score>=0.95,symbol.score<0.70 {
                                possibleLatinA.insert(tile.at)
                            }
                        }
                        if assist,tile.fixed.isEmpty,sample.slot == .whole,answer?.kind == .text,
                           let next=initial?.secondHan,initial?.value==answer?.value {alternateHan[tile.at]=next}
                    }
                    if script && assist && (role==nil || role == .math) && (contextual == .physics || contextual == .auto) {
                        let velocity:Bool,length:Bool
                        if tile.fixed.contains(.base) {
                            velocity=grid.fixedVelocityBases.contains(tile.at)
                            length=grid.fixedFractionLengths.contains(tile.at) && grid.inStack(tile.at)
                        } else {
                            let owner=parts.first{$0.cell?.slot == .base && $0.kind == .formula}?.latex
                            velocity=owner=="v"
                            length=owner=="L" && grid.inStack(tile.at)
                        }
                        if let retry=try faintScript(page,in:tile.box,sample:sample,crop:crop,first:answer,
                                                     initialValue:velocity || length,
                                                     loop:length ? grid.lengthLoops?.contains(tile.at):nil) {
                            answer=retry.0
                            b=retry.1
                            crop=page.crop(b,margin:max(3,b.height/9))
                        }
                    }
                    let kind=answer?.kind ?? .ink
                    let value=answer?.value ?? ""
                    let slot:CellSlot = sample.slot == .whole && kind == .formula ? .base:sample.slot
                    var frame=grid.frame(tile.at,slot:slot)
                    if label?.centered==true {frame.origin.y+=pitch*0.5/grid.size.height}
                    let box=b.rect.applying(.init(scaleX:1/CGFloat(page.width),y:1/CGFloat(page.height)))
                    let mark=CellMark(at:tile.at,slot:slot)
                    parts.append(Fragment(kind:kind,text:kind == .text ? value:"",latex:kind == .formula ? value:"",
                        note:answer?.note ?? "此格未辨清，留原笔迹",source:crop.png() ?? Data(),
                        frame:frame,cell:mark,inkFrame:box,role:role))
                }
                if assist && contextual != .greek && (role==nil || role == .math),let j=parts.firstIndex(where:{$0.cell?.slot == .base && $0.kind == .formula}),
                   parts.contains(where:{$0.cell?.slot == .upper && $0.latex=="2"}) {
                    let v=parts[j].latex
                    var capital=false
                    if role == .math && v=="X",let b=samples.first(where:{$0.slot == .base})?.box {
                        capital=GreekSymbols.distinctShape(page,b,"Xx")=="X"
                    }
                    if !capital && (v=="X" || v == #"\times"#) && parts[j].originalFrame.height*grid.size.height < 0.59*pitch {
                        parts[j].latex="x";parts[j].note="核对 x 或 X 的平方"
                    }
                    let frame=parts[j].originalFrame
                    let small=frame.height*grid.size.height < 0.58*pitch
                    let ambiguousV=v=="V" && parts[j].showCheck && frame.width*grid.size.width*8>frame.height*grid.size.height*7
                    let similarGreek=parts[j].showCheck && [#"\nu"#,#"\upsilon"#].contains(v)
                    if small && (ambiguousV || similarGreek),
                       parts.contains(where:{$0.cell?.slot == .lower && $0.latex=="0"}) {
                        parts[j].latex="v";parts[j].note="核对初速度 v、电压 V 或希腊字母 ν、υ"
                    }
                }
                // Never display a free-floating exponent when we couldn't read its base.
                if parts.contains(where:{$0.cell?.slot == .base && $0.kind == .ink}) {
                    for i in parts.indices {parts[i].kind = .ink;parts[i].note="主符号未辨清，留原笔迹"}
                }
                return parts
            }
            if out.isEmpty {skipped+=1}
            list+=out
        }
        // Never start a relation from a possible 二. In automatic mode require
        // an explicit math cell or independently recognized operands on both sides.
        if !wideSigns.isEmpty {
            let operands=Set(list.compactMap { f -> CellAddress? in
                guard f.kind == .formula,let mark=f.cell,mark.slot == .base,
                      !wideSigns.contains(mark.at),f.latex.count==1,
                      let c=f.latex.first,c.isASCII,c.isLetter || c.isNumber else {return nil}
                return mark.at
            })
            for i in list.indices {
                guard let at=list[i].cell?.at,wideSigns.contains(at),
                      mode == .physics || list[i].role == .math ||
                      (operands.contains(at.offset(col:-1)) && operands.contains(at.offset(col:1))) else {continue}
                list[i].kind = .formula;list[i].latex="=";list[i].text="";list[i].note="核对等号与二"
                list[i].cell=CellMark(at:at,slot:.base)
                list[i].frame=grid.frame(at,slot:.base)
            }
        }
        if assist,scan.tiles.count<=180,mode == .auto || mode == .physics {
            try GridNumbers.resolve(&list,on:page,tiles:ordinary,grid:grid,locked:locked,reader:words)
        }
        if !prose.isEmpty {
            GridWords.resolveProse(&list,readings:prose,grid:grid,locked:locked)
        }
        if assist,(mode == .auto || mode == .chinese),!grid.mixedScripts,scan.tiles.count<=180 {
            try GridHan.resolve(&list,on:page,tiles:ordinary,grid:grid,locked:locked,reader:words)
        }
        if !alternateHan.isEmpty,list.count>=4,(mode == .auto || mode == .chinese),scan.tiles.count<=180 {
            GridWords.resolveHan(&list,alternates:alternateHan,titles:library.hanTitles)
        }
        var result=InkPage.gridded(list,skipped:skipped,truncated:scan.tiles.count>180)
        if assist && mode != .english && mode != .chinese && mode != .greek {
            for i in result.rows.indices {
                // A band must neither enter nor suppress a neighbouring
                // ordinary relation. Keep the catalogue on its own side.
                let row=result.rows[i]
                var start=0
                for j in 0...row.count {
                    if j<row.count,let mark=row[j].cell,grid.role(mark.at)==nil,
                       row[j].kind != .text {continue}
                    if j-start>=4 {
                        var region=Array(row[start..<j])
                        improve(&region,grid:grid,possibleLatinA:possibleLatinA)
                        result.rows[i].replaceSubrange(start..<j,with:region)
                    }
                    start=j+1
                }
            }
            GridFunctions.resolve(&result,mode:mode)
        }
        return result
    }
    /// A matching relation may resolve case when all its variables are new.
    /// Never allow the catalogue to add, delete or reorder a cell or its scripts.
    private func improve(_ row:inout [Fragment],grid:CellGrid,possibleLatinA:Set<CellAddress>) {
        guard row.count>=4,row.count<=32,row.allSatisfy({$0.kind == .formula}),
              row.contains(where:{$0.latex=="="}),let start=row.first?.cell?.at.col,
              let end=row.last?.cell?.at.col,end-start+1==Set(row.map{$0.cell?.at.col}).count else {return}
        var candidate=row
        // A weak alpha and a strong Latin reading can only break a tie in
        // a complete, exact, unambiguous catalogue match. Do not touch an
        // isolated symbol, another sign, a different index or Greek mode.
        if !possibleLatinA.isEmpty {
            let positions=row.indices.filter { j in
                guard let mark=row[j].cell,mark.slot == .base else {return false}
                return possibleLatinA.contains(mark.at) && row[j].latex == #"\alpha"#
            }
            if positions.count==1,let j=positions.first {
                var latin=row
                latin[j].latex="a"
                let key=EquationSpelling.key(String(InkPage.transcription(latin).dropFirst().dropLast()))
                if let entries=library.byCase[key.lowercased()],entries.count==1,entries[0].key==key {
                    row[j].latex="a";row[j].note="核对字母 a 和希腊字母 α"
                    return
                }
            }
        }
        // Some italic v shapes are also Greek nu/upsilon. Reconsider one
        // ambiguous base only on a complete, unique catalogue match. Operators,
        // indices, and the user's own variable choices remain untouched.
        let uncertain=row.indices.filter{ j in
            row[j].showCheck && row[j].cell?.slot == .base &&
                [#"\nu"#,#"\upsilon"#].contains(row[j].latex) &&
                row.contains(where:{$0.cell?.at==row[j].cell?.at && $0.cell?.slot == .upper})
        }
        if uncertain.count==1,let i=uncertain.first {candidate[i].latex="v"}
        let formula=String(InkPage.transcription(candidate).dropFirst().dropLast())
        var result=library.adjust(formula,ocr:"")
        if uncertain.count==1,let i=uncertain.first {
            let key=EquationSpelling.key(formula)
            if let matches=library.byCase[key.lowercased()],matches.count==1,
               matches[0].key==EquationSpelling.key(result.tex) {
                if result.note.isEmpty {result.note="核对速度 v、希腊字母 ν 和 υ"}
            } else {
                // A reversed direction can flip a term in a worksheet. Only
                // propose the disputed letter. Never copy the sign, values
                // or exponent from the related equation.
                guard library.hasOppositeTerm(key),let sample=try? Gray.decode(row[i].source),
                      let box=sample.inkBox(below:185),GreekSymbols.distinctShape(sample,box,"vV")=="v" else {return}
                row[i].latex="v";row[i].note="保留原式正负号，核对 v、ν 或 υ"
                return
            }
        }
        guard !result.note.isEmpty else {return}
        let original=EquationSpelling.key(formula),corrected=EquationSpelling.key(result.tex)
        guard original.lowercased()==corrected.lowercased(),original.count==corrected.count else {return}
        var k=0
        for j in row.indices {
            if row[j].cell?.slot.isScript==true {k+=1}
            let key=EquationSpelling.key(candidate[j].latex)
            defer {k+=key.count}
            if key.count==1,candidate[j].latex.count==1, k<corrected.count {
                let target=String(corrected[corrected.index(corrected.startIndex,offsetBy:k)])
                if let mark=row[j].cell,mark.slot == .base,row[j].latex != target,target.first?.isLetter==true,
                   key.lowercased()==target.lowercased() {
                    let original=row[j].latex
                    if original.count==1,original.first?.isUppercase==true,target.first?.isLowercase==true {
                        let tall=row[j].originalFrame.height*grid.size.height >= 0.58*grid.pitch(at:mark.at)
                        if !GridLatin.allowsLowering(row[j],tall:tall) {continue}
                    }
                    row[j].latex=target
                    row[j].note=result.note
                }
            }
        }
    }
}

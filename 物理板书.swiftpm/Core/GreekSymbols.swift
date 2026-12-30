import Foundation
import CoreGraphics
import CoreText

/// A single cell in the physics grid, never a text line or complete equation.
/// Keep the two readings independent. Shape evidence can break a tie, but a
/// Latin homograph doesn't turn into Greek just because it has a Greek name.
enum GreekSymbols {
    static let palette:[(symbol:String,tex:String)] = {
        let lower = "αβγδεζηθικλμνξοπρστυφχψω"
        let upper = "ΑΒΓΔΕΖΗΘΙΚΛΜΝΞΟΠΡΣΤΥΦΧΨΩ"
        let basic = "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau upsilon phi chi psi omega".split(separator:" ").map(String.init)
        let variants = ["epsilon","vartheta","varpi","varrho","varsigma","phi","varkappa"]
        let symbols = lower+upper+"ϵϑϖϱςϕϰ"
        let names = basic.map{ $0=="epsilon" || $0=="phi" ? "var"+$0 : $0 }
            + basic.map{ $0.prefix(1).uppercased()+$0.dropFirst() } + variants
        return zip(symbols,names).map{(String($0),"\\"+$1)}
    }()
    private static let commands = Dictionary(uniqueKeysWithValues:palette.map{($0.symbol,$0.tex)})
    private static let unicode = Dictionary(uniqueKeysWithValues:palette.map{($0.tex,$0.symbol)})
    private static let variants = ["ϵ":"ε","ϕ":"φ","ϑ":"θ","ϖ":"π","ϱ":"ρ","ς":"σ","ϰ":"κ"]
    private static let equivalent = ["µ":"μ","Ω":"Ω","∆":"Δ","ϐ":"β","ϴ":"Θ","ϲ":"ς","\\varTheta":"Θ","\\vupsilon":"υ"]
    private static let lookalikes = [
        "A":"Α","B":"Β","E":"Ε","Z":"Ζ","H":"Η","I":"Ι","K":"Κ","M":"Μ","N":"Ν",
        "O":"Ο","P":"Ρ","T":"Τ","Y":"Υ","X":"Χ","o":"ο"
    ]
    private static let ambiguous = [
        "α":"a","β":"B","γ":"y","δ":"d 或 8","ε":"e","ζ":"z","η":"n","θ":"0 或 Θ","ι":"i 或 l",
        "κ":"k","λ":"Λ","μ":"u","ν":"v","ξ":"ζ","ο":"o","π":"Π","ρ":"p","σ":"o","τ":"t",
        "υ":"u","φ":"Φ","χ":"x","ψ":"Ψ","ω":"w","Γ":"T","Δ":"三角形",
        "Θ":"θ 或 0","Λ":"λ","Ξ":"三条横线","Π":"π 或连乘号","Σ":"求和号","Φ":"φ","Ψ":"ψ","Ω":"O"
    ]
    private static let similar = [
        "a":"α","b":"β","y":"γ","e":"ε","n":"η","l":"ι","k":"κ","u":"μ","v":"ν","w":"ω",
        "p":"ρ","r":"ρ","s":"σ","t":"τ","x":"χ","z":"ζ","V":"ν","U":"υ","W":"ω","L":"Λ"
    ]
    private static func compact(_ value:String) -> String {
        var s=value.filter{!$0.isWhitespace && $0 != "$"}
        guard s.count<=62 else {return ""}
        for _ in 0..<3 {
            if s.hasPrefix("{") && s.hasSuffix("}") { s=String(s.dropFirst().dropLast());continue }
            if let wrapper=["\\mathrm{","\\mathit{","\\mathbf{","\\boldsymbol{","\\mathsf{","\\text{","\\operatorname{"].first(where:{s.hasPrefix($0)}),s.hasSuffix("}") {
                s=String(s.dropFirst(wrapper.count).dropLast());continue
            }
            break
        }
        return s
    }
    private static func greek(_ s:String)->String? {
        if commands[s] != nil {return s}
        if let v=unicode[s] ?? equivalent[s] {return v}
        if s.hasPrefix("\\up"), let v=unicode["\\"+s.dropFirst(3)] {return v}
        if s.count==1 {
            let alias=s.precomposedStringWithCompatibilityMapping
            if commands[alias] != nil {return alias}
        }
        return nil
    }
    private static func base(_ s:String)->String { variants[s] ?? s }
    private static func ascii(_ s:String)->String? {
        guard s.count==1,let c=s.first,c.isASCII,(c.isLetter || c.isNumber) else {return nil}
        return s
    }

    // Font outlines are obtained from this device. The cache holds only tiny
    // normalized distance maps of public glyphs. No user handwriting is saved.
    private struct Shape:Sendable {
        static let n=24
        let locations:[Int]
        let distance:[UInt8]
        let aspect:Float
        init?(_ ink:Gray, ratio:Float) {
            let n=Self.n
            guard ink.width==n,ink.height==n,ratio>0.045,ratio<3.2 else {return nil}
            let points=ink.pixels.indices.filter{ink.pixels[$0]<171}
            guard points.count>=10,points.count<n*n*8/9 else {return nil}
            var field=[UInt8](repeating:18,count:n*n)
            for i in points {field[i]=0}
            for i in field.indices {
                let x=i%n
                if x>0 {field[i]=min(field[i],field[i-1]+3)}
                if i>=n {
                    field[i]=min(field[i],field[i-n]+3)
                    if x>0 {field[i]=min(field[i],field[i-n-1]+4)}
                    if x<n-1 {field[i]=min(field[i],field[i-n+1]+4)}
                }
            }
            for i in field.indices.reversed() {
                let x=i%n
                if x<n-1 {field[i]=min(field[i],field[i+1]+3)}
                if i<field.count-n {
                    field[i]=min(field[i],field[i+n]+3)
                    if x>0 {field[i]=min(field[i],field[i+n-1]+4)}
                    if x<n-1 {field[i]=min(field[i],field[i+n+1]+4)}
                }
            }
            distance=field; locations=points; aspect=log(ratio)
        }
        func cost(_ other:Shape)->Float {
            var a=0,b=0
            for i in locations {a+=Int(other.distance[i])}
            for i in other.locations {b+=Int(distance[i])}
            return (Float(a)/Float(locations.count)+Float(b)/Float(other.locations.count))/6
                + 0.82*min(1.65,abs(aspect-other.aspect))
        }
        static func glyph(_ ch:String,font:CTFont)->Shape? {
            guard var code=ch.utf16.first else {return nil}
            var glyph:CGGlyph=0
            guard CTFontGetGlyphsForCharacters(font,&code,&glyph,1),glyph != 0,
                  let path=CTFontCreatePathForGlyph(font,glyph,nil) else {return nil}
            let box=path.boundingBoxOfPath
            guard box.width>0 && box.height>0 else {return nil}
            var image=Gray(n,n)
            let drawn=image.pixels.withUnsafeMutableBytes{ ptr -> Bool in
                guard let ctx=CGContext(data:ptr.baseAddress,width:n,height:n,bitsPerComponent:8,
                    bytesPerRow:n,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else {return false}
                ctx.scaleBy(x:CGFloat(n)/box.width,y:CGFloat(n)/box.height)
                ctx.translateBy(x:-box.minX,y:-box.minY)
                ctx.setFillColor(gray:0,alpha:1); ctx.addPath(path);ctx.fillPath()
                return true
            }
            return drawn ? Shape(image,ratio:Float(box.width/box.height)):nil
        }
    }
    private static let bank:[(String,Shape)] = {
        let characters=palette.map(\.symbol)+Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789").map(String.init)
        var shapes=[(String,Shape)]()
        for name in ["TimesNewRomanPSMT","TimesNewRomanPS-ItalicMT","ArialMT","Arial-ItalicMT","STIXTwoMath-Regular"] {
            let font=CTFontCreateWithName(name as CFString,74,nil)
            guard CTFontCopyPostScriptName(font) as String == name else {continue}
            for ch in characters {
                if let shape=Shape.glyph(ch,font:font) {shapes.append((ch,shape))}
            }
        }
        return shapes
    }()
    private static func scores(_ g:Gray,_ box:Box)->[String:Float] {
        guard let grid=try? g.crop(box).resized(Shape.n,Shape.n),
              let input=Shape(grid,ratio:Float(box.width)/Float(box.height)) else {return [:]}
        var best=[String:Float]()
        for (name,pattern) in bank {
            let value=pattern.cost(input)
            if value<best[name,default:Float.infinity] {best[name]=value}
        }
        return best
    }
    // A focused second reading for characters that lose their case or
    // alphabet in an isolated cell. Use only fonts already on the device.
    private static let pairs:[(String,Shape)] = {
        let symbols=Set("0OoΟοκΚΦφϕΠπuUvVsSνυxXyYzZIl1wWωpPρλΛ".map(String.init))
        var shapes=bank.filter{symbols.contains($0.0)}
        for name in ["Baskerville-Italic","HelveticaNeue","Palatino-Italic","Georgia-Italic","STIXGeneral-Italic"] {
            let font=CTFontCreateWithName(name as CFString,74,nil)
            guard CTFontCopyPostScriptName(font) as String == name else {continue}
            for ch in symbols {
                if let shape=Shape.glyph(ch,font:font) {shapes.append((ch,shape))}
            }
        }
        return shapes
    }()
    private static func pairCosts(_ g:Gray,_ box:Box,_ choices:String)->[String:Float] {
        // Enlarging a tiny letter would give artificial weight to a few
        // pixels. Leave these to the two sequence readers.
        let stem=choices=="Il1" && box.height>=Shape.n && box.width>=8
        guard stem || min(box.width,box.height)>=Shape.n,
              let grid=try? g.crop(box).resized(Shape.n,Shape.n),
              let input=Shape(grid,ratio:Float(box.width)/Float(box.height)) else {return [:]}
        var best=[String:Float]()
        for (name,pattern) in pairs where choices.contains(name) {
            let value=pattern.cost(input)
            if value<best[name,default:Float.infinity] {best[name]=value}
        }
        return best
    }
    /// No decision if two outlines are nearly identical. Never identify a
    /// symbol outside the small group already suggested by the recognizers.
    static func distinctShape(_ g:Gray,_ box:Box,_ choices:String,
                              limit:Float=0.16,lead:Float=0.04)->String? {
        let ranked=pairCosts(g,box,choices).sorted{$0.value<$1.value}
        guard ranked.count==choices.count,ranked.count>=2,
              ranked[0].value<limit,ranked[0].value+lead<ranked[1].value else {return nil}
        return ranked[0].key
    }
    static func letterOval(_ g:Gray,_ box:Box)->Bool {
        let costs=pairCosts(g,box,"Oo0")
        guard let big=costs["O"],let small=costs["o"],let zero=costs["0"] else {return false}
        return min(big,small)<0.16 && min(big,small)+0.04<zero
    }
    /// Only used for an explicitly handwritten differential when the
    /// formula model reports a wedge. Keep capitals and close ties unchanged.
    static func lowercaseV(_ g:Gray,_ box:Box)->Bool {
        guard min(box.width,box.height)>=Shape.n else {return false}
        let costs=scores(g,box)
        guard let lower=costs["v"],let upper=costs["V"] else {return false}
        return lower<0.30 && lower+0.09<upper
    }
    /// Keeping an already recognized capital needs less evidence than
    /// changing a student's spelling to a different letter.
    static func supportsCapital(_ g:Gray,_ box:Box,_ letter:String)->Bool {
        let costs=pairCosts(g,box,letter+letter.lowercased())
        guard let upper=costs[letter],let lower=costs[letter.lowercased()] else {return false}
        return upper<0.16 && upper<=lower
    }
    #if GREEK_METRICS
    static func metrics(_ image:Gray)->[String:Float] {
        guard let box=image.inkBox(below:181) else {return [:]}
        return scores(image,box)
    }
    #endif
    /// Preserve an uncertain Latin variable by returning nil. The explicitly
    /// selected Greek tool may propose a homograph with a review note.
    static func resolve(_ image:Gray, math:Reading, ocr:Reading, preferGreek:Bool) -> (tex:String, note:String)? {
        let g=image.normalized(cleanPaper:false)
        guard let box=g.inkBox(below:181),box.width>1,box.height>=4,box.area>=18 else {return nil}
        let f=compact(math.value),t=compact(ocr.value)
        let a=greek(f),b=greek(t)
        func result(_ symbol:String,_ review:Bool)->(tex:String,note:String)? {
            guard let tex=commands[symbol] else {return nil}
            if !review {return (tex,"")}
            let other=ambiguous[base(symbol)] ?? lookalikes.first(where:{$0.value==symbol})?.key
            return (tex,other.map{"核对希腊字母 \(symbol) 和 \($0)"} ?? "核对希腊字母 \(symbol)")
        }
        if let a, a==b && math.score>0.70 && ocr.score>0.55 {
            let review=math.score<0.85 || ocr.score<0.7 || "νροιυ".contains(a) || lookalikes.values.contains(a)
            return result(a,review)
        }
        let fm=ascii(f),to=ascii(t)
        if preferGreek {
            if (t != "n" || ocr.score<0.90),
               let symbol=barSymbol(g,box,formula:f,text:t) {return result(symbol,true)}
            let group:String?
            let symbols:Set<String>=[a ?? "",b ?? ""]
            if !symbols.isDisjoint(with:["π","Π"]) {group="πΠ"}
            else if !symbols.isDisjoint(with:["Φ","φ","ϕ"]) {group="Φφϕ"}
            else if to=="K" || a=="κ" || b=="κ" {group="κΚ"}
            else if a=="λ" || a=="Λ" || b=="λ" || b=="Λ" || t=="入" {group="λΛ"}
            else if to=="O" && (math.score<0.65 || ocr.score<0.65) || to=="0" && fm=="O" {group="οΟ0"}
            else {group=nil}
            if let group,let best=distinctShape(g,box,group),best != "0" {return result(best,true)}
            if group=="Φφϕ",b=="φ",a==nil,
               distinctShape(g,box,"Φφϕ",limit:0.33,lead:0.15)=="ϕ" {return result("ϕ",true)}
            if to=="0" && fm=="O" {return nil}
        }
        // Both decoders reading Latin (especially v/V, p/P or w/W) is not
        // evidence of Greek, even for a glyph exactly matching a Greek font.
        if !preferGreek && a==nil && b==nil {
            if fm != nil && to != nil {return nil}
            if [#"\sum"#,#"\prod"#,#"\equiv"#,#"\in"#,#"\infty"#,#"\partial"#,#"\int"#].contains(f) ||
                ["∑","∏","∞","∈","∫","∂"].contains(t) {return nil}
        }
        if preferGreek {
            if to?.first?.isNumber==true && ocr.score>=0.84 && (a==nil || math.score<0.75) {return nil}
            if fm?.first?.isNumber==true && math.score>=0.82 && b==nil {return nil}
        }
        let distances=scores(g,box)
        let nearest=distances.filter{commands[$0.key] != nil}.min{
            $0.value==$1.value ? $0.key<$1.key : $0.value<$1.value
        }
        let latin=distances.filter{commands[$0.key] == nil}.values.min() ?? 0
        func cost(_ ch:String)->Float { distances[ch] ?? .infinity }
        // Do not turn a clear Latin letter or digit into Greek in automatic
        // mode when the text reader and the outline both support it.
        if !preferGreek,let to,let a,ocr.score>=0.94,ocr.score>math.score+0.05 {
            let plain=min(cost(to),cost(to.lowercased()))
            if plain<0.50 && plain<=cost(a)+0.01 {return nil}
        }
        // A capital T, Y etc. does not prove a Greek variable. Keep the
        // Latin reading when its outline is as good as the Greek choice.
        if let to,let a,let other=lookalikes[to],ocr.score>=0.78,
           other==a || cost(to)+0.10<cost(a) && cost(to)<0.58 {
            return preferGreek ? result(other,true) : nil
        }
        if let fm,let b,lookalikes[fm]==b,math.score>=0.78 {
            return preferGreek ? result(b,true) : nil
        }
        // OCR tends to collapse both forms of phi. Preserve the variant in
        // the formula decoder when supported by the outline. Also check case.
        if let nearest,nearest.value<0.61,nearest.value<latin+0.03 {
            let candidate=nearest.key
            if let a,let b,base(a).lowercased()==base(b).lowercased(),
                base(a).lowercased()==base(candidate).lowercased(),
                math.score>=0.58 || ocr.score>=0.55 {
                // A tiny contour difference cannot decide case reliably.
                if a != b,abs(cost(a)-cost(b))<0.07 {
                    return result(math.score>ocr.score ? a : b,true)
                }
                return result(candidate,true)
            }
            if let a,b==candidate,nearest.value<0.34,nearest.value+0.25<cost(a) {
                return result(candidate,true)
            }
            if (a==candidate && math.score>=0.56) || (b==candidate && ocr.score>=0.55) {
                return result(candidate,true)
            }
            if let a,b==nil,math.score>=0.70,base(a)=="φ",candidate=="Φ",nearest.value+0.04<cost(a) {
                return result(candidate,true)
            }
        }
        if let symbol=b,ocr.score>=0.65 {return result(symbol,true)}
        if let symbol=a,math.score>=0.85 {return result(symbol,true)}
        if preferGreek,let fm,let to,fm.lowercased()==to.lowercased(),
           "wavpu".contains(fm),let suggested=similar[fm] {
            return result(suggested,true)
        }
        if let nearest,nearest.value<0.58 && nearest.value+0.20<latin {
            // A curly pi has a horizontal roof. Without it a supported
            // double curve can be omega, provided neither model said pi.
            if nearest.key=="ϖ",a==nil,b==nil,cost("ω")<0.55,cost("ω")+0.10<latin,
               g.inkBox(Box(box.l+box.width*2/5,box.t,box.r-box.width*2/5,box.t+box.height/5),below:185)==nil {
                return result("ω",true)
            }
            let strongLatin=(to != nil && ocr.score>0.50) || (fm != nil && math.score>0.50)
            let distinctive="αβδεζηθλμξπρσφψωΓΔΘΛΞΠΣΦΨΩ".contains(nearest.key)
            if preferGreek || !strongLatin || distinctive && nearest.value+0.24<latin {
                return result(nearest.key,true)
            }
        }
        guard preferGreek else {return nil}
        if let b,ocr.score>math.score {return result(b,true)}
        if let a {return result(a,true)}
        if let b {return result(b,true)}
        if let named=unicode["\\"+f] ?? unicode["\\"+t] {return result(named,true)}
        let primary=math.score>ocr.score ? fm ?? to : to ?? fm
        if let id=primary,id.first?.isNumber==true {return nil}
        // A handwritten lambda is often read as 入 in a Chinese OCR model.
        if t=="入",nearest?.key=="λ",cost("λ")<1 {return result("λ",true)}
        if let nearest,nearest.value<0.59, nearest.value<=latin+0.035 {
            let known=primary.flatMap{lookalikes[$0] ?? similar[$0]}
            if let known {
                if !lookalikes.values.contains(nearest.key),nearest.value+0.05<cost(known) {
                    return result(nearest.key,true)
                }
            } else {return result(nearest.key,true)}
        }
        if let id=primary,let symbol=lookalikes[id] ?? similar[id] {return result(symbol,true)}
        if let nearest,nearest.value<0.9 {return result(nearest.key,true)}
        return nil
    }

    /// The Greek tool can use the overhang of a top bar and the shape of
    /// both legs. A bare horizontal stroke, T or gamma lacks the second leg.
    private static func barSymbol(_ g:Gray,_ box:Box,formula:String,text:String)->String? {
        guard box.width>=16,box.height>=18 else {return nil}
        if formula == #"\equiv"# || text=="三" || formula == #"\Pi"# {
            var bars=0,blank=true,broad=0
            for y in box.t..<box.b {
                let stripe=g.inkBox(Box(box.l,y,box.r,y+1),below:185)
                if stripe==nil {blank=true;continue}
                if blank {bars+=1;blank=false}
                if let stripe,stripe.width*2>=box.width {broad+=1}
            }
            if bars==3 && broad>=3 {return "Ξ"}
        }
        guard [#"\Pi"#,#"\Gamma"#,#"\sq"#].contains(formula),
              text=="n" || text.contains("π") || text=="∏" else {return nil}
        let side=max(1,box.width/3)
        guard g.inkBox(Box(box.l,box.cy,box.l+side,box.b),below:185) != nil,
              g.inkBox(Box(box.r-side,box.cy,box.r,box.b),below:185) != nil,
              g.inkBox(Box(box.l+side,box.cy,box.r-side,box.b),below:185)==nil,
              let top=g.inkBox(Box(box.l,box.t,box.r,box.t+box.height/5),below:185),
              top.width*10>=box.width*9 else {return nil}
        let strong=(top.t..<top.b).contains { y in
            let count=(top.l..<top.r).filter { g.pixels[y*g.width+$0]<185 }.count
            return count*4>=box.width*3
        }
        guard strong else {return nil}
        if text=="n" && box.width*5>=box.height*4 && formula != #"\sq"# {return "π"}
        if text.contains("π"),text.count>1 {return "π"}
        if formula == #"\Pi"# && box.width*10>box.height*11,
           let mid=g.inkBox(Box(box.l,box.cy,box.r,box.cy+1),below:185),
           mid.width*4<=top.width*3 {return "π"}
        if text=="n" {return "Π"}
        return nil
    }
}

import Foundation

struct EquationEntry:Codable,Identifiable,Sendable {
    let id:String
    let unit:String
    let topic:String
    let zh:String
    let en:String
    let tex:String
    let aliases:[String]
}

final class EquationBook:Sendable {
    static let shared=EquationBook(assets:Assets.root)
    let entries:[EquationEntry]
    init(assets:URL) {
        let location=assets.appendingPathComponent("Edexcel.json")
        if let bytes=try? Data(contentsOf:location),let list=try? JSONDecoder().decode([EquationEntry].self,from:bytes) {
            entries=list
        } else {entries=[]}
    }
}

/// Normalize notation only. Keep case, signs, digits, nesting, subscripts and superscripts distinct.
enum EquationSpelling {
    private static let commands:[String:String] = [
        "sum":"∑","Sigma":"∑","Delta":"Δ","varDelta":"Δ","delta":"δ","theta":"θ","pi":"π","mu":"μ",
        "lambda":"λ","eta":"η","rho":"ρ","epsilon":"ε","varepsilon":"ε","sigma":"σ",
        "phi":"φ","varphi":"φ","Phi":"Φ","tau":"τ","omega":"ω","Omega":"Ω","nu":"ν",
        "sin":"sin","cos":"cos","tan":"tan","ln":"ln","log":"log","max":"max","min":"min",
        "sqrt":"√","left":"","right":"","displaystyle":"","textstyle":"","quad":"",
        "times":"×","cdot":"·","frac":"÷","dfrac":"÷","tfrac":"÷","ell":"ℓ",
        "approx":"≈","pm":"±","int":"∫","langle":"⟨","rangle":"⟩","infty":"∞"]
    private static let superGlyph=Array("⁰¹²³⁴⁵⁶⁷⁸⁹⁻⁺")
    private static let subGlyph=Array("₀₁₂₃₄₅₆₇₈₉₋₊")
    private static let numerals=Array("0123456789-+")
    static func key(_ raw:String,additionalCommands:[String:String]=[:])->String {
        var s=raw
        if s.contains("\\") {
            s=s.replacingRx(#"\\(?:mathrm|operatorname\*?|text|mathit|mathbf|mathcal)\s*\{([a-zA-Z]+)\}"#,"$1")
        }
        let a=Array(s)
        var out="",i=0
        while i<a.count {
            let c=a[i];i+=1
            if c.isWhitespace || c=="$" || c=="~" {continue}
            if c=="\\" && i<a.count {
                if ",;!: ".contains(a[i]) {i+=1;continue}
                let b=i
                while i<a.count && a[i].isASCII && a[i].isLetter {i+=1}
                let name=String(a[b..<i])
                out += commands[name] ?? additionalCommands[name.lowercased()] ?? ("\\"+name)
                continue
            }
            if let j=superGlyph.firstIndex(of:c) {out.append("^");out.append(numerals[j]);continue}
            if let j=subGlyph.firstIndex(of:c) {out.append("_");out.append(numerals[j]);continue}
            switch c {
            case "∆","△":out.append("Δ")
            case "−","–","－":out.append("-")
            case "＝":out.append("=")
            case "ϕ":out.append("φ")
            case "ϵ":out.append("ε")
            case "Σ":out.append("∑")
            case "∨":out.append("v")
            default:out.append(c)
            }
        }
        if out.contains("{"){out=out.replacingRx(#"([_\^])\{([a-zA-Z0-9])\}"#,"$1$2")}
        return out
    }
    static func typeset(_ s:String)->String {
        var result=s.replacingOccurrences(of:#"\varDelta"#,with:#"\Delta"#)
        for name in ["sin","cos","tan","ln","log"] {
            result=result.replacingOccurrences(of:"\\operatorname{"+name+"}",with:"\\"+name+" ")
            result=result.replacingOccurrences(of:"\\mathrm{"+name+"}",with:"\\"+name+" ")
        }
        return Physics.tidy(result)
    }
}

struct EquationIndex:Sendable {
    struct Candidate:Sendable {
        let id:String, title:String, tex:String, key:String
    }
    let all:[Candidate]
    let hanTitles:Set<String>
    let byCase:[String:[Candidate]]
    let volumes:[String:[Candidate]]
    init(_ book:EquationBook) {
        var candidates=[Candidate](),seen=Set<String>()
        for e in book.entries where e.unit != "DATA" {
            for tex in [e.tex]+e.aliases {
                let key=EquationSpelling.key(tex)
                guard key.contains("=") || key.contains("≈"), key.count>=4, seen.insert(key).inserted else {continue}
                candidates.append(Candidate(id:e.id,title:e.zh,tex:tex,key:key))
            }
        }
        all=candidates
        hanTitles=Set(book.entries.compactMap { e in
            e.unit != "DATA" && e.zh.count>=4 && e.zh.hasHan ? e.zh:nil
        })
        byCase=Dictionary(grouping:candidates,by:{$0.key.lowercased()})
        volumes=Dictionary(grouping:candidates,by:{Self.shape($0.key)})
    }
    // Only letters are variable here. A change to a digit, sign, exponent,
    // denominator structure or bracket is never an automatic catalogue edit.
    private static func shape(_ key:String)->String {
        String(key.map{$0.isLetter || $0=="∫" ? "a":$0})
    }
    private static func deltas(_ a:String,_ b:String)->[(Character,Character)] {
        zip(a,b).filter{$0 != $1}
    }
    func bonus(_ tex:String)->Float {
        if (!tex.contains("=") && !tex.contains("≈") && !tex.contains(#"\approx"#)) || tex.count>160 {return 0}
        let k=EquationSpelling.key(tex)
        guard let list=byCase[k.lowercased()] else {return 0}
        return list.contains(where:{$0.key==k}) ? 0.075:0.030
    }
    private func verbatim(_ key:String)->Candidate? {
        byCase[key.lowercased()]?.first(where:{$0.key==key})
    }
    /// Compare only one binary + or - in an otherwise identical equation.
    /// The caller can resolve a disputed letter, never substitute a formula.
    func hasOppositeTerm(_ key:String)->Bool {
        guard key.count<=80,key.filter({$0=="="}).count==1,
              key.filter({$0=="+" || $0=="-"}).count==1,
              key.hasRx(#"=[^=]+[A-Za-z0-9][+-][A-Za-z0-9]"#) else {return false}
        let opposite=key.map{ c -> Character in c=="+" ? "-" : c=="-" ? "+" : c }
        return verbatim(String(opposite)) != nil
    }
    private func caseStyle(_ key:String,hint:String)->Candidate? {
        guard let matches=byCase[key.lowercased()], !matches.contains(where:{$0.key==key}) else {return nil}
        let filtered=matches.filter{option in
            let changes=Self.deltas(key,option.key)
            // In particular M and m, Q and q can denote genuinely different bodies.
            return !changes.isEmpty && changes.count<=2 && changes.allSatisfy{ a,b in
                ("vuxpwsctif".contains(a.lowercased()) && a.lowercased()==b.lowercased()) ||
                (hint==option.key && !"mMqQ".contains(a))
            }
        }
        if filtered.count==1 {return filtered.first}
        return filtered.first(where:{$0.key==hint})
    }
    private func reconcile(_ key:String,hint:String)->Candidate? {
        guard key.contains("="),key.count<130 else {return nil}
        if verbatim(key) != nil {return nil}
        if let candidate=caseStyle(key,hint:hint) {return candidate}
        let options=volumes[Self.shape(key)] ?? []
        let matches=options.filter { candidate in
            let changes=Self.deltas(key,candidate.key)
            guard changes.count<=2,!changes.isEmpty else {return false}
            // Plain OCR omits the grouping braces of a simple terminal
            // radical. Never remove nested grouping or a fractional boundary.
            let plain=candidate.key.replacingRx(#"√\{([a-zA-Z0-9]+)\}$"#,"√$1")
            let supported=hint.count>=4 && (candidate.key.lowercased()==hint.lowercased() || plain.lowercased()==hint.lowercased())
            return changes.allSatisfy { a,b in
                if a.lowercased()==b.lowercased() {return "vuxpwsctif".contains(a.lowercased())}
                if a=="w" && b=="ω" && (hint.contains("ω") || key.contains("w^2")) {return true}
                if a=="τ" && b=="T" && hint.hasPrefix("T=") {return true}
                if supported && ["aQ","dh","dg","nh","cl","∫l","lI","Il","γv","νv","wv","Ωω"].contains(String(a)+String(b)) {return true}
                return false
            }
        }
        return matches.count==1 ? matches[0]:nil
    }
    /// A matching catalogue entry is insufficient on its own. Require both
    /// readers on the isolated numerator, plus case evidence on the left.
    func recoverNumerator(_ parsed:String,ocr:String,word:Reading,math:Reading)->String? {
        let hint=EquationSpelling.key(ocr)
        guard parsed.hasRx(#"^[A-Za-z]=\\(?:d|t)?frac\{[A-Za-z]\}\{[A-Za-z]\}$"#),
              bonus(parsed)==0,hint.hasRx(#"^[A-Za-z]="#),
              let lhs=hint.first,let old=parsed.first,old.lowercased()==lhs.lowercased(),
              word.score>0.90,math.score>0.60,
              word.value.tight==math.value.tight,word.value.tight.count==1,
              let letter=word.value.tight.first,letter.isASCII,letter.isLetter,
              let brace=parsed.firstIndex(of:"{") else {return nil}
        let n=parsed.index(after:brace)
        guard parsed[n].lowercased() != letter.lowercased() else {return nil}
        var candidate=parsed
        candidate.replaceSubrange(n...n,with:String(letter))
        candidate=String(lhs)+candidate.dropFirst()
        return verbatim(EquationSpelling.key(candidate))==nil ? nil : candidate
    }
    /// Preserve a complete high-confidence spelling agreed on by two readers.
    /// A flattened OCR line cannot vote on an unseen fraction denominator.
    func keepSpelling(_ value:String,adjusted:String,hint:String,confident:Bool)->String? {
        guard value != adjusted else {return nil}
        let key=EquationSpelling.key(EquationSpelling.typeset(value)),other=EquationSpelling.key(adjusted)
        guard key != other,key.lowercased()==other.lowercased() else {return nil}
        let words=EquationSpelling.key(hint)
        if key.hasRx(#"÷\{[A-Za-z]\}\{[A-Za-z]\}$"#),key.suffix(3) != other.suffix(3),
           words != other {return EquationSpelling.typeset(value)}
        if confident && key.replacingRx(#"[_^{}]"#,"")==words {return EquationSpelling.typeset(value)}
        return nil
    }
    /// Never infer the unit from the value of a physical constant. A gap in
    /// the image is also mandatory at the caller. Preserve the whole number.
    func spacedUnit(_ value:String,ocr:String)->String? {
        guard value.hasSuffix(#"\mathrm{mK}"#),value.contains("="),value.contains(where:{$0.isNumber}),
              ocr.hasRx(#"\bm\s+K\s*$"#),
              EquationSpelling.key(value).replacingRx(#"[_^{}]"#,"")==EquationSpelling.key(ocr) else {return nil}
        return String(value.dropLast(#"\mathrm{mK}"#.count)) + #"\,\mathrm{m\,K}"#
    }
    /// Restrict recognition assistance to one whole relation. Never overwrite
    /// the following numerical substitution or a student's own derivation.
    func adjust(_ parsed:String,ocr:String)->(tex:String,note:String) {
        let input=EquationSpelling.typeset(parsed)
        guard input.count<=320 else {return (input,"")}
        let hint=EquationSpelling.key(ocr)
        let key=EquationSpelling.key(input)
        if verbatim(key) != nil {return (input,"")}
        // A missing backslash can turn a typesetting directive into letters.
        // Require independent agreement on every remaining symbol, including
        // the sign, as well as an exact catalogue match.
        if Physics.leakedStyle(input),input.hasRx(#"^[a-zA-Z](?:boldsymbol|mathbf|mathrm|mathit|mathsf)="#) {
            let clean=input.replacingRx(#"^([a-zA-Z])(?:boldsymbol|mathbf|mathrm|mathit|mathsf)="#,"$1=")
            if hint==EquationSpelling.key(clean),let known=verbatim(hint) {
                return (known.tex,"去除了误读的排版指令，请核对变量和正负号")
            }
        }
        var head=input, suffix=""
        if let k=input.firstIndex(of:"="),let j=input[input.index(after:k)...].firstIndex(of:"=") {
            head=String(input[..<j]);suffix=String(input[j...])
        }
        let first=EquationSpelling.key(head)
        if let entry=reconcile(first,hint:hint) {
            return (entry.tex+suffix,"按「"+entry.title+"」核对变量和大小写")
        }
        // T and tau can look alike. Use only an unambiguous period prefix
        // supported by the independent OCR and preserve the entire radicand.
        if first.hasPrefix("τ=2π√"),hint.hasPrefix("T=2π√"),head.hasPrefix(#"\tau="#) {
            return ("T"+String(head.dropFirst(4))+suffix,"核对周期 T 与时间常量 τ")
        }
        // If the equation reader broke a formula but the independent text recognizer
        // returned a complete relation verbatim, allow recovery for short equations.
        guard suffix.isEmpty, hint.count>=4,hint.count<60,let clean=verbatim(hint),
              let equal=key.firstIndex(of:"="),let hintEqual=hint.firstIndex(of:"="),
              key.prefix(through:equal).lowercased()==hint.prefix(through:hintEqual).lowercased(),
              !key.hasRx(#"[0-9+\-±×÷√\^_]"#), !hint.hasRx(#"[0-9+\-±×÷√\^_]"#),
              key.hasSuffix("\\") || key.hasSuffix("=") || key.contains(#"\operatorname"#) else {return (input,"")}
        return (clean.tex,"已按文字结果恢复「"+clean.title+"」，请核对")
    }
    func suggestions(_ value:String,limit:Int=5)->[String] {
        let k=EquationSpelling.key(value).lowercased()
        guard k.count>=2,k.count<180 else {return []}
        let left=String(k.prefix(while:{$0 != "=" && $0 != "≈"}))
        var best=[String:Int]()
        for v in all {
            let other=v.key.lowercased()
            let common=zip(k,other).prefix(while:{$0==$1}).count
            let sameLHS = !left.isEmpty && (other.hasPrefix(left+"=") || other.hasPrefix(left+"≈"))
            let changes = Self.deltas(k,other).count+abs(k.count-other.count)
            guard sameLHS || (k.count>=4 && changes<=2) || common>=4 else {continue}
            let score=(sameLHS ? 45:0)+common*4-changes*2-abs(k.count-other.count)
            best[v.id]=max(score,best[v.id] ?? Int.min)
        }
        return best.sorted{a,b in a.value==b.value ? a.key<b.key:a.value>b.value}.prefix(limit).map(\.key)
    }
}

/// Search spellings are for the picker only. In particular, slash notation
/// and unmarked digits never enter the recognition or correction index.
struct FormulaSearch {
    let entry: EquationEntry
    private let words: String
    private let math: String
    // Retain Greek glyphs in the search key. Converting ξ and ψ to ASCII
    // made them match English fragments inside "maximum" and "epsilon".
    private static let greek: [String:String] = [
        "alpha":"α","beta":"β","gamma":"γ","delta":"δ","epsilon":"ε","zeta":"ζ",
        "eta":"η","theta":"θ","iota":"ι","kappa":"κ","lambda":"λ","mu":"μ",
        "nu":"ν","xi":"ξ","omicron":"ο","pi":"π","rho":"ρ","sigma":"σ",
        "tau":"τ","upsilon":"υ","phi":"φ","chi":"χ","psi":"ψ","omega":"ω",
        "varepsilon":"ε","vartheta":"θ","varphi":"φ","varrho":"ρ","varsigma":"σ","varpi":"π"
    ]
    private static let spelledGreek = Dictionary(uniqueKeysWithValues:
        greek.filter { !$0.key.hasPrefix("var") }.map { (Character($0.value),$0.key) })
    private let spelledMath:String
    private let greekWords:Set<String>
    private static let symbols: [Character:String] = [
        "−":"-","－":"-","×":"*","·":"*","⋅":"*","√":"sqrt","∝":"propto","∞":"infty","÷":"frac","∑":"sum","≈":"approx","⁄":"/","∕":"/","’":"'"
    ]

    private static func key(_ text: String) -> String {
        // Read Unicode scripts before compatibility folding turns them into
        // plain digits. A written v₂ and v² must remain distinguishable.
        let scripts=ScienceStyle.scripts(text.replacingOccurrences(of:"₁/₂",with:"_{1/2}"))
        let source=EquationSpelling.key(scripts,additionalCommands:greek).replacingOccurrences(of:#"\mathrm"#,with:"")
        var key = ""
        for c in source.precomposedStringWithCompatibilityMapping.lowercased() {
            if c.isWhitespace || "\\{},;~$".contains(c) { continue }
            if let symbol = symbols[c] { key.append(symbol) } else { key.append(c) }
        }
        return key
    }

    static func terms(_ query:String) -> [String] {
        // Keep spaced arithmetic together so the signs and digits remain
        // in order. Multi-word names and mixed topic queries use all terms.
        let input=query.contains("/") ? query.replacingRx(#"\s*([=/])\s*"#,"$1")
            .replacingRx(#"\(\s+"#,"(").replacingRx(#"\s+\)"#,")") : query
        return input.split(whereSeparator: \.isWhitespace).map { key(String($0)) }.filter { !$0.isEmpty }
    }

    private static func spelling(_ tex:String) -> String {
        var forms=[key(tex)]
        if tex.contains("frac") {
            var flat=EquationSpelling.key(tex,additionalCommands:greek).replacingRx(#"([_^])\{([^{}]+)\}"#,"$1$2")
            // Reduce the innermost pairs first, including (F/A)/(ΔL/L₀).
            // Only bundled catalogue entries go through this conversion.
            for _ in 0..<4 {
                let next=flat.replacingRx(#"÷\{([^{}]+)\}\{([^{}]+)\}"#,"$1/$2")
                if next==flat { break }
                flat=next
            }
            if !flat.contains("÷") { forms.append(key(flat)) }
        }
        let result=forms.joined(separator:" ")
        let bare=result.filter { !"^_".contains($0) }
        return result==bare ? result:result+" "+bare
    }

    init(_ entry:EquationEntry,unitLabel:String="") {
        self.entry=entry
        let labels=[entry.id,entry.zh,entry.en,entry.topic,entry.unit,unitLabel]
        words=labels.map(Self.key).joined(separator:" ")
        greekWords=Set(labels.joined(separator:" ").lowercased().split(whereSeparator:{!$0.isLetter})
            .compactMap{Self.greek[String($0)]})
        math=([entry.tex]+entry.aliases).map(Self.spelling).joined(separator:" ")
        spelledMath=math.map{Self.spelledGreek[$0] ?? String($0)}.joined()
    }

    func contains(_ term:String) -> Bool {
        if let greek=Self.greek[term] {
            return math.contains(greek) || words.contains(greek) || greekWords.contains(greek)
        }
        if math.contains(term) || words.contains(term) || greekWords.contains(term) { return true }
        if term.count>1 && spelledMath.contains(term) {return true}
        // Permit an explicit product where the catalogue juxtaposes
        // factors. Never discard an operator at the start/end of a query.
        let compact=term.contains("*")
            ? term.replacingRx(#"(?<=[\p{L}\d)])\*(?=[\p{L}\d(])"#,"") : term
        if compact != term && (math.contains(compact) || spelledMath.contains(compact)) {return true}
        guard compact.contains("/") else {return false}
        let flat=compact.filter { !"()".contains($0) }
        return math.contains(flat) || spelledMath.contains(flat)
    }
}

import Foundation

enum ContentKind:String, Codable, Sendable {case text, formula, ink}

struct Fragment:Codable, Identifiable, Sendable, Equatable {
    var id=UUID()
    var kind:ContentKind
    var text:String
    var latex:String
    var note:String
    var source:Data
    var frame:CGRect = .zero
    var vertical:Bool? = nil
    // A column is read top to bottom even after locking splits it into
    // individual upright glyphs. These keys carry no drawing geometry.
    var columnID:UUID? = nil
    var columnWord:UUID? = nil
    var inColumn:Bool {vertical==true || columnID != nil}
    var cell:CellMark? = nil
    var inkFrame:CGRect? = nil
    var inkColor:String? = nil
    var role:FormulaRole? = nil
    var originalFrame:CGRect {inkFrame ?? frame}
    var value:String {kind == .formula ? latex : text}
    var showCheck:Bool { !note.isEmpty }
    var copied:String {
        switch kind {
        case .text: return text
        case .formula: return "$"+latex+"$"
        case .ink: return ""
        }
    }
}
struct InkPage:Codable, Sendable {
    var rows:[[Fragment]]
    var truncated=false
    var outsideGrid:Int? = nil
    var empty:Bool { rows.allSatisfy{$0.isEmpty} }
    var reviewCount:Int { rows.joined().filter{$0.showCheck}.count }
    var plain:String {rows.map(Self.transcription).joined(separator:"\n")}
}
extension String {
    func hasRx(_ pat:String)->Bool {range(of:pat,options:.regularExpression) != nil}
    func replacingRx(_ pat:String,_ new:String) -> String { replacingOccurrences(of:pat,with:new,options:.regularExpression) }
    var tight:String {filter{!$0.isWhitespace}}
    var hasHan:Bool {hasRx(#"[\u3400-\u9FFF\uF900-\uFAFF]"#)}
    var academicWord:Bool {hasRx(#"[A-Za-z]{4,}"#)}
    var hasMath:Bool {hasRx(#"[=\^√≈+×÷∝≤≥⁰¹²³⁴⁵⁶⁷⁸⁹⁻₀-₉∫∑∆ΔΩωλ∂θπμϵ]"#)}
}

enum Physics {
    /// Four adjacent Latin letters can be an algebraic product or a script,
    /// not necessarily prose. Keep compact relations intact only when there
    /// is a separately verified two-stroke equals sign in the original ink.
    static func compactRelation(_ raw:String,lowerLabel:Bool=false)->Bool {
        guard !raw.hasHan,raw.academicWord,raw.count<150 else {return false}
        let terms=raw.split(separator:"=",omittingEmptySubsequences:false)
        guard (2...4).contains(terms.count),terms.dropFirst(2).allSatisfy({
            String($0).tight.hasRx(#"^[−+\-]?[0-9]+(?:\.[0-9]+)?$"#)
        }) else {return false}
        let left=String(terms[0]).trimmingCharacters(in:.whitespaces)
        let right=String(terms[1]).trimmingCharacters(in:.whitespaces)
        let label=lowerLabel && left.hasRx(#"^[a-zA-Z][a-z]{3,7}$"#)
        guard !right.isEmpty,label || left.hasRx(#"^(?:[A-Za-zα-ωΑ-Ω][A-Za-z0-9₀-₉²³]{0,2}|[∆Δα-ωΑ-Ω][a-zA-Z₀-₉0-9]{1,7})$"#) else {return false}
        if right.hasRx(#"[a-zA-Z]{4,}\s+[a-zA-Z]{2,}|\b[a-z]{4,}\b"#) {return false}
        return (label && right.hasRx(#"^[a-zA-Z]{1,3}$"#)) || right.hasRx(#"[0-9Α-Ωα-ω∆×÷√±−+^_]|[a-z][A-Z]|[A-Z][a-z]"#)
    }
    static func intactEquation(_ raw:String,on page:Gray,in box:Box)->Bool {
        guard compactRelation(raw,lowerLabel:true) else {return false}
        return PageLayout.hasEqualities(page,box,count:raw.filter{$0=="="}.count,
                                        requireLabel:!compactRelation(raw))
    }
    static func leakedStyle(_ value:String)->Bool {
        value.hasRx(#"(?<!\\)(?:boldsymbol|operatorname|mathbf|mathrm|mathcal|mathsf|mathit|mathbb|boxed)(?=[{=+\-^_])|^[a-zA-Z]ed\{[a-zA-Z]="#)
    }
    static func isProse(_ s:String)->Bool {
        if s.hasHan {return true}
        if s.contains("=") || s.contains("≈") {return false}
        return s.academicWord || s.hasRx(#"(?i)\b(?:the|an|of|to|in|is|and|per|new|for|let|at|if|or|on|as|by|was|can|you)\b"#)
    }
    static func valid(_ s:String)->Bool {
        guard !s.isEmpty, s.count<480, !s.contains("�"), !s.contains("_limits"), !s.hasPrefix("_"), !s.hasPrefix("^"), !s.hasPrefix(#"\_"#),
              !s.hasRx(#"\\(?:lefted|html|href|includegraphics|url|input|define|gdef|require|tag|class)|[\^_]\{[-+]?\}|\{\{\}\}"#)
        else {return false}
        // Escaped braces are printed characters, not TeX grouping tokens.
        // Treat a dangling escape as incomplete so another reading can win.
        var n=0,escaped=false
        for c in s {
            if escaped {escaped=false;continue}
            if c=="\\" {escaped=true;continue}
            if c=="{" {n+=1}
            if c=="}" {n-=1}
            if n<0 || n>25 {return false}
        }
        return n==0 && !escaped
    }
    /// Remove tokenization spaces without swallowing the next variable into a TeX command.
    static func tidy(_ raw:String) -> String {
        let s=raw.trimmingCharacters(in:.whitespacesAndNewlines)
            .replacingOccurrences(of:"−",with:"-")
        var result="",cmd=false,space=false,word=false
        for c in s {
            if c.isWhitespace {space=true;continue}
            if space && word && c.isLetter {result.append(" ");word=false;cmd=false}
            space=false
            if c=="\\" {cmd=true;word=false}
            else if cmd && c.isASCII && c.isLetter {word=true}
            else {word=false;cmd=false}
            result.append(c)
        }
        result=result.replacingRx(#"\^\{\{(-?\d+)\}\}"#,"^{$1}")
        if result.hasPrefix(#"\boxed{"#),result.last=="}" {
            let unboxed=String(result.dropFirst(7).dropLast())
            if valid(unboxed) {result=unboxed}
        }
        if result.hasSuffix(".") {result.removeLast()}
        return result
    }
    static func rank(_ m:Reading,_ line:String)->Float {
        let tex=tidy(m.value)
        guard valid(tex),!leakedStyle(tex) else {return -1}
        var q=m.score+0.09*m.lowest
        if line.contains("=") && !tex.contains("=") {q-=0.35}
        if tex.contains(#"\begin"#) || tex.contains(#"\\"#) {q-=0.17}
        if tex.hasPrefix("|") || tex.hasPrefix(#"\left["#) || m.value.hasPrefix(#"\boxed"#) {q-=0.09}
        if line.hasRx(#"[⁻−-][¹²³123]"#) && !tex.contains("^{-") {q-=0.22}
        if line.contains("²") && !tex.contains("^") {q-=0.14}
        return q
    }
    static func normalizedUnit(_ s:String)->String {
        var v=s
        // Only typeset a unit when there is an explicit negative exponent.
        let pat = #"(?:\\[,;! ]|\\quad)*(?:\\mathrm\{m(?:\\[,;])?s\}\^\{-(\d+)\}|\\mathrm\{m(?:\\[,;])?s\^\{-(\d+)\}\}|ms\^\{-(\d+)\}|\\mathrm\{m\}\\?[,;]?\\mathrm\{s\}\^\{-(\d+)\})$"#
        if let r=v.range(of:pat,options:.regularExpression) {
            let prefix=String(v[..<r.lowerBound])
            let number=String(v[r].filter{$0.isNumber})
            if prefix.isEmpty || prefix.last?.isNumber==true {
                v=prefix+(prefix.isEmpty ? "":#"\,"#) + #"\mathrm{m}\,\mathrm{s}^{-"#+number+"}"
            }
        }
        return v
    }
    static func refine(_ expr:String, evidence:String, assist:Bool) -> (String,String) {
        let raw=evidence.tight
        var v=expr, check=[String]()
        if assist {
            // Physics priors are suggestions. Always flag substitutions of ambiguous variables.
            if v.hasRx(#"[vxyaUItTEFRpQV]_\{[oO]\}"#) {
                v=v.replacingRx(#"([vxyaUItTEFRpQV])_\{[oO]\}"#,"$1_{0}")
                check.append("下标 o 或 0，暂按初始值 0 排版")
            }
            // A velocity clue at the start does not authorize a change to a
            // voltage in a later substitution or another equation.
            if !raw.contains("V"),v.hasPrefix("V^"),raw.hasPrefix("v²") || raw.hasPrefix("v2") {
                v="v"+v.dropFirst()
                check.append("核对 v 和 V")
            }
            if v.first=="|",v.last=="|",v.contains("="),!raw.contains("|"),v.count>2 {
                v=String(v.dropFirst().dropLast());check.append("核对两端竖线")
            }
            // A v elsewhere in the line says nothing about a gamma or a
            // frequency. Require matching symbols in the same positions,
            // allowing plain OCR to flatten the subscript and exponent.
            if raw.contains("v"),v.contains("_"),v.contains(#"\gamma"#) || v.contains(#"\nu_"#) {
                let candidate=v.replacingRx(#"\\(?:gamma(?=[_^])|nu(?=_))"#,"v")
                func flattened(_ s:String)->String {EquationSpelling.key(s).replacingRx(#"[_^{}]"#,"")}
                // A line reader may see only the upper numeral of a
                // stacked pair. Never remove either script from the output.
                let highOnly=candidate.replacingRx(#"v_\{[0-9]+\}(?=\^\{[0-9]+\})"#,"v")
                let words=flattened(raw)
                if candidate != v,flattened(candidate)==words || flattened(highOnly)==words {
                    if v.hasRx(#"\\gamma[_^]"#) {check.append("核对 v 和 γ")}
                    if v.contains(#"\nu_"#) {check.append("核对 v 和 ν")}
                    v=candidate
                }
            }
            if raw.hasSuffix("as"),v.hasSuffix("aS") || v.hasSuffix("AS") {
                v=String(v.dropLast(2))+"as";check.append("核对 a、s 的大小写")
            }
        }
        if expr.hasRx(#"[vV]_\{[oO]\}"#) && !assist {check.append("核对下标 o 和 0")}
        if expr.hasRx(#"V_\{[oO0]\}"#) && raw.hasPrefix("V") {check.append("核对初速度 v 或电压 V")}
        return (normalizedUnit(v),check.joined(separator:" · "))
    }
    static func openVCorrection(_ latex:String, image:Gray) -> String? {
        let prefixes=[#"\vee"#,#"\nabla"#,#"\sqrt"#]
        guard let prefix=prefixes.first(where:{latex.hasPrefix($0)}) else {return nil}
        let suffix=String(latex.dropFirst(prefix.count))
        guard suffix.hasRx(#"^(?:[_\^]\{[a-zA-Z0-9]{1,3}\}){1,2}$"#),
              PageLayout.openVWithScript(image) else {return nil}
        return "v"+suffix
    }
    static func compactScript(text:String, crop:Gray)->String? {
        var s=Array(text.tight)
        if s.count==2, "vV∨√".contains(s[0]),"。.".contains(s[1]),PageLayout.openVWithScript(crop) {s[1]="0"}
        if s.count==2, "∨√".contains(s[0]),PageLayout.openVWithScript(crop) {s[0]="v"}
        guard s.count==2, s[0].isLetter, s[0].isASCII,
              s[1].isNumber || "okpxtynOm".contains(s[1]),let raised=PageLayout.script(crop) else {return nil}
        let digit=s[1].wholeNumberValue.map{String($0)} ?? String(s[1])
        return String(s[0])+(raised ? "^{":"_{")+digit+"}"
    }
}

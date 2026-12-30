import Foundation

/// A display run only. The caller keeps each source fragment, its cell,
/// handwriting, correction and identity for hit testing, locking and export.
struct ScienceGroup: Sendable {
    let items: [Fragment]
    let latex: String
    let frame: CGRect
}

enum ScienceStyle {
    private static let operators = [
        "arcsin", "arccos", "arctan", "sinh", "cosh", "tanh",
        "sin", "cos", "tan", "cot", "sec", "csc", "log", "ln", "exp"
    ]
    private static let units = Set("""
        m kg g s A K mol cd rad sr Hz N Pa J W C V F S Wb T H Bq Gy Sv kat eV
        km cm mm nm pm fm mg kmol mmol ms ns ps min h mA nA kA mK
        kHz MHz GHz THz kN mN kPa MPa GPa mJ kJ MJ mW kW MW GW
        mC nC pC mV kV MV mF nF pF mT mH keV MeV GeV TeV
        L mL cmHg mmHg
        """.split(whereSeparator: \.isWhitespace).map(String.init))
    private static let elements = """
        H He Li Be B C N O F Ne Na Mg Al Si P S Cl Ar K Ca Sc Ti V Cr Mn Fe Co Ni Cu Zn
        Ga Ge As Se Br Kr Rb Sr Y Zr Nb Mo Tc Ru Rh Pd Ag Cd In Sn Sb Te I Xe Cs Ba
        La Ce Pr Nd Pm Sm Eu Gd Tb Dy Ho Er Tm Yb Lu Hf Ta W Re Os Ir Pt Au Hg
        Tl Pb Bi Po At Rn Fr Ra Ac Th Pa U Np Pu Am Cm Bk Cf Es Fm Md No Lr
        Rf Db Sg Bh Hs Mt Ds Rg Cn Nh Fl Mc Lv Ts Og
        """.split(whereSeparator: \.isWhitespace).map(String.init)

    // Group consecutive raised or lowered digits for display and search.
    // Recognition still requires a complete scientific construction.
    private static let raised = Dictionary(uniqueKeysWithValues: zip("⁰¹²³⁴⁵⁶⁷⁸⁹⁻⁺", "0123456789-+"))
    private static let lowered = Dictionary(uniqueKeysWithValues: zip("₀₁₂₃₄₅₆₇₈₉₋₊", "0123456789-+"))
    static func scripts(_ raw: String) -> String {
        guard raw.contains(where: { raised[$0] != nil || lowered[$0] != nil }) else { return raw }
        var result = "", slot = "", digits = ""
        func close() {
            if !digits.isEmpty { result += slot + "{" + digits + "}" }
            digits = ""
        }
        for symbol in raw {
            if let digit = raised[symbol] ?? lowered[symbol] {
                let next = raised[symbol] == nil ? "_" : "^"
                if next != slot { close(); slot = next }
                digits.append(digit)
            } else { close(); result.append(symbol) }
        }
        close()
        return result
    }

    private static func consume(_ pattern: String, _ text: inout String) -> String? {
        guard let r = text.range(of: "^(?:" + pattern + ")", options: .regularExpression) else { return nil }
        let token = String(text[r])
        text.removeSubrange(r)
        return token
    }

    private static func power(_ rest: inout String) -> String? {
        guard let token = consume(#"\^(?:\{[-+]?[0-9]{1,3}\}|[-+]?[0-9]{1,3})"#, &rest) else { return nil }
        return "^{" + token.dropFirst().filter { !"{}".contains($0) } + "}"
    }

    private static func unit(_ symbol: String) -> String? {
        if units.contains(symbol) { return "\\mathrm{" + symbol + "}" }
        if symbol == "°C" { return #"{}^{\circ}\mathrm{C}"# }
        if symbol.hasSuffix("Ω"), ["", "k", "M", "m"].contains(String(symbol.dropLast())) {
            return (symbol.count == 1 ? "" : "\\mathrm{" + symbol.dropLast() + "}") + #"\Omega"#
        }
        if symbol.first == "μ", ["m","s","g","A","V","F","C","J","T"].contains(String(symbol.dropFirst())) {
            return #"\mu\mathrm{"# + symbol.dropFirst() + "}"
        }
        return nil
    }

    /// Require a quantity before a unit. In particular the m in F=ma,
    /// the s in v=s/t, and the V in doubled volume are still variables.
    private static func quantity(_ source: String, quantityName: String = "") -> String? {
        var rest = source.replacingOccurrences(of: #"\,"#, with: " ")
            .replacingOccurrences(of: #"\ "#, with: " ")
            .replacingOccurrences(of: "−", with: "-")
        guard var number = consume(#"[-+]?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)"#, &rest) else { return nil }
        var scientific = false
        if let cross = consume(#"\s*(?:\\times|×|\\cdot|·)\s*10(?=\^)"#, &rest) {
            guard let exp = power(&rest) else { return nil }
            number += (cross.contains("cdot") || cross.contains("·") ? #"\cdot"# : #"\times"#) + "10" + exp
            scientific = true
        } else if ["10", "-10", "+10"].contains(number), let exp = power(&rest) {
            number += exp
            scientific = true
        }
        if rest.isEmpty { return scientific ? number : nil }
        let spaced = rest.first?.isWhitespace == true || rest.hasPrefix(#"\mathrm{"#)
        rest = rest.trimmingCharacters(in: .whitespaces)
            .replacingRx(#"\\mathrm\{([a-zA-Z]{1,6})\}"#, "$1")
            .replacingOccurrences(of: #"\Omega"#, with: "Ω")
            .replacingOccurrences(of: #"\mu "#, with: "μ")
            .replacingOccurrences(of: "µ", with: "μ")
            .replacingOccurrences(of: #"\cdot"#, with: "·")
        // A negative time index distinguishes m s⁻¹ from milliseconds.
        if rest.hasRx(#"^(kg)?ms\^\{?-[12]\}?$"#) {
            rest = rest.replacingOccurrences(of: "kg", with: "kg ").replacingOccurrences(of: "ms", with: "m s")
        }
        var factors = [String](), label = "", first = ""
        while !rest.isEmpty && factors.count < 6 {
            if !factors.isEmpty {
                guard let separator = consume(#"\s*[/·]\s*|\s+"#, &rest) else { return nil }
                label += separator.contains("/") ? "/" : (separator.contains("·") ? #"\cdot "# : #"\,"#)
            }
            guard let symbol = consume(#"°C|[A-Za-zμΩ]+"#, &rest), let upright = unit(symbol) else { return nil }
            if factors.isEmpty { first = symbol }
            let exp = power(&rest) ?? ""
            factors.append(symbol)
            label += upright + exp
        }
        guard rest.isEmpty else { return nil }
        if factors.count == 1 && !scientific && !spaced {
            if first == "m" && !["s","x","y","h","r","d","l","L","λ",#"\lambda"#].contains(quantityName) { return nil }
            if first == "s" && !["t",#"\Delta t"#].contains(quantityName) { return nil }
            if first == quantityName { return nil }
            if ["g","h","T","S","H","F","C","L","A"].contains(first) && quantityName.isEmpty { return nil }
        }
        return number + #"\,"# + label
    }

    private static func nucleus(_ text: inout String) -> String? {
        var rest = text
        if rest.hasPrefix("{}") { rest.removeFirst(2) }
        var mass: String?, atomic: String?
        for _ in 0..<2 {
            // A positron may explicitly carry the signed lower index +1.
            guard let token = consume(#"[_^](?:\{[+-]?[0-9]{1,3}\}|[+-]?[0-9]{1,3})"#, &rest) else { return nil }
            let n = String(token.dropFirst().filter { !"{}".contains($0) })
            if token.first == "^" { mass = n } else { atomic = n }
        }
        guard let mass, let atomic, let a = Int(mass), let z = Int(atomic),
              let symbol = consume("[A-Z][a-z]?|[nep]", &rest) else { return nil }
        let valid = (elements.firstIndex(of: symbol).map { $0+1 == z && a >= z } ?? false)
            || (symbol == "n" && a == 1 && z == 0) || (symbol == "p" && a == 1 && z == 1)
            || (symbol == "e" && a == 0 && abs(z) == 1)
        guard valid else { return nil }
        text = rest
        return "{}_{\(atomic)}^{\(mass)}\\mathrm{\(symbol)}"
    }

    /// Explicit indices or a compact, unambiguous compound are required.
    /// Never infer an ion from an adjacent plus or minus operator.
    private static func compound(_ text: inout String) -> String? {
        var rest = text
        var names = [String](), result = "", indexed = false
        while let symbol = consume("[A-Z][a-z]?", &rest) {
            guard elements.contains(symbol), names.count < 12 else { return nil }
            names.append(symbol)
            result += "\\mathrm{\(symbol)}"
            if let lower = consume(#"_(?:\{[1-9][0-9]?\}|[1-9][0-9]?)"#, &rest) {
                result += "_{" + lower.dropFirst().filter(\.isNumber) + "}"
                indexed = true
            }
        }
        guard !names.isEmpty else { return nil }
        if let charge = consume(#"\^(?:\{[1-9]?[+-]\}|[1-9]?[+-])"#, &rest) {
            guard names.count > 1 || names[0].count == 2 || ["H","K","O"].contains(names[0]) else { return nil }
            result += "^{" + charge.dropFirst().filter { !"{}".contains($0) } + "}"
        } else {
            let distinctive = names.contains { ["O","H","Cl","Br","N","S","C"].contains($0) }
            guard (names.count > 1 && indexed && distinctive) || ["NaCl","HCl","KCl","NaOH","MgO","CaO"].contains(names.joined()) else {
                return nil
            }
        }
        text = rest
        return result
    }

    private static func chemistry(_ source: String) -> String? {
        var rest = source.tight.replacingOccurrences(of: "−", with: "-")
        var latex = ""
        while !rest.isEmpty {
            if !latex.isEmpty {
                guard let op = consume(#"\\rightarrow|\\to|→|\+"#, &rest) else { return nil }
                latex += op == "+" ? "+" : #"\to"#
            }
            guard let part = nucleus(&rest) ?? compound(&rest) else { return nil }
            latex += part
        }
        return latex.isEmpty ? nil : latex
    }

    private static func functions(_ source: String) -> String {
        let names = operators.joined(separator: "|")
        let word = #"(?<![\\a-zA-Z])("# + names + ")"
        let argument = #"(?=(?:[\^_](?:\{[-+]?[0-9]+\}|[0-9]))?(?:\s*(?:[({0-9α-ω]|\\(?:theta|phi|omega|alpha|beta|pi|left))|\s+[xtuyz](?![A-Za-z])))"#
        return source.replacingRx(word + #"([\^_](?:\{[-+]?[0-9]+\}|[0-9]))?x(?![a-zA-Z])"#, #"\\$1$2 x"#)
            .replacingRx(word + argument, #"\\$1"#)
    }

    private static func differential(_ source: String) -> String {
        var result = source.replacingRx(
            #"(\\(?:d?frac)\{)d(\^?\{?[0-9]*\}?[a-zA-Z]?\}\{)d([a-zA-Z](?:\^\{?[0-9]+\}?)?\})"#,
            #"$1\\mathrm{d}$2\\mathrm{d}$3"#)
        result = result.replacingRx(#"(?<![a-zA-Z\\])d([a-zA-Z])/d([a-zA-Z])(?![a-zA-Z])"#,
                                    #"\\mathrm{d}$1/\\mathrm{d}$2"#)
        if result.hasRx(#"\\int(?![a-zA-Z])"#) {
            result = result.replacingRx(#"(?:\\,|\s)*d([xtuvyz]|\\(?:theta|phi|omega))(\s*(?:\+C)?)$"#,
                                        #"\\,\\mathrm{d}$1$2"#)
        }
        return result
    }

    private static func styled(_ raw: String) -> String? {
        guard (2...320).contains(raw.count), !raw.contains("\n"), !raw.hasHan,
              !raw.hasRx(#"\\(?:begin|end|text|operatorname|mathbf|mathit|mathsf|class|html|href|url|includegraphics|def|newcommand|require)|[$%&#]"#)
        else { return nil }
        let normalized = scripts(raw)
        let sides = normalized.split(separator: "=", omittingEmptySubsequences: false)
        if sides.count <= 2 {
            let name = sides.count == 2 ? String(sides[0]).trimmingCharacters(in: .whitespaces) : ""
            let rhs = String(sides.last ?? "").trimmingCharacters(in: .whitespaces)
            if sides.count == 1 || name.hasRx(#"^(?:[a-zA-Zα-ω]|\\(?:Delta|lambda|theta|omega)\s*[a-zA-Z]?)(?:_\{?[0-9a-zA-Z]\}?)?$"#) {
                if let value = quantity(rhs, quantityName: name) {
                    let latex = name.isEmpty ? value : name + "=" + value
                    return latex == raw ? nil : latex
                }
            }
        }
        if raw.contains(#"\mathrm{"#) { return nil }
        if let value = chemistry(normalized), value != raw { return value }
        let value = differential(functions(raw))
        return value == raw ? nil : value
    }

    private struct Atom {
        let items: [Fragment]
        let base: String
        let code: String
        var maths: Bool { items.allSatisfy { $0.kind == .formula } }
    }

    private static func group(_ items: [Fragment], _ latex: String) -> ScienceGroup {
        ScienceGroup(items: items, latex: latex, frame: items.reduce(CGRect.null) { $0.union($1.frame) })
    }

    private static func grid(_ atoms: [Atom]) -> [ScienceGroup] {
        guard !atoms.isEmpty else { return [] }
        var groups = [ScienceGroup]()
        let equation = atoms.map(\.code).joined()
        let assignment = atoms.firstIndex { $0.base == "=" && $0.maths }
        let known = ["F=ma","E=mc^{2}","P=IV","V=IR","Q=It","W=Fs","W=Fd","p=mv","v=u+at","s=vt","P=E/t","v=s/t","m=F/a"]
        let variable = known.contains(equation)
        var i = 0
        while i < atoms.count {
            let a = atoms[i]
            if variable, a.items[0].kind == .text, a.base.count == 1,
               a.base.first?.isLetter == true, assignment != nil {
                groups.append(group([a.items[0]], a.base))
                i += 1
                continue
            }
            guard a.maths else { i += 1; continue }
            let prior = i == 0 ? "" : atoms[i-1].base
            let startsTerm = i == 0 || ["=", "+", "-", "(", #"\times"#].contains(prior)
            if startsTerm, a.base.first?.isNumber == true || a.base.first?.isUppercase == true {
                var end = i + 1
                while end < atoms.count, atoms[end].maths, !["=", "+", "-", ")", ","].contains(atoms[end].base) {
                    end += 1
                }
                let term = atoms[i..<end].map(\.code).joined()
                let name = prior == "=" && i == 2 ? atoms[0].base : ""
                if let value = quantity(term, quantityName: name) ?? chemistry(term) {
                    groups.append(group(atoms[i..<end].flatMap(\.items), value))
                    i = end
                    continue
                }
            }
            if startsTerm, let op = operators.first(where: { name in
                let end = i + name.count
                guard end < atoms.count, atoms[i..<end].allSatisfy({ $0.maths && $0.items.count == 1 }),
                      atoms[i..<end].map(\.base).joined() == name, atoms[end].maths else { return false }
                let next = atoms[end].base
                if name == "cos" && (next == "y" || next == "t") { return false }
                return next == "(" || next.hasRx(#"^(?:[0-9]|[α-ω]|\\(?:theta|phi|omega|alpha|beta|pi)|[xtuyz])$"#)
                    && (end+1 == atoms.count || atoms[end+1].base.first?.isLetter != true)
            }) {
                let end = i + op.count
                groups.append(group(atoms[i..<end].flatMap(\.items), "\\" + op))
                i = end
                continue
            }
            if a.base == "d", a.items.count == 1, i+1 < atoms.count, atoms[i+1].maths,
               atoms[i+1].base.hasRx(#"^[a-zA-Z]$"#),
               (equation.hasRx(#"^d[a-zA-Z]/d[a-zA-Z]$"#) || (equation.contains(#"\int"#) && i+2 == atoms.count)) {
                groups.append(group(a.items, #"\mathrm{d}"#))
            }
            i += 1
        }
        return groups
    }

    static func groups(_ row: [Fragment]) -> [ScienceGroup] {
        guard !row.isEmpty, Set(row.map(\.id)).count == row.count else { return [] }
        var answer = [ScienceGroup](), run = [Atom]()
        var previous: CellAddress?
        var blocked = false
        func flush() {
            if !blocked { answer += grid(run) }
            run.removeAll(keepingCapacity: true)
            previous = nil
            blocked = false
        }
        func available(_ f: Fragment) -> Bool {
            (f.role == nil || f.role == .math) && f.vertical != true && f.kind != .ink
                && !f.showCheck && !f.value.isEmpty && f.value.utf8.count <= 1024
                && !f.frame.isEmpty && !f.frame.isInfinite && !f.frame.isNull
                && f.frame.minX.isFinite && f.frame.minY.isFinite && f.frame.maxX.isFinite && f.frame.maxY.isFinite
        }
        var index = 0
        while index < row.count {
            let first = row[index]
            guard let mark = first.cell else {
                flush()
                if available(first), first.kind == .formula, let latex = styled(first.latex) {
                    answer.append(group([first], latex))
                }
                index += 1
                continue
            }
            let start = index
            repeat { index += 1 } while index < row.count && row[index].cell?.at == mark.at
            let items = Array(row[start..<index])
            guard mark.at.row >= 0, mark.at.col >= 0 else { flush(); continue }
            if let old = previous, old.row != mark.at.row || old.col != mark.at.col - 1 { flush() }
            if blocked && ["=", "+", "-", ","].contains(first.value) { flush() }
            previous = mark.at
            // Do not silently turn the suffix of 9[uncertain decimal]81 into
            // a separate quantity, or merge across two pen colors.
            guard !blocked, !mark.slot.isScript, items.allSatisfy(available), items.count <= 3,
                  items.dropFirst().allSatisfy({ $0.cell?.slot.isScript == true && $0.kind == .formula }),
                  Set(items.compactMap { $0.cell?.slot }).count == items.count,
                  items.allSatisfy({ $0.inkColor == first.inkColor && $0.role == first.role }),
                  run.isEmpty || (run[0].items[0].role == first.role && run[0].items[0].inkColor == first.inkColor)
            else { blocked = true; continue }
            var code = first.value
            for slot in [CellSlot.lower, .upper] {
                if let v = items.first(where: { $0.cell?.slot == slot }) {
                    code += (slot == .lower ? "_{" : "^{") + v.value + "}"
                }
            }
            run.append(Atom(items: items, base: first.value, code: code))
        }
        flush()
        return answer
    }
}

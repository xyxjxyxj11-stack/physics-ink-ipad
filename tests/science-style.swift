import Foundation

@main enum ScienceChecks {
    static func main() throws {
        func fragment(_ s: String, _ kind: ContentKind = .formula) -> Fragment {
            Fragment(kind: kind, text: kind == .text ? s : "", latex: kind == .formula ? s : "",
                     note: "", source: Data([1,2,3]), frame: CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.06))
        }
        let grid = CellGrid(size: CGSize(width: 1194, height: 834), step: 52)
        func mark(_ s: String, col: Int, slot: CellSlot = .base, row: Int = 1,
                  kind: ContentKind = .formula) -> Fragment {
            var f = fragment(s, kind)
            let at = CellAddress(row: row, col: col)
            f.frame = grid.frame(at, slot: slot)
            f.inkFrame = f.frame.insetBy(dx: 0.002, dy: 0.002)
            f.cell = CellMark(at: at, slot: slot)
            return f
        }
        func cells(_ sequence: [String]) -> [Fragment] {
            sequence.enumerated().map { mark($0.element, col: $0.offset) }
        }
        var passed = 0, failed = 0, examples = Set<String>()
        func test(_ name: String, _ row: [Fragment], _ expected: [String], sizes: [Int]? = nil) {
            let previous = row
            let result = ScienceStyle.groups(row)
            let items = result.flatMap(\.items)
            let identities = Set(items.map(\.id))
            let physical = result.allSatisfy { group in
                !group.items.isEmpty && group.items.allSatisfy(previous.contains) &&
                group.frame == group.items.reduce(CGRect.null) { $0.union($1.frame) }
            }
            let values = result.map(\.latex)
            guard values == expected, previous == row, physical,
                  items.count == identities.count, items == row.filter({ identities.contains($0.id) }),
                  sizes == nil || result.map({ $0.items.count }) == sizes else {
                print("FAIL", name, "expected", expected, "received", values)
                failed += 1
                return
            }
            passed += 1
            examples.formUnion(values)
        }
        let accepted: [(String, String)] = [
            (#"5\mathrm{kg}"#, #"5\,\mathrm{kg}"#),
            ("cos t", #"\cos t"#),
            ("9.8 m s⁻²", #"9.8\,\mathrm{m}\,\mathrm{s}^{-2}"#),
            ("1.6×10⁻¹⁹ C", #"1.6\times10^{-19}\,\mathrm{C}"#),
            ("H₂O", #"\mathrm{H}_{2}\mathrm{O}"#),
            ("SO₄²⁻", #"\mathrm{S}\mathrm{O}_{4}^{2-}"#),
            ("²³⁸₉₂U→²³⁴₉₀Th+⁴₂He", #"{}_{92}^{238}\mathrm{U}\to{}_{90}^{234}\mathrm{Th}+{}_{2}^{4}\mathrm{He}"#),
            ("sin^2x", #"\sin^2 x"#),
            ("F=5N", #"F=5\,\mathrm{N}"#),
            ("I=2A", #"I=2\,\mathrm{A}"#),
            ("12 kg", #"12\,\mathrm{kg}"#),
            ("9.81ms^{-2}", #"9.81\,\mathrm{m}\,\mathrm{s}^{-2}"#),
            ("a=9.81 m s^-2", #"a=9.81\,\mathrm{m}\,\mathrm{s}^{-2}"#),
            ("v=12m/s", #"v=12\,\mathrm{m}/\mathrm{s}"#),
            ("T=300 K", #"T=300\,\mathrm{K}"#),
            ("3.2 mA", #"3.2\,\mathrm{mA}"#),
            ("0.20 m^2", #"0.20\,\mathrm{m}^{2}"#),
            ("1.8 kg m s^{-1}", #"1.8\,\mathrm{kg}\,\mathrm{m}\,\mathrm{s}^{-1}"#),
            ("1.5 N·m", #"1.5\,\mathrm{N}\cdot \mathrm{m}"#),
            ("2.5 kΩ", #"2.5\,\mathrm{k}\Omega"#),
            ("5 μm", #"5\,\mu\mathrm{m}"#),
            ("25 °C", #"25\,{}^{\circ}\mathrm{C}"#),
            ("1.60×10^{-19}C", #"1.60\times10^{-19}\,\mathrm{C}"#),
            (#"-3.2\cdot10^-4"#, #"-3.2\cdot10^{-4}"#),
            (#"c=3.00\times10^8ms^{-1}"#, #"c=3.00\times10^{8}\,\mathrm{m}\,\mathrm{s}^{-1}"#),
            ("sin(x)", #"\sin(x)"#), ("cos30", #"\cos30"#),
            ("ln x", #"\ln x"#), ("log_{10}(x)", #"\log_{10}(x)"#),
            (#"sin\theta+cos\phi"#, #"\sin\theta+\cos\phi"#),
            ("y=sinx", #"y=\sin x"#),
            ("y=exp(-t)", #"y=\exp(-t)"#),
            ("dv/dt", #"\mathrm{d}v/\mathrm{d}t"#),
            (#"\frac{dy}{dx}"#, #"\frac{\mathrm{d}y}{\mathrm{d}x}"#),
            (#"\frac{d^{2}x}{dt^{2}}"#, #"\frac{\mathrm{d}^{2}x}{\mathrm{d}t^{2}}"#),
            (#"\int_{0}^{1}x^{2}dx"#, #"\int_{0}^{1}x^{2}\,\mathrm{d}x"#),
            (#"\int sin(x) dx+C"#, #"\int \sin(x)\,\mathrm{d}x+C"#),
            ("H_2O", #"\mathrm{H}_{2}\mathrm{O}"#),
            ("CO_{2}", #"\mathrm{C}\mathrm{O}_{2}"#),
            ("Ca^{2+}", #"\mathrm{Ca}^{2+}"#),
            ("Na^+", #"\mathrm{Na}^{+}"#),
            ("Cl^{-}", #"\mathrm{Cl}^{-}"#),
            ("SO_4^{2-}", #"\mathrm{S}\mathrm{O}_{4}^{2-}"#),
            ("NH_{4}^{+}", #"\mathrm{N}\mathrm{H}_{4}^{+}"#),
            ("NaCl", #"\mathrm{Na}\mathrm{Cl}"#),
            ("^{14}_{6}C", #"{}_{6}^{14}\mathrm{C}"#),
            (#"{}_{92}^{238}U\to{}_{90}^{234}Th+{}_{2}^{4}He"#,
             #"{}_{92}^{238}\mathrm{U}\to{}_{90}^{234}\mathrm{Th}+{}_{2}^{4}\mathrm{He}"#)
        ]
        for (source, latex) in accepted {
            test(source, [fragment(source)], [latex], sizes: [1])
            test("already styled " + source, [fragment(latex)], [])
        }
        for value in ["sin","cos","ln","sine","cosy","sink","single","cost","logbook","secant","arcsine",
                      "velocity","time","F","V","m","s","A","d","x","x^2","v_0","C_2","I_1","x²","v₀","I₁","F=2F","K=2K","CO","He","Na",
                      "F=ma","v=u+at","E=mc^2","I_1V","P_2V","=12 kg","m=2m","V=2V","2m","2s","2x","2as","10x10^2","2kgx",
                      "3.2×10","9.8m s^-","2Kg","2KG","Na+","Q^{+}","v^-","Ca^2","Xx_{2}O","{}_{7}^{14}C",
                      "dx","dt","d=vt","data/dt","dx/distance","t=day","s=distance",
                      #"\mathrm{d}x"#,#"\text{sin(x)}"#,#"\operatorname{sin}(x)"#,#"\sin x"#,#"\frac{a}{b}"#,
                      #"\mathrm{H}_{2}\mathrm{O}"#,#"10\,\mathrm{m}"#,
                      #"\begin{aligned}v&=12m/s\end{aligned}"#,"$sin(x)$","三角形sin(x)"] {
            test("leave " + value, [fragment(value)], [])
        }
        for text in ["sin(x)", "ln x", "12 kg", "NaCl", "He", "CO", "5 s", "V=IR"] {
            test("English " + text, [fragment(text, .text)], [])
        }
        var q = cells(["9",".","8","1","m","s"])
        q.append(mark("-2", col: 5, slot: .upper))
        test("number and signed exponent", q, [#"9.81\,\mathrm{m}\,\mathrm{s}^{-2}"#], sizes: [7])
        var notice = cells(["3",".","0",#"\times"#,"1","0"])
        notice.append(mark("8", col: 5, slot: .upper))
        notice += [mark("m", col: 6), mark("s", col: 7), mark("-1", col: 7, slot: .upper)]
        test("scientific grid", notice, [#"3.0\times10^{8}\,\mathrm{m}\,\mathrm{s}^{-1}"#], sizes: [10])
        test("function names preserve argument cells", cells(["s","i","n",#"\theta"#,"+","l","n","x"]),
             [#"\sin"#,#"\ln"#], sizes: [3,2])
        test("grid derivative", cells(["d","v","/","d","t"]), [#"\mathrm{d}"#,#"\mathrm{d}"#], sizes: [1,1])
        let water = [mark("H", col: 0),mark("2", col: 0, slot: .lower),mark("O", col: 1)]
        test("grid chemistry", water, [#"\mathrm{H}_{2}\mathrm{O}"#], sizes: [3])
        var equation = cells(["F","=","m","a"])
        for i in [0,2,3] { equation[i] = mark(equation[i].value, col: i, kind: .text) }
        test("mixed equation italic variables", equation, ["F","m","a"], sizes: [1,1,1])
        test("ordinary math already italic", cells(["F","=","m","a"]), [])
        test("operator cannot cross a blank cell", [mark("s", col: 0),mark("i",col: 1),
                                                    mark("n", col: 3),mark("x",col: 4)], [])
        test("operator cannot cross rows", [mark("s", col: 0),mark("i",col: 1),
                                             mark("n", col: 2,row: 2),mark("x",col: 3,row: 2)], [])
        test("short product", cells(["m","g","h"]), [])
        test("English cost", cells(["c","o","s","t"]), [])
        test("English cosy", cells(["c","o","s","y"]), [])
        var doubtful = q
        doubtful[1].note = "核对小数点"
        test("uncertain token never silently merged", doubtful, [])
        test("English partial function", cells(["s","i","n","g","l","e"]), [])
        test("unreadable atom", [fragment("H_2O", .ink)], [])
        var column = fragment("H_2O")
        column.vertical = true
        test("vertical stays intact", [column], [])
        var colored = water
        colored[2].inkColor = "#ff0000"
        test("color boundary", colored, [])
        var assigned = water
        for i in assigned.indices { assigned[i].role = .chemical }
        test("template already owns chemistry", assigned, [])
        test("unsourced script", [mark("2", col: 1, slot: .upper), mark("m", col: 2)], [])
        let duplicated = water + [water[1]]
        test("duplicate ID", duplicated, [])
        print("Science layout", passed, "passed,", failed, "failed")
        guard failed == 0 else { exit(1) }
        try JSONEncoder().encode(examples.sorted()).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
    }
}

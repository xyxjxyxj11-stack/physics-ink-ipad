import Foundation
@main struct IndexTests {
    static func main() throws {
        let root=URL(fileURLWithPath:"物理板书.swiftpm/Assets")
        let book=EquationBook(assets:root)
        let index=EquationIndex(book)
        let groups=Dictionary(grouping:book.entries,by:{$0.unit})
        for (unit,expected) in ["U1":23,"U2":21,"U4":28,"U5":28,"DATA":14] {
            precondition(groups[unit]?.count==expected)
        }
        let control=[
          ("F=Ma","F=ma"),("V=IR","v=ir"),("Q=It","q=it"),
          ("V=Ir","v=ir"),("E=mc^{3}","E=mc²"),("F=-ma","F=ma"),
          ("F=ma=12.5","F=Ma"),("s=ut-0.5at^{2}","s=ut+0.5at²"),
          ("v^{2}=u^{2}-2as","v²=u²+2as"),("V^{2}=IR^{2}","v²=IR²"),
          ("x_{2}=x_{1}+1","x₂=x₁+1"),("a=b+c","a=b+c"),
          (#"z\approx\frac{v}{c}"#,"z=v/c"),(#"C=\frac{a}{V}"#,"C="),
          (#"\tau=\frac{r}{g}"#,"T="),("E=mc^{2}=9.0\\times10^{16}","E=mc²")
        ]
        var passed=0
        for (value,ocr) in control {
            let actual=index.adjust(value,ocr:ocr).tex
            guard value==actual else {throw InkError.problem("Unexpected correction \(value) → \(actual)")}
            passed+=1
        }
        for (value,hint,answer) in [
            ("V^{2}=u^{2}+2as=64.0","v²=u²+2as=64.0","v^{2}=u^{2}+2as=64.0"),
            (#"v=\sqrt{2dh}"#,"∨=√2gh",#"v=\sqrt{2gh}"#),
            (#"\tau=2\pi\sqrt{\frac{r}{g}}"#,"T=2π√",#"T=2\pi\sqrt{\frac{r}{g}}"#)
        ] {
            let a=index.adjust(value,ocr:hint)
            guard a.tex==answer && !a.note.isEmpty else {throw InkError.problem("Expected a reviewable suggestion \(value) → \(a.tex)")}
            passed+=1
        }
        let v=Physics.refine("V^{2}=u^{2}+2as=V_{1}^{2}",evidence:"v²=u²+2as",assist:true).0
        precondition(v=="v^{2}=u^{2}+2as=V_{1}^{2}")
        precondition(!index.suggestions(#"z\approx\frac{v}{c}"#).isEmpty)
        precondition(index.bonus(#"z\approx\frac{v}{c}"#)>0)
        let all=book.entries.flatMap{[$0.tex]+$0.aliases}
        precondition(all.allSatisfy(Physics.valid))
        print("PASS",passed+3,"equation controls,",book.entries.count,"catalogue entries,",all.count,"spellings")
    }
}

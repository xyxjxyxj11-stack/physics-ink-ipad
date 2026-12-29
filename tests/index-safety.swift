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
        func reading(_ v:String,_ confidence:Float=0.99)->Reading {
            Reading(value:v,score:confidence,lowest:confidence)
        }
        let proposed = #"c=\frac{a}{V}"#
        let correct = #"C=\frac{Q}{V}"#
        let q=reading("Q")
        let trials:[(String,String,Reading,Reading,String?)]=[
            (proposed,"C=",q,q,correct),
            (proposed,"C=",reading("a"),reading("a"),nil),
            (proposed,"C=",reading("Q",0.5),q,nil),
            (proposed,"C=",q,reading("Q",0.4),nil),
            (proposed,"C=",q,reading("a"),nil),
            (proposed,"C=",q,reading("q"),nil),
            (proposed,"C=",reading("Qx"),reading("Qx"),nil),
            (proposed,"Z=",q,q,nil),
            (proposed,"",q,q,nil),
            (proposed+"=0.25","C=",q,q,nil),
            (#"C=\frac{q}{V}"#,"C=",q,q,nil),
            (#"C=\frac{a}{v}"#,"C=",q,q,nil),
            (#"C=\frac{a}{V^2}"#,"C=",q,q,nil),
            (#"C=\frac{a_{0}}{V}"#,"C=",q,q,nil),
            (#"C=-\frac{a}{V}"#,"C=",q,q,nil),
            (#"C=\frac{0}{V}"#,"C=",q,q,nil),
            (correct,"C=",reading("a"),reading("a"),nil)
        ]
        for (expr,hint,words,math,expected) in trials {
            let actual=index.recoverNumerator(expr,ocr:hint,word:words,math:math)
            guard actual==expected else {throw InkError.problem("Incorrect isolated numerator decision for \(expr)")}
            passed+=1
        }
        func check(_ result:Bool,_ label:String) throws {
            guard result else {throw InkError.problem("Unexpected decision for "+label)}
            passed+=1
        }
        for raw in ["I = nqvA","I = nqvA = 5","∆Egrav = −mg∆h","λmaxT = 2.897 × 10−3 m K"] {
            try check(Physics.compactRelation(raw),raw)
        }
        for raw in ["第二题 I = nqvA","I 二 nqvA","nqvA","I = work","Speed = 2","Fnet = ma",
                    "F = kinetic energy","I = nqvA =","I = nqvA = solution","I = nqvA = x + 5"] {
            try check(!Physics.compactRelation(raw),raw)
        }
        try check(Physics.compactRelation("Fnet = ma",lowerLabel:true),"a subscript with geometric support")
        let blank=Gray(90,40)
        try check(!Physics.intactEquation("I = nqvA",on:blank,in:blank.bounds),"no drawn equals sign")
        let leak = #"vboldsymbol=-A\omega\sin\omega t"#
        let fixed = #"v=-A\omega\sin\omega t"#
        try check(Physics.leakedStyle(leak) && Physics.leakedStyle(#"vboxed{v=x}"#),"broken commands")
        try check(!Physics.leakedStyle(#"\boldsymbol{v}=\mathrm{m}"#),"valid TeX commands")
        try check(!Physics.valid(#"\sigma=\frac{F\}{A}"#),"escaped closing brace of numerator")
        try check(!Physics.valid("V=\\"),"dangling escape")
        try check(Physics.valid(#"\left\{x^{2}\right."#),"printed opening brace")
        try check(Physics.valid(#"\sigma=\frac{F}{A}"#),"valid fraction")
        try check(index.adjust(leak,ocr:"v = −Aω sin ωt").tex==fixed,"corroborated command repair")
        for raw in ["V = −Aω sin ωt","v = Aω sin ωt","v = −Aω cos ωt",""] {
            try check(index.adjust(leak,ocr:raw).tex==leak,"conflicting or incomplete OCR")
        }
        let joined = #"\lambda_{\mathrm{max}}T=2.897\times10^{-3}\mathrm{mK}"#
        let spaced = #"\lambda_{\mathrm{max}}T=2.897\times10^{-3}\,\mathrm{m\,K}"#
        try check(index.spacedUnit(joined,ocr:"λmaxT = 2.897 × 10−3 m K")==spaced,"spaced metre kelvin")
        for hint in ["λmaxT = 2.897 × 10−3 mK","λmaxT = 2.898 × 10−3 m K",
                     "λmaxT = 2.897 × 10−2 m K","m K","λmaxT = 2.897 × 10−3 M K"] {
            try check(index.spacedUnit(joined,ocr:hint)==nil,"unsupported split of mK")
        }
        let lower = #"C=\frac{Q}{v}"#
        try check(index.keepSpelling(lower,adjusted:correct,hint:"c=q",confident:false)==lower,"hidden denominator")
        try check(index.keepSpelling("v^{2}=u^{2}+2aS",adjusted:"v^{2}=u^{2}+2as",
                  hint:"v2 = u2 + 2aS",confident:true) != nil,"independent uppercase S")
        try check(index.keepSpelling("F=-ma",adjusted:"F=ma",hint:"F=-ma",confident:true)==nil,"case-only guard")
        try check(index.keepSpelling("V=-A\\omega\\operatorname{sin}\\omega t",adjusted:fixed,
                  hint:"V = −Aω sin ωt",confident:true) != nil,"independent uppercase V")
        try check(index.hasOppositeTerm("v^2=u^2-2as"),"a reversed direction")
        for key in ["v^2=u^2-2aS","v^2=u^2-3as","v^2=u^2-2as=15","v^2=u^2-2as+3",
                    "v^2=-u^2-2as","V^2=u^2-2as","v^2=u^2","v^2=u^2-2a"] {
            try check(!index.hasOppositeTerm(key),"signed-term protection "+key)
        }
        let all=book.entries.flatMap{[$0.tex]+$0.aliases}
        precondition(all.allSatisfy(Physics.valid))
        print("PASS",passed+3,"equation controls,",book.entries.count,"catalogue entries,",all.count,"spellings")
    }
}

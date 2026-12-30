// Run from the project root with only local, synthetic inputs.
// swiftc -swift-version 5 物理板书.swiftpm/Core/*.swift tests/math-edge.swift -o tmp/math-edge && tmp/math-edge
import Foundation

@main private enum MathEdgeChecks {
    static func main() throws {
        var failures=[String](),count=0
        func check(_ ok:Bool,_ name:String) {
            count+=1
            if !ok { failures.append(name) }
        }
        let root=URL(fileURLWithPath:"物理板书.swiftpm/Assets")
        let book=EquationBook(assets:root)
        let data=try Data(contentsOf:root.appendingPathComponent("FormulaExtras.json"))
        let extras=try JSONDecoder().decode([EquationEntry].self,from:data)
        let fields=(extras+book.entries).map { FormulaSearch($0) }
        func matches(_ query:String,_ field:FormulaSearch)->Bool {
            let terms=FormulaSearch.terms(query)
            return !terms.isEmpty && terms.allSatisfy(field.contains)
        }
        func hits(_ query:String)->[String] {
            fields.filter { matches(query,$0) }.map(\.entry.id)
        }
        check(fields.count==200,"complete picker")
        for field in fields {
            let entry=field.entry
            for query in [entry.id,entry.zh,entry.en,entry.tex]+entry.aliases {
                check(matches(query,field),entry.id+" cannot find "+query)
            }
        }
        for (query,key) in [
            ("E=(F/A)/(ΔL/L₀)","NOTE-01"),("E=FL₀/(AΔL)","NOTE-02"),
            ("ε=ΔL/L₀","NOTE-03"),("E=σ/ε","U1-21"),("Young’s modulus","NOTE-01"),
            ("F=mv²/r","NOTE-04"),("F=m×v²/r","NOTE-04"),("F=m⋅v²/r","NOTE-04"),("F=m*v^2/r","NOTE-04"),("a=v²/r","U4-05"),("F=mv^2/r","U4-07"),
            ("a=4π²r/T²","NOTE-05"),("F=4π²mr/T²","NOTE-06"),("F=mv2/r","NOTE-04"),
            ("λ=ln2/t₁/₂","U5-08"),("t₁/₂=ln2/λ","U5-08"),("N=N₀e⁻λt","U5-09"),
            ("1.60×10⁻¹⁹","DATA-04"),("9.81ms⁻²","DATA-01"),("3.00×10⁸ms⁻¹","DATA-12"),
            ("E = ( F / A ) / ( ΔL / L₀ )","NOTE-01"),("U4 a = v² / r","U4-05"),
            ("向心力 圆周运动","NOTE-04"),("U4 centripetal","U4-05"),
            (#"E=\frac{\frac{F}{A}}{\frac{\Delta L}{L_{0}}}"#,"NOTE-01")
        ] {check(hits(query).contains(key),query+" should find "+key)}
        for query in ["F=mv₂/r","F=mv³/r","F=-mv²/r","a=v_2/r","E=FL⁰/(AΔL)"] {
            check(hits(query).isEmpty,"conflicting script or sign "+query)
        }
        for (symbol,name) in [("ξ","xi"),("ψ","psi"),("μ","mu"),("π","pi"),("ε","epsilon"),("θ","theta")] {
            check(hits(symbol)==hits("\\"+name) && hits(symbol)==hits(name),"Greek name, glyph and LaTeX agree for "+name)
        }
        check(hits("ξ").isEmpty && hits("ψ").isEmpty,"Greek letters do not match a substring of an English word")
        check(hits("π").contains("NOTE-05") && hits("a=4pi^2r/T^2").contains("NOTE-05"),"pi shorthand still finds circular motion")
        let index=EquationIndex(book)
        for e in index.all where !e.key.contains("=") {
            check(index.adjust("z=",ocr:e.tex).tex=="z=","approximation hint "+e.key)
        }
        check(index.bonus("F=mv²/r")==0 && index.bonus(extras[0].tex)==0,"picker spellings cannot influence OCR")
        func styled(_ value:String)->[String] {
            let item=Fragment(kind:.formula,text:"",latex:value,note:"",source:Data(),
                              frame:CGRect(x:0,y:0,width:0.5,height:0.1))
            return ScienceStyle.groups([item]).map(\.latex)
        }
        check(styled("²²₁₁Na→²²₁₀Ne+⁰₊₁e")==[#"{}_{11}^{22}\mathrm{Na}\to{}_{10}^{22}\mathrm{Ne}+{}_{+1}^{0}\mathrm{e}"#],"signed positron")
        check(styled("¹⁴₆C→¹⁴₇N+⁰₋₁e")==[#"{}_{6}^{14}\mathrm{C}\to{}_{7}^{14}\mathrm{N}+{}_{-1}^{0}\mathrm{e}"#],"signed electron")
        for input in ["⁰₊₂e","⁰₋₀e","⁰₊₁","²²₁₂Na","²²₁₁Na→²²₁₀Ne+"] {
            check(styled(input).isEmpty,"invalid or incomplete nucleus "+input)
        }
        for (value,hint) in [(#"v_{0}=v+\gamma t"#,"v0=v+yt"),(#"v_{0}=v+\nu_{1}"#,"v0=v+u1"),
                             (#"v_{0}=v=\gamma_{0}"#,"v0=v"),(#"v=\gamma_{0}+\nu_{1}"#,"v=γ0+ν1")] {
            check(Physics.refine(value,evidence:hint,assist:true).0==value,"unrelated v in "+value)
        }
        for (value,hint,expected) in [(#"\gamma_{0}=v"#,"v0=v","v_{0}=v"),
                                       (#"|\gamma^{2}=\nu_{0}^{2}+2as|"#,"v²=v2+2as","v^{2}=v_{0}^{2}+2as"),
                                       (#"v^{2}=\nu_{0}^{2}+2as"#,"v²=v₀²+2as","v^{2}=v_{0}^{2}+2as")] {
            let result=Physics.refine(value,evidence:hint,assist:true)
            check(result.0==expected && !result.1.isEmpty,"corroborated, flagged correction "+value)
            check(Physics.refine(value,evidence:hint,assist:false).0==value,"assistance disabled "+value)
        }
        failures.forEach { print("FAIL",$0) }
        print("Math edge",count-failures.count,"passed,",failures.count,"failed")
        if !failures.isEmpty { exit(1) }
    }
}

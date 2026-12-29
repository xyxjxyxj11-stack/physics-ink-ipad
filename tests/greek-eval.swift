import Foundation

@main struct GreekEvaluation {
    static func main() throws {
        let file = CommandLine.arguments.contains("--pen") ? "tmp/greek/strokes.json" : "tmp/greek/samples.json"
        let rows = try JSONDecoder().decode([GreekSample].self,from:Data(contentsOf:URL(fileURLWithPath:file)))
        let lookup=Dictionary(uniqueKeysWithValues:GreekSymbols.palette.map{ ($0.tex,$0.symbol) })
        precondition(lookup.count==55 && Set(lookup.values).count==55)
        try JSONEncoder().encode(lookup.keys.sorted()).write(to:URL(fileURLWithPath:"tmp/greek/palette.json"))
        let specimen=try Gray.decode(rows.first!.image)
        func read(_ s:String)->Reading {Reading(value:s,score:0.99,lowest:0.99)}
        precondition(GreekSymbols.resolve(Gray(64,64),math:read("\\mu"),ocr:read("μ"),preferGreek:true)==nil)
        for pair in GreekSymbols.palette {
            let m=read("\\mathbf{"+pair.tex+"}")
            let choice=GreekSymbols.resolve(specimen,math:m,ocr:read(pair.symbol),preferGreek:false)
            precondition(choice?.tex==pair.tex,pair.symbol)
        }
        for (latin,greek) in ["w":"ω","v":"ν","p":"ρ","u":"μ","a":"α"] {
            let word=read(latin)
            let automatic=GreekSymbols.resolve(specimen,math:word,ocr:word,preferGreek:false)
            let picked=GreekSymbols.resolve(specimen,math:word,ocr:word,preferGreek:true)
            precondition(automatic==nil && picked.flatMap{lookup[$0.tex]}==greek && picked?.note.isEmpty==false)
        }
        for op in [#"\sum"#,#"\prod"#,#"\in"#,#"\equiv"#,#"\partial"#] {
            precondition(GreekSymbols.resolve(specimen,math:read(op),ocr:.empty,preferGreek:false)==nil)
        }
        let primary=Set("ω ν ρ μ α λ θ φ Δ Ω σ π".split(separator:" ").map(String.init))
        func family(_ v:String)->String { ["ϕ":"φ","ϑ":"θ","ϵ":"ε","ϱ":"ρ","ϖ":"π","ϰ":"κ","ς":"σ"][v] ?? v }
        let homographs=Set(Array("ΑΒΕΖΗΙΚΜΝΟΡΤΥΧο").map(String.init))
        var automatic=0, forced=0, wrong=0, foreign=0, negatives=0, selected=0, selectedAuto=0, selectedForced=0, trues=0, exact=0, distinct=0, autoDistinct=0
        var ms=[Double]()
        print("font\twanted\tauto\tforced\tmath\ttext\tms\tdata")
        for row in rows {
            let image=try Gray.decode(row.image)
            let f=Reading(value:row.formula,score:row.f,lowest:row.least)
            let t=Reading(value:row.text,score:row.t,lowest:row.minimum)
            func symbol(_ prefer:Bool)->String {
                guard let v=GreekSymbols.resolve(image,math:f,ocr:t,preferGreek:prefer) else {return "-"}
                return lookup[v.tex] ?? "?"
            }
            let start=Date()
            let a=symbol(false), p=symbol(true)
            let elapsed=Date().timeIntervalSince(start)*500
            ms.append(elapsed)
            var data=""
            #if GREEK_METRICS
            let d=GreekSymbols.metrics(image)
            let values=d.sorted{$0.value<$1.value}
            data=values.prefix(7).map{$0.key+String(format:"%.03f",$0.value)}.joined(separator:" ")+" #"+String(format:"%.03f",d[row.expected] ?? 9)
            #endif
            print([row.source,row.expected,a,p,f.value,t.value,String(format:"%.3f",elapsed),data].joined(separator:"\t"))
            if row.expected.first!.isASCII {
                negatives+=1
                if a != "-" {foreign+=1}
            } else {
                trues+=1
                let aa=family(a)==family(row.expected), pp=family(p)==family(row.expected)
                if aa {automatic+=1} else if a != "-" {wrong+=1}
                if pp {forced+=1}
                if p==row.expected {exact+=1}
                if !homographs.contains(row.expected) {
                    distinct+=1
                    if aa {autoDistinct+=1}
                }
                if primary.contains(row.expected) {
                    selected+=1
                    if aa {selectedAuto+=1}
                    if pp {selectedForced+=1}
                }
            }
        }
        print("SUMMARY", "Greek",trues,"auto",automatic,"wrong",wrong,"explicit",forced,"exact",exact,
              "Latin/digit",negatives,"false",foreign,"focus",selected,"auto",selectedAuto,"explicit",selectedForced,"distinct",autoDistinct,"/",distinct)
        precondition(negatives>0 && selected>0 && foreign==0, "Latin or numeric symbol changed to Greek in automatic mode")
        precondition(selectedForced*100>=90*selected && selectedAuto*100>=75*selected)
        print("TIME per call ms",ms.sorted()[ms.count/2],"max",ms.max() ?? -1)
    }
}

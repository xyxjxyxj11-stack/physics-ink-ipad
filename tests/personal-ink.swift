import Foundation
import CoreGraphics
import CoreText

/// The drawing, source marker, corrections and storage directory are test-only.
private struct Example {
    let image: Gray
    var item: Fragment

    init(_ pen: String, read: String, variant: Int = 0, step: Int = 100, col: Int = 1,
         slot: CellSlot = .base, role: FormulaRole? = nil, scale: CGFloat = 1,
         font: String? = nil, kind: ContentKind = .formula) throws {
        let glyph: CGPath
        if let font {
            guard let path = GreekFixtures.path(pen.first!, GreekFixtures.font(font)) else {
                throw InkError.problem("Missing fixture glyph \(pen) in \(font)")
            }
            glyph = path
        } else { glyph = GreekPen.shape(pen) }
        let slants: [CGFloat] = [-0.045, 0, 0.048, 0.018, -0.022, 0.034, 0.32]
        let widths: [CGFloat] = [0.070, 0.079, 0.075, 0.073, 0.077, 0.072, 0.13]
        let side = CGFloat(step) * (slot.isScript ? 0.25:0.5) * scale
        let g = try GreekFixtures.raster(glyph, cap: side, skew: slants[variant],
                                         stroke: font == nil ? widths[variant]*side:0)
        var canvas = Gray(5*step, 3*step)
        let grid = CellGrid(size: CGSize(width:canvas.width,height:canvas.height),step:CGFloat(step))
        let mark = CellMark(at:CellAddress(row:1,col:col),slot:slot)
        let frame = grid.frame(mark.at,slot:slot)
        let x = Int((frame.midX*CGFloat(canvas.width)).rounded()) - g.width/2
        let y = Int((frame.midY*CGFloat(canvas.height)).rounded()) - g.height/2
        for i in 0..<g.height {
            let start = (y+i)*canvas.width+x
            canvas.pixels[start..<(start+g.width)] = g.pixels[(i*g.width)..<((i+1)*g.width)]
        }
        image = canvas
        let ink = canvas.inkBox(below:185)!.rect.applying(.init(scaleX:1/CGFloat(canvas.width),
                                                              y:1/CGFloat(canvas.height)))
        item = Fragment(kind:kind,text:kind == .text ? read:"fake-private-note",
                        latex:kind == .formula ? QuickChoice.code(read):"",
                        note:"fake-private-review",source:Data("test-only-image-marker".utf8),
                        frame:frame,cell:mark,inkFrame:ink,inkColor:"#292970",role:role)
    }

    func corrected(_ label:String) -> Fragment {
        var copy = item
        if copy.kind == .text { copy.text = label }
        else { copy.latex = QuickChoice.code(label) }
        copy.note = ""
        return copy
    }

    var page: InkPage { InkPage(rows:[[item]],truncated:true,outsideGrid:4) }

    func result(_ model:PersonalInk, mode:CellMode = .physics, fixed:Set<CellMark> = []) -> Fragment {
        let output = model.apply(page,mode:mode,snapshot:image,fixed:fixed)
        precondition(output.truncated && output.outsideGrid==4 && output.rows.count==1 && output.rows[0].count==1)
        let answer = output.rows[0][0]
        var copy = answer
        copy.text=item.text; copy.latex=item.latex; copy.note=item.note
        precondition(copy==item,"An automatic suggestion moved, recoloured or retagged a cell")
        return answer
    }
}

@main
private struct PersonalProbe {
    static func check(_ ok:Bool,_ title:String) throws {
        if !ok { throw InkError.problem("FAIL "+title) }
        print("PASS",title)
    }
    static func main() async {
        do {
            try run()
            try await actualCells()
        }
        catch { print(error.localizedDescription);exit(1) }
    }

    static func actualCells() async throws {
        let folder=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        var model=PersonalInk(folder:folder)
        try model.clear()
        let engine=PageEngine(assets:URL(fileURLWithPath:"物理板书.swiftpm/Assets"))
        var recovered=0,unchanged=0,changed=0
        // The real mathematical reader varies between v and V. Teach each
        // original label independently, then use fresh variations elsewhere.
        for step in [90,100,110] {
            for i in 0...2 {
                let image=try Example("ν",read:"v",variant:i,step:step).image
                let grid=CellGrid(size:CGSize(width:image.width,height:image.height),step:CGFloat(step))
                let input=try await engine.parseCells(image,grid:grid,mode:.physics)
                guard let sample=input.rows.first?.first, ["v","V"].contains(sample.latex) else {continue}
                var corrected=sample
                corrected.latex = #"\nu"#
                try model.learn(before:sample,after:corrected,mode:.physics,snapshot:image)
            }
        }
        for i in 3...5 {
            let image=try Example("ν",read:"v",variant:i,step:105,col:3).image
            let grid=CellGrid(size:CGSize(width:image.width,height:image.height),step:105)
            let input=try await engine.parseCells(image,grid:grid,mode:.physics)
            let output=model.apply(input,mode:.physics,snapshot:image)
            if output.rows.first?.first?.latex == #"\nu"# {recovered+=1}
            if output.rows.first?.first?.latex == #"\nu"# && input.rows.first?.first?.latex != #"\nu"# {changed+=1}
            let other=try Example("v",read:"v",variant:i,step:105,col:2).image
            let latin=try await engine.parseCells(other,grid:grid,mode:.physics)
            let kept=model.apply(latin,mode:.physics,snapshot:other)
            if kept.rows==latin.rows && latin.rows.first?.first?.value=="v" {unchanged+=1}
        }
        print("CELL",model.count,"learned",recovered,"correct",changed,"changed",unchanged,"controls preserved")
        try check(model.count>=3 && changed>=2 && recovered==3 && unchanged==3,"real PageEngine.parseCells and a different v handwriting style")
        try model.clear()
    }
    static func run() throws {
        let fm = FileManager.default
        let folder = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let file = folder.appendingPathComponent("personal-ink-v1.json")
        var model = PersonalInk(folder:folder)
        let hold = try Example("ν",read:"v",variant:3,step:105,col:3)
        try check(model.count==0 && hold.result(model)==hold.item && !fm.fileExists(atPath:file.path),
                  "empty model is a no-op and does not write")
        let pairs = [("ν","v","v"),("ρ","p","p"),("ω","w","w"),("λ","Λ","Δ"),
                     ("l","I","y"),("v","V","ν"),("φ","ϕ","Φ"),("π","Π","n"),("x","X","y")]
        var hits=0, misses=0, negatives=0, total=0
        for (pen,from,other) in pairs {
            var learner = PersonalInk(folder:folder)
            try learner.clear()
            let unseen = try Example(pen,read:from,variant:3,step:105,col:3)
            for i in 0...2 {
                guard unseen.result(learner)==unseen.item else {throw InkError.problem("Before threshold")}
                let sample = try Example(pen,read:from,variant:i)
                let added = try learner.learn(before:sample.item,after:sample.corrected(pen),mode:.physics,
                                              snapshot:sample.image)
                let duplicate = try Example(pen,read:from,variant:i,col:2)
                let voted = try learner.learn(before:duplicate.item,after:duplicate.corrected(pen),mode:.physics,
                                              snapshot:duplicate.image)
                guard added && !voted && learner.count==i+1 else {
                    throw InkError.problem("Source uniqueness \(pen) \(i) \(learner.count)")
                }
            }
            let loaded = PersonalInk(folder:folder)
            guard loaded.count==3 else {throw InkError.problem("Reload \(pen)")}
            for variant in 3...5 {
                let test = try Example(pen,read:from,variant:variant,step:[105,96,110][variant-3],col:3)
                let answer = test.result(loaded)
                total+=1
                if answer.latex==QuickChoice.code(pen) && answer.showCheck {hits+=1}
                else {print("ABSTAIN",pen,variant)}
                guard answer==test.result(learner) else {throw InkError.problem("Persistence mismatch")}
            }
            for sample in [
                try Example(other,read:from,variant:3),
                try Example(pen,read:from,variant:6),
                try Example(pen,read:from,variant:3,scale:0.66),
                try Example(pen,read:from,variant:3,scale:1.38),
                try Example(from=="ϕ" ? "φ":from,read:from,font:"Georgia"),
                try Example(from=="ϕ" ? "φ":from,read:from,font:"Verdana")
            ] {
                negatives+=1
                if sample.result(loaded) != sample.item {misses+=1; print("FALSE",pen,negatives)}
            }
            for mode:CellMode in [.auto,.greek,.english,.chinese] {
                guard unseen.result(loaded,mode:mode)==unseen.item else {throw InkError.problem("Mode leak")}
            }
        }
        print("RESULT unseen", hits, "/",total,"negative errors",misses,"/",negatives)
        try check(hits>=20 && misses==0,"unseen variations, other styles, languages, scales and shapes")
        try model.clear()
        for i in 0...2 {
            let s = try Example("ν",read:"v",variant:i)
            try model.learn(before:s.item,after:s.corrected("ν"),mode:.physics,snapshot:s.image)
            var moved = try Example("ν",read:"v",variant:i+1,step:114,col:2)
            moved.item.id = s.item.id
            guard try !model.learn(before:moved.item,after:moved.corrected("ν"),mode:.physics,snapshot:moved.image)
            else {throw InkError.problem("Replayed physical source")}
        }
        let answer = hold.result(model)
        try check(answer.latex == #"\nu"# && answer.showCheck, "three independent corrections activate a matching suggestion")
        let fixed:Set<CellMark> = [hold.item.cell!]
        try check(hold.result(model,fixed:fixed)==hold.item,"fixed glyph stays untouched")
        let script = try Example("ν",read:"v",variant:3,slot:.upper)
        let role = try Example("ν",read:"v",variant:3,role:.math)
        try check(script.result(model)==script.item && role.result(model)==role.item,"scope excludes other indices and guide roles")
        for role:FormulaRole in [.integral,.differential,.partial,.x,.t,.chemical,.numbers,.element,.arrow,.plus] {
            let s=try Example("ν",read:"v",role:role)
            let added=try model.learn(before:s.item,after:s.corrected("ν"),mode:.physics,snapshot:s.image)
            guard !added && s.result(model)==s.item else {throw InkError.problem("Protected guide \(role)")}
        }
        for label in ["v","hello","x",#"\frac{p}{t}"#,"+","物理"] {
            guard try !model.learn(before:hold.item,after:hold.corrected(label),mode:.physics,snapshot:hold.image)
            else {throw InkError.problem("Rejected edit \(label)")}
        }
        var moved=hold.corrected("ν")
        moved.cell=CellMark(at:hold.item.cell!.at,slot:.lower)
        guard try !model.learn(before:hold.item,after:moved,mode:.physics,snapshot:hold.image),
              try !model.learn(before:hold.item,after:hold.corrected("ν"),mode:.physics,snapshot:Gray(80,80))
        else {throw InkError.problem("Unexpected learning from moved or blank mark")}
        let text=try Example("l",read:"I",slot:.whole,kind:.text)
        var number=text.item
        number.kind = .formula; number.latex="1"
        try check(try !model.learn(before:text.item,after:number,mode:.english,snapshot:text.image),
                  "no cross-type I to 1, whole words, operators, guide meanings or moved marks")
        let bytes=try Data(contentsOf:file)
        let payload=String(decoding:bytes,as:UTF8.self)
        let archive=try JSONSerialization.jsonObject(with:bytes) as! [String:Any]
        let records=archive["samples"] as! [[String:Any]]
        let valid=records.count==3 && records.allSatisfy { row in
            guard Set(row.keys)==Set(["scope","from","to","shape"]),
                  let shape=row["shape"] as? [String:String],shape.count==1,let code=shape["bytes"],
                  let feature=Data(base64Encoded:code),feature.count==39 else {return false}
            return true
        }
        try check(valid && !["fake-private","test-only","note","source","position","time","frame","uuid","path","color"]
                    .contains(where:payload.lowercased().contains),"compressed numeric classes and direction statistics only")
        var opposite=hold.item
        opposite.latex = #"\nu"#
        try model.learn(before:opposite,after:hold.item,mode:.physics,snapshot:hold.image)
        try check(hold.result(model)==hold.item && hold.result(PersonalInk(folder:folder))==hold.item,
                  "one close counterexample vetoes prior votes after reload")
        try model.clear()
        try check(model.count==0 && !fm.fileExists(atPath:file.path) && hold.result(model)==hold.item,
                  "clear removes all saved and in-memory samples")
        for i in 0...2 {
            let s=try Example("v",read:"V",variant:i,slot:.whole,kind:.text)
            try model.learn(before:s.item,after:s.corrected("v"),mode:.english,snapshot:s.image)
        }
        let word=try Example("v",read:"V",variant:3,step:105,col:3,slot:.whole,kind:.text)
        try check(word.result(model,mode:.english).text=="v" && word.result(model,mode:.auto)==word.item,
                  "same-language single-letter correction, automatic mode still unchanged")
        try model.clear()
        var bad=records[0]
        bad["shape"]=["bytes":Data(repeating:0,count:39).base64EncodedString()]
        let invalid=[Data("broken".utf8),Data(repeating:0,count:70_000),
                     try JSONSerialization.data(withJSONObject:["version":2,"samples":records]),
                     try JSONSerialization.data(withJSONObject:["version":1,"samples":records+[bad]]),
                     try JSONSerialization.data(withJSONObject:["version":1,"samples":Array(repeating:records[0],count:3)])]
        for data in invalid {
            try data.write(to:file,options:.atomic)
            let empty=PersonalInk(folder:folder)
            guard empty.count==0 && hold.result(empty)==hold.item else {throw InkError.problem("Malformed archive loaded")}
        }
        try model.clear()
        try check(!fm.fileExists(atPath:file.path),"corrupt, oversized, wrong-version and duplicate samples are ignored and clearable")
        let target=folder.appendingPathComponent("test-target.json")
        try bytes.write(to:target)
        try fm.createSymbolicLink(at:file,withDestinationURL:target)
        let linked=PersonalInk(folder:folder)
        try model.clear()
        try check(try linked.count==0 && Data(contentsOf:target)==bytes,"no following a sample file symlink")
        var accepted=0,peak=0
        for group in QuickChoice.groups {
            for a in group where a.isLetter {
                guard let b=group.first(where:{$0 != a && $0.isLetter}) else {continue}
                for i in 0...2 {
                    let s=try Example("ν",read:String(a),variant:i)
                    if try model.learn(before:s.item,after:s.corrected(String(b)),mode:.physics,snapshot:s.image) {
                        accepted+=1;peak=max(peak,model.count)
                    }
                }
            }
        }
        let finalSize=try Data(contentsOf:file).count
        print("CAPACITY",accepted,"accepted, peak",peak,"current",model.count,"bytes",finalSize)
        try check(accepted>128 && peak<=128 && finalSize<65536 && PersonalInk(folder:folder).count==model.count,
                  "bounded records, bounded file and successful reload")
        try model.clear()
    }
}

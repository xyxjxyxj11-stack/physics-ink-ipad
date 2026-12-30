// Generated glyphs and the bundled CoreML models. No saved user ink.
import Foundation
import CoreText
import UIKit
import PencilKit

private struct NotationFixture {
    let step=100
    let grid:CellGrid
    var page=Gray(1100,600)
    var expected=[Fragment]()
    static func band(_ row:Int,_ col:Int,_ kind:FormulaBand.Kind,_ width:Int=1)->FormulaBand {
        FormulaBand(start:CellAddress(row:row,col:col),kind:kind,count:width)
    }
    static let bands=[
        band(1,1,.fraction,3),band(1,4,.fraction),band(1,6,.radical,3),
        band(2,1,.vector),band(2,3,.overline,2),band(2,6,.dot),band(2,8,.doubleDot),
        band(3,1,.derivative),band(3,3,.secondDerivative),
        band(4,1,.summation),band(4,3,.limit),band(4,6,.condition),band(5,1,.fraction,3)
    ]
    static let fractions=[
        band(1,1,.compoundFraction,2),band(1,4,.stackedFraction,2),
        band(1,7,.stackedFraction),band(3,4,.stackedFraction,3),band(3,8,.stackedFraction,2)
    ]
    init(fractions:Bool=false) throws {
        grid=CellGrid(size:CGSize(width:page.width,height:page.height),step:CGFloat(step),bands:fractions ? Self.fractions:Self.bands)
        if fractions {
            try put(1,1,"F");try put(2,1,"A")
            try put(3,1,"Δ",.base,#"\Delta"#);try put(3,2,"L")
            try put(4,1,"L");try put(4,1,"0",.lower)
            try put(1,4,"m");try put(1,5,"v");try put(1,5,"2",.upper);try put(2,4,"r")
            try put(1,7,"v");try put(1,7,"2",.upper);try put(2,7,"r")
            try put(3,4,"4");try put(3,5,"π",.base,#"\pi"#);try put(3,5,"2",.upper)
            try put(3,6,"r");try put(4,4,"T");try put(4,4,"2",.upper)
            try put(3,8,"F");try put(3,9,"L");try put(3,9,"0",.lower)
            try put(4,8,"A");try put(4,9,"x")
            return
        }
        try put(1,1,"a",.upper)
        try put(1,2,"+",.upper)
        try put(1,2,"c",.lower)
        try put(1,3,"b",.upper)
        try put(1,4,"2",.upper)
        try put(1,4,"3",.lower)
        try put(1,6,"x")
        try put(1,7,"-")
        try put(1,8,"2")
        try put(2,1,"v")
        try put(2,3,"A")
        try put(2,4,"B")
        try put(2,6,"x")
        try put(2,8,"x")
        try put(3,1,"y",.upper)
        try put(3,1,"x",.lower)
        try put(3,3,"y",.upper)
        try put(3,3,"x",.lower)
        try put(4,1,"S",.base,#"\sum"#)
        try put(4,1,"n",.upper)
        try put(4,1,"i=1",.lower)
        try put(4,3,"x")
        try put(4,3,"0",.lower)
        try put(4,6,"=",.base,#"\to"#)
        try put(4,6,"加热",.upper,#"\text{加热}"#)
        try put(5,1,"C",.upper)
        try put(5,2,"=",.upper)
        try put(5,3,"2",.upper)
        try put(5,1,"3",.lower)
        try put(5,2,"-",.lower)
        try put(5,3,"2",.lower)
    }
    private mutating func put(_ row:Int,_ col:Int,_ text:String,_ slot:CellSlot = .base,_ answer:String?=nil)throws {
        let mark=CellMark(at:CellAddress(row:row,col:col),slot:slot)
        guard let role=grid.role(mark.at) else {throw InkError.problem("Invalid fixture")}
        let frame=grid.frame(mark.at,slot:slot)
        let box=frame.applying(.init(scaleX:CGFloat(page.width),y:CGFloat(page.height)))
        let font=GreekFixtures.font(text.hasHan ? "PingFangSC-Regular":"ArialMT")
        let path=CGMutablePath()
        var x:CGFloat=0
        for letter in text {
            guard let glyph=GreekFixtures.path(letter,font) else {throw InkError.problem("Missing glyph \(letter)")}
            let r=glyph.boundingBoxOfPath
            path.addPath(glyph,transform:.init(translationX:x-r.minX,y:0))
            x+=r.width+7
        }
        let mask=try GreekFixtures.raster(path,cap:118)
        let crop=mask.crop(mask.inkBox()!)
        // Match the actual x-height. Making every lowercase c as tall as C
        // would deliberately remove an important visual cue from the input.
        let letterScale:CGFloat = text.count==1 && text.first?.isLowercase==true
            ? min(1,path.boundingBoxOfPath.height/CTFontGetCapHeight(font)):1
        let scale=min(box.width*0.84/CGFloat(crop.width),box.height*0.85*letterScale/CGFloat(crop.height))
        let image=try crop.resized(max(2,Int(scale*CGFloat(crop.width))),max(2,Int(scale*CGFloat(crop.height))))
        let left=Int(box.midX)-image.width/2,top=Int(box.midY)-image.height/2
        for y in 0..<image.height {for x in 0..<image.width {
            page.pixels[(top+y)*page.width+left+x]=image.pixels[y*image.width+x]
        }}
        expected.append(Fragment(kind:.formula,text:"",latex:answer ?? text,note:"",source:Data(),
                                 frame:frame,cell:mark,role:role))
    }
}

@main private enum NotationChecks {
    static let latex=[
        #"\frac{a+b}{c}"#,#"\frac{2}{3}"#,#"\sqrt{x-2}"#,
        #"\vec{v}"#,#"\overline{AB}"#,#"\dot{x}"#,#"\ddot{x}"#,
        #"\frac{\mathrm{d}y}{\mathrm{d}x}"#,#"\frac{\mathrm{d}^{2}y}{\mathrm{d}x^{2}}"#,
        #"\sum_{i=1}^{n}"#,#"\lim_{x\to 0}"#,#"\xrightarrow{\text{加热}}"#,
        #"\frac{C=2}{3-2}"#
    ]
    static func check(_ pass:Bool,_ text:String)throws {
        guard pass else {throw InkError.problem(text)}
        print("PASS",text)
        fflush(stdout)
    }
    @MainActor static func pencil(_ engine:PageEngine) async throws {
        let bands=[NotationFixture.band(1,1,.fraction,3),NotationFixture.band(1,5,.vector),
                   NotationFixture.band(1,7,.radical),NotationFixture.band(1,8,.fraction)]
        let size=CGSize(width:520,height:208)
        let grid=CellGrid(size:size,step:52,bands:bands)
        let ink=PenFixture.gridSample().strokes
        var strokes=[PKStroke]()
        func write(_ indices:[Int],_ col:Int,_ slot:CellSlot,fullHeight:Bool=false) {
            let glyph=indices.map{ink[$0]}
            let frame=grid.frame(CellAddress(row:1,col:col),slot:slot)
                .applying(.init(scaleX:size.width,y:size.height))
            let box=PKDrawing(strokes:glyph).bounds
            // Keep the original 52 pt fixture's lowercase x-height. Its v
            // spans 23 of the 33 available points, its 2 fills a script slot.
            let naturalHeight:CGFloat=indices == [0] && !fullHeight ? 33:box.height/0.85
            let scale=min(frame.width*0.85/box.width,frame.height/naturalHeight)
            let t=CGAffineTransform(a:scale,b:0,c:0,d:scale,tx:frame.midX-box.midX*scale,ty:frame.midY-box.midY*scale)
            for sample in glyph {
                let path=PKStrokePath(controlPoints:Array(sample.path),
                    creationDate:Date(timeIntervalSinceReferenceDate:Double(strokes.count)+5000))
                strokes.append(PKStroke(ink:sample.ink,path:path,transform:t,randomSeed:UInt32(strokes.count)+100))
            }
        }
        func read() async throws -> InkPage {
            guard let raster=PKDrawing(strokes:strokes).image(from:CGRect(origin:.zero,size:size),scale:2).cgImage else {
                throw InkError.problem("No PencilKit raster")
            }
            return try await engine.parseCells(Gray(blackInk:raster),grid:grid,mode:.physics)
        }
        write([2],2,.lower)
        let half=try await read()
        try check(half.plain=="$2$" && half.rows.flatMap(StructuredNotation.groups).isEmpty,
                  "denominator-first PencilKit input stays independent")
        write([0],1,.upper)
        write([14,15],2,.upper)
        write([2],3,.upper)
        write([0],5,.base)
        write([2],7,.base)
        write([0],8,.upper,fullHeight:true)
        write([2],8,.lower)
        let whole=try await read()
        print("PENCIL",whole.plain)
        try check(whole.rows.flatMap(StructuredNotation.groups).map(\.latex)==[
                    #"\frac{v+2}{2}"#,#"\vec{v}"#,#"\sqrt{2}"#,#"\frac{V}{2}"#],
                  "52-point PencilKit strokes distinguish v and V in fractions beside vector and radical templates")
    }
    @MainActor static func fractions(_ engine:PageEngine,_ renderer:InkRenderer,root:String) async throws {
        let fixture=try NotationFixture(fractions:true)
        let bands=NotationFixture.fractions
        let restored=try JSONDecoder().decode([FormulaBand].self,from:JSONEncoder().encode(bands))
        let grid=fixture.grid
        try check(restored==bands && FormulaBand.mapping(bands,cols:grid.cols,rows:grid.rows)?.count==24,
                  "multi-row footprints survive restore")
        try check(FormulaBand.mapping([bands[0],NotationFixture.band(4,2,.fraction)],cols:11,rows:6)==nil &&
                  FormulaBand.mapping([NotationFixture.band(3,2,.compoundFraction)],cols:11,rows:6)==nil,
                  "bottom-row overlap and overflow blocked")
        let ideal=InkPage.gridded(fixture.expected,skipped:0)
        let stacks=FractionStack.groups(ideal,bands:bands)
        let expected=[#"\frac{\frac{F}{A}}{\frac{\Delta L}{L_{0}}}"#,#"\frac{mv^{2}}{r}"#,#"\frac{v^{2}}{r}"#,
                      #"\frac{4\pi^{2}r}{T^{2}}"#,#"\frac{FL_{0}}{Ax}"#]
        print("STACKED ideal",ideal.plain(bands:bands))
        try check(stacks.map(\.latex)==expected &&
                  expected.allSatisfy{ideal.plain(bands:bands).contains($0)},"nested Young modulus, circular motion, full script transcription")
        let stack=stacks[0]
        try check(stack.rowCount==4 && stacks.dropFirst().allSatisfy{$0.rowCount==2},
                  "both inner pairs belong to one four-row fraction")
        let clean=InkPage(rows:[])
        try check(FractionStack.groups(clean,bands:bands).isEmpty && clean.plain(bands:bands).isEmpty,"no invented value in empty slots")
        let stress=InkPage.gridded(Array(stack.items.prefix(4)),skipped:0)
        try check(FractionStack.groups(stress,bands:bands).map(\.latex)==[#"\frac{F}{A}"#],"no denominator inferred while strain is unfinished")
        var items=stack.items
        items[0].latex="P"
        let fixed=InkPage.gridded(items,skipped:0)
        try check(fixed.plain(bands:bands).contains(#"\frac{P}{A}"#),"one corrected symbol never replaced by the catalog")
        items[0].kind = .ink
        let unclear=InkPage.gridded(items,skipped:0)
        try check(FractionStack.groups(unclear,bands:bands).map(\.latex)==[#"\frac{\Delta L}{L_{0}}"#],"raw ink blocks only its own quotient")
        let orphan=InkPage.gridded(stacks[2].items.filter{$0.value != "v"},skipped:0)
        try check(FractionStack.groups(orphan,bands:bands).isEmpty,"unattached exponent never earns a fraction bar")
        let result=try await renderer.render(ideal,size:grid.size,bands:bands)
        try check(result.items==ideal.rows.flatMap{$0} && result.composites.map(\.value)==expected &&
                  result.composites.flatMap(\.rules).count==7 && result.failed.isEmpty,"one or three rules, no synthetic locked glyphs")
        let nested=result.composites[0]
        try check(nested.rules.count==3 && nested.rules[1].width>nested.rules[0].width &&
                  nested.rules[1].width>nested.rules[2].width && nested.rules[0].maxY<nested.rules[1].minY &&
                  nested.rules[1].maxY<nested.rules[2].minY,"actual outer fraction bar longer than either inner bar")
        for group in result.composites {
            let center=group.frame.midX
            try check(group.rules.allSatisfy{abs($0.midX-center)*grid.size.width<0.5} &&
                      abs(group.rules[group.rules.count/2].midY-group.frame.midY)*grid.size.height<0.5,
                      "all KaTeX rules centered on the same axis")
            try check(group.items.allSatisfy{v in
                guard let target=result.projected[v.id] else {return false}
                return !target.isEmpty && group.frame.insetBy(dx:-0.0001,dy:-0.0001).contains(target)
            },"each printed glyph retains a measured tap target")
        }
        let force=result.composites[1],r=force.items.first{$0.value=="r"}!
        let v=force.items.first{$0.value=="v"}!,power=force.items.first{$0.value=="2"}!
        try check(abs(result.projected[r.id]!.midX-force.frame.midX)*grid.size.width<2 &&
                  result.projected[r.id] != r.frame &&
                  result.projected[power.id]!.midY<result.projected[v.id]!.midY &&
                  result.projected[power.id]!.midX>result.projected[v.id]!.midX,
                  "short denominator centered and exponent beside its own base")
        let both=try await renderer.render(ideal,size:grid.size,bands:bands)
        try check(result.projected==both.projected && result.composites.flatMap(\.rules)==both.composites.flatMap(\.rules),
                  "cached fraction projection preserves rule and glyph coordinates")
        try result.pdf.write(to:URL(fileURLWithPath:root).appendingPathComponent("fractions.pdf"))
        var unreadable=fixture.expected
        guard let child=unreadable.firstIndex(where:{$0.cell?.at==CellAddress(row:2,col:4)}) else {
            throw InkError.problem("No test denominator")
        }
        unreadable[child].latex = #"\unrenderableink"#
        let rejection=try await renderer.render(InkPage.gridded(unreadable,skipped:0),size:grid.size,bands:bands)
        try check(rejection.failed==[unreadable[child].id.uuidString] && rejection.items.count==unreadable.count-1 &&
                  rejection.composites.flatMap(\.rules).count==6 && rejection.composites.contains{$0.value==expected[0]},
                  "unrenderable denominator keeps its ink and drops only its own rule")
        guard let provider=CGDataProvider(data:result.pdf as CFData),let doc=CGPDFDocument(provider),
              let sheet=doc.page(at:1),let proof=PDFSheet.proof(sheet,width:1100,height:600) else {throw InkError.problem("fraction proof")}
        for rule in result.composites.flatMap(\.rules) {
            let y=Int((rule.midY*600).rounded())
            let x0=Int(rule.minX*1100)+6,x1=Int(rule.maxX*1100)-6
            try check((x0..<x1).allSatisfy{x in (y-2...y+2).contains{proof.pixels[$0*1100+x]<204}},"continuous KaTeX bar across measured width")
        }
        let actual=try await engine.parseCells(fixture.page,grid:grid,mode:.chinese)
        for f in actual.rows.joined() {
            if let want=fixture.expected.first(where:{$0.cell==f.cell}),want.value != f.value {
                print("STACK DIFF",f.cell!,want.value,f.value,f.note)
            }
        }
        print("STACKED model",actual.plain(bands:bands))
        try check(Set(actual.rows.joined().compactMap(\.cell))==Set(fixture.expected.compactMap(\.cell)),"recognition found all hand slots")
        try check(FractionStack.groups(actual,bands:bands).map(\.latex)==expected,"CoreML stacked expressions exactly transcribed")
        let rendered=try await renderer.render(actual,size:grid.size,bands:bands)
        try check(rendered.failed.isEmpty && rendered.items.count==fixture.expected.count,"recognized stacked formulas retain every symbol")
    }
    @MainActor static func equations(_ engine:PageEngine,_ renderer:InkRenderer,root:String) async throws {
        let bands=FractionPencil.equations,size=FractionPencil.size
        let grid=CellGrid(size:size,step:52,bands:bands)
        let expected=FractionPencil.whole
        for (offset,pdf) in [(0,false),(-26,false),(26,false),(0,true)] {
            let ink=FractionPencil.sample(scriptWidth:2.5,leadOffset:offset)
            let image=ink.image(from:CGRect(origin:.zero,size:size),scale:2)
            let gray=try Gray(blackInk:image.cgImage!)
            let actual:InkPage
            if pdf {actual=try await engine.parseMixed(gray,grid:grid,mode:.auto,fixed:[],assist:true)}
            else {actual=try await engine.parseCells(gray,grid:grid,mode:.auto)}
            let groups=FractionExpression.groups(actual,bands:bands)
            print("FULL",offset,pdf,actual.plain(bands:bands),groups.map(\.latex))
            for f in actual.rows.joined() where f.role != .math {
                print("LABEL",f.cell?.at as Any,f.value,f.note)
            }
            let result=try await renderer.render(actual,size:size,bands:bands)
            for g in result.composites where g.fraction {
                let eq=g.leftItems.last.flatMap{result.projected[$0.id]?.midY}
                print("WHOLE",g.value,g.rules.count,eq.map{($0-g.frame.midY)*size.height} as Any)
            }
            try check(groups.map(\.latex)==expected && expected.allSatisfy{actual.plain(bands:bands).contains("$"+$0+"$")},
                      "handwritten label and quotient copied once on the same axis")
            try check(result.failed.isEmpty && result.composites.map(\.value)==expected &&
                      result.composites.flatMap(\.rules).count==5 && result.projected.count==19,
                      "nineteen original operands in three complete equations, all individually mapped")
            try check(result.composites.allSatisfy { group in
                guard let sign=group.leftItems.last,sign.value=="=",let hit=result.projected[sign.id],
                      group.rules.count==1 || group.rules.count==3 else {return false}
                return abs(hit.midY-group.rules[group.rules.count/2].midY)*size.height<0.5
            },"printed equality and main rule share an axis at offset \(offset), mixed PDF \(pdf)")
            if offset==0 && !pdf {
                try result.pdf.write(to:URL(fileURLWithPath:root).appendingPathComponent("handwritten-equations.pdf"))
                try FractionParity.prove(result,ink:ink,in:URL(fileURLWithPath:root),whole:true)
            }
        }
    }
    @MainActor static func neighbours(_ renderer:InkRenderer) async throws {
        let band=FormulaBand(start:.init(row:1,col:6),kind:.fraction)
        let grid=CellGrid(size:FractionPencil.size,step:52,bands:[band])
        func field(_ col:Int,_ value:String,_ slot:CellSlot = .base,_ row:Int=1)->Fragment {
            let m=CellMark(at:.init(row:row,col:col),slot:slot)
            return Fragment(kind:slot == .whole ? .text:.formula,text:slot == .whole ? value:"",latex:slot == .whole ? "":value,
                note:"",source:Data(),frame:grid.frame(m.at,slot:m.slot),cell:m,role:grid.role(m.at))
        }
        let terms=[field(6,"F",.upper),field(6,"A",.lower)]
        let name=field(4,"E",.whole),equals=field(5,"=")
        func page(_ extra:[Fragment])->InkPage {InkPage.gridded(terms+extra,skipped:0)}
        func separate(_ extra:[Fragment])->Bool {
            let g=FractionExpression.groups(page(extra),bands:[band])
            return g.count==1 && g[0].left.isEmpty && g[0].latex == #"\frac{F}{A}"#
        }
        try check(separate([]) && separate([equals]) && separate([name]) && separate([name,field(5,"-")]) &&
                  separate([field(3,"E"),equals]) && separate([name,field(5,"=",.base,2)]),
                  "no insertion of missing variable or sign, no inference across gaps or rows")
        var vertical=name;vertical.vertical=true
        var upright=name
        upright.cell=nil
        upright.columnID=UUID()
        upright.columnWord=UUID()
        let neighbour=InkPage(rows:[[upright],[equals],terms])
        var horizontal=upright
        horizontal.columnID=nil
        horizontal.columnWord=nil
        let sameArea=InkPage(rows:[[horizontal,equals],terms])
        try check(FractionExpression.groups(neighbour,bands:[band]).first?.left.isEmpty==true &&
                  FractionExpression.groups(sameArea,bands:[band]).first?.left.isEmpty==false,
                  "a locked upright E beside a fraction stays in its column, horizontal E joins")
        var unknown=name;unknown.kind = .ink
        let word=[field(1,"N",.whole),field(2,"O",.whole),field(3,"T",.whole),name]
        try check(separate([vertical,equals]) && separate([unknown,equals]) && separate(word+[equals]) &&
                  PrintLayout(page(word+[equals]),natural:true,bands:[band]).composites.contains{$0.word && $0.value=="NOTE"},
                  "vertical writing, unreadable ink and an adjacent English word remain independent")
        let clean=page([field(1,"压",.whole),field(2,"强",.whole),name,equals])
        let formatted=try await renderer.render(clean,size:grid.size,bands:[band])
        try check(formatted.failed.isEmpty && formatted.composites.first?.value == #"E=\frac{F}{A}"# &&
                  formatted.projected.count==4 && clean.plain(bands:[band]).contains(#"$E=\frac{F}{A}$"#),
                  "compact ratio binds adjacent single letter without modifying Chinese text")
        let detached=try await renderer.render(clean,size:grid.size,bands:[band],separate:[name.id])
        try check(detached.composites.first?.value == #"\frac{F}{A}"# && detached.projected.count==2,
                  "a rejected left side falls back to the intact fraction")
        let annotated=page([field(4,#"\sigma"#),field(4,"1",.lower),equals])
        let scripted=try await renderer.render(annotated,size:grid.size,bands:[band])
        try check(scripted.composites.first?.value == #"\sigma_{1}=\frac{F}{A}"# &&
                  scripted.projected.count==5 && scripted.failed.isEmpty,"Greek variable with its own subscript")
        let stack=FormulaBand(start:.init(row:1,col:6),kind:.stackedFraction,count:2)
        let full=CellGrid(size:grid.size,step:52,bands:[stack])
        func operand(_ row:Int,_ col:Int,_ value:String,_ slot:CellSlot = .base)->Fragment {
            var part=field(col,value,slot,row)
            let at=CellAddress(row:row,col:col)
            part.role=full.role(at)
            part.frame=full.frame(at,slot:slot)
            return part
        }
        let base=operand(1,7,"v"),lower=operand(1,7,"0",.lower),upper=operand(1,7,"2",.upper)
        let parts=[upper,lower,base,operand(1,6,"m"),operand(2,6,"r"),field(4,"F"),field(4,"c",.lower),equals]
        let force=InkPage.gridded(parts,skipped:0)
        let written=try await renderer.render(force,size:full.size,bands:[stack])
        let equation = #"F_{c}=\frac{mv_{0}^{2}}{r}"#
        try check(force.plain(bands:[stack])=="$"+equation+"$" && written.composites.map(\.value)==[equation]
                  && written.failed.isEmpty && Set(written.projected.keys)==Set(parts.map(\.id)),
                  "both script boxes and subscripted force survive writing indices before their bases")
        if let a=written.projected[upper.id],let b=written.projected[lower.id],let v=written.projected[base.id] {
            try check(a.midX>v.midX && b.midX>v.midX && a.midY<v.midY && b.midY>v.midY && !a.intersects(b),
                      "upper and lower indices have distinct measured correction targets")
        }
        let stored=field(4,"P=")
        var joined=stored;joined.cell=nil
        joined.frame=grid.rect(stored.cell!.at).union(grid.rect(equals.cell!.at)).insetBy(dx:0.02,dy:0.04)
        let free=InkPage(rows:[[joined],terms])
        let prior=try await renderer.render(free,size:grid.size,bands:[band])
        try check(prior.composites.first?.value == #"P=\frac{F}{A}"# && prior.projected.count==3 &&
                  free.plain(bands:[band]) == #"$P=\frac{F}{A}$"#,"prior free-paper label stays a single editable target")
    }
    // Read a line of both writing systems and real PencilKit equations on
    // one mixed PDF layer. Only the selected script is allowed to change.
    @MainActor static func bilingual(_ engine:PageEngine,_ renderer:InkRenderer,root:String) async throws {
        let folder=URL(fileURLWithPath:root)
        let words=try Gray.decode(Data(contentsOf:folder.appendingPathComponent("line.png")))
        let size=CGSize(width:624,height:416)
        let bands=FractionPencil.equations.map{$0.at(.init(row:$0.start.row+2,col:$0.start.col+1))}
        let grid=CellGrid(size:size,step:52,bands:bands)
        let ink=FractionPencil.sample(scriptWidth:2.5,leadOffset:0)
        let raw=ink.image(from:CGRect(origin:.zero,size:FractionPencil.size),scale:2)
        var source=Gray(1248,832)
        let x=(source.width-words.width)/2
        source.replace(Box(x,65,x+words.width,65+words.height),from:words,x:0,y:0)
        source.replace(Box(104,208,1144,832),from:try Gray(blackInk:raw.cgImage!),x:0,y:0)
        let recognized=try await engine.parseMixed(source,grid:grid,mode:.auto,fixed:[],assist:true)
        let text=recognized.rows.joined().filter{$0.kind == .text}.map(\.text)
        print("MIXED",text,recognized.plain(bands:bands))
        try check(text==["初速度与动能","Initial velocity and kinetic energy"] &&
                  FractionExpression.groups(recognized,bands:bands).map(\.latex)==FractionPencil.whole,
                  "offline bilingual text and full equations recognized together")
        func draw(_ name:String) async throws -> (Gray,[CGRect]) {
            let result=try await renderer.render(recognized,size:size,bands:bands)
            guard result.failed.isEmpty,result.items.count==21,
                  let src=CGDataProvider(data:result.pdf as CFData),let doc=CGPDFDocument(src),
                  let p=doc.page(at:1),let proof=PDFSheet.proof(p,width:624,height:416)
            else {throw InkError.problem("Bilingual PDF rendering failed")}
            try result.pdf.write(to:folder.appendingPathComponent(name+".pdf"))
            let boxes=result.composites.filter(\.fraction).flatMap{group in
                group.rules+group.items.compactMap{result.projected[$0.id]}
            }
            return (proof,boxes)
        }
        renderer.english = .standard;renderer.selectChinese(.standard)
        let (initial,a)=try await draw("mixed-default")
        renderer.english=NoteFace.all[5]
        let (latin,b)=try await draw("mixed-english")
        renderer.selectChinese(HanFace.all[2])
        let (han,c)=try await draw("mixed-both")
        let zh=Box(0,0,203,101),en=Box(210,0,624,101),math=Box(0,104,624,416)
        func same(_ s:Gray,_ t:Gray,_ box:Box)->Bool {s.crop(box).pixels==t.crop(box).pixels}
        let regions=[zh,en,math]
        print("LANGUAGE AREAS",regions.map{initial.inkBox($0) as Any},regions.map{same(initial,latin,$0)},regions.map{same(latin,han,$0)})
        try check(regions.allSatisfy{initial.inkBox($0) != nil} && same(initial,latin,zh) && !same(initial,latin,en) && !same(latin,han,zh) && same(latin,han,en),
                  "changing one of two bundled fonts affects only the chosen language")
        try check(a.count==24 && a==b && b==c && same(initial,latin,math) && same(latin,han,math),
                  "all three formula images and every correction target stay fixed after both font changes")
        renderer.english = .standard;renderer.selectChinese(.standard)
        // Three unscaled crops of the recognition result, aligned to the
        // same input line. Caption fonts are separate from the note itself.
        let rect=CGRect(x:0,y:0,width:624,height:326)
        var printed=0
        let pages=[("mixed-default","志莽行","Libre Baskerville Italic"),
                   ("mixed-english","志莽行","Lora"),
                   ("mixed-both","马善政楷书","Lora")]
        let proof=UIGraphicsPDFRenderer(bounds:rect).pdfData { page in
            page.beginPage()
            let g=page.cgContext
            g.setFillColor(UIColor.white.cgColor);g.fill(rect)
            let accent=UIColor(red:0.06,green:0.32,blue:0.28,alpha:1)
            let quiet=UIColor(red:0.35,green:0.42,blue:0.45,alpha:1)
            let pale=UIColor(red:0.938,green:0.967,blue:0.958,alpha:1)
            func label(_ text:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ color:UIColor) {
                (text as NSString).draw(at:CGPoint(x:x,y:y),withAttributes:[
                    .font:UIFont.systemFont(ofSize:size,weight:.semibold),.foregroundColor:color])
            }
            g.setFillColor(pale.cgColor);g.fill(CGRect(x:0,y:0,width:624,height:44))
            label("书圣模拟器",36,12,15,accent)
            label("同一行笔记，中英文分别选字体",362,13,14,accent)
            for (i,item) in pages.enumerated() {
                let y=CGFloat(53+i*90)
                guard let doc=CGPDFDocument(folder.appendingPathComponent(item.0+".pdf") as CFURL),
                      let p=doc.page(at:1) else {continue}
                label(item.1,39,y+7,12,quiet);label(item.2,220,y+7,12,quiet)
                g.saveGState()
                g.clip(to:CGRect(x:0,y:y+27,width:rect.width,height:60))
                g.translateBy(x:0,y:y+size.height-1)
                g.scaleBy(x:1,y:-1);g.drawPDFPage(p);g.restoreGState()
                if i<2 {
                    g.setFillColor(pale.cgColor)
                    g.fill(CGRect(x:34,y:y+88,width:556,height:1))
                }
                printed+=1
            }
        }
        try check(printed==3,"three native bilingual outputs retained at physical size")
        try proof.write(to:folder.appendingPathComponent("bilingual-parity.pdf"))
    }
    @MainActor static func run() async throws {
        guard let root=ProcessInfo.processInfo.environment["NOTATION_HOME"],
              try Assets.userFolder().path==root+"/PhysicsInk" else {throw InkError.problem("Unverified test home")}
        let fixture=try NotationFixture()
        let bands=NotationFixture.bands
        let restored=try JSONDecoder().decode([FormulaBand].self,from:JSONEncoder().encode(bands))
        try check(restored==bands && FormulaBand.mapping(restored,cols:11,rows:6) != nil,
                  "all eleven template kinds survive Codable persistence")
        try check(FormulaBand.mapping(bands+[bands[0]],cols:11,rows:6)==nil &&
                  FormulaBand.mapping([NotationFixture.band(4,10,.radical,2)],cols:11,rows:6)==nil,
                  "overlapping and out-of-page templates are rejected")
        let legacy=Data(#"{"start":{"row":1,"col":1},"kind":"decay","count":1,"variable":"x"}"#.utf8)
        try check(try JSONDecoder().decode(FormulaBand.self,from:legacy).roles==[.numbers,.element,.arrow,.numbers,.element,.plus,.numbers,.element],
                  "legacy decay roles remain byte-compatible")
        let ideal=InkPage.gridded(fixture.expected,skipped:0)
        let groups=ideal.rows.flatMap(StructuredNotation.groups)
        print(ideal.plain)
        try check(groups.map(\.latex)==latex && ideal.plain.contains(#"$\frac{a+b}{c}\frac{2}{3}$"#),
                  "exact transcription including adjacent independent fractions")
        try check(groups.flatMap(\.items)==Array(ideal.rows.joined()) &&
                  groups.allSatisfy({g in g.items.allSatisfy{g.frame.contains($0.frame)}}) &&
                  groups.indices.allSatisfy({i in !groups.dropFirst(i+1).contains{$0.frame.intersects(groups[i].frame)}}),
                  "each original identity contributes once in its own printable area")
        let first=groups[0].items
        let single=first.filter{$0.cell?.at.col==2}
        let short=StructuredNotation.groups(single)
        try check(short.count==1 && short[0].frame.width*3<groups[0].frame.width,
                  "a single occupied column creates a short line that grows with the expression")
        let upper=first.filter{$0.cell?.slot == .upper}
        try check(StructuredNotation.groups(upper).isEmpty && !InkPage.transcription(upper).contains("frac") &&
                  !InkPage.transcription(upper).contains("^"),"an unfinished numerator does not invent a denominator or exponent")
        var obstacle=first
        obstacle[1].kind = .ink
        try check(StructuredNotation.groups(obstacle).isEmpty,"unreadable ink is never covered by the combined expression")
        var neighbour=first[0]
        neighbour.id=UUID()
        neighbour.cell=CellMark(at:CellAddress(row:1,col:0),slot:.base)
        neighbour.role=nil
        try check(StructuredNotation.groups([neighbour]+first).isEmpty,"reject a region occupied by an unrelated corrected glyph")
        var corrected=groups[0].items
        corrected[0].latex="z"
        try check(InkPage.transcription(corrected)==#"$\frac{z+b}{c}$"#,"correcting a child immediately updates the expression")
        let engine=PageEngine(assets:Assets.root)
        let blank=try await engine.parseCells(Gray(1100,600),grid:fixture.grid,mode:.physics)
        try check(blank.empty && blank.plain.isEmpty,"blank templates contain no generated symbols")
        let actual=try await engine.parseCells(fixture.page,grid:fixture.grid,mode:.chinese)
        print("MODEL\n"+actual.plain)
        let recognized=Array(actual.rows.joined())
        try check(Set(recognized.compactMap(\.cell))==Set(fixture.expected.compactMap(\.cell)) &&
                  actual.outsideGrid==0,"every physical sample reached the intended slot")
        for f in recognized {
            if let expected=fixture.expected.first(where:{$0.cell==f.cell}),expected.value != f.value {
                print("DIFF",f.cell!,expected.value,f.value,f.note)
            }
        }
        let renderer=InkRenderer()
        let result=try await renderer.render(actual,size:fixture.grid.size)
        try check(result.composites.filter(\.fraction).allSatisfy{$0.rules.count==1},"compact fractions use KaTeX bars")
        try check(result.items==recognized && result.composites.count==groups.count && result.failed.isEmpty,
                  "actual model fragments survive grouped rendering, identity and PDF validation")
        try check(result.projected.count==recognized.count && result.projected.values.allSatisfy{!$0.isEmpty},
                  "every rendered template symbol retains a correction target")
        let repeated=try await renderer.render(actual,size:fixture.grid.size)
        try check(repeated.projected==result.projected && repeated.items==recognized,
                  "cached structured layout retains complete geometry")
        try result.pdf.write(to:URL(fileURLWithPath:root).appendingPathComponent("notation.pdf"))
        try check(actual.rows.flatMap(StructuredNotation.groups).map(\.latex)==latex,"CoreML reads the generated template worksheet")
        try await pencil(engine)
        try await fractions(engine,renderer,root:root)
        let size=FractionPencil.size,marks=FractionPencil.bands
        let handwritten=FractionPencil.sample().image(from:CGRect(origin:.zero,size:size),scale:2)
        let pencilPage=try await engine.parseCells(Gray(blackInk:handwritten.cgImage!),grid:CellGrid(size:size,step:52,bands:marks),mode:.physics)
        print("PENCIL STACK",pencilPage.plain(bands:marks))
        for item in pencilPage.rows.joined() {
            print("STROKE",item.cell!.at.row,item.cell!.at.col,item.cell!.slot,item.value,item.note)
        }
        try check(FractionStack.groups(pencilPage,bands:marks).map(\.latex)==FractionPencil.latex,
                  "52-point PencilKit Young modulus, centripetal force and acceleration")
        let printed=try await renderer.render(pencilPage,size:size,bands:marks)
        try check(printed.failed.isEmpty && printed.composites.flatMap(\.rules).count==5,
                  "PencilKit ratios keep all five rules")
        try printed.pdf.write(to:URL(fileURLWithPath:root).appendingPathComponent("handwritten-fractions.pdf"))
        let regular=FractionPencil.sample(scriptWidth:2.5)
        let reference=regular.image(from:CGRect(origin:.zero,size:size),scale:2)
        let source=try await engine.parseCells(Gray(blackInk:reference.cgImage!),grid:CellGrid(size:size,step:52,bands:marks),mode:.physics)
        try check(FractionStack.groups(source,bands:marks).map(\.latex)==FractionPencil.latex,
                  "standard-width PencilKit samples agree with fine scripts")
        let typeset=try await renderer.render(source,size:size,bands:marks)
        try FractionParity.prove(typeset,ink:regular,in:URL(fileURLWithPath:root))
        try await equations(engine,renderer,root:root)
        try await bilingual(engine,renderer,root:root)
        try await neighbours(renderer)
    }
    @MainActor static func main() async {
        do {try await run();exit(0)}
        catch {print("FAIL",error.localizedDescription);exit(1)}
    }
}

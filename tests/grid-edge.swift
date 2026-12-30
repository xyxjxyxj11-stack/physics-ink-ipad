// Local synthetic controls. Never opens a notebook or a personal ink profile.
import Foundation
import CoreGraphics
import CoreText

private struct EdgePage {
    let step:Int
    var paper:Gray
    var grid:CellGrid

    init(step:Int = 100,bands:[FormulaBand]=[],mixed:Bool=false) {
        self.step=step
        paper=Gray(step*14,step*10)
        grid=CellGrid(size:CGSize(width:paper.width,height:paper.height),step:CGFloat(step),bands:bands)
        grid.mixedScripts=mixed
    }
    mutating func write(_ text:String,row:Int=1,col:Int=1,vertical:Bool=false,slot:CellSlot = .whole,
                        center:CGPoint?=nil,fontName:String="ArialMT")throws {
        let font=GreekFixtures.font(fontName)
        let reference=GreekFixtures.path("H",font)!.boundingBoxOfPath.height
        for (k,ch) in text.enumerated() where !ch.isWhitespace {
            guard let path=GreekFixtures.path(ch,font) else {throw InkError.problem("Missing glyph "+String(ch))}
            let glyph=try GreekFixtures.raster(path,cap:112)
            let clip=glyph.crop(glyph.inkBox()!)
            let scale=slot.isScript ? 0.25 : slot == .base ? 0.47:0.65
            let size=scale*CGFloat(step)*min(1,max(path.boundingBoxOfPath.width,path.boundingBoxOfPath.height)/reference)
            let factor=size/CGFloat(max(clip.width,clip.height))
            let shape=try clip.resized(max(1,Int(CGFloat(clip.width)*factor)),max(1,Int(CGFloat(clip.height)*factor)))
            let at=CellAddress(row:row+(vertical ? k:0),col:col+(vertical ? 0:k))
            let frame=grid.frame(at,slot:slot)
            let x=center.map{Int((CGFloat(at.col)+$0.x)*CGFloat(step))} ?? Int((frame.midX*CGFloat(paper.width)).rounded())
            let y=center.map{Int((CGFloat(at.row)+$0.y)*CGFloat(step))} ?? Int((frame.midY*CGFloat(paper.height)).rounded())
            for j in 0..<shape.height {for i in 0..<shape.width {
                let dst=(y+j-shape.height/2)*paper.width+x+i-shape.width/2
                paper.pixels[dst]=min(paper.pixels[dst],shape.pixels[j*shape.width+i])
            }}
        }
    }
    mutating func stroke(_ box:Box,_ shade:UInt8=0) {
        for y in box.t..<box.b {for x in box.l..<box.r {paper.pixels[y*paper.width+x]=shade}}
    }
    mutating func token(_ label:String,_ at:CellAddress,_ slot:CellSlot,_ fontName:String)throws {
        let font=GreekFixtures.font(fontName),path=CGMutablePath()
        var pen=CGFloat.zero
        for ch in label {
            guard let p=GreekFixtures.path(ch,font) else {throw InkError.problem("Missing "+String(ch))}
            let bounds=p.boundingBoxOfPath
            path.addPath(p,transform:.init(translationX:pen-bounds.minX,y:0))
            pen+=bounds.width+6
        }
        let raster=try GreekFixtures.raster(path,cap:118)
        let source=raster.crop(raster.inkBox()!)
        let unit=grid.role(at)!.unit(slot)
        let width=Int(CGFloat(step)*unit.width*0.91),height=Int(CGFloat(step)*unit.height*0.86)
        let factor=min(CGFloat(width)/CGFloat(source.width),CGFloat(height)/CGFloat(source.height))
        let ink=try source.resized(Int(CGFloat(source.width)*factor),Int(CGFloat(source.height)*factor))
        let x=at.col*step+Int(unit.midX*CGFloat(step))-ink.width/2
        let y=at.row*step+Int(unit.midY*CGFloat(step))-ink.height/2
        paper.replace(Box(x,y,x+ink.width,y+ink.height),from:ink,x:0,y:0)
    }
}

@main private struct GridEdge {
    static func main() async throws {
        let assets=URL(fileURLWithPath:"物理板书.swiftpm/Assets")
        let engine=PageEngine(assets:assets)
        var failures=[String]()
        func check(_ passed:Bool,_ label:String) {
            if !passed {failures.append(label)}
            print(passed ? "PASS":"FAIL",label)
        }
        // The heading above 1+2 must not relabel the operator. An
        // isolated numeric character beside a locked Han title is prose.
        for sign in ["+","-"] {
            let mark=CellAddress(row:2,col:2)
            let title=CellAddress(row:1,col:2)
            for adjacent in [false,true] {
                var test=EdgePage()
                test.grid.fixedHan=[title]
                var locks:Set<CellMark>=[.init(at:title,slot:.whole)]
                if adjacent {
                    for col in [1,3] {locks.insert(.init(at:.init(row:2,col:col),slot:.base))}
                }
                let box=test.grid.rect(mark)
                let ink=box.insetBy(dx:0.15*box.width,dy:(sign=="+" ? 0.15:0.47)*box.height)
                var parts=[Fragment(kind:.formula,text:"",latex:sign,note:"",source:Data(),
                                    frame:test.grid.frame(mark,slot:.base),cell:.init(at:mark,slot:.base),inkFrame:ink)]
                let reading=Reading(value:sign=="+" ? "十":"一",score:0.99,lowest:0.99)
                GridWords.resolveProse(&parts,readings:[mark:reading],grid:test.grid,locked:locks)
                let correct=adjacent ? parts[0].kind == .formula && parts[0].latex==sign :
                    parts[0].kind == .text && parts[0].text==reading.value
                check(correct,"Han title above \(sign) with horizontal operands \(adjacent)")
            }
        }
        for text in ["sint","tant","sin2t","cos2t","sinx","cosx","cost","cosy","since","iPhone","iPad","ipad","iphone","apple","happy"] {
            var sample=EdgePage()
            try sample.write(text)
            let parsed=try await engine.parseCells(sample.paper,grid:sample.grid,mode:.auto,fixed:[])
            let parts=Array(parsed.rows.joined())
            let formula=["sint","tant","sin2t","cos2t","sinx","cosx"].contains(text)
            check(parts.count==text.count && (formula ?
                parts.allSatisfy{$0.kind == .formula} :
                parts.allSatisfy{$0.kind == .text} && parts.map(\.value).joined()==text),
                "bilingual prose and compact function \(text) → "+parsed.plain)
        }
        let at=CellAddress(row:1,col:1)
        for slot:CellSlot in [.upper,.lower] {
            let locked:CellSlot=slot == .upper ? .lower:.upper
            let digit=slot == .upper ? "2":"0"
            for pitch in [64,101] {
                var sheet=EdgePage(step:pitch)
                try sheet.write(digit,slot:slot)
                for mode:CellMode in [.physics,.greek,.english,.chinese,.auto] {
                    let held:Set<CellMark>=[.init(at:at,slot:locked)]
                    let page=try await engine.parseCells(sheet.paper,grid:sheet.grid,mode:mode,fixed:held)
                    let items=Array(page.rows.joined())
                    check(items.count==1 && items[0].cell == CellMark(at:at,slot:slot) &&
                          items[0].value==digit && items[0].frame==sheet.grid.frame(at,slot:slot),
                          "second script before base \(mode) \(slot) \(pitch) → "+page.plain)
                }
                let same=try await engine.parseCells(sheet.paper,grid:sheet.grid,mode:.physics,fixed:[.init(at:at,slot:slot)])
                check(same.empty,"duplicate locked "+slot.rawValue)
            }
        }
        for vertical in [false,true] {
            var sheet=EdgePage()
            try sheet.write("Wave",vertical:vertical)
            try sheet.write("F=ma",row:vertical ? 3:1,col:vertical ? 3:6,slot:.base)
            let page=try await engine.parseCells(sheet.paper,grid:sheet.grid,mode:.auto)
            let all=Array(page.rows.joined())
            let text=all.filter{$0.kind == .text}
            let formula=all.filter{$0.kind == .formula}
            let positions=(0..<4).map{CellAddress(row:vertical ? $0+1:1,col:vertical ? 1:$0+1)}
            check(text.map(\.text).joined()=="Wave" && text.compactMap{$0.cell?.at}==positions &&
                  formula.map(\.latex).joined()=="F=ma",
                  "word near equation vertical=\(vertical) → "+page.plain.replacingOccurrences(of:"\n",with:"/"))
        }
        var gap=EdgePage()
        try gap.write("F = mass")
        let spaced=try await engine.parseCells(gap.paper,grid:gap.grid,mode:.auto)
        check(spaced.rows.joined().count==6 && spaced.rows.joined().allSatisfy{$0.kind == .formula},
              "spaces beside an equality keep its adjacent operands in maths")
        let saved:Set<CellMark>=[.init(at:at,slot:.upper),.init(at:at,slot:.lower)]
        var missing=EdgePage()
        try missing.write("v",slot:.base)
        let filled=try await engine.parseCells(missing.paper,grid:missing.grid,mode:.english,fixed:saved)
        check(filled.rows.joined().map(\.cell)==[CellMark(at:at,slot:.base)] &&
              filled.rows.joined().first?.kind == .formula,"a late base respects both scripts after a language change")
        var bridge=EdgePage()
        bridge.stroke(Box(174,128,178,168))
        let crossed=try await engine.parseCells(bridge.paper,grid:bridge.grid,mode:.physics,fixed:[.init(at:at,slot:.upper)])
        check(crossed.empty,"a stroke crossing the upper and lower lanes remains ink")

        let integral=FormulaBand(start:at,kind:.integral)
        let custom=FormulaBand(start:.init(row:2,col:1),kind:.differential,variable:.custom)
        var notation=EdgePage(bands:[integral,custom])
        try notation.write("S",slot:.base)
        try notation.write("D",col:3,slot:.base)
        try notation.write("K",col:4,slot:.base)
        try notation.write("K",col:5)
        try notation.write("d",row:2,slot:.base)
        try notation.write("y",row:2,col:2,slot:.base)
        let marked=try await engine.parseCells(notation.paper,grid:notation.grid,mode:.english,assist:false)
        let markedItems=Array(marked.rows.joined())
        check(markedItems.map(\.value)==[#"\int"#,#"\mathrm{d}"#,"x","K",#"\mathrm{d}"#,"y"] &&
              markedItems[3].kind == .text && markedItems[3].cell?.slot == .whole,
              "explicit integral and dx, blank integrand, ordinary English and custom dy → "+marked.plain)
        let greek=Reading(value:"ν",score:0.99,lowest:0.99)
        let latin=Reading(value:"v",score:0.99,lowest:0.99)
        let crop=missing.paper.crop(missing.paper.inkBox()!,margin:6)
        check(GridReader.choose(crop,ocr:greek,math:greek,mode:.greek,script:false)?.value == #"\nu"# &&
              GridReader.choose(crop,ocr:latin,math:latin,mode:.auto,script:false)?.value=="v",
              "a Greek preference never changes an unrelated automatic-mode reading")
        let number=Reading(value:"2",score:0.99,lowest:0.99)
        let op=Reading(value:"∫",score:0.99,lowest:0.99)
        let chinese=Reading(value:"物",score:0.99,lowest:0.99)
        check(GridReader.choose(crop,ocr:number,math:number,mode:.english,script:false)?.kind == .text,
              "an English number stays in the full text cell")
        check(GridReader.choose(crop,ocr:op,math:op,mode:.english,script:false)==nil,
              "a mathematical command cannot escape into plain English")
        check(GridReader.choose(crop,ocr:chinese,math:latin,mode:.english,script:false)==nil &&
              GridReader.choose(crop,ocr:latin,math:latin,mode:.chinese,script:false)==nil,
              "confident foreign-language readings are left as ink")
        for symbol in ["?","!","'","%","-",",","."] {
            let text=Reading(value:symbol,score:0.97,lowest:0.97)
            let chosen=GridReader.choose(crop,ocr:text,math:.empty,mode:.english,script:false)
            check(chosen?.kind == .text && chosen?.value==symbol,"literal English punctuation "+symbol)
        }
        let panel=(1...4).map{FormulaBand(start:.init(row:$0,col:1),kind:.integral,variable:.custom)}
        for font in ["ArialMT","ChalkboardSE-Regular","BradleyHandITCTT-Bold","TimesNewRomanPS-ItalicMT"] {
            var limits=EdgePage(bands:panel)
            for (j,label) in ["2π","-∞","-8","3π"].enumerated() {
                let row=j+1
                try limits.token(label,.init(row:row,col:1),.upper,font)
                try limits.token("d",.init(row:row,col:3),.base,font)
                try limits.token(j%2==0 ? "z":"v",.init(row:row,col:4),.base,font)
            }
            let locked=Set(panel.map{CellMark(at:$0.start,slot:.base)})
            let page=try await engine.parseCells(limits.paper,grid:limits.grid,mode:.english,fixed:locked,assist:false)
            let parts=Array(page.rows.joined())
            check(parts.filter{$0.role == .integral}.map(\.value)==[#"2\pi"#,#"-\infty"#,"-8",#"3\pi"#] &&
                  parts.filter{$0.role == .variable}.map(\.value)==["z","v","z","v"] &&
                  parts.allSatisfy{$0.cell.map(locked.contains) != true} && parts.count==12,
                  "late bounds, numeric control and custom variables "+font+" → "+parts.map(\.value).joined(separator:" "))
        }
        for (font,step,labels,expected) in [
            ("ArialMT",68,["-∞","-8","4n","40"],[#"-\infty"#,"-8","4n","40"]),
            ("CourierNewPSMT",78,["-2n","4n","-8","40"],["-2n","4n","-8","40"]),
            ("Verdana",95,["-2π","4π","2π","4Π","-2n","4n","-8","40"],
             [#"-2\pi"#,#"4\pi"#,#"2\pi"#,#"4\Pi"#,"-2n","4n","-8","40"])
        ] {
            let guides=labels.indices.map{FormulaBand(start:.init(row:$0+1,col:1),kind:.integral)}
            var limits=EdgePage(step:step,bands:guides)
            for (guide,label) in zip(guides,labels) {
                try limits.token(label,guide.start,.upper,font)
            }
            let fixed=Set(guides.map{CellMark(at:$0.start,slot:.base)})
            let page=try await engine.parseCells(limits.paper,grid:limits.grid,mode:.physics,fixed:fixed)
            let values=page.rows.joined().map(\.value)
            check(values==expected,"small limits and literal controls \(font) \(step) → "+values.joined(separator:" "))
        }
        let band=FormulaBand(start:.init(row:2,col:3),kind:.stackedFraction)
        // On a 52 pt grid either bar can be written before the pause.
        // The unfinished label must stay out of both OCR paths, even
        // when the single stroke happens to be centred on a physical row.
        var body=EdgePage(step:104,bands:[band])
        try body.write("F",row:2,col:3,slot:.base)
        try body.write("A",row:3,col:3,slot:.base)
        let previous=try await engine.parseCells(body.paper,grid:body.grid,mode:.auto)
        let kept=Array(previous.rows.joined())
        let fixedBody=Set(kept.compactMap(\.cell))
        var missed=[String](),misreadMinus=[Int]()
        for offset in -26...26 {
            let center=CGPoint(x:0.5,y:1+CGFloat(offset)/52)
            var letter=EdgePage(step:104,bands:[band])
            try letter.write("E",row:2,col:1,center:center)
            let y=312+2*offset
            for dy in [-10,10] {
                var partial=letter
                partial.stroke(Box(226,y+dy-2,280,y+dy+2))
                let grid=partial.grid
                let fields=grid.equationFields(partial.paper,fixed:[])
                if fields.count != 2 || !fields.allSatisfy(\.pending) ||
                    !grid.scan(partial.paper,fixed:[],fields:fields).tiles.isEmpty {
                    missed.append("\(offset)/\(dy)")
                }
                guard [-13,12,13,14].contains(offset) else {continue}
                let first=try await engine.parseCells(partial.paper,grid:grid,mode:.auto,fixed:fixedBody)
                let free=try await engine.parseMixed(partial.paper,grid:grid,mode:.auto,fixed:fixedBody,assist:true)
                check(first.empty && free.empty && (first.outsideGrid ?? 0)>0 && (free.outsideGrid ?? 0)>0,"pause before second bar \(offset)/\(dy)")
                partial.stroke(Box(226,y-dy-2,280,y-dy+2))
                let after=try await engine.parseCells(partial.paper,grid:grid,mode:.auto,fixed:fixedBody)
                let local=try await engine.parseMixed(partial.paper,grid:grid,mode:.auto,fixed:fixedBody,assist:true)
                check([after,local].allSatisfy { page in
                    let restored=InkPage.gridded(kept+Array(page.rows.joined()),skipped:0)
                    return (page.outsideGrid ?? 0)==0 && page.rows.joined().count==2 &&
                        FractionExpression.groups(restored,bands:[band]).map(\.latex)==[#"E=\frac{F}{A}"#]
                },"complete both bars on grid and free paper \(offset)/\(dy)")
            }
            letter.stroke(Box(226,y-2,280,y+2))
            if !letter.grid.equationFields(letter.paper,fixed:[]).isEmpty {misreadMinus.append(offset)}
        }
        check(missed.isEmpty,"both bar orders across a full row "+missed.joined(separator:","))
        check(misreadMinus.isEmpty,"a true minus aligned with the variable stays distinct \(misreadMinus)")
        for offset in [-21,21] {
            var partial=EdgePage(step:104,bands:[band])
            let y=312+2*offset,dy=offset>0 ? 10:-10
            partial.grid.freeLetters=[CGPoint(x:1.5/14,y:CGFloat(y)/1040)]
            let fixed=fixedBody.union([CellMark(at:.init(row:offset>0 ? 3:2,col:1),slot:.base)])
            partial.stroke(Box(226,y+dy-2,280,y+dy+2))
            let pending=partial.grid.equationFields(partial.paper,fixed:fixed)
            partial.stroke(Box(226,y-dy-2,280,y-dy+2))
            let complete=try await engine.parseCells(partial.paper,grid:partial.grid,mode:.auto,fixed:fixed)
            check(pending.count==1 && pending[0].pending && complete.rows.joined().map(\.value)==["="],
                  "the locked variable's actual height resolves a bar on the grid centre \(offset)")
        }
        for offset in [-16,-14,-13,-11,-10,10,11,13,14,16] {
            let center=CGPoint(x:0.5,y:1+CGFloat(offset)/52)
            var sheet=EdgePage(step:104,bands:[band])
            try sheet.write("E=",row:2,col:1,center:center)
            try sheet.write("F",row:2,col:3,slot:.base)
            try sheet.write("A",row:3,col:3,slot:.base)
            let page=try await engine.parseCells(sheet.paper,grid:sheet.grid,mode:.auto)
            check(FractionExpression.groups(page,bands:[band]).map(\.latex)==[#"E=\frac{F}{A}"#] &&
                  page.outsideGrid==0 && page.rows.joined().count==4,
                  "variable straddling row boundary \(offset) → "+page.plain(bands:[band]))
            var signOnly=EdgePage(step:104,bands:[band])
            try signOnly.write("=",row:2,col:2,center:center)
            let survivors=Array(page.rows.joined().filter{$0.value != "="})
            let holds=Set(survivors.compactMap(\.cell))
            let rewritten=try await engine.parseCells(signOnly.paper,grid:signOnly.grid,mode:.auto,fixed:holds)
            let restored=InkPage.gridded(survivors+Array(rewritten.rows.joined()),skipped:0)
            check(rewritten.rows.joined().map(\.value)==["="] &&
                  FractionExpression.groups(restored,bands:[band]).map(\.latex)==[#"E=\frac{F}{A}"#],
                  "rewrite just the equals sign after partial erasure \(offset)")
            if [13,14].contains(abs(offset)) {
                let fresh=try await engine.parseMixed(signOnly.paper,grid:signOnly.grid,mode:.auto,fixed:holds,assist:true)
                let merged=InkPage.gridded(survivors+Array(fresh.rows.joined()),skipped:0)
                check(FractionExpression.groups(merged,bands:[band]).map(\.latex)==[#"E=\frac{F}{A}"#],
                      "rewrite only the equals sign on free paper \(offset)")
            }
            if abs(offset)==14 {
                let free=try await engine.parseMixed(sheet.paper,grid:sheet.grid,mode:.auto,fixed:[],assist:true)
                check(FractionExpression.groups(free,bands:[band]).map(\.latex)==[#"E=\frac{F}{A}"#],
                      "same shifted label on free paper \(offset)")
                var isolated=EdgePage(step:104,bands:[band])
                try isolated.write("E",row:2,col:1,center:center)
                check(isolated.grid.equationFields(isolated.paper,fixed:[]).isEmpty,
                      "no cross-boundary label without a sign")
                let held=CellAddress(row:offset>0 ? 3:2,col:2)
                isolated.grid.lockedSigns[held]=(2+center.y)/10
                let fixed:Set<CellMark>=[.init(at:held,slot:.base)]
                let later=try await engine.parseCells(isolated.paper,grid:isolated.grid,mode:.auto,fixed:fixed)
                check(later.rows.joined().map(\.value)==["E"] && later.rows.first?.first?.cell?.at.row==held.row,
                      "shifted variable beside a locked sign \(offset)")
                isolated.stroke(Box(115,217,122,223))
                check(isolated.grid.equationFields(isolated.paper,fixed:fixed).isEmpty,
                      "a second mark in the neighbouring square vetoes the shifted crop")
            }
        }
        let isotope=FormulaBand(start:at,kind:.isotope)
        var crossing=EdgePage(bands:[isotope])
        crossing.stroke(Box(157,121,223,125),200)
        let scan=crossing.grid.scan(crossing.paper,fixed:[])
        check(scan.tiles.isEmpty && scan.skipped>0,"a faint cross-cell line is not an isotope sign")
        var dots=EdgePage()
        for x in [112,148,184] { dots.stroke(Box(x,143,x+5,146)) }
        let parts=dots.paper.inkBox()!
        check(GridReader.operatorSign(dots.paper,parts)==nil,"separate dots are not a minus sign")
        dots.stroke(Box(112,159,117,162));dots.stroke(Box(184,159,189,162))
        check(GridReader.operatorSign(dots.paper,dots.paper.inkBox()!)==nil,"two rows of separated dots are not equals")
        var corners=EdgePage()
        for (x,y) in [(150,120),(120,150),(150,180),(180,150)] {
            corners.stroke(Box(x-2,y-2,x+3,y+3))
        }
        check(GridReader.operatorSign(corners.paper,corners.paper.inkBox()!)==nil,"four dots are not a plus charge")
        var equation=EdgePage()
        equation.stroke(Box(115,130,185,139))
        equation.stroke(Box(115,143,185,145))
        check(GridReader.operatorSign(equation.paper,equation.paper.inkBox()!)=="=",
              "unequal pressure on two bars still produces equals")
        // A complete relation can have a centered sign between two left-aligned
        // operands, even after only the unused paper has changed pitch.
        let mathBand=FormulaBand(start:.init(row:1,col:1),kind:.math,count:4)
        var centered=EdgePage(step:68,bands:[mathBand])
        try centered.write("F",slot:.base)
        try centered.write("=",col:2,slot:.whole)
        try centered.write("ma",col:3,slot:.base)
        let retained=GridFootprint(base:68,cells:(1...4).map{.init(row:1,col:$0)})
        let mixed=CellGrid(size:centered.grid.size,step:52,bands:[mathBand],kept:retained)
        let site=CellAddress(row:1,col:2)
        for layout in [centered.grid,mixed] {
            let result=try await engine.parseCells(centered.paper,grid:layout,mode:.physics)
            check(result.plain=="$F=ma$" && result.rows.joined().contains{$0.cell==CellMark(at:site,slot:.base)},
                  "centered equals crossing the script guide at pitch \(layout.step)")
            let held=CellMark(at:site,slot:.upper)
            let guarded=layout.scan(centered.paper,fixed:[held]).tiles.filter{$0.at==site}
            check(guarded.allSatisfy{layout.samples($0,on:centered.paper,mode:.physics).isEmpty},
                  "the centered equals fallback respects an occupied script")
        }
        var sloped=EdgePage()
        for x in 0..<42 {
            let y=130+x/4
            sloped.stroke(Box(115+x,y,116+x,y+3))
            sloped.stroke(Box(115+x,y+8,116+x,y+11))
        }
        check(GridReader.operatorSign(sloped.paper,sloped.paper.inkBox()!)=="=",
              "parallel strokes can overlap in horizontal projection")
        sloped.stroke(Box(115,130,117,141))
        check(GridReader.operatorSign(sloped.paper,sloped.paper.inkBox()!)==nil,
              "a connecting vertical stroke vetoes the parallel bars")
        var signs=EdgePage()
        signs.stroke(Box(115,148,185,152))
        check(GridReader.operatorSign(signs.paper,signs.paper.inkBox()!)=="-","solid minus")
        // A wide gap must not cause the reader to infer an equality in prose.
        var spread=EdgePage(step:68)
        spread.stroke(Box(147,89,171,92))
        spread.stroke(Box(147,113,171,116))
        for preference in [CellMode.auto,.chinese] {
            let alone=try await engine.parseCells(spread.paper,grid:spread.grid,mode:preference)
            check(!alone.rows.joined().contains{$0.latex=="="},"isolated wide bars stay ambiguous in \(preference)")
        }
        try spread.write("F",slot:.base)
        try spread.write("ma",col:3,slot:.base)
        for preference in [CellMode.auto,.physics] {
            let relation=try await engine.parseCells(spread.paper,grid:spread.grid,mode:preference)
            check(relation.plain=="$F=ma$","two equal bars between formula operands in \(preference)")
        }
        for decoy in ["二","三","faint join","faint edge","vertical"] {
            var foil=EdgePage(step:68)
            foil.stroke(Box(decoy=="二" ? 150:147,89,decoy=="二" ? 168:171,92))
            foil.stroke(Box(147,113,171,116))
            if decoy=="三" {foil.stroke(Box(147,101,171,104))}
            if decoy=="faint edge" {foil.stroke(Box(147,89,148,116),206)}
            if decoy=="vertical" {foil.stroke(Box(147,89,149,116))}
            if decoy=="faint join" {foil.stroke(Box(158,89,160,116),206)}
            check(!GridReader.parallelBars(foil.paper,foil.paper.inkBox(below:185)!,wide:true),
                  "wide equal sign rejects "+decoy)
        }
        for label in ["第二章","二十","三角","×8B0"] {
            let prose=label.hasHan
            var foil=EdgePage(step:68)
            try foil.write(label,fontName:prose ? "PingFangSC-Regular":"ArialMT")
            let reading=try await engine.parseCells(foil.paper,grid:foil.grid,mode:prose ? .auto:.physics)
            check(prose ? reading.plain==label :
                reading.rows.joined().count==label.count && !reading.rows.joined().contains{$0.latex=="="},
                "wide equality leaves "+label+" unchanged")
        }
        signs.stroke(Box(148,115,152,185))
        check(GridReader.operatorSign(signs.paper,signs.paper.inkBox()!)=="+","solid plus")
        let chosen=Fragment(kind:.formula,text:"",latex:"0",note:"",source:Data([1]),
                            cell:.init(at:at,slot:.lower))
        let options=QuickChoice.suggestions(for:chosen,among:[chosen],grid:dots.grid)
        check(options.contains{$0.label=="θ"} && options.contains{$0.label=="O"} &&
              options.contains{$0.label=="°"} && Set(options.map(\.id)).count==options.count,
              "direct zero alternatives include theta, degree and O")
        if !failures.isEmpty {print("FAILURES",failures.count);exit(1)}
    }
}

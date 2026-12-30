import UIKit
import CoreText
import PencilKit
import WebKit

#if SCIENCE_SCAN_ONLY
@main struct ScienceRaw {
    @MainActor static func main() throws {
        try ScienceInk(narrow:CommandLine.arguments.contains("--fine") ? 1.95 : 2.5).scan()
    }
}
#else
/// In-memory settings for the disposable Catalyst host.
final class SciencePreferences {
    static let shared=SciencePreferences()
    private var values:[String:Any]=["checkedBuild":"test-science"]
    func set(_ value:Any,forKey key:String){values[key]=value}
    func removeObject(forKey key:String){values.removeValue(forKey:key)}
    func register(defaults:[String:Any]){values.merge(defaults){a,_ in a}}
    func string(forKey key:String)->String? {values[key] as? String}
    func double(forKey key:String)->Double {values[key] as? Double ?? 0}
    func bool(forKey key:String)->Bool {values[key] as? Bool ?? false}
}

private extension Gray {
    func ink(in frame:CGRect,below cutoff:UInt8=195)->Int {
        let rect=frame.applying(CGAffineTransform(scaleX:CGFloat(width),y:CGFloat(height))).integral
        let area=Box(Int(rect.minX),Int(rect.minY),Int(rect.maxX),Int(rect.maxY)).shared(bounds)
        guard area.area>0 else {return 0}
        var total=0
        for y in area.t..<area.b {
            for x in area.l..<area.r where pixels[y*width+x]<cutoff {total+=1}
        }
        return total
    }
}

@MainActor private final class ScienceCheck {
    let session=BoardSession()
    var paper:Paper {session.paper}
    let ink:ScienceInk
    let root:URL
    let flags=CommandLine.arguments
    private var checks=0
    private var failures=[String]()
    private let expected:[Int:String]=[
        1:#"\int_{0}^{1}x^{2}\mathrm{d}x"#, 3:"v_{0}^{2}", 5:#"\mathrm{H}_{2}\mathrm{O}"#,
        7:#"{}_{92}^{238}\mathrm{U}\to{}_{90}^{234}\mathrm{Th}+{}_{2}^{4}\mathrm{He}"#,
        9:#"\mathrm{d}x"#,11:#"\partial x"#
    ]
    private let bands=ScienceInk.bands
    init(folder:URL) {
        root=folder
        ink=ScienceInk(narrow:CommandLine.arguments.contains("--fine") ? 1.95 : 2.5)
    }
    func expect(_ condition:Bool,_ title:String) {
        checks+=1
        if !condition {failures.append(title)}
        print(condition ? "PASS":"FAIL",title)
        fflush(stdout)
    }
    func settled(_ target:BoardSession?=nil) async throws {
        let model=target ?? session
        for _ in 0..<600 {
            if !model.pending {break}
            try await Task.sleep(nanoseconds:50_000_000)
        }
        if model.pending || model.errorMessage != nil {
            throw InkError.problem(model.errorMessage ?? "Timed out "+model.status)
        }
    }
    func write(_ value:PKDrawing) async throws {
        let canvas=paper.canvas
        paper.canvasViewDidBeginUsingTool(canvas)
        canvas.drawing=value
        paper.canvasViewDrawingDidChange(canvas)
        paper.canvasViewDidEndUsingTool(canvas)
        try await settled()
    }
    func report(_ stage:String) {
        print("Stage",stage,session.status,session.page.parts.count)
        print(session.page.plain)
        if flags.contains("--trace") {
            for f in session.page.parts {
                print("Cell",f.cell?.at.row ?? -1,f.cell?.at.col ?? -1,
                      f.cell?.slot.rawValue ?? "?",f.kind.rawValue,f.value,f.note)
            }
        }
        fflush(stdout)
    }
    func text(_ row:Int)->String {
        InkPage.transcription(session.page.parts.filter{$0.cell?.at.row==row})
    }
    func unchanged(_ old:[Fragment],in other:[Fragment]?=nil)->Bool {
        let newer=other ?? session.page.parts
        return old.allSatisfy { a in
            newer.contains { b in
                a.id==b.id && a.value==b.value && a.cell==b.cell &&
                a.frame==b.frame && a.originalFrame==b.originalFrame && a.kind==b.kind
            }
        }
    }
    func proof(raw:Bool=false,save:Bool=false,from source:BoardSession?=nil)throws->Gray {
        let session=source ?? self.session
        let paper=session.paper
        let restore=session.raw
        defer {session.raw=restore}
        session.raw=raw
        let data=try paper.exportPDF()
        guard let src=CGDataProvider(data:data as CFData),let doc=CGPDFDocument(src),
              doc.numberOfPages==1,let page=doc.page(at:1),page.getBoxRect(.mediaBox)==CGRect(origin:.zero,size:paper.size)
              else {throw InkError.problem("Bad PDF export")}
        if save && flags.contains("--proof") {
            var prefix=flags.contains("--local") ? "local-" : flags.contains("--lasso") ? "science-lasso-" : "science-"
            if flags.contains("--equations") {prefix=flags.contains("--pdf") ? "equation-pdf-":"equation-"}
            else if flags.contains("--fractions") {prefix=flags.contains("--pdf") ? "fraction-pdf-":"fraction-"}
            try data.write(to:root.appendingPathComponent(prefix+(raw ? "raw.pdf":"clean.pdf")),options:.atomic)
        }
        return try proofRaster(page,size:paper.size)
    }
    func proofRaster(_ page:CGPDFPage,size:CGSize)throws->Gray {
        // The synthetic paper is unrotated. Draw at three pixels per point
        // so tiny handwritten indices are measured independently of display scale.
        let w=Int(size.width)*3,h=Int(size.height)*3
        var rendered=Gray(w,h)
        try rendered.pixels.withUnsafeMutableBytes{p in
            guard let context=CGContext(data:p.baseAddress,width:w,height:h,bitsPerComponent:8,
                 bytesPerRow:w,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue)
            else {throw InkError.problem("Cannot inspect exported page")}
            context.scaleBy(x:3,y:3)
            context.drawPDFPage(page)
        }
        return rendered
    }
    func slot(_ group:ScienceInk.Group,grid:CellGrid)->CellMark {
        let at=CellAddress(row:group.row,col:group.col)
        let role=grid.role(at)
        let indexed=role == .numbers || (role?.scripts==true && group.box.midX>CGFloat(group.col*52+32))
        let position:CellSlot=indexed ? (group.box.midY<CGFloat(group.row*52+26) ? .upper:.lower) : .base
        return CellMark(at:at,slot:position)
    }
    func verifyComplete(_ grid:CellGrid) throws {
        let fragments=session.page.parts
        for row in expected.keys.sorted() {
            let wanted="$"+expected[row]!+"$"
            let actual=text(row)
            if actual != wanted {print("Mismatch",row,"expected",wanted,"got",actual)}
            expect(actual==wanted,"row \(row) transcription")
        }
        expect(fragments.count==ink.groups.count && fragments.allSatisfy{$0.kind == .formula},
               "one rendered symbol or numeral group per written slot")
        expect((session.page.outsideGrid ?? 0)==0 && !session.page.truncated,"no dropped cells")
        let raw=try proof(raw:true,save:true),clean=try proof(save:true)
        expect(raw.pixels != clean.pixels,"typeset and raw exports differ")
        let locked=LockedInk.load(pageID:paper.pageID).current
        expect(locked.count==fragments.count && unchanged(fragments,in:locked.map(\.fragment)),"all rendered symbols locked on disk")
        let groups=ink.groups.map{slot($0,grid:grid)}
        expect(Set(groups).count==groups.count && Set(groups)==Set(fragments.compactMap(\.cell)),
               "exact cell ownership including upper and lower nuclear numbers")
        expect(fragments.allSatisfy{ f in
            guard let cell=f.cell else {return false}
            return f.frame==grid.frame(cell.at,slot:cell.slot)
        },"all display frames match assigned physical slots")
        expect(fragments.allSatisfy{clean.ink(in:$0.frame)>=4},"every symbol has visible ink in its exported frame")
        let missing=fragments.filter{raw.ink(in:$0.originalFrame)<2}
        for f in missing {
            let original=raw.crop(LockedInk.pixelBox(f.originalFrame,in:raw))
            print("Inspect raw PDF",f.value,f.cell?.at.row ?? -1,f.cell?.slot.rawValue ?? "?",original.width,original.height,"gray",original.pixels.min() ?? 0,"count",original.pixels.filter{$0<235}.count)
        }
        expect(missing.isEmpty,"original PDF retains all source strokes")
        let controls=CGRect(x:0,y:CGFloat(13*52)/paper.size.height,width:1,height:52/paper.size.height)
        let margin=CGRect(x:CGFloat(10*52)/paper.size.width,y:0,width:0.5,height:1)
        expect(clean.ink(in:controls)==0 && raw.ink(in:controls)==0 && clean.ink(in:margin)==0,
               "empty bands, guides and page margins print nothing")
        for mark in groups where mark.at.row==7 && mark.slot.isScript {
            let frame=grid.frame(mark.at,slot:mark.slot)
            paper.onFingerTap?(CGPoint(x:frame.midX,y:frame.midY))
            expect(session.quickEdit?.cell==mark,"independent correction target \(mark.at.col) \(mark.slot.rawValue)")
            session.quickEdit=nil
        }
    }

    @available(iOS 27.0,macCatalyst 27.0,*)
    func erase(_ drawing:PKDrawing,from:CGPoint,to:CGPoint,width:CGFloat)->PKDrawing {
        let points=(0...48).map{n -> PKStrokePoint in
            let f=CGFloat(n)/48
            let p=CGPoint(x:from.x+(to.x-from.x)*f,y:from.y+(to.y-from.y)*f)
            return PKStrokePoint(location:p,timeOffset:Double(n)/120,size:CGSize(width:width,height:width),
                                 opacity:1,force:1,azimuth:0,altitude:.pi/2)
        }
        return drawing.erasingPath(PKStrokePath(controlPoints:points,creationDate:Date(timeIntervalSinceReferenceDate:23_000)))
    }

    @available(iOS 27.0,macCatalyst 27.0,*)
    func verifyErasing(_ original:[Fragment],grid:CellGrid) async throws {
        session.select(.eraser)
        defer {session.select(.writing)}
        let before=try paper.snapshot()
        let canvas=paper.canvas
        let partial=erase(canvas.drawing,from:CGPoint(x:57,y:280),to:CGPoint(x:61,y:280),width:6)
        paper.canvasViewDidBeginUsingTool(canvas)
        canvas.drawing=partial
        paper.canvasViewDrawingDidChange(canvas)
        expect(unchanged(original) && canvas.layer.mask != nil,"locked glyphs stay in place during erasure")
        paper.canvasViewDidEndUsingTool(canvas)
        try await settled()
        expect(before.pixels != (try paper.snapshot()).pixels && unchanged(original),
               "partial erasure cuts the original H without moving or replacing other symbols")
        let index=CellMark(at:.init(row:5,col:1),slot:.lower)
        let removed=erase(partial,from:CGPoint(x:93,y:289),to:CGPoint(x:93,y:310),width:16)
        try await write(removed)
        let survivors=original.filter{$0.cell != index}
        expect(session.page.parts.count==survivors.count && unchanged(survivors),
               "only the fully erased water subscript disappears")
        let clean=try proof()
        expect(text(5)==#"$\mathrm{H}\mathrm{O}$"# && clean.ink(in:grid.frame(index.at,slot:.lower))==0,
               "erased subscript cannot return through formula completion or export")
        paper.undo();try await settled()
        expect(unchanged(original) && text(5)=="$"+expected[5]!+"$","undo restores exact H₂O identities")
        paper.redo();try await settled()
        expect(unchanged(survivors) && session.page.parts.count==survivors.count,"redo removes one subscript")
        paper.undo();try await settled()
        let upper=CellMark(at:.init(row:7,col:4),slot:.upper)
        let cut=erase(canvas.drawing,from:CGPoint(x:215,y:377),to:CGPoint(x:253,y:377),width:19)
        try await write(cut)
        let kept=original.filter{$0.cell != upper}
        expect(unchanged(kept) && session.page.parts.count==kept.count &&
               !text(7).contains("234") && text(7).contains("90"),"erase mass number without erasing atomic number")
        expect(try proof().ink(in:grid.frame(upper.at,slot:.upper))==0,"erased mass leaves no ghost in exported PDF")
        paper.undo();try await settled()
        expect(unchanged(original) && text(7)=="$"+expected[7]!+"$","undo restores nuclear equation exactly")
    }

    func verifyPersistence(_ original:[Fragment])async throws {
        let pageID=paper.pageID
        paper.save()
        paper.addPage()
        try await settled()
        expect(paper.bands.isEmpty && !paper.hasInk && session.page.empty,"local layouts do not leak onto next page")
        let isotope=FormulaBand(start:.init(row:7,col:1),kind:.isotope)
        try paper.insertBand(isotope)
        try await settled()
        try await write(ink.drawing{$0.row==7 && $0.col==1})
        let indices=session.page.parts
        expect(indices.count==2 && !text(7).contains("U"),"numbers written first do not fabricate an element")
        try await write(ink.drawing{$0.row==7 && $0.col<=2})
        expect(unchanged(indices) && text(7)=="$"+#"{}_{92}^{238}\mathrm{U}$"#,
               "adding uranium after its left indices keeps both numbers in place")
        paper.go(0);try await settled()
        expect(paper.pageID==pageID && paper.bands==bands && unchanged(original),"return to page restores layout and locks")
        paper.save()
        let reopened=BoardSession()
        reopened.connect();try await settled(reopened)
        expect(reopened.paper.pageID==pageID && reopened.paper.bands==bands &&
               unchanged(original,in:reopened.page.parts),"new session restores the same layouts, identities and geometry")
        reopened.interrupt()
        try await write(PKDrawing())
        let clear=try proof()
        expect(session.page.empty && !paper.hasInk && clear.inkBox()==nil,"clear all handwriting without printing guides")
        paper.undo();try await settled()
        expect(unchanged(original) && session.page.parts.count==original.count,"undo restores the complete science sheet")
    }

    // Simulate the transformed strokes returned by a native lasso drag. The
    // brush, drawing, canvas delegates, history, recognition, lock store and PDFs
    // are real. No pointing device, UIKit hit testing or selection UI is driven.
    typealias Origin=InkBinding.Source
    func shifted(_ drawing:PKDrawing,_ selection:Set<Origin>,dx:CGFloat,dy:CGFloat)->PKDrawing {
        let transform=CGAffineTransform(translationX:dx,y:dy)
        return PKDrawing(strokes:drawing.strokes.map { stroke in
            guard selection.contains(Origin(stroke)) else {return stroke}
            var copy=stroke
            copy.transform=copy.transform.concatenating(transform)
            return copy
        })
    }
    func sameStrokes(_ before:PKDrawing,_ after:PKDrawing,excluding:Set<Origin>=[])->Bool {
        let a=before.strokes.filter{!excluding.contains(Origin($0))}
        let b=after.strokes.filter{!excluding.contains(Origin($0))}
        // PencilKit quantizes UIColor components when reloading a drawing.
        // Compare the actual 8-bit colors used for the exported content.
        let beforeColors=StrokeMap(drawing:before,size:paper.size).colors
        let afterColors=StrokeMap(drawing:after,size:paper.size).colors
        return a.count==b.count && a.allSatisfy { original in
            let key=Origin(original)
            return beforeColors[key]==afterColors[key] && b.contains { other in
                key==Origin(other) && original.transform==other.transform &&
                original.path.count==other.path.count && original.ink.inkType==other.ink.inkType
            }
        }
    }

    func simulate(_ targets:[PKDrawing],denialAllowed:Bool=false) async throws {
        let canvas=paper.canvas
        session.select(.lasso)
        expect(session.lasso && canvas.tool is PKLassoTool && canvas.layer.mask==nil,
               "native lasso shows selectable original strokes")
        paper.canvasViewDidBeginUsingTool(canvas)
        for target in targets {
            canvas.drawing=target
            paper.canvasViewDrawingDidChange(canvas)
        }
        paper.canvasViewDidEndUsingTool(canvas)
        print("Notice",paper.lassoNotice ?? "-")
        if denialAllowed {
            expect(paper.lassoNotice != nil && session.errorMessage==nil,"move feedback stays inline")
        }
        try await settled()
        session.select(.writing)
        try await settled()
        expect(!session.lasso && canvas.tool is PKInkingTool && canvas.layer.mask != nil,
               "returning to pen restores typeset overlay")
    }
    func matched(_ old:[Fragment],_ new:[Fragment],integral:FormulaBand)->Bool {
        let original=bands[0].start,target=integral.start
        let dx=target.col-original.col,dy=target.row-original.row
        let grid=CellGrid(size:paper.size,step:paper.gridStep,bands:[integral])
        let w=paper.size.width,h=paper.size.height
        guard new.count==old.count else {return false}
        return old.allSatisfy { a in
            guard let source=a.cell,let b=new.first(where:{$0.id==a.id}),let dest=b.cell,
                  a.kind==b.kind,a.value==b.value,a.inkColor==b.inkColor,source.slot==dest.slot else {return false}
            if source.at.row != original.row {return unchanged([a],in:new)}
            let expected=CellAddress(row:source.at.row+dy,col:source.at.col+dx)
            let box=grid.frame(expected,slot:source.slot)
            return dest.at==expected && abs(b.frame.midX-box.midX)*w<0.01 &&
                abs(b.frame.midY-box.midY)*h<0.01 &&
                abs(a.frame.width-b.frame.width)*w<0.01 && abs(a.frame.height-b.frame.height)*h<0.01 &&
                abs((b.originalFrame.midX-a.originalFrame.midX)*w-CGFloat(dx)*52)<0.55 &&
                abs((b.originalFrame.midY-a.originalFrame.midY)*h-CGFloat(dy)*52)<0.55
        }
    }
    func lassoProof(_ name:String,integral:FormulaBand,empty:Int,save:Bool=false)throws {
        let start=integral.start
        let line=session.page.parts.filter{$0.cell?.at.row==start.row}
        let clean=try proof(save:save),raw=try proof(raw:true,save:save)
        let gap=CGRect(x:0,y:CGFloat(empty*52)/paper.size.height,width:1,height:52/paper.size.height)
        // A thin native colored pen can be much lighter than a typeset glyph.
        // Inspect the raw export at the source-ink threshold, never the clean one.
        let visible=line.count==7 && line.allSatisfy{clean.ink(in:$0.frame)>8 && raw.ink(in:$0.originalFrame,below:235)>2}
        for part in line where raw.ink(in:part.originalFrame)<3 || clean.ink(in:part.frame)<9 {
            let pixels=raw.crop(LockedInk.pixelBox(part.originalFrame,in:raw)).pixels
            print("Inspect color",name,part.value,part.inkColor ?? "-",pixels.min() ?? 0,
                  "ink pixels under 235",pixels.filter{$0<235}.count,"typeset",clean.ink(in:part.frame))
        }
        expect(visible && clean.ink(in:gap)==0 && raw.ink(in:gap)==0 && clean.pixels != raw.pixels,
               name+" PDF has seven integral symbols and no ghost row")
        let source=try paper.snapshot()
        expect(source.ink(in:gap)==0 && line.allSatisfy{source.ink(in:$0.originalFrame)>2},
               name+" handwriting snapshot and adjusted mask agree")
        guard let provider=CGDataProvider(data:try paper.exportPDF() as CFData),
              let doc=CGPDFDocument(provider),let page=doc.page(at:1),
              let image=PDFSheet.raster(page,size:paper.size),let data=image.dataProvider?.data else {
            throw InkError.problem("Cannot read lasso color proof")
        }
        let rgba=data as Data
        var counts=[0,0,0]
        for y in (start.row*52)..<(start.row*52+52) {
            for x in (start.col*52)..<(start.col*52+52) {
                let k=y*image.bytesPerRow+4*x
                let r=Int(rgba[k]),g=Int(rgba[k+1]),b=Int(rgba[k+2])
                if b>r+50 && b>g+25 {counts[0]+=1}
                if g>r+35 && b>r+25 {counts[1]+=1}
                if r>g+50 && r>b+35 {counts[2]+=1}
            }
        }
        print("Integral RGB evidence",name,counts)
        expect(counts.allSatisfy{$0>5},name+" exported integral and two bounds retain blue, green and red")
    }
    func splitChineseCharacter()async throws {
        // A character can cover the whole cell, even if its detached stroke
        // is read as a math operator in the new location.
        paper.addPage()
        session.cellMode = .chinese
        let cross=PKDrawing(strokes:Array(PenFixture.gridSample().strokes.suffix(2)))
        try await write(cross)
        let old=session.page.parts
        expect(old.count==1 && old[0].cell?.slot == .whole && old[0].value=="十",
               "Chinese two-stroke character occupies a whole cell")
        session.cellMode = .physics
        try await settled()
        let selected:Set<Origin>=[Origin(cross.strokes[0])]
        let moved=shifted(cross,selected,dx:208,dy:104)
        try await simulate([moved],denialAllowed:true)
        print("Detached bar",session.page.parts.map{$0.value+":"+($0.cell?.slot.rawValue ?? "?")})
        expect(LockedInk.load(pageID:paper.pageID).current.count==1 && session.page.parts.filter{$0.kind != .ink}.count==1,
               "detached stroke remains source ink with no extra minus sign lock")
        expect(unchanged(old) && sameStrokes(cross,paper.canvas.drawing,excluding:selected),
               "detached bar keeps the rest of 十 in place")
        if !sameStrokes(cross,paper.canvas.drawing) {paper.undo();try await settled()}
        let locks=LockedInk.load(pageID:paper.pageID).current
        print("Reunited character",session.page.parts.map{$0.value+":"+($0.cell?.slot.rawValue ?? "?")},locks.count)
        expect(session.page.parts.count==1 && unchanged(old) && locks.count==1 && sameStrokes(cross,paper.canvas.drawing),
               "undo detached horizontal bar leaves no superimposed minus in Chinese cell")
    }
    func lasso()async throws {
        print("Simulated PKStroke translations in native PKLassoTool mode")
        let first=bands[0],second=first.at(.init(row:2,col:3))
        let shiftedBands=[second]+Array(bands.dropFirst())
        let keys=Set(ink.groups.filter{$0.row==1}.flatMap(\.strokes).map(Origin.init))
        let strokes=ink.groups.flatMap{ group -> [PKStroke] in
            let index=group.label=="∫" ? 1 : group.label=="0" ? 2 : 3
            return group.strokes.map { s in
                var copy=s
                if group.row==1 && group.col==1 {copy.ink=PKInk(.pen,color:InkSwatch.writing[index].color)}
                return copy
            }
        }
        // Additional ordinary unbanded handwriting for a distinct collision test.
        var unbanded=PenFixture.gridSample().strokes[0]
        unbanded.transform=CGAffineTransform(translationX:8*52,y:2*52)
        let initial=PKDrawing(strokes:strokes+[unbanded])
        try await write(initial)
        let parts=session.page.parts,baseID=paper.pageID
        report("before simulated selection")
        let fixed=LockedInk.load(pageID:baseID).current
        let inkIDs=Set(initial.strokes.map(Origin.init))
        func validate(_ title:String,_ band:FormulaBand,_ layout:[FormulaBand],_ input:PKDrawing) {
            let now=LockedInk.load(pageID:baseID).current
            let intact=now.count==fixed.count && fixed.allSatisfy{a in
                now.contains{b in a.fragment.id==b.fragment.id && a.paths==b.paths}
            }
            expect(paper.bands==layout && sameStrokes(input,paper.canvas.drawing),
                   title+" actual strokes and whole formula layout move together")
            expect(text(band.start.row)=="$"+expected[1]!+"$" && matched(parts,session.page.parts,integral:band),
                   title+" cell addresses, colors, values and all identities match")
            expect(intact && matched(parts,now.map(\.fragment),integral:band),
                   title+" persisted source bindings retain exact stroke ownership")
        }
        expect(parts.count==ink.groups.count+1 && parts.allSatisfy{$0.kind == .formula} && fixed.count==parts.count,
               "recognized colored integral, other expressions and one ordinary variable")
        validate("before",first,bands,initial)
        let moved=shifted(initial,keys,dx:104,dy:52)
        let preview=shifted(initial,keys,dx:57,dy:31)
        let released=shifted(initial,keys,dx:107,dy:50)
        try await simulate([preview,released])
        report("released 107,50 pt")
        print("Actual integral band",paper.bands.first(where:{$0.kind == .integral})?.start as Any)
        print("First stroke transform",paper.canvas.drawing.strokes.first?.transform as Any)
        validate("snapped 104,52 pt",second,shiftedBands,moved)
        try lassoProof("snapped",integral:second,empty:1,save:true)
        paper.undo();try await settled()
        validate("single undo",first,bands,initial)
        try lassoProof("undo",integral:first,empty:2)
        paper.redo();try await settled()
        validate("single redo",second,shiftedBands,moved)
        try lassoProof("redo",integral:second,empty:1)
        paper.save()
        paper.addPage();try await settled()
        expect(session.page.empty && !paper.hasInk && paper.bands.isEmpty,"second page starts clean")
        paper.go(0);try await settled()
        validate("page switch",second,shiftedBands,moved)
        try lassoProof("page switch",integral:second,empty:1)
        paper.save()
        let reopened=BoardSession()
        reopened.connect();try await settled(reopened)
        expect(reopened.paper.bands==shiftedBands && sameStrokes(moved,reopened.paper.canvas.drawing) &&
               matched(parts,reopened.page.parts,integral:second),"reopened session preserves snapped identity and coordinates")
        let cold=try proof(from:reopened)
        let emptyRow=CGRect(x:0,y:52/paper.size.height,width:1,height:52/paper.size.height)
        expect(cold.ink(in:emptyRow)==0 && reopened.page.parts.allSatisfy{cold.ink(in:$0.frame)>4},
               "cold PDF shows every glyph in its current frame only")
        reopened.interrupt()
        // Select the same source paths after serialization. No simulated native
        // event is allowed to translate an unrelated formula or lose source ink.
        for (label,dx,dy) in [("occupied band",-104,156),("occupied handwriting",364,104),
                              ("empty reserved cells",-104,572),("below half a cell",12,-9),("outside paper",884,0)] {
            let before=paper.canvas.drawing
            let proposal=shifted(before,keys,dx:CGFloat(dx),dy:CGFloat(dy))
            try await simulate([proposal],denialAllowed:true)
            expect(sameStrokes(before,paper.canvas.drawing) && paper.bands==shiftedBands &&
                   matched(parts,session.page.parts,integral:second),
                   label+" blocks whole move and preserves all ink and locks")
            if !sameStrokes(before,paper.canvas.drawing) {paper.undo();try await settled()}
        }
        let exponent=ink.groups.first{$0.row==1 && $0.label=="2"}!.strokes[0]
        let diagonal=ink.groups.first{$0.row==1 && $0.label=="x"}!.strokes[0]
        for (name,symbol) in [("one superscript",exponent),("one of two x strokes",diagonal)] {
            let selected:Set<Origin>=[Origin(symbol)]
            let before=paper.canvas.drawing
            try await simulate([shifted(before,selected,dx:310,dy:52)],denialAllowed:true)
            let result=paper.canvas.drawing
            expect(paper.bands==shiftedBands && result.strokes.count==before.strokes.count &&
                   Set(result.strokes.map(Origin.init))==inkIDs && sameStrokes(before,result,excluding:selected),
                   name+" cannot move a whole band, touch unrelated strokes or lose ink")
            let unaffected=fixed.filter{$0.paths.isDisjoint(with:selected)}.map(\.fragment)
            let retained=session.page.parts.filter{f in unaffected.contains{$0.id==f.id}}
            expect(matched(unaffected,retained,integral:second),name+" leaves the other lock identities undisturbed")
            let interim=LockedInk.load(pageID:baseID).current
            print("Before undo partial",name,session.page.parts.count,interim.count,text(2))
            expect(interim.count==fixed.count && session.page.parts.filter{$0.kind != .ink}.count==fixed.count,
                   name+" does not create an extra recognized glyph or lock")
            if !sameStrokes(before,result) {paper.undo();try await settled()}
            print("After undo partial",name,session.page.parts.count,text(2))
            expect(matched(parts,session.page.parts,integral:second) && sameStrokes(before,paper.canvas.drawing),
                   name+" undo leaves no duplicate, displaced or missing glyph")
            let extras=session.page.parts.filter{item in !parts.contains{$0.id==item.id}}
            for f in extras {print("Ghost fragment",f.value,f.cell as Any,f.kind,f.note)}
            let remaining=LockedInk.load(pageID:baseID).current.filter{binding in !parts.contains{$0.id==binding.fragment.id}}
            for f in remaining {print("Ghost binding",f.fragment.value,f.fragment.cell as Any,f.paths.count)}
        }
        validate("after guarded moves",second,shiftedBands,moved)
        try lassoProof("after guarded moves",integral:second,empty:1)
        try await splitChineseCharacter()
        print("Lasso checks",checks,"failures",failures.count)
        if !failures.isEmpty {throw InkError.problem(failures.joined(separator:" | "))}
    }

    func fullEquations() async throws {
        let pdf=flags.contains("--pdf")
        if pdf {
            let url=root.appendingPathComponent("test-labels.pdf")
            let file=UIGraphicsPDFRenderer(bounds:CGRect(origin:.zero,size:ink.size)).pdfData{output in
                for title in ["Young modulus and circular motion","Second page"] {
                    output.beginPage()
                    (title as NSString).draw(at:CGPoint(x:52,y:15),withAttributes:[.font:UIFont.systemFont(ofSize:16)])
                }
            }
            try file.write(to:url)
            try paper.importPDF(url)
            try await settled()
        }
        session.cellMode = .auto
        let stack=FractionPencil.equations
        for b in stack {try paper.insertBand(b);try await settled()}
        let drawing=FractionPencil.sample(scriptWidth:2.5,leadOffset:0)
        let start=FractionPencil.sample().strokes.count
        let strokes=Array(drawing.strokes.dropFirst(start))
        func groups()->[PrintSpan] {session.probeSpans.filter(\.fraction)}
        func values()->[String] {groups().map(\.value)}
        try await write(PKDrawing(strokes:Array(strokes.prefix(4))))
        report("variable alone")
        let earlier=session.page.parts.filter{$0.value=="E"}
        try await write(PKDrawing(strokes:Array(strokes.prefix(5))))
        report("pause after first dash")
        expect(!session.page.parts.contains{$0.value=="=" || $0.value=="-"},"first horizontal stroke not frozen as a minus")
        try await write(PKDrawing(strokes:Array(strokes.prefix(6))))
        report("before the fraction")
        let lhs=session.page.parts
        expect(unchanged(earlier) && lhs.count==2 && Set(lhs.map(\.value))==Set(["E","="]) && groups().isEmpty,"only inked label before the ratio is filled")
        let ordered=PKDrawing(strokes:strokes+Array(drawing.strokes.prefix(start)))
        try await write(ordered)
        report("all equations")
        let all=session.page.parts
        expect(unchanged(lhs) && all.count==19 && values()==FractionPencil.whole,"three complete handwritten equations retain their leading locks")
        let raw=try proof(raw:true,save:true),clean=try proof(save:true)
        let leaked=paper.probeUnmaskedFractionInk(raw,right:475)
        print("Uncovered equation pixels",leaked)
        expect(leaked==0,"no second copy of the input through the mask")
        expect(paper.probeFractionEdit(at:CGPoint(x:80,y:156),neighbour:CGPoint(x:399,y:84)),
               "writing on a variable keeps the entire equation typeset")
        var hits=0
        for v in all {
            let box=session.visualFrame(v)
            if clean.ink(in:box)>1 {
                session.quickEdit=nil
                paper.onFingerTap?(CGPoint(x:box.midX,y:box.midY))
                if session.quickEdit?.id==v.id {hits+=1}
            }
        }
        session.quickEdit=nil
        expect(hits==19,"all nineteen printed original targets including equals signs are editable")
        expect(groups().count==3 && groups().allSatisfy { g in
            guard let sign=g.leftItems.last,!g.rules.isEmpty else {return false}
            return abs(session.visualFrame(sign).midY-g.rules[g.rules.count/2].midY)*paper.size.height<0.1
        },"equality hit targets share the main axis")
        paper.configureGrid(visible:false)
        expect(try proof().pixels==clean.pixels && unchanged(all),"guide visibility preserves positions and exports")
        session.select(.eraser)
        var partial=ordered.strokes
        partial.remove(at:5)
        try await write(PKDrawing(strokes:partial))
        expect(unchanged(all) && values()==FractionPencil.whole,"a single surviving stroke keeps the confirmed equals sign locked")
        partial.remove(at:4)
        try await write(PKDrawing(strokes:partial))
        let remaining=all.filter{$0.cell?.at != .init(row:2,col:2)}
        expect(unchanged(remaining) && values().first==FractionPencil.latex[0],"fully erasing equals detaches only this left side")
        paper.undo();try await settled()
        session.select(.writing)
        expect(unchanged(all) && values()==FractionPencil.whole,"undo restores the original equality and its layout")
        let before=paper.canvas.drawing
        let selection=Set(before.strokes.filter{$0.renderBounds.maxX<260}.map(Origin.init))
        try await simulate([shifted(before,selection,dx:0,dy:52)])
        report("whole move")
        print("MOVE VALUES",paper.bands.map{$0.start},values(),selection.count)
        expect(paper.bands.first?.start == .init(row:2,col:3) && Set(values())==Set(FractionPencil.whole),
               "lasso moves the complete equation including both handwritten leading symbols")
        paper.undo();try await settled()
        expect(paper.bands==stack && values()==FractionPencil.whole,"lasso undo restores the same guide and expression")
        paper.save()
        let kept=session.page.parts
        let reopened=BoardSession()
        reopened.connect();try await settled(reopened)
        let copy=reopened.page.plain(bands:reopened.paper.bands)
        expect(unchanged(kept,in:reopened.page.parts) && reopened.paper.bands==stack &&
               FractionPencil.whole.allSatisfy{copy.components(separatedBy:"$"+$0+"$").count==2},
               "reopen keeps all lock identities and copies each equation once")
        reopened.interrupt()
    }

    func handwrittenFractions() async throws {
        let pdf=flags.contains("--pdf")
        if pdf {
            let url=root.appendingPathComponent("test-ratios.pdf")
            let file=UIGraphicsPDFRenderer(bounds:CGRect(origin:.zero,size:ink.size)).pdfData{output in
                for title in ["Young modulus and circular motion","Second page"] {
                    output.beginPage()
                    (title as NSString).draw(at:CGPoint(x:52,y:15),withAttributes:[.font:UIFont.systemFont(ofSize:16)])
                }
            }
            try file.write(to:url)
            try paper.importPDF(url)
            try await settled()
        }
        session.cellMode = .chinese
        var stack=FractionPencil.bands
        // Intentionally leave the last column available for another term.
        stack[2]=FormulaBand(start:stack[2].start,kind:.stackedFraction,count:2)
        for b in stack {try paper.insertBand(b);try await settled()}
        expect(paper.bands==stack && paper.usesGrid != pdf && !paper.hasInk,"empty fractions do not create ink")
        let drawing=FractionPencil.sample()
        let zero=drawing.strokes[8]
        let withoutZero=PKDrawing(strokes:drawing.strokes.enumerated().compactMap{$0.offset==8 ? nil:$0.element})
        try await write(withoutZero)
        report("fractions before final length index")
        let original=session.page.parts
        let unindexed=FractionPencil.latex[0].replacingOccurrences(of:"L_{0}",with:"L")
        func formulas()->[String] {FractionStack.groups(session.page,bands:paper.bands).map(\.latex)}
        expect(formulas().first==unindexed && original.count==12,"no invented subscript or catalogue completion")
        expect(paper.probeFractionEdit(at:CGPoint(x:94,y:248),neighbour:CGPoint(x:294,y:90)),
               "writing over a fraction keeps its original strokes and guide hidden")
        expect(paper.probeFractionEdit(at:CGPoint(x:338,y:182),neighbour:CGPoint(x:94,y:248)),
               "a pen stroke in a spare column never reopens an earlier fraction")
        try await write(PKDrawing(strokes:withoutZero.strokes+[zero]))
        report("fractions with subscript")
        expect(unchanged(original) && formulas()==FractionPencil.latex,"later L subscript preserves all twelve earlier locks")
        let all=session.page.parts
        expect(all.count==13 && paper.canvas.layer.mask != nil,"only real handwritten slots are bound")
        let clean=try proof(save:true),raw=try proof(raw:true,save:true)
        let leaked=paper.probeUnmaskedFractionInk(raw)
        print("Uncovered source pixels below gray 250",leaked)
        expect(leaked==0,"writing mask covers the faint stroke ends as well as the OCR crop")
        // The two handwritten superscripts sit farther right than their
        // typeset versions. Inspect the exported pixels at both old positions.
        let tails=[CGRect(x:347,y:54,width:14,height:19),CGRect(x:302,y:158,width:8,height:19)]
            .map{$0.applying(.init(scaleX:1/paper.size.width,y:1/paper.size.height))}
        expect(tails.allSatisfy{raw.ink(in:$0,below:250)>5 && clean.ink(in:$0,below:250)==0},
               "no duplicate superscript in the export, including low-opacity pixels")
        let groups=session.probeSpans.filter(\.fraction)
        let rules=groups.flatMap(\.rules)
        func bar(_ line:CGRect,_ image:Gray)->Bool {
            let w=CGFloat(image.width),h=CGFloat(image.height)
            let row=Int(line.midY*h),left=Int(ceil(line.minX*w))+2,right=Int(floor(line.maxX*w))-2
            guard left>=0,right<image.width,right-left>10,row>4,row+4<image.height else {return false}
            return (row-3...row+3).contains{y in
                (left..<right).allSatisfy{x in image.pixels[y*image.width+x]<204}
            }
        }
        expect(rules.count==5 && rules.allSatisfy{bar($0,clean) && !bar($0,raw)},
               "all five actual KaTeX rules in the exported layout, none in the manuscript")
        expect(groups.count==3 && groups.allSatisfy { g in
            g.rules.allSatisfy {abs($0.midX-g.frame.midX)*paper.size.width<0.5}
        },"short denominators and nested bars centered on the template")
        var picked=0
        for fragment in all {
            let box=session.visualFrame(fragment)
            if clean.ink(in:box)>1 {
                session.quickEdit=nil
                paper.onFingerTap?(CGPoint(x:box.midX,y:box.midY))
                if session.quickEdit?.id==fragment.id {picked+=1}
            }
        }
        session.quickEdit=nil
        expect(picked==13,"all 13 drawn operands and scripts can be selected at their printed positions")
        session.raw=true
        expect(paper.probeOriginalFractions && unchanged(all),"raw view restores all original cells and strokes")
        session.raw=false
        paper.configureGrid(visible:false)
        let hidden=try proof()
        expect(hidden.pixels==clean.pixels && unchanged(all),"hiding guides preserves every symbol and exported rule")
        session.select(.eraser)
        expect(session.showingOriginal && paper.probeOriginalFractions,"eraser exposes the original subscript")
        try await write(withoutZero)
        expect(formulas().first==unindexed && unchanged(original),"erasing only zero keeps the full expression and all other locks")
        paper.undo()
        try await settled()
        session.select(.writing)
        expect(formulas()==FractionPencil.latex && unchanged(original),"undo restores zero and all rules")
        let beforeMove=paper.canvas.drawing
        let selection=Set(beforeMove.strokes.filter{$0.renderBounds.maxX<210}.map(Origin.init))
        let moved=shifted(beforeMove,selection,dx:52,dy:52)
        try await simulate([moved])
        let shiftedBand=stack[0].at(.init(row:2,col:2))
        expect(paper.bands.first==shiftedBand &&
            Set(formulas())==Set(FractionPencil.latex) && unchanged(original.filter{($0.cell?.at.col ?? 0)>=5}),
            "lasso moves the entire four-row template with its ink")
        paper.undo()
        try await settled()
        expect(paper.bands==stack && formulas()==FractionPencil.latex,"one undo restores nested ratio at original origin")
        let kept=session.page.parts
        paper.save()
        let reopened=BoardSession()
        reopened.connect();try await settled(reopened)
        let copy=reopened.page.plain(bands:reopened.paper.bands)
        expect(unchanged(kept,in:reopened.page.parts) && reopened.paper.bands==stack &&
               FractionPencil.latex.allSatisfy{copy.contains($0)},"reopen preserves nested LaTeX and lock identities")
        reopened.interrupt()
        if pdf {
            paper.go(2);try await settled()
            expect(paper.bands.isEmpty && session.page.empty,"second exam page is unaffected")
            guard let document=paper.document else {throw InkError.problem("Missing fraction exam")}
            var composed=0
            let file=try await paper.exportPDFPages(in:document.id,pages:[1,2],raw:false,render:{ page in
                composed+=1
                return try await self.session.renderer.renderExistingPDFInk(page)
            },progress:{_,_ in})
            defer {try? FileManager.default.removeItem(at:file.url.deletingLastPathComponent())}
            guard let result=CGPDFDocument(file.url as CFURL),let first=result.page(at:1),result.numberOfPages==2
            else {throw InkError.problem("Missing offscreen fraction page")}
            let again=try proofRaster(first,size:paper.size)
            expect(file.fallbackPages==0 && composed==1 && paper.index==2 && rules.allSatisfy{bar($0,again)} &&
                   tails.allSatisfy{again.ink(in:$0,below:250)==0},
                   "export from a different page retains all five rules without a second handwritten exponent")
            paper.go(1);try await settled()
            expect(unchanged(kept) && formulas()==FractionPencil.latex,"exam page round trip preserves fractions")
        }
    }

    func localPage() async throws {
        let input=root.appendingPathComponent("class.pdf")
        let source=UIGraphicsPDFRenderer(bounds:CGRect(origin:.zero,size:ink.size)).pdfData { output in
            for num in 1...2 {
                output.beginPage()
                let c=output.cgContext
                c.setStrokeColor(UIColor.systemTeal.cgColor);c.setLineWidth(1)
                c.stroke(CGRect(x:38,y:20,width:1090,height:780))
                ("Practice "+String(num) as NSString).draw(at:.init(x:60,y:22),
                    withAttributes:[.font:UIFont.systemFont(ofSize:17)])
            }
        }
        try source.write(to:input)
        try paper.importPDF(input);try await settled()
        guard let doc=paper.document else {throw InkError.problem("Missing PDF")}
        expect(!paper.usesGrid && paper.size==ink.size && paper.gridStep==52 && paper.index==1,"two-page PDF starts unruled")
        let pre=try paper.snapshot()
        expect(pre.inkBox()==nil,"printed question never becomes handwriting")
        let initial=PenFixture.sample()
        let free=PKDrawing(strokes:initial.strokes.map { s in
            var stroke=s;stroke.transform=CGAffineTransform(translationX:500.75,y:6.25)
            return stroke
        })
        try await write(free)
        report("free ink first")
        let fixed=session.page.parts
        expect(!fixed.isEmpty && fixed.allSatisfy{$0.cell==nil} && session.page.plain.contains("F"),"free equations identified before adding any guide")
        session.toggle(.formula)
        try paper.place(at:CGPoint(x:77,y:180));try await settled()
        expect(paper.hasLocalBands && paper.bands==[bands[1]] && !paper.usesGrid && unchanged(fixed),
               "formula switch on a written PDF places only a local script cell")
        try paper.insertBand(bands[0]);try await settled()
        expect(!paper.usesGrid && unchanged(fixed),"second local guide keeps the old free ink fixed")
        let groups=ink.groups.filter{$0.row==1 || ($0.row==3 && $0.label != "0")}
        let additions=groups.flatMap{group in group.strokes.map { s->PKStroke in
            var copy=s
            if group.col==1 && group.row==1 {copy.ink=PKInk(.pen,color:InkSwatch.writing[group.label=="∫" ? 1:2].color)}
            return copy
        }}
        let freeAndMath=PKDrawing(strokes:free.strokes+additions)
        try await write(freeAndMath)
        report("mixed free and formula")
        expect(unchanged(fixed) && text(1)=="$"+expected[1]!+"$" && text(3)=="$v^{2}$","actual PencilKit ink recognized in two different local templates")
        let inCell=session.page.parts.filter{$0.cell?.at.row==1}
        expect(inCell.count==7 && Set(inCell.compactMap(\.inkColor)).count>=3,"seven independent colored fields form one integral")
        let pair=session.page.parts.filter{$0.cell?.at.row==3}
        guard let square=pair.first(where:{$0.cell?.slot == .upper}),
              let base=pair.first(where:{$0.cell?.slot == .base}) else {throw InkError.problem("Missing upper script")}
        let combined=try proof(save:true),raw=try proof(raw:true,save:true)
        expect(combined.pixels != raw.pixels,"mixed page exports raw or typeset on top of the question")
        paper.configureGrid(visible:false)
        let noLines=try proof()
        expect(!paper.usesGrid && combined.pixels==noLines.pixels,"hiding the local guides changes no exported content")
        guard let down=QuickChoice.suggestions(for:square,among:session.page.parts,grid:paper.recognitionGrid)
                .first(where:{$0.label=="下标"})?.fragment else {throw InkError.problem("No script correction")}
        session.correct(down);try await settled()
        expect(text(3)=="$v_{2}$" && unchanged(fixed+inCell+[base,down]),"edit one index without reflowing any free handwriting")
        let deleted=PKDrawing(strokes:free.strokes+groups.filter{$0.row==3}.flatMap(\.strokes))
        session.select(.eraser)
        try await write(deleted)
        expect(unchanged(fixed+[base,down]) && text(1).isEmpty,"erasing a whole integral retains the corrected index and free ink")
        paper.undo();try await settled()
        session.select(.writing)
        expect(text(1)=="$"+expected[1]!+"$" && unchanged(fixed+[base,down]),"undo restores the mixed page")
        let original=paper.canvas.drawing
        let keys=Set(groups.filter{$0.row==1}.flatMap(\.strokes).map(Origin.init))
        let moved=shifted(original,keys,dx:52,dy:52)
        try await simulate([moved])
        expect(text(2)=="$"+expected[1]!+"$" && text(1).isEmpty && unchanged(fixed+[base,down]),"lasso moves only the selected local guide")
        let freeKeys=Set(free.strokes.map(Origin.init))
        let translated=shifted(paper.canvas.drawing,freeKeys,dx:18.25,dy:13.5)
        try await simulate([translated])
        let translatedItems=session.page.parts
        expect(fixed.allSatisfy{a in translatedItems.contains{b in
            b.id==a.id && abs((b.frame.minX-a.frame.minX)*ink.size.width-18.25)<0.1 &&
            abs((b.frame.minY-a.frame.minY)*ink.size.height-13.5)<0.1
        }} && unchanged([base,down]),"free ink can move by a fraction of a grid step")
        let movedContent=session.page.plain
        paper.save()
        let reopened=BoardSession()
        reopened.connect();try await settled(reopened)
        expect(reopened.paper.hasLocalBands && !reopened.paper.gridVisible && unchanged(translatedItems,in:reopened.page.parts)
               && movedContent==reopened.page.plain,"cold launch preserves a mixed PDF and corrected index")
        reopened.interrupt()
        paper.go(2);try await settled()
        expect(paper.index==2 && !paper.hasInk && !paper.usesGrid && paper.bands.isEmpty,"second PDF page stays clean")
        var offscreen=0
        let result=try await paper.exportPDFPages(in:doc.id,pages:[1,2],raw:false,render:{ page in
            offscreen+=1
            let output=try await self.session.renderer.renderExistingPDFInk(page)
            self.expect(output?.items.count==translatedItems.count,"offscreen export uses all existing free and local locks")
            return output
        },progress:{_,_ in})
        defer {try? FileManager.default.removeItem(at:result.url.deletingLastPathComponent())}
        let exported=CGPDFDocument(result.url as CFURL)
        expect(offscreen==1 && exported?.numberOfPages==2 && result.fallbackPages==0 && paper.index==2,
               "both PDF pages export in order without navigating or repeating OCR")
        let backup=root.appendingPathComponent("class.physicsink")
        try paper.backup(to:backup)
        let restored=try paper.restore(from:backup);try await settled()
        paper.go(4);try await settled()
        expect(restored==3 && paper.index==4 && paper.hasLocalBands && paper.document?.id != doc.id &&
               movedContent==session.page.plain && sameStrokes(translated,paper.canvas.drawing),
               "editable backup restores free and gridded ink together in another document")
    }
    func typography() async throws {
        session.cellMode = .chinese
        expect(paper.ruling == nil && paper.usesGrid && session.cellMode == .chinese,"Chinese keeps cell recognition without interior crosshairs")
        session.cellMode = .english
        expect(paper.ruling == .english,"English selects its reference baselines")
        session.guideLines=false
        expect(paper.ruling==nil && !BoardSession().guideLines,"guide opt-out persists without disabling cells")
        session.guideLines=true
        session.toggle(.formula)
        expect(paper.ruling==nil && paper.showsScriptGuides,"formula mode prevents competing reference lines")
        session.toggle(.formula)
        guard !session.naturalEnglish else {throw InkError.problem("Expected single-cell mode by default")}
        let cols=[1,2,3,4,5,6,7,8,10,11,12]
        let drawing=ink.practice(cols)
        try await write(drawing)
        let original=session.page.parts
        report("before word edits")
        guard original.count==cols.count else {throw InkError.problem("Letter fixture incomplete")}
        for (item,letter) in zip(original,"velocitymax") {
            var edit=item
            edit.kind = .text;edit.text=String(letter);edit.latex="";edit.note=""
            session.correct(edit)
            try await settled()
        }
        let saved=session.page.parts,hand=paper.handwriting
        expect(saved.allSatisfy{$0.cell?.slot == .whole} && session.page.plain=="velocity max",
               "one physical cell per corrected letter, one blank between words")
        let first=try proof()
        let gray=try paper.snapshot()
        session.guideLines=false
        let second=try proof(),withoutLines=try paper.snapshot()
        expect(first.pixels==second.pixels && gray.pixels==withoutLines.pixels,"writing guides never enter PDF or OCR")
        session.guideLines=true
        session.setNaturalEnglish(true);try await settled()
        let combined=try proof()
        expect(unchanged(saved) && saved.count==session.page.parts.count && paper.handwriting==hand &&
               combined.pixels != first.pixels,"word display changes only its printed appearance")
        let hitFrames=saved.map{session.visualFrame($0)}
        let textWidth=hitFrames[7].maxX-hitFrames[0].minX
        let wide=saved[7].frame.maxX-saved[0].frame.minX
        let gap=hitFrames[8].minX-hitFrames[7].maxX
        expect(textWidth<wide*0.87 && gap>0 && gap<saved[7].frame.width,"single blank is an ordinary word space")
        let fence=FormulaBand(start:.init(row:saved[7].cell!.at.row,col:9),kind:.integralSign)
        expect(PrintLayout(session.page,natural:true,bands:[fence]).composites.count==2,"never typeset over a blank formula slot")
        expect(PrintLayout(InkPage(rows:[Array(saved.prefix(7))+Array(saved.suffix(3))]),natural:true).composites.count==2,"two blanks preserve separate columns")
        session.select(.eraser)
        let whileErasing=try proof()
        expect(session.showingOriginal && !session.raw && whileErasing.pixels != combined.pixels,"erase at the original ink location")
        session.select(.writing)
        let afterErasing=try proof()
        expect(!session.showingOriginal && afterErasing.pixels==combined.pixels,"leaving eraser restores the exact typeset view")
        for (i,fragment) in saved.enumerated() {
            let rect=hitFrames[i]
            paper.onFingerTap?(CGPoint(x:rect.midX,y:rect.midY))
            expect(session.quickEdit?.id==fragment.id,"hit printed letter "+String(i+1))
            session.quickEdit=nil
        }
        session.chooseEnglish(NoteFace.all[10]);try await settled()
        let cursive=try proof()
        expect(unchanged(saved) && cursive.pixels != combined.pixels,"script face changes the word without a new reading")
        paper.save()
        let reopen=BoardSession()
        reopen.connect();try await settled(reopen)
        let again=try proof(from:reopen)
        expect(reopen.naturalEnglish && unchanged(saved,in:reopen.page.parts) && again.pixels==cursive.pixels,
               "cold reload restores word spacing and correction anchors")
        reopen.interrupt()
        session.chooseEnglish(.standard);try await settled()
        session.setNaturalEnglish(false);try await settled()
        let last=try proof()
        expect(last.pixels==first.pixels && unchanged(saved) && paper.handwriting==hand,"exact round trip from words to cells")
        var vertical=Array(saved.prefix(2))
        vertical[1].cell=CellMark(at:.init(row:5,col:1),slot:.whole)
        vertical[1].frame=paper.recognitionGrid.frame(vertical[1].cell!.at,slot:.whole)
        var colored=Array(saved.prefix(2))
        colored[1].inkColor="#BA5252"
        let protected=InkPage(rows:[vertical,colored,Array(saved.prefix(1)),[saved[7],saved[8]]])
        expect(PrintLayout(protected,natural:true).composites.isEmpty,"do not combine vertical, mixed color, isolated or gapped letters")
        paper.addPage()
        session.cellMode = .physics
        let pen=PKDrawing(strokes:[PenFixture.gridSample().strokes[0]])
        session.learnLocally=false
        try await write(pen)
        guard let base=session.page.parts.first,let candidate=QuickChoice.suggestions(for:base,among:session.page.parts,
              grid:paper.recognitionGrid).first(where:{$0.label=="ν"}) else {throw InkError.problem("No training glyph")}
        session.correct(candidate.fragment);try await settled()
        expect(session.learnedCount==0 && !BoardSession().learnLocally,"opt-out prevents training")
        session.learnLocally=true
        session.correct(base);try await settled()
        expect(session.learnedCount==1 && BoardSession().learnedCount==1 && session.page.parts.first?.id==base.id,
               "an explicit correction stores one feature set locally")
        session.clearLearning()
        expect(session.learnedCount==0 && BoardSession().learnedCount==0 && session.page.parts.first?.value==base.value,
               "clear training leaves old letters in place")
    }
    func writing() async throws {
        var rhythm=WritingRhythm()
        let math=rhythm.wait(mode:.physics,onGrid:true,mixed:false)
        let han=rhythm.wait(mode:.chinese,onGrid:true,mixed:false)
        expect((0.2...0.25).contains(math) && (0.35...0.40).contains(han) && math<han,
               "short symbol delay and room to finish Chinese strokes")
        rhythm.lifted(at:20);rhythm.lifted(at:20.15);rhythm.began(at:20.28)
        expect(rhythm.wait(mode:.physics,onGrid:true,mixed:false)==0.40,"adaptation ignores duplicate callbacks and clamps long gaps")
        rhythm.lifted(at:20.4);rhythm.began(at:22.5)
        expect(rhythm.wait(mode:.physics,onGrid:true,mixed:false)==math,"new phrase resets wait")
        session.adaptive=false;session.delay=0.76
        expect(BoardSession().effectiveDelay==0.76,"fixed pause reopens")
        session.adaptive=true
        expect(BoardSession().adaptive,"automatic pause reopens")
        paper.configureGrid(visible:false)
        session.toggle(.chinese);session.toggle(.formula)
        session.preferGreek(true)
        expect(session.cellMode == .greek && !paper.gridVisible,"Greek mode respects hidden guides")
        session.preferGreek(false)
        expect(session.formulaEnabled && session.englishEnabled && !session.chineseEnabled && !paper.gridVisible,
               "Greek mode restores last language combination")
        let revived=BoardSession()
        expect(revived.englishEnabled && revived.formulaEnabled && !revived.chineseEnabled,"mixed formula setting reopens")
        session.toggle(.formula);session.toggle(.english)
        expect(session.drawingOnly && paper.sketching && BoardSession().drawingOnly,
               "closing all four choices activates persistent drawing")
        session.toggle(.formula)
        expect(session.cellMode == .physics && !session.drawingOnly && !paper.sketching,"one tap returns from sketch")
        for i in [2,6,10,6] {session.chooseEnglish(NoteFace.all[i])}
        let faces=[6,10,2].map{NoteFace.all[$0]}
        expect(session.recentEnglish==faces && BoardSession().recentEnglish==faces,"three unique recent faces in use order")
        session.toggle(.formula)
        session.toggle(.integral)
        try paper.place(at:CGPoint(x:132,y:130))
        expect(!paper.gridVisible && paper.integralEnabled && !session.drawingOnly && session.sketchOnly,
               "one integral in a sketch does not reset hidden grids")
        let strokes=PenFixture.gridSample().strokes
        func sketch(_ v:PKStroke)->PKStroke {
            // A fresh PKStrokePath, like a new pencil gesture. Reusing
            // the exact old path UUID would intentionally simulate Undo.
            let path=PKStrokePath(controlPoints:Array(v.path),creationDate:v.path.creationDate.addingTimeInterval(30))
            return PKStroke(ink:PKInk(.monoline,color:.black),path:path,randomSeed:v.randomSeed+200)
        }
        try await write(PKDrawing(strokes:[sketch(strokes[0])]))
        expect(session.page.parts.map(\.value)==[#"\int"#],"integral-only recognizes the designated cell")
        try await write(PKDrawing(strokes:paper.canvas.drawing.strokes+[sketch(strokes[3])]))
        expect(session.page.parts.map(\.value)==[#"\int"#] && paper.handwriting.strokes.count==1,
               "adjacent sketch outside integral remains handwritten")
        session.toggle(.integral)
        session.toggle(.formula)
        session.changed(immediate:true);try await settled()
        expect(!paper.gridVisible && session.page.parts.count==1 && paper.handwriting.strokes.count==1,
               "restarting formula recognition ignores old sketches")
        try await write(PKDrawing())
        expect(paper.bands.isEmpty,"erasing a closed integral releases its square")
        try await write(PKDrawing(strokes:[strokes[0],strokes[2]]))
        report("rewritten after integral")
        guard let base=session.page.parts.first(where:{$0.cell?.slot == .base}),
              let square=session.page.parts.first(where:{$0.cell?.slot == .upper}) else {
            throw InkError.problem("Missing paired script "+session.page.plain)
        }
        func options(_ item:Fragment)->[QuickChoice] {
            QuickChoice.suggestions(for:item,among:session.page.parts,grid:paper.recognitionGrid)
        }
        paper.onFingerTap?(CGPoint(x:base.frame.midX,y:base.frame.midY))
        expect(session.quickEdit?.id==base.id && options(base).map(\.label).contains("ν"),"tap v offers Greek nu")
        session.quickEdit=nil
        guard let nu=options(base).first(where:{$0.label=="ν"})?.fragment,
              let down=options(square).first(where:{$0.label=="下标"})?.fragment else {throw InkError.problem("Missing candidates")}
        expect(!options(square).contains(where:{$0.label=="主格"}) && options(square).first?.label=="下标",
               "script shortcut first, no move onto occupied base")
        session.correct(nu);try await settled()
        session.correct(down);try await settled()
        let pair=session.page.parts
        expect(pair.map(\.value)==[#"\nu"#,"2"] && pair.map(\.id)==[base.id,square.id] &&
               pair.last?.frame==down.frame && down.originalFrame==square.originalFrame &&
               session.page.plain.contains("_{2}"),"two taps correct value and script position without moving ink")
        paper.save()
        let fresh=BoardSession()
        fresh.connect();try await settled(fresh)
        expect(unchanged(pair,in:fresh.page.parts) && fresh.page.parts.last?.cell==down.cell &&
               fresh.page.plain==session.page.plain,"corrected positions survive a complete reopen")
        fresh.interrupt()
        try await write(PKDrawing(strokes:Array(strokes.prefix(3))))
        let after=session.page.parts
        expect(after.count==2 && after.last?.value=="2" && after.last?.frame==down.frame,"new stroke cannot overwrite a corrected slot")
        var keep=nu;keep.kind = .ink;keep.note=""
        session.correct(keep);try await settled()
        expect(session.page.parts.first(where:{$0.id==keep.id})?.kind == .ink,"keep original handwriting in a single slot")
        try await write(PKDrawing())
        let old=strokes[0]
        let freshV=PKStroke(ink:old.ink,path:PKStrokePath(controlPoints:Array(old.path),
                    creationDate:old.path.creationDate.addingTimeInterval(60)),randomSeed:old.randomSeed)
        try await write(PKDrawing(strokes:[freshV]))
        expect(session.page.parts.first?.id != base.id && session.page.parts.first?.value=="v" &&
               session.page.parts.first?.kind != .ink,"same shape rewritten after complete erase uses a fresh decision")
        let a=session.page.parts.first
        paper.onFingerTap?(CGPoint(x:base.frame.midX,y:base.frame.midY))
        expect(a?.id==session.quickEdit?.id,"correction popup can reopen")
        paper.onNavigate?()
        expect(session.quickEdit==nil,"pan or zoom dismisses transient choices")
        var collision=down
        collision.cell=base.cell;collision.frame=base.frame
        session.correct(collision)
        expect(session.page.parts==[a].compactMap{$0} && !session.pending,"stale action cannot overwrite a rewritten cell")
    }
    func independentSwitches() async throws {
        func mask()->Int {
            (session.chineseEnabled ? 1:0) | (session.englishEnabled ? 2:0) |
            (session.formulaSwitchOn ? 4:0) | (paper.integralEnabled ? 8:0)
        }
        let actions:[BoardSession.RecognitionSwitch]=[.chinese,.english,.formula,.integral]
        for start in 0..<16 {
            for bit in 0..<4 {
                for k in 0..<4 where (mask() & (1<<k)) != (start & (1<<k)) {session.toggle(actions[k])}
                guard mask()==start else {throw InkError.problem("failed to select switch combination \(start)")}
                session.toggle(actions[bit])
                let after=mask()
                session.toggle(actions[bit])
                expect(after==start ^ (1<<bit) && mask()==start,"independent switch \(start) / \(bit)")
            }
        }
        for bit in 0..<4 where mask() & (1<<bit) != 0 {session.toggle(actions[bit])}
        let sample=root.appendingPathComponent("single-formula.pdf")
        try UIGraphicsPDFRenderer(bounds:CGRect(origin:.zero,size:ink.size)).writePDF(to:sample){$0.beginPage()}
        let staged=try await InputReview.prepare([sample],kind:.pdf)
        _=try await paper.appendExamsInBackground(staged)
        try await settled()
        expect(mask()==0 && session.drawingOnly && !paper.usesGrid && paper.isPDF,"PDF starts with all four off")
        session.toggle(.formula)
        expect(mask()==4 && paper.placement != nil && session.sketchOnly,"draft formula never enables unrelated languages")
        paper.cancelPlacement()
        expect(mask()==0 && paper.placement==nil && BoardSession().drawingOnly,"cancel leaves old switches untouched")
        session.toggle(.formula)
        session.toggle(.formula)
        expect(mask()==0 && paper.placement==nil,"second tap cancels the draft without persistent changes")
        session.select(.eraser)
        session.toggle(.formula)
        paper.cancelPlacement()
        expect(session.eraser && paper.eraser && mask()==0,"cancel leaves the previous eraser active")
        session.select(.marker)
        session.toggle(.integral)
        session.toggle(.integral)
        expect(session.marker && paper.marker && mask()==0,"cancelling an integral leaves the marker active")
        session.select(.lasso)
        session.toggle(.formula)
        try paper.place(at:CGPoint(x:130,y:130))
        try await settled()
        expect(!session.lasso && !session.eraser && !session.marker,"successful placement selects the writing tool")
        expect(mask()==4 && session.cellMode == .physics && paper.hasLocalBands && !session.chineseEnabled && !session.englishEnabled,
               "placing the actual template enables only formula recognition")
        let sampleStrokes=PenFixture.gridSample().strokes
        func sketch(_ source:PKStroke)->PKStroke {
            var s=source
            s.ink=PKInk(.monoline,color:.black)
            return s
        }
        try await write(PKDrawing(strokes:[sketch(sampleStrokes[0])]))
        expect(paper.handwriting.strokes.count==1 && !session.page.parts.isEmpty,"formula-only recognizes ink inside the local template")
        let first=session.page.parts
        try await write(PKDrawing(strokes:paper.canvas.drawing.strokes+[sketch(sampleStrokes[3])]))
        expect(unchanged(first) && paper.handwriting.strokes.count==1 && paper.canvas.drawing.strokes.count==2,
               "the margin of the PDF remains unrecognized sketch ink")
        session.toggle(.english)
        session.changed(immediate:true)
        try await settled()
        expect(paper.handwriting.strokes.count==1 && unchanged(first),"adding English cannot reinterpret a committed sketch")
        // Real gestures in a formula-only margin begin as sketch ink.
        // The prefix slots beside the fraction must still accept E and =.
        session.toggle(.english)
        let another=root.appendingPathComponent("local-prefix.pdf")
        try UIGraphicsPDFRenderer(bounds:CGRect(origin:.zero,size:ink.size)).writePDF(to:another){$0.beginPage()}
        try paper.importPDF(another)
        try await settled()
        try paper.insertBand(FractionPencil.equations[0])
        let full=FractionPencil.sample(scriptWidth:2.5,leadOffset:0)
        let label=full.strokes.dropFirst(FractionPencil.sample().strokes.count).prefix(6)
        for pen in label {
            let current=paper.canvas
            paper.canvasViewDidBeginUsingTool(current)
            current.drawing=PKDrawing(strokes:current.drawing.strokes+[sketch(pen)])
            paper.canvasViewDrawingDidChange(current)
            paper.canvasViewDidEndUsingTool(current)
        }
        try await settled()
        expect(paper.handwriting.strokes.count==6 && Set(session.page.parts.map(\.value))==Set(["E","="]),
               "formula-only PDF includes both prefix slots beside the fraction")
        let inkOnly=Fragment(kind:.ink,text:"",latex:"",note:"",source:Data())
        var failedFormula=inkOnly
        failedFormula.kind = .formula
        failedFormula.note = InkPage.layoutFailureNote
        expect(InkPage(rows:[[failedFormula]]).incompleteTranscription,"copy warns when a manual formula failed to render")
        expect(InkPage(rows:[[inkOnly]]).incompleteTranscription &&
               InkPage(rows:[],truncated:true).incompleteTranscription &&
               InkPage(rows:[],outsideGrid:1).incompleteTranscription &&
               !InkPage(rows:[]).incompleteTranscription,"copy warns for partial equations, omitted ink and dense pages")
    }
    func switches() async throws {
        session.toggle(.chinese)
        expect(session.englishEnabled && !session.chineseEnabled && !session.formulaEnabled,
               "English without global script boxes")
        session.toggle(.integral)
        let point=CGPoint(x:130,y:130)
        let start=CellAddress(row:2,col:2)
        try paper.place(at:point)
        expect(paper.integralEnabled && !paper.showsScriptGuides && paper.recognitionGrid.role(start) == .integral,
               "single integral placed on plain paper")
        let strokes=PenFixture.gridSample().strokes
        let canvas=paper.canvas
        func lift(_ drawing:PKDrawing) {
            paper.canvasViewDidBeginUsingTool(canvas)
            canvas.drawing=drawing
            paper.canvasViewDrawingDidChange(canvas)
            paper.canvasViewDidEndUsingTool(canvas)
        }
        lift(PKDrawing(strokes:[strokes[0]]))
        paper.configureGrid(visible:false)
        expect(session.pending,"pen lift waiting for the off switch")
        session.toggle(.integral)
        try await settled()
        let base=session.page.parts
        expect(!paper.integralEnabled && !paper.gridVisible && base.map(\.value)==[#"\int"#],
               "switching off before the pause keeps the integral and grid visibility")
        try await write(PKDrawing(strokes:Array(strokes.prefix(3))))
        let printed=session.page.parts
        expect(unchanged(base) && printed.map(\.value)==[#"\int"#,"0","2"],
               "late limits keep the selected integral after closing")
        paper.save()
        let reopened=BoardSession()
        reopened.connect();try await settled(reopened)
        expect(!reopened.paper.integralEnabled && !reopened.paper.gridVisible &&
               unchanged(printed,in:reopened.page.parts) && reopened.paper.recognitionGrid.role(start) == .integral,
               "closed integral survives a reopen with exact IDs and geometry")
        reopened.interrupt()
        session.toggle(.integral)
        try paper.place(at:CGPoint(x:234,y:130))
        expect(paper.integralEnabled && paper.bands.count==2,"a second quick integral can be placed independently")
        session.toggle(.integral)
        expect(!paper.integralEnabled && paper.bands.count==1,"unused integral leaves no reserved square")
        try await write(PKDrawing())
        expect(paper.bands.isEmpty && paper.canChangeGrid && paper.recognitionGrid.role(start)==nil,
               "complete erasure returns the integral to a plain square")
        paper.undo();try await settled()
        expect(unchanged(printed) && session.page.parts.count==3 && !paper.integralEnabled,
               "undo restores closed integral and its identities")
        paper.addPage()
        session.toggle(.formula)
        expect(paper.showsScriptGuides && session.englishEnabled && session.formulaEnabled,"mixed scripts without Chinese")
        lift(PKDrawing(strokes:[strokes[2]]))
        session.toggle(.formula)
        try await settled()
        expect(!paper.showsScriptGuides && session.page.parts.first?.cell?.slot == .upper &&
               session.page.parts.map(\.value)==["2"],"closing script guide before pause preserves a top-first exponent")
    }
    func fontCheck() async throws {
        let size=paper.size
        func item(_ s:String,_ x:Int,_ w:Int,col:Int?=nil,math:Bool=false,y:Int=60,h:Int=60)->Fragment {
            let box=CGRect(x:x,y:y,width:w,height:h).applying(.init(scaleX:1/size.width,y:1/size.height))
            return Fragment(kind:math ? .formula:.text,text:s,latex:math ? s:"",note:"",source:Data(),
                frame:box,cell:col.map{CellMark(at:.init(row:1,col:$0),slot:.whole)},inkColor:"#153334")
        }
        func page(_ data:Data)throws->CGPDFPage {
            guard let src=CGDataProvider(data:data as CFData),let pdf=CGPDFDocument(src),let sheet=pdf.page(at:1)
            else {throw InkError.problem("Missing PDF")}
            return sheet
        }
        let grid="Speed".enumerated().map{item(String($1),552+60*$0,60,col:$0)}
        let row=[item("Initial velocity",32,466)]+grid+[item("v_{0}^{2}",922,88,math:true),item("速度",1040,122)]
        let details=[item("Energy and motion",32,662,y:215,h:72),item("I l 1   O 0   g j y",724,438,y:215,h:72)]
        let sample=InkPage(rows:[row,details])
        let file=Assets.root.appendingPathComponent("Web/ZhiMangXing-Regular.ttf")
        let chinese=try Data(contentsOf:file)
        let previous=try Assets.userFolder().appendingPathComponent("Chinese.font")
        try chinese.write(to:previous)
        let renderer=InkRenderer()
        expect(!renderer.hasPersonalFont && renderer.english==NoteFace.standard,"ignore legacy import, use open default")
        expect(NoteFace.named("Baskerville-Italic")==NoteFace.standard,"unknown preference falls back to A")
        expect(NoteFace.all.count==12 && NoteFace.licenses.count==11,"12 styles, 11 English families")
        var common:[UInt8]?
        var styles=Set<Data>()
        for face in NoteFace.all {
            renderer.english=face
            let sampleFont=face.sample(at:30)
            expect(sampleFont.map{CTFontCopyPostScriptName($0) as String == face.id && CTFontGetSize($0)==30} == true,
                   face.code+" native picker reads exact font without registration")
            expect(face.sample(at:25).map{CTFontCopyPostScriptName($0) as String == face.id && CTFontGetSize($0)==25} == true,
                   face.code+" recent picker reads same font at its own size")
            let result=try await renderer.render(sample,size:size)
            let sheet=try page(result.pdf)
            if !PDFSheet.canEmbed(sheet,personal:false) {
                var resources:CGPDFDictionaryRef?,fonts:CGPDFDictionaryRef?
                if let dict=sheet.dictionary,CGPDFDictionaryGetDictionary(dict,"Resources",&resources),let resources,
                   CGPDFDictionaryGetDictionary(resources,"Font",&fonts),let fonts {
                    CGPDFDictionaryApplyBlock(fonts, {key,_,_ in
                        var faceDict:CGPDFDictionaryRef?,name:UnsafePointer<CChar>?
                        if CGPDFDictionaryGetDictionary(fonts,key,&faceDict),let faceDict,
                           CGPDFDictionaryGetName(faceDict,"BaseFont",&name),let name {print("PDF face",String(cString:name))}
                        return true
                    },nil)
                }
            }
            expect(result.items==sample.parts && result.failed.isEmpty && !result.personalTypeface,face.code+" all ink visible")
            let state=try await renderer.web.evaluateJavaScript("document.fonts.check('100px Note"+face.code+"','Speed') && getComputedStyle(document.querySelector('.latin')).fontFamily.includes('Note"+face.code+"')")
            expect(state as? Bool==true,face.code+" active local face")
            expect(PDFSheet.canEmbed(sheet,personal:false),face.code+" approved PDF resources")
            paper.show(result,raw:false)
            let pdf=try paper.exportPDF()
            try pdf.write(to:root.appendingPathComponent("font-"+face.code+".pdf"))
            let exported=try page(pdf)
            guard let gray=PDFSheet.proof(exported,width:1194,height:834) else {throw InkError.problem("No proof")}
            let pixels=gray.crop(Box(905,48,1173,134),margin:0).pixels
            if common==nil {common=pixels}
            expect(common==pixels && pixels.contains(where:{$0<160}),face.code+" math and Chinese unchanged")
            styles.insert(Data(gray.crop(Box(28,50,500,132),margin:0).pixels))
        }
        expect(styles.count==12,"12 distinct Latin runs on exported pages")
        var hanSamples=Set<Data>(),stable:[UInt8]?
        let sentence="初速度与动量守恒"
        let hanRow=[item(sentence,36,940,y:82,h:78)]
        let cells=sentence.enumerated().map{item(String($1),42+80*$0,75,col:$0,y:216,h:75)}
        let scientific=[item("Initial velocity",40,470,y:375,h:75),item("v_{0}^{2}",663,132,math:true,y:375,h:75)]
        let hand=InkPage(rows:[hanRow,cells,scientific])
        var coverage=[(han:Int,latin:Int)](),mathPixels:[UInt8]?
        for weight in PrintWeight.allCases {
            renderer.weight=weight
            let out=try await renderer.render(hand,size:size)
            paper.invalidatePrintCache()
            paper.show(out,raw:false)
            let bytes=try paper.exportPDF()
            guard let printCheck=PDFSheet.proof(try page(bytes),width:1194,height:834) else {
                throw InkError.problem("No weight export")
            }
            func coverageOf(_ region:Box)->Int {
                printCheck.crop(region).pixels.reduce(0){$0+255-Int($1)}
            }
            let math=printCheck.crop(Box(640,350,870,480)).pixels
            if mathPixels==nil {mathPixels=math}
            expect(out.failed.isEmpty && out.items==hand.parts && mathPixels==math,
                   weight.rawValue+" text weight preserves all slots and the exact math raster")
            coverage.append((coverageOf(Box(25,60,990,305)),coverageOf(Box(15,353,545,480))))
            print("Text coverage",weight.rawValue,coverage.last!)
        }
        expect(zip(coverage,coverage.dropFirst()).allSatisfy{$1.han>$0.han && $1.latin>$0.latin},
               "both Chinese and English get visibly thicker in the real PDF at each step")
        renderer.weight = .regular
        var previewDigests=Set<Data>()
        let previewStart=ProcessInfo.processInfo.systemUptime
        for face in HanFace.all {
            let bytes=try Data(contentsOf:face.sample)
            guard let image=UIImage(data:bytes)?.cgImage,image.height==126,image.width==804,
                  bytes.count<30_000 else {throw InkError.problem("Invalid sample "+face.code)}
            previewDigests.insert(bytes)
        }
        expect(previewDigests.count==7,"seven lightweight style samples")
        print(String(format:"PICKER seven sample files loaded %.1f ms",(ProcessInfo.processInfo.systemUptime-previewStart)*1000))
        renderer.english = .standard
        for face in HanFace.all {
            renderer.selectChinese(face)
            expect(FileManager.default.fileExists(atPath:Assets.root.appendingPathComponent("Web/"+face.filename).path) &&
                   renderer.fontLabel==face.title,face.id+" Chinese preview and full font")
            let out=try await renderer.render(hand,size:size)
            let printLayer=try page(out.pdf)
            expect(out.failed.isEmpty && out.items==hand.parts && out.personalTypeface==face.previewOnly &&
                PDFSheet.canEmbed(printLayer,personal:out.personalTypeface) == !face.previewOnly,face.id+" approved export path and complete print")
            if face.previewOnly {expect(!PDFSheet.canEmbed(printLayer,personal:false),face.id+" font not in vector allowlist")}
            paper.invalidatePrintCache()
            paper.show(out,raw:false)
            let bytes=try paper.exportPDF()
            try bytes.write(to:root.appendingPathComponent("han-"+face.code+".pdf"))
            guard let proof=PDFSheet.proof(try page(bytes),width:1194,height:834) else {throw InkError.problem("No Chinese export")}
            let latin=proof.crop(Box(15,353,850,480)).pixels
            let hanPixels=Data(proof.crop(Box(25,60,990,180)).pixels)
            expect(hanPixels.contains(where:{$0<160}) && cells.allSatisfy({proof.ink(in:$0.frame)>44}),
                   face.id+" all Chinese glyphs are visible")
            hanSamples.insert(hanPixels)
            if stable==nil {stable=latin}
            if face.previewOnly {
                let drift=zip(stable!,latin).reduce(0){$0+abs(Int($1.0)-Int($1.1))}
                expect(drift<latin.count*3 && scientific.allSatisfy{proof.ink(in:$0.frame)>48},face.id+" Latin and formula retained in raster")
            } else {
                expect(stable==latin && latin.contains(where:{$0<160}),face.id+" Latin and formula untouched")
            }
        }
        expect(hanSamples.count==7,"seven distinct Chinese rendering styles")
        renderer.selectChinese(.standard)
        session.chooseChinese(HanFace.all[1])
        expect(BoardSession().renderer.chinese==HanFace.all[1],"Chinese selection is stored locally")
        session.chooseEnglish(NoteFace.all[2])
        expect(BoardSession().englishFace==NoteFace.all[2],"local preference restored on a new session")
        let flags:[UInt16]=[2,4,0x100,0x200,0x108,0x20,0xffff]
        expect(flags.allSatisfy{!InkRenderer.permitsLocalFont($0)} && InkRenderer.embeddingFlags(chinese)==0,
               "restricted metadata rejected")
        expect(InkRenderer.embeddingFlags(Data(chinese.prefix(100)))==nil,"truncated font rejected")
        let latin=try Data(contentsOf:NoteFace.standard.url(in:Assets.root))
        let detectedLatin=try InkRenderer.inspectFont(latin)
        let detectedHan=try InkRenderer.inspectFont(chinese)
        expect(detectedLatin.english && !detectedHan.english,"authorized sources are classified into distinct font lists")
        do {
            _ = try await InputReview.prepare([file],kind:.font,authorized:false)
            expect(false,"missing confirmation")
        } catch {expect(!renderer.hasPersonalFont,"missing confirmation has no effect")}
        let unknown=UIGraphicsPDFRenderer(bounds:CGRect(x:0,y:0,width:120,height:120)).pdfData {ctx in
            ctx.beginPage()
            ("Unknown" as NSString).draw(at:.zero,withAttributes:[.font:UIFont.systemFont(ofSize:15)])
        }
        expect(!PDFSheet.canEmbed(try page(unknown),personal:false),"reject an unlisted system fallback")
        // Reuse only our OFL test face as an explicit local import. A name
        // match with the built-in font must not bypass raster export.
        try await renderer.installFonts(InputReview.prepare([file],kind:.font,authorized:true))
        let personal=try await renderer.render(sample,size:size)
        expect(personal.personalTypeface && InkRenderer().hasPersonalFont,"confirmed copy persists")
        expect(!PDFSheet.canEmbed(try page(personal.pdf),personal:true),"private layer cannot embed even with identical name")
        paper.show(personal,raw:false)
        let raster=try paper.exportPDF()
        try raster.write(to:root.appendingPathComponent("personal.pdf"))
        guard let probe=PDFSheet.proof(try page(raster),width:1194,height:834) else {throw InkError.problem("No raster")}
        expect(row.allSatisfy{probe.ink(in:$0.frame)>25},"raster export retains every region")
        renderer.selectChinese(HanFace.all[2])
        let fallback=try await renderer.render(hand,size:size)
        expect(renderer.hasPersonalFont && !fallback.personalTypeface && fallback.failed.isEmpty,
               "bundled face can be selected without losing the authorized copy")
        renderer.selectChinese(nil)
        let selected=try await renderer.render(hand,size:size)
        let privatePage=try page(selected.pdf)
        expect(selected.personalTypeface && !PDFSheet.canEmbed(privatePage,personal:true),"reselect personal font remains raster-only")
        try renderer.removePersonalFont()
        expect(!renderer.hasPersonalFont && !InkRenderer().hasPersonalFont && FileManager.default.fileExists(atPath:previous.path),
               "only the approved app copy removed")
        let final=try await renderer.render(sample,size:size)
        expect(!final.personalTypeface && final.failed.isEmpty,"restored bundled fonts after removal")
        // Reload the same page without waiting for unrelated UI work.
        for index in 1...3 {
            try await renderer.installFonts(InputReview.prepare([file],kind:.font,authorized:true))
            try renderer.removePersonalFont()
            let fresh=try await renderer.render(sample,size:size)
            expect(!fresh.personalTypeface && fresh.failed.isEmpty && fresh.items==sample.parts,
                   "same-turn font reset "+String(index))
        }
        let second=URL(fileURLWithPath:ProcessInfo.processInfo.environment["BATCH_FONT"]!)
        let multi=try await InputReview.prepare([second,file,second],kind:.font,authorized:true)
        try await renderer.installFonts(multi)
        expect(renderer.myFaces.count==2 && renderer.activeFace?.title==multi.files[0].title,"select first newly added font in chosen order")
        let installed=renderer.myFaces
        try renderer.selectUserFace(installed[1])
        let different=try await renderer.render(hand,size:size)
        expect(different.personalTypeface && different.failed.isEmpty && InkRenderer().activeFace==installed[1],"multiple personal faces and selected identifier restored")
        try renderer.removePersonalFont(installed[0])
        expect(renderer.usingPersonal && renderer.activeFace==installed[1] && InkRenderer().myFaces==[installed[1]],"removing an inactive face leaves typesetting untouched")
        try renderer.removePersonalFont(installed[1])
        expect(renderer.chinese == .standard && !InkRenderer().hasPersonalFont,"removing selected face restores default")
        paper.show(nil,raw:false)
        session.cellMode = .english
        let original=ink.drawing{$0.row==5 && $0.label=="H"}
        try await write(original)
        let locked=session.page.parts
        let initial=try proof()
        expect(locked.count==1 && locked[0].kind == .text && locked[0].value=="H","handwritten H recognized as English")
        session.chooseWeight(.bold)
        try await settled()
        let heavy=try proof(),otherSession=BoardSession()
        expect(unchanged(locked) && initial.pixels != heavy.pixels && otherSession.printWeight == .bold &&
               otherSession.renderer.weight == .bold && paper.canvas.drawing==original,
               "typeset weight changes existing letters, persists, and preserves locks and source ink")
        session.chooseWeight(.regular)
        try await settled()
        let regular=try proof()
        expect(regular.pixels==initial.pixels,"regular weight restores the original page exactly")
        session.chooseEnglish(NoteFace.all[10])
        try await settled()
        let script=try proof()
        expect(unchanged(locked) && paper.canvas.drawing==original && initial.pixels != script.pixels,
               "switching fonts redraws an existing English letter without changing its identity, cell or strokes")
        session.chooseEnglish(NoteFace.all[6])
        session.chooseEnglish(NoteFace.all[7])
        session.chooseEnglish(NoteFace.all[2])
        try await settled()
        let back=try proof()
        expect(unchanged(locked) && session.englishFace==NoteFace.all[2] && initial.pixels==back.pixels,
               "latest choice wins, switching back restores the exact original PDF raster")
        session.chooseChinese(.standard)
        SciencePreferences.shared.removeObject(forKey:"hanNoteFace")
        let combo=try await InputReview.prepare([NoteFace.all[10].url(in:Assets.root),file],kind:.font,authorized:true)
        let beforeCN=session.renderer.chinese
        try await session.importFonts(combo)
        try await settled()
        let personalResult=try proof()
        guard let userEnglish=session.renderer.activeEnglishFace,let userHan=session.renderer.activeFace else {
            throw InkError.problem("Missing imported language")
        }
        expect(session.renderer.usingPersonalEnglish && session.englishLabel==userEnglish.title &&
               session.renderer.chinese==beforeCN && !session.renderer.usingPersonal && personalResult.pixels==script.pixels &&
               unchanged(locked),"importing English first displays its exact letter without disturbing Chinese or original ink")
        let firstRestart=BoardSession()
        expect(!firstRestart.renderer.usingPersonal && firstRestart.renderer.chinese==beforeCN &&
               firstRestart.renderer.usingPersonalEnglish,"first mixed import does not silently enable personal Chinese after restart")
        session.usePersonalFace(userHan)
        try await settled()
        let reloaded=BoardSession()
        expect(reloaded.renderer.usingPersonalEnglish && reloaded.renderer.usingPersonal &&
               reloaded.englishLabel==userEnglish.title && reloaded.fontLabel==userHan.title,
               "two personal languages reopen independently")
        session.chooseEnglish(session.englishFace)
        try await settled()
        let resetLatin=try proof()
        expect(!session.renderer.usingPersonalEnglish && session.renderer.usingPersonal &&
               !BoardSession().renderer.usingPersonalEnglish && resetLatin.pixels==initial.pixels && unchanged(locked),
               "choosing the previous built-in English style clears only personal English")
        expect(session.recentPersonalEnglish==userEnglish && BoardSession().recentPersonalEnglish==userEnglish,
               "last selected personal English remains available in Recent after returning to a built-in")
        session.usePersonalFace(userEnglish)
        try await settled()
        session.removePersonalFont(userHan)
        try await settled()
        expect(session.renderer.usingPersonalEnglish && !session.renderer.usingPersonal &&
               BoardSession().renderer.usingPersonalEnglish,"removing the selected Chinese face keeps personal English")
        session.removePersonalFont(userEnglish)
        try await settled()
        expect(session.recentPersonalEnglish==nil && BoardSession().recentPersonalEnglish==nil,
               "removed personal font disappears from Recent")
        expect(!session.renderer.usingAnyPersonal && BoardSession().renderer.myFaces.isEmpty &&
               session.englishLabel==NoteFace.all[2].title && unchanged(locked) && paper.canvas.drawing==original,
               "removing both personal fonts leaves exact handwritten input and returns to built-ins")
    }
    func sizesAndLimits() async throws {
        for kind in InkWidth.allCases {
            session.select(kind == .pen ? .writing:kind == .marker ? .marker:.eraser)
            let widths=kind.widths
            expect(Set(widths).count==5 && widths.sorted()==widths,kind.title+" has five distinct widths")
            for width in widths {
                paper.chooseWidth(width,for:kind)
                if kind == .eraser {
                    let tool=paper.canvas.tool as? PKEraserTool
                    expect(tool?.eraserType == .fixedWidthBitmap && abs((tool?.width ?? 0)-width)<1e-8,
                           "native fixed width eraser \(width)")
                } else {
                    let tool=paper.canvas.tool as? PKInkingTool
                    expect(tool?.inkType == (kind == .pen ? .pen:.marker) && abs((tool?.width ?? 0)-width)<1e-8,
                           "native \(kind.rawValue) \(width)")
                }
            }
        }
        paper.chooseWidth(24,for:.eraser)
        paper.chooseWidth(13,for:.marker)
        paper.chooseWidth(3.2,for:.pen)
        let fresh=BoardSession()
        expect(fresh.paper.width(.pen)==3.2 && fresh.paper.width(.marker)==13 && fresh.paper.width(.eraser)==24,
               "three independent last-used sizes survive reopen")
        session.select(.writing)
        session.cellMode = .english
        let address=CellAddress(row:1,col:1)
        let source=ink.groups
        func moved(_ g:Int,_ x:CGFloat,_ color:UIColor = .black)->PKStroke {
            var value=source[g].strokes[0]
            value.transform=CGAffineTransform(translationX:x,y:0)
            value.ink=PKInk(.pen,color:color)
            return value
        }
        for turn in 0...2 {
            if turn>0 {paper.addPage();try await settled()}
            let single=turn==1
            try paper.insertBand(FormulaBand(start:address,kind:single ? .integralSign:.integral))
            paper.configureGrid(visible:turn != 1)
            let sign=moved(0,turn==2 ? 9:4)
            let lower=moved(1,turn==2 ? -11:0,.blue)
            let upper=moved(2,turn==2 ? -12:0,.red)
            let first=turn==0 ? lower:upper
            let second=turn==0 ? upper:lower
            try await write(PKDrawing(strokes:[sign]))
            let base=session.page.parts
            report("sign alone \(turn)")
            expect(base.count==1 && base.first?.latex == #"\int"# && base.first?.cell?.slot == .base,
                   "sign-only layout after pen lift \(turn)")
            let anchor=CGPoint(x:sign.renderBounds.midX,y:sign.renderBounds.midY)
            expect(paper.probePenOverlay(at:anchor),"pen on a source stays visible over the stable printed sign")
            let corner=CGPoint(x:(52+34)/paper.size.width,y:(52+12)/paper.size.height)
            paper.onFingerTap?(corner)
            expect(session.quickEdit==nil,"empty limit never selects the sign for correction")
            paper.zoom(by:2)
            paper.canvasViewDidBeginUsingTool(paper.canvas)
            paper.canvas.drawing=PKDrawing(strokes:[sign,first])
            paper.canvasViewDrawingDidChange(paper.canvas)
            if turn==2 {
                expect(paper.probeOverlayStrokes==1,"only the newly overlapping limit is redrawn inside the pen mask")
            }
            paper.canvasViewDidEndUsingTool(paper.canvas)
            try await settled()
            let pair=session.page.parts
            report("sign and first bound \(turn)")
            expect(unchanged(base) && pair.count==2 &&
                   pair.contains(where:{$0.value==(turn==0 ? "0":"1") && $0.cell?.slot==(turn==0 ? .lower:.upper)}),
                   "one late \(turn==0 ? "lower":"upper") bound preserves the sign \(turn)")
            try await write(PKDrawing(strokes:[sign,first,second]))
            let complete=session.page.parts
            report("both bounds \(turn)")
            expect(unchanged(pair) && complete.count==3 && complete.contains{$0.value=="0" && $0.cell?.slot == .lower} &&
                   complete.contains{$0.value=="1" && $0.cell?.slot == .upper},"three independent slots \(turn)")
            let bindings=LockedInk.load(pageID:paper.pageID).current
            expect(bindings.count==3 && bindings.allSatisfy{$0.paths.count==1} &&
                   Set(bindings.flatMap(\.paths)).count==3,"no shared ownership between the sign and its bounds")
            expect(complete.contains{$0.inkColor=="#FF0000" && $0.cell?.slot == .upper} &&
                   complete.contains{$0.inkColor=="#0000FF" && $0.cell?.slot == .lower},
                   "new limits keep their own colors")
            let printLayer=try proof()
            expect(paper.probeOverlayStrokes==0 && complete.allSatisfy{printLayer.ink(in:session.visualFrame($0))>5},
                   "no duplicated input strokes and all three printed slots are visible")
            session.select(.eraser)
            try await write(PKDrawing(strokes:[sign,lower]))
            expect(session.page.parts.count==2 && unchanged(complete.filter{$0.cell?.slot != .upper}),
                   "erasing just the upper bound keeps the lower and sign")
            paper.undo();try await settled()
            session.select(.writing)
            expect(unchanged(complete),"undo restores the original three identities")
            if !single {
                let full=[sign,first,second]+source[3...6].flatMap(\.strokes)
                try await write(PKDrawing(strokes:full))
                report("equation \(turn)")
                expect(unchanged(complete) && text(1)=="$"+expected[1]!+"$",
                       "continuing with x squared and dx preserves all existing slots")
            }
            paper.save()
            let final=session.page.parts
            let again=BoardSession()
            again.connect()
            try await settled(again)
            expect(unchanged(final,in:again.page.parts),"restored limits retain exact value, position and identity")
        }
        // Finishing all three strokes before the first debounce must give
        // the same slots as three separate waits, including overlaps.
        for local in [false,true] {
            paper.addPage();try await settled()
            if local {paper.configureGrid(enabled:false)}
            try paper.insertBand(FormulaBand(start:address,kind:.integralSign))
            let sign=moved(0,9),lower=moved(1,-11,.blue),upper=moved(2,-12,.red)
            try await write(PKDrawing(strokes:[sign,upper,lower]))
            report("one rapid sequence, local \(local)")
            let final=session.page.parts
            expect(text(1)==#"$\int_{0}^{1}$"# && final.count==3,"rapid sign and overlapping limits, local \(local)")
            expect(final.contains{$0.inkColor=="#FF0000" && $0.cell?.slot == .upper} &&
                   final.contains{$0.inkColor=="#0000FF" && $0.cell?.slot == .lower},
                   "rapid limit colors and owners")
            try await write(PKDrawing(strokes:[upper,lower]))
            expect(unchanged(final.filter{$0.cell?.slot.isScript==true}) && session.page.parts.count==2 &&
                   session.page.parts.allSatisfy{$0.cell?.slot.isScript==true},
                   "both overlapping limits survive deletion of their sign")
            paper.undo();try await settled()
            expect(unchanged(final),"undo restores sign with both limits")
        }
    }
    func continuedLimits() async throws {
        let target=CellAddress(row:1,col:1)
        for turn in 0...2 {
            if turn>0 {paper.addPage();try await settled()}
            paper.configureGrid(enabled:turn != 2)
            let band=FormulaBand(start:target,kind:.integral)
            try paper.insertBand(band)
            try await settled()
            var one=ink.groups[2].strokes[0]
            one.transform=CGAffineTransform(translationX:-6,y:0)
            let original=ink.groups[4].strokes[0]
            let path=PKStrokePath(controlPoints:Array(original.path),creationDate:Date(timeIntervalSinceReferenceDate:77007))
            var two=PKStroke(ink:original.ink,path:path,randomSeed:99915)
            two.transform=CGAffineTransform(a:0.65,b:0,c:0,d:1,tx:97-145*0.65,ty:0)
            let kept=ink.groups[0].strokes+ink.groups[1].strokes+ink.groups[3...6].flatMap(\.strokes)
            let prefix=kept+[one]
            if turn>0 {try await write(PKDrawing(strokes:prefix))}
            let prior=session.page.parts
            try await write(PKDrawing(strokes:prefix+[two]))
            let bound=CellMark(at:target,slot:.upper)
            func upper(_ page:InkPage)->Fragment? {page.parts.first(where:{$0.cell==bound})}
            let complete=session.page.parts
            let result=session.page.plain(bands:[band])
            print("LIMIT",turn,result,session.page.outsideGrid ?? 0)
            expect(result == #"$\int_{0}^{12}x^{2}\mathrm{d}x$"# && !session.page.incompleteTranscription,
                   "one or two lifts display and copy the exact integral bound \(turn)")
            if turn==0 {continue}
            expect(unchanged(prior.filter{$0.cell != bound}) && upper(session.page)?.id==prior.first(where:{$0.cell==bound})?.id,
                   "adding the second digit retains the first digit identity and all neighbours")
            paper.save()
            let again=BoardSession()
            again.connect()
            try await settled(again)
            expect(upper(again.page)?.latex=="12" && unchanged(complete,in:again.page.parts),"both digits survive reopening")
            session.select(.eraser)
            try await write(PKDrawing(strokes:prefix))
            expect(upper(session.page)?.latex=="1" && unchanged(prior),"only the second digit is erased")
            paper.undo();try await settled()
            expect(upper(session.page)?.latex=="12" && unchanged(complete),"undo restores both digits exactly")
            try await write(PKDrawing(strokes:kept+[two]))
            expect(upper(session.page)?.latex=="2" && unchanged(prior.filter{$0.cell != bound}),"only the first digit is erased")
            paper.undo();try await settled()
            expect(upper(session.page)?.latex=="12" && unchanged(complete),"undo restores both digits after deleting the first")
            session.select(.writing)
            let both=try proof()
            expect(complete.allSatisfy{both.ink(in:session.visualFrame($0))>2},
                   "composed limit is painted together with the integral and its lower bound")
            if var bound=upper(session.page) {
                bound.latex="15";bound.note=""
                session.correct(bound);try await settled()
                expect(upper(session.page)?.latex=="15","manual correction applies to the complete multi-digit upper bound")
                let manual=BoardSession();manual.connect();try await settled(manual)
                expect(upper(manual.page)?.latex=="15","manual correction of a composite bound persists on reopen")
            }
            if var base=session.page.parts.first(where:{$0.cell?.at.col==2 && $0.cell?.slot == .base}) {
                base.latex = #"\unrenderableink"#
                base.note=""
                session.correct(base);try await settled()
                expect(session.page.incompleteTranscription,"invalid LaTeX produces a warning before copying")
            }
        }
    }
    func run()async throws {
        session.delay=0.45
        session.cellMode=flags.contains("--physics") ? .physics:.auto
        session.connect()
        expect(!paper.usesGrid && paper.bands.isEmpty,"new pages start in freehand mode")
        paper.configureGrid(enabled:true)
        expect(paper.gridStep==52 && paper.size==ink.size && !paper.hasInk && paper.usesGrid,
               "fresh empty 52-point paper")
        if flags.contains("--independent") {
            try await independentSwitches()
            print("Independent checks",checks,"failures",failures.count)
            if !failures.isEmpty {throw InkError.problem(failures.joined(separator:" | "))}
            return
        }
        if flags.contains("--continued-limits") || flags.contains("--bounds") {
            if flags.contains("--bounds") {try await sizesAndLimits()}
            if paper.hasInk {paper.addPage();try await settled()}
            try await continuedLimits()
            print("Bounds and tool checks",checks,"failures",failures.count)
            if !failures.isEmpty {throw InkError.problem(failures.joined(separator:" | "))}
            return
        }
        if flags.contains("--practice") {
            try await PracticeSheet.test(in:root,session:session)
            return
        }
        if flags.contains("--fractions") || flags.contains("--equations") {
            if flags.contains("--equations") {try await fullEquations()} else {try await handwrittenFractions()}
            print("Fraction board checks",checks,"failures",failures.count)
            if !failures.isEmpty {throw InkError.problem(failures.joined(separator:" | "))}
            return
        }
        if flags.contains("--local") {
            try await localPage()
            print("Local page checks",checks,"failures",failures.count)
            if !failures.isEmpty {throw InkError.problem(failures.joined(separator:" | "))}
            return
        }
        if flags.contains("--writing") || flags.contains("--typography") {
            if flags.contains("--typography") {try await typography()} else {try await writing()}
            print("Writing checks",checks,"failures",failures.count)
            if !failures.isEmpty {throw InkError.problem(failures.joined(separator:" | "))}
            return
        }
        if flags.contains("--fonts") {
            try await fontCheck()
            print("Font checks",checks,"failures",failures.count)
            if !failures.isEmpty {throw InkError.problem(failures.joined(separator:" | "))}
            return
        }
        if flags.contains("--ink-check") || flags.contains("--switches") {
            if flags.contains("--ink-check") {
                let file=root.appendingPathComponent("InkCheck.json")
                for _ in 0..<900 {
                    if FileManager.default.fileExists(atPath:file.path) {break}
                    try await Task.sleep(nanoseconds:50_000_000)
                }
                let report=try JSONSerialization.jsonObject(with:Data(contentsOf:file)) as? [String:Any]
                expect(report?["integralGrid"] as? Bool == true,"on-device integral check in English mode")
                expect(report?["success"] as? Bool == true,"all launch checks")
                if report?["success"] as? Bool != true {print("Synthetic checks",report ?? [:])}
            }
            if flags.contains("--switches") {try await switches()}
            print("Switch checks",checks,"failures",failures.count)
            if !failures.isEmpty {throw InkError.problem(failures.joined(separator:" | "))}
            return
        }
        if flags.contains("--scan"){try ink.scan()}
        for band in bands {try paper.insertBand(band)}
        try await settled()
        expect(paper.bands==bands,"all local layouts persisted in order")
        let grid=CellGrid(size:paper.size,step:paper.gridStep,bands:paper.bands)
        let emptyPDF=try proof(),emptyInk=try paper.snapshot()
        expect(session.page.empty && emptyPDF.inkBox()==nil && emptyInk.inkBox()==nil,
               "blank layouts make no expressions or printed labels")
        if flags.contains("--lasso") {try await lasso();return}
        let first=ink.drawing{["∫","v","H","U"].contains($0.label)}
        try await write(first)
        report("four base symbols")
        let placed=session.page.parts
        expect(placed.count==4 && placed.allSatisfy{$0.cell?.slot == .base},
               "no generated limits, d, x, arrow, reactants or products")
        let full=ink.drawing()
        try await write(full)
        report("complete")
        expect(unchanged(placed),"adding limits, powers and left indices preserves the first pen lifts")
        expect(paper.canvas.drawing==full,"recognition never rewrites source strokes")
        try verifyComplete(grid)
        let original=session.page.parts
        if #available(iOS 27.0,macCatalyst 27.0,*) {try await verifyErasing(original,grid:grid)}
        else {print("SKIP bitmap eraser unavailable on this host")}
        try await verifyPersistence(original)
        print("Science checks",checks,"failures",failures.count)
        if !failures.isEmpty {throw InkError.problem(failures.joined(separator:" | "))}
    }
}

@main struct ScienceBoardProbe {
    @MainActor static func main() async {
        do {
            guard let folder=ProcessInfo.processInfo.environment["SCIENCE_PROBE_FOLDER"],
                  try Assets.userFolder().path.hasPrefix(folder+"/") else {throw InkError.problem("Storage isolation failed")}
            let check=ScienceCheck(folder:URL(fileURLWithPath:folder,isDirectory:true))
            try await check.run()
            exit(0)
        } catch {
            print("FAILED",error.localizedDescription)
            exit(1)
        }
    }
}
#endif

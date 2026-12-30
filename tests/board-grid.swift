import SwiftUI
import UIKit
import PencilKit

/// The test harness substitutes this process-local dictionary in scratch copies
/// of the sources. Neither the real app nor another test run sees these settings.
final class ProbePreferences {
    static let shared=ProbePreferences()
    var values:[String:Any]=["checkedBuild":"grid-test"]
    func set(_ v:Any,forKey key:String) {values[key]=v}
    func register(defaults:[String:Any]) {values.merge(defaults){a,_ in a}}
    func double(forKey key:String)->Double {values[key] as? Double ?? 0}
    func string(forKey key:String)->String? {values[key] as? String}
    func bool(forKey key:String)->Bool {values[key] as? Bool ?? false}
}

/// Inspect the exported PDF itself, independently of the app's view hierarchy.
private struct GridProof {
    let width:Int
    let height:Int
    let rgba:Data
    let stride:Int
    init(_ pdf:Data,_ size:CGSize)throws {
        guard let provider=CGDataProvider(data:pdf as CFData),
              let document=CGPDFDocument(provider),document.numberOfPages==1,
              let page=document.page(at:1),page.getBoxRect(.mediaBox).size==size,
              let raster=PDFSheet.raster(page,size:size),
              let pixels=raster.dataProvider?.data else {throw InkError.problem("Invalid single-page export")}
        rgba=pixels as Data;stride=raster.bytesPerRow
        width=raster.width;height=raster.height
    }
    func count(_ rect:CGRect,_ test:(Int,Int,Int)->Bool)->Int {
        let box=rect.integral.intersection(CGRect(x:0,y:0,width:width,height:height))
        guard !box.isEmpty else {return 0}
        return rgba.withUnsafeBytes { (raw:UnsafeRawBufferPointer)->Int in
            var result=0
            for y in Int(box.minY)..<Int(box.maxY) {
                for x in Int(box.minX)..<Int(box.maxX) {
                    let k=y*stride+x*4
                    if test(Int(raw[k]),Int(raw[k+1]),Int(raw[k+2])) {result+=1}
                }
            }
            return result
        }
    }
    func ink(_ rect:CGRect)->Int { count(rect){r,g,b in min(r,g,b)<150} }
    func yellow(_ rect:CGRect)->Int { count(rect){r,g,b in r>195 && g>165 && r>b+28 && g>b+16} }
}

@main struct BoardGridProbe {
    @MainActor static func main() async {
        do {try await run();print("Grid probe finished");exit(0)}
        catch {print("FAIL",error.localizedDescription);exit(1)}
    }
    @MainActor static func run() async throws {
        guard let folder=ProcessInfo.processInfo.environment["GRID_PROBE_FOLDER"],
              try Assets.userFolder().path.hasPrefix(folder+"/") else {throw InkError.problem("Storage isolation failed")}
        let model=BoardSession(), fixture=PenFixture.gridSample(scriptWidth:CommandLine.arguments.contains("--regular") ? 2.5:1.95)
        let paper=model.paper, canvas=paper.canvas
        model.cellMode = .physics
        model.delay=0.45
        model.connect()
        let scale=CGAffineTransform(scaleX:paper.size.width,y:paper.size.height)
        var checks=0
        func verify(_ valid:Bool,_ label:String)throws {
            guard valid else {throw InkError.problem(label+" · "+(model.errorMessage ?? model.status))}
            checks+=1
            print("PASS",label)
            fflush(stdout)
        }
        func wait(_ session:BoardSession) async throws {
            for _ in 0..<400 {
                if !session.pending {break}
                try await Task.sleep(nanoseconds:50_000_000)
            }
            guard !session.pending,session.errorMessage==nil else {throw InkError.problem(session.errorMessage ?? "Timed out")}
        }
        func write(_ value:PKDrawing) async throws {
            paper.canvasViewDidBeginUsingTool(canvas)
            canvas.drawing=value
            paper.canvasViewDrawingDidChange(canvas)
            paper.canvasViewDidEndUsingTool(canvas)
            try await wait(model)
        }
        func report(_ label:String) {
            print(label,model.status,model.page.rows.map{InkPage.transcription($0)})
            for f in model.page.parts {
                print("Glyph",f.cell?.at.row ?? -1,f.cell?.at.col ?? -1,f.cell?.slot.rawValue ?? "-",
                      f.kind.rawValue,f.value,f.frame.applying(scale),f.inkColor ?? "-",f.note)
            }
            fflush(stdout)
        }
        if CommandLine.arguments.contains("--scan") {
            let grid=CellGrid(size:paper.size,step:paper.gridStep)
            let math=try FormulaReader(Assets.root), words=try LineReader(Assets.root)
            do {
                var image=UIImage()
                UITraitCollection(userInterfaceStyle:.light).performAsCurrent {
                    image=fixture.image(from:CGRect(origin:.zero,size:paper.size),scale:2304/paper.size.width)
                }
                let page=try Gray(image:image.cgImage!)
                let scan=grid.scan(page,fixed:[])
                for tile in scan.tiles {
                    for sample in grid.samples(tile,on:page,mode:.physics) {
                        let b=sample.box
                        let piece=page.crop(b,margin:max(3,b.height/9))
                        let m=try math.read(piece),o=try words.read(piece)
                        let answer=GridReader.choose(piece,ocr:o,math:m,mode:.physics,script:sample.slot.isScript)
                        print("scan",tile.at.row,tile.at.col,sample.slot.rawValue,b.width,b.height,m.value,m.score,o.value,o.score,answer?.value ?? "?")
                    }
                }
            }
            fflush(stdout)
        }
        paper.configureGrid(enabled:true)
        try verify(paper.usesGrid && paper.gridStep==52 && !paper.hasInk,"empty isolated 52 point grid")
        let grid=CellGrid(size:paper.size,step:52)
        let site=CellAddress(row:2,col:2)
        let slots:[CellSlot]=[.base,.lower,.upper]
        let values=["v","0","2"]
        let expected=values+["x","2","F","=","m","a",#"\omega"#,"+",#"\Delta"#,#"\theta"#,"+"]
        func pageProof()throws->GridProof {try GridProof(paper.exportPDF(),paper.size)}
        func saveProof(_ name:String)throws {
            guard CommandLine.arguments.contains("--proof") else {return}
            let raw=model.raw
            defer {model.raw=raw}
            let root=URL(fileURLWithPath:folder,isDirectory:true)
            for mode in ["raw","clean"] {
                model.raw=mode=="raw"
                try paper.exportPDF().write(to:root.appendingPathComponent(name+"-"+mode+".pdf"),options:.atomic)
            }
        }
        func unchanged(_ reference:[Fragment],in parts:[Fragment])->Bool {
            reference.allSatisfy { old in
                parts.contains { new in
                    old.id==new.id && old.cell==new.cell && old.value==new.value &&
                    old.frame==new.frame && old.originalFrame==new.originalFrame && old.inkColor==new.inkColor
                }
            }
        }
        var first=[Fragment]()
        for n in 1...3 {
            try await write(PKDrawing(strokes:Array(fixture.strokes.prefix(n))))
            report("pen lift \(n)")
            let parts=model.page.parts
            try verify(parts.map(\.value)==Array(values.prefix(n)) && unchanged(first,in:parts),"pen lift \(n) preserves earlier glyphs")
            try verify(parts.enumerated().allSatisfy { i,v in
                v.cell==CellMark(at:site,slot:slots[i]) && v.frame==grid.frame(site,slot:slots[i])
            },"pen lift \(n) occupies only designated slots")
            first=parts
        }
        try verify(InkPage.transcription(first)=="$v_{0}^{2}$","combined script transcription")
        let original=try paper.snapshot()
        let originalProof=try pageProof()
        try verify(canvas.layer.mask != nil && first.allSatisfy{originalProof.ink($0.frame.applying(scale))>=8},"rendered slots physically present in PDF")
        for f in first {
            paper.onFingerTap?(CGPoint(x:f.frame.midX,y:f.frame.midY))
            try verify(model.quickEdit?.id==f.id,"tap selects \(f.cell!.slot.rawValue) independently")
            model.quickEdit=nil
        }
        model.raw=true
        let rawProof=try pageProof()
        try verify(canvas.layer.mask==nil && rawProof.rgba != originalProof.rgba && original.pixels == (try paper.snapshot()).pixels,"raw view reveals original drawing without changing snapshot")
        model.raw=false
        try await write(fixture)
        report("complete")
        let complete=model.page.parts
        try verify(complete.map(\.value)==expected && unchanged(first,in:complete),"all 14 physics glyphs including Greek and x squared")
        try verify((model.page.outsideGrid ?? 0)==0 && canvas.drawing==fixture,"no skipped cells or changes to source")
        let proof=try pageProof()
        try saveProof("symbols")
        try verify(complete.allSatisfy{proof.ink($0.frame.applying(scale))>=8},"all 14 glyphs present in their own exported frames")
        try verify(proof.ink(CGRect(x:360,y:0,width:700,height:800))==0,"no grid or content painted in blank area")
        let page1=paper.pageID
        paper.addPage()
        try verify(paper.pageID != page1 && model.page.empty && !paper.hasInk,"blank second page")
        let page2=paper.pageID
        let choices=[InkSwatch.writing[1],InkSwatch.writing[2],InkSwatch.writing[3]]
        var colored=[PKStroke]()
        for (i,tone) in choices.enumerated() {
            model.select(.writing);paper.choose(tone)
            guard let tool=canvas.tool as? PKInkingTool else {throw InkError.problem("No writing tool")}
            try verify(paper.tone==tone && tool.inkType == .pen,"selected pen \(tone.name)")
            let stroke=fixture.strokes[i]
            colored.append(PKStroke(ink:PKInk(.pen,color:tool.color),path:stroke.path,randomSeed:stroke.randomSeed))
            try await write(PKDrawing(strokes:colored))
        }
        let painted=model.page.parts
        report("colors")
        if CommandLine.arguments.contains("--scan") || painted.map(\.value) != values {
            let math=try FormulaReader(Assets.root), words=try LineReader(Assets.root)
            let colorSource=try paper.snapshot()
            for cell in painted {
                let g=try Gray.decode(cell.source)
                let m=try math.read(g),t=try words.read(g)
                let same=LockedInk.pixelBox(cell.originalFrame,in:colorSource)
                let old=original.crop(same),new=colorSource.crop(same)
                let delta=zip(old.pixels,new.pixels).filter{$0.0 != $0.1}.count
                print("color",cell.inkColor ?? "?",g.width,g.height,"min",g.pixels.min() ?? 0,"delta",delta,m.value,m.score,t.value,t.score)
            }
        }
        try verify(painted.map(\.value)==values && painted.compactMap(\.inkColor)==choices.map(\.id),"independent blue, green and red glyph colors")
        let source=try paper.snapshot()
        try verify(source.width==original.width && source.height==original.height && source.pixels==original.pixels,
                   "colored and black source shapes are pixel-identical for OCR")
        let colorPDF=try pageProof()
        let frames=painted.map{$0.frame.applying(scale)}
        let blue=colorPDF.count(frames[0]){r,g,b in b>r+50 && b>g+25}
        let green=colorPDF.count(frames[1]){r,g,b in g>r+35 && b>r+25}
        let red=colorPDF.count(frames[2]){r,g,b in r>g+50 && r>b+35}
        print("Export colored pixel counts",blue,green,red)
        try verify(min(blue,green,red)>8,"PDF preserves actual glyph colors")
        model.select(.marker);paper.choose(InkSwatch.markers[0])
        guard let tool=canvas.tool as? PKInkingTool,tool.inkType == .marker else {throw InkError.problem("No marker tool")}
        let markerPoints=(0...80).map { i in
            PKStrokePoint(location:CGPoint(x:92+2*i,y:130),timeOffset:Double(i)/120,
                size:CGSize(width:20,height:20),opacity:1,force:1,azimuth:0,altitude:.pi/2)
        }
        let path=PKStrokePath(controlPoints:markerPoints,creationDate:Date(timeIntervalSinceReferenceDate:1500))
        let marker=PKStroke(ink:PKInk(.marker,color:tool.color),path:path,randomSeed:123)
        let marked=PKDrawing(strokes:colored+[marker])
        try await write(marked)
        let markedProof=try pageProof()
        try saveProof("colors")
        let clear=CGRect(x:178,y:123,width:55,height:14)
        let yellow=markedProof.yellow(clear),behind=markedProof.yellow(frames[0].insetBy(dx:4,dy:10))
        print("Export yellow pixel counts",yellow,behind)
        try verify(!model.pending && unchanged(painted,in:model.page.parts) && model.page.parts.count==3,"marker never enters recognition")
        try verify(paper.handwriting.strokes.count==3 && source.pixels == (try paper.snapshot()).pixels,"marker excluded from OCR snapshot")
        try verify(yellow>100 && behind>20 && colorPDF.yellow(clear)==0,"marker present behind glyph and in blank space in PDF")
        paper.undo();try await wait(model)
        try verify(unchanged(painted,in:model.page.parts) && (try pageProof()).yellow(clear)==0,"undo removes only the highlight")
        paper.redo();try await wait(model)
        try verify(unchanged(painted,in:model.page.parts) && (try pageProof()).yellow(clear)>100,"redo restores highlight")
        // Keep the scripts in place even if the main letter is replaced later,
        // including after the user switches the language of surrounding notes.
        let indices=Array(painted.dropFirst()),onlyScripts=Array(colored.dropFirst())+[marker]
        try await write(PKDrawing(strokes:onlyScripts))
        try verify(unchanged(indices,in:model.page.parts) && model.page.parts.count==2,
                   "erasing the base keeps each of the two scripts fixed")
        model.cellMode = .chinese
        try await wait(model)
        let newBase=fixture.strokes[3...4].map { s -> PKStroke in
            var letter=s
            letter.transform=CGAffineTransform(translationX:-52,y:0)
            return letter
        }
        try await write(PKDrawing(strokes:onlyScripts+newBase))
        let replacement=model.page.parts
        report("Replacement")
        try verify(unchanged(indices,in:replacement) && replacement.count==3 &&
                   replacement.first?.cell==painted.first?.cell && replacement.first?.frame==painted.first?.frame &&
                   replacement.first?.kind == .formula && replacement.first?.value.lowercased()=="x",
                   "a replacement base fits the original slot without displacing scripts")
        paper.undo();try await wait(model)
        paper.undo();try await wait(model)
        model.cellMode = .physics
        try await wait(model)
        try verify(unchanged(painted,in:model.page.parts) && model.page.parts.count==3,
                   "undo replacement and erasure restores all three colored glyphs")
        if #available(iOS 27.0,macCatalyst 27.0,*) {
            model.select(.eraser)
            func cut(_ drawing:PKDrawing,x:Int,y:Int,length:Int,width:CGFloat)->PKDrawing {
                let points=(0...length).map { n in
                    PKStrokePoint(location:CGPoint(x:x,y:y+n),timeOffset:Double(n)/120,
                        size:CGSize(width:width,height:width),opacity:1,force:1,azimuth:0,altitude:.pi/2)
                }
                let eraser=PKStrokePath(controlPoints:points,creationDate:Date(timeIntervalSinceReferenceDate:2000))
                return drawing.erasingPath(eraser)
            }
            let partial=cut(marked,x:114,y:123,length:7,width:6)
            try verify(partial != marked,"PencilKit pixel eraser changed the drawing")
            paper.canvasViewDidBeginUsingTool(canvas)
            canvas.drawing=partial
            paper.canvasViewDrawingDidChange(canvas)
            try verify(unchanged(painted,in:model.page.parts) && canvas.layer.mask != nil,"no flicker while erasing")
            paper.canvasViewDidEndUsingTool(canvas)
            try await wait(model)
            let partialSource=try paper.snapshot()
            try saveProof("partial")
            try verify(source.pixels != partialSource.pixels && unchanged(painted,in:model.page.parts),"partial erasure changes source but keeps all glyphs")
            let trimmed=cut(partial,x:146,y:104,length:21,width:16)
            try await write(trimmed)
            let kept=Array(painted.prefix(2))
            try verify(unchanged(kept,in:model.page.parts) && model.page.parts.count==2,"full erasure of superscript preserves base and subscript")
            let removedProof=try pageProof()
            try saveProof("removed")
            try verify(removedProof.ink(frames[2])==0 && removedProof.ink(frames[1])>8 && removedProof.ink(frames[0])>8,"PDF removes superscript only")
            paper.undo();try await wait(model)
            try verify(unchanged(painted,in:model.page.parts) && (try pageProof()).ink(frames[2])>8,"undo restores exact exponent and frame")
            paper.redo();try await wait(model)
            try verify(unchanged(kept,in:model.page.parts) && model.page.parts.count==2,"redo erases exponent again")
            paper.undo();try await wait(model)
            try await write(PKDrawing(strokes:[marker]))
            try verify(model.page.empty && paper.hasInk && paper.handwriting.strokes.isEmpty && (try paper.snapshot()).inkBox()==nil,"marker alone leaves no recognized or source text")
            let markerOnly=try pageProof()
            try saveProof("marker")
            try verify(markerOnly.yellow(clear)>100 && markerOnly.count(frames[2]){r,g,b in r>g+50 && r>b+35}==0,"no ghost text over marker-only PDF")
            paper.undo();try await wait(model)
            try verify(unchanged(painted,in:model.page.parts),"undo full writing removal restores all identities")
            model.select(.writing)
        } else {print("SKIP PencilKit bitmap eraser requires macCatalyst 27")}
        paper.save()
        paper.go(0);try await wait(model)
        try verify(paper.pageID==page1 && unchanged(complete,in:model.page.parts),"page switch restores first worksheet and all identities")
        paper.go(1);try await wait(model)
        try verify(paper.pageID==page2 && unchanged(painted,in:model.page.parts) && (try pageProof()).yellow(clear)>100,"return preserves partial erasure, marker and colors")
        paper.save()
        let fresh=BoardSession()
        fresh.connect();try await wait(fresh)
        try verify(fresh.paper.pageID==page2 && unchanged(painted,in:fresh.page.parts) && fresh.paper.canvas.drawing.strokes.contains{$0.ink.inkType == .marker},"cold session restores writing and marker")
        fresh.interrupt()
        paper.addPage()
        model.cellMode = .chinese
        try await write(PKDrawing(strokes:Array(fixture.strokes.suffix(2))))
        report("Chinese")
        let han=model.page.parts
        try verify(han.count==1 && han[0].kind == .text && han[0].value=="十" && han[0].cell?.slot == .whole,"Chinese cross stays 十")
        model.cellMode = .greek
        try await wait(model)
        let greek=[13,16,17,18,19,20].map{fixture.strokes[$0]}
        try await write(PKDrawing(strokes:greek))
        report("Greek")
        try verify(model.page.parts.map(\.value)==[#"\omega"#,#"\Delta"#,#"\theta"#,"十"] && unchanged(han,in:model.page.parts),"Greek additions keep existing Chinese cell")
        try await write(PKDrawing())
        try verify(model.page.empty && !paper.hasInk && canvas.layer.mask==nil && (try pageProof()).ink(CGRect(origin:.zero,size:paper.size))==0,"blank page after removing every stroke")
        paper.undo();try await wait(model)
        try verify(model.page.parts.map(\.value)==[#"\omega"#,#"\Delta"#,#"\theta"#,"十"] && unchanged(han,in:model.page.parts),"undo restores mixed-script page")

        // One-pass automatic mode must also see both indices without a prior lock.
        paper.addPage()
        model.cellMode = .auto
        try await write(fixture)
        report("Automatic")
        let auto=model.page.parts
        try verify(auto.count==expected.count && Array(auto.dropLast()).map(\.value)==Array(expected.dropLast()) &&
                   ["+","十"].contains(auto.last?.value ?? ""),
                   "complete worksheet in automatic mode")
        try verify(auto.prefix(3).map(\.cell)==first.map(\.cell) && auto.prefix(3).map(\.frame)==first.map(\.frame),
                   "one-pass and incremental script positions match exactly")
        var changed=auto[1]
        changed.latex="1";changed.note=""
        model.correct(changed)
        try await wait(model)
        let corrected=model.page.parts
        try verify(corrected[1].value=="1" && corrected[1].frame==auto[1].frame &&
                   unchanged(auto.filter{$0.id != changed.id},in:corrected),
                   "single-slot correction leaves adjacent cells unchanged")
        let selected=paper.index
        paper.addPage()
        model.cellMode = .physics
        var down=[PKStroke]()
        for s in fixture.strokes[6...12] {
            var moved=s
            let offset=(floor(s.renderBounds.midX/52)-2)*52
            moved.transform=CGAffineTransform(translationX:-offset,y:offset)
            down.append(moved)
        }
        try await write(PKDrawing(strokes:down))
        report("Vertical")
        let vertical=model.page.parts
        let positions=(4...7).map{CellAddress(row:$0,col:2)}
        try verify(vertical.map(\.value)==["F","=","m","a"] && vertical.compactMap{$0.cell?.at}==positions,
                   "vertical F=ma keeps all four rows in the same column")
        let column=try pageProof()
        try saveProof("vertical")
        try verify(vertical.allSatisfy{column.ink($0.frame.applying(scale))>8} &&
                   column.ink(CGRect(x:160,y:190,width:180,height:245))==0,
                   "vertical PDF output stays vertical without horizontal spill")
        paper.go(selected)
        try await wait(model)
        try verify(unchanged(corrected,in:model.page.parts) && model.page.parts.count==corrected.count,
                   "slot correction survives page change and mode switch")
        print("Checks passed",checks)
    }
}

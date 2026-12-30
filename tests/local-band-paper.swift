// The runner appends these checks to its disposable copy of Paper.swift.
private final class LocalDefaults {
    static let shared=LocalDefaults()
    func set(_ value:Any,forKey key:String) {}
    func string(forKey key:String)->String? {nil}
    func double(forKey key:String)->Double {0}
}
@main private struct LocalBandProbe {
    @MainActor static func main() {
        do {
            guard let home=ProcessInfo.processInfo.environment["LOCAL_BAND_HOME"],
                  try Assets.userFolder().path==home+"/PhysicsInk" else {throw InkError.problem("Unverified isolation")}
            try Paper.testLocalBands(root:URL(fileURLWithPath:home,isDirectory:true))
            print("PASS local template regression")
            exit(0)
        } catch {print("FAIL",error.localizedDescription);exit(1)}
    }
}
extension Paper {
    fileprivate static func testLocalBands(root:URL)throws {
        func check(_ value:Bool,_ message:String)throws {
            guard value else {throw InkError.problem(message)}
            print("PASS",message)
            fflush(stdout)
        }
        func denied(_ action:()throws->Void)throws->Bool {
            do {try action();return false} catch {return true}
        }
        func point(_ row:Int,_ col:Int)->CGPoint {CGPoint(x:col*52+26,y:row*52+26)}
        let base=try Assets.userFolder()
        let p=Paper(testFolder:base)
        let canvas=p.canvas
        func draw(_ strokes:[PKStroke]) {
            p.canvasViewDidBeginUsingTool(canvas)
            canvas.drawing=PKDrawing(strokes:strokes)
            p.canvasViewDrawingDidChange(canvas)
            p.canvasViewDidEndUsingTool(canvas)
        }
        func move(_ indices:[Int],_ dx:CGFloat,_ dy:CGFloat) {
            var changed=p.drawing.strokes
            for i in indices {
                changed[i].transform=changed[i].transform.concatenating(.init(translationX:dx,y:dy))
            }
            draw(changed)
        }
        func visibleInk()throws->Gray {
            let data=try p.exportPDF()
            guard let reader=CGDataProvider(data:data as CFData),let document=CGPDFDocument(reader),
                  let page=document.page(at:1),let cg=PDFSheet.raster(page,size:p.size) else {throw InkError.problem("PDF")}
            return try Gray(image:cg)
        }
        let fixture=PenFixture.gridSample().strokes
        let free=fixture[13]
        p.configureGrid(enabled:false)
        p.showsScriptGuides=true
        p.ruling = .english
        draw([free])
        let raw=p.drawing
        let snapshot=try p.snapshot()
        let zone=CGRect(x:104,y:104,width:156,height:52)
        let band=FormulaBand(start:.init(row:2,col:2),kind:.math,count:3)
        let guides=p.scroll.guides
        try check(!p.usesGrid && p.hasInk && guides.isHidden,"pre-existing unruled page")
        let output=CGRect(x:425,y:116,width:36,height:23)
        let sample=UIGraphicsPDFRenderer(bounds:p.rect).pdfData { context in
            context.beginPage()
            context.cgContext.setFillColor(UIColor.black.cgColor)
            context.cgContext.fill(output)
        }
        let scale=CGAffineTransform(scaleX:1/p.size.width,y:1/p.size.height)
        let label=Fragment(kind:.text,text:"t",latex:"",note:"",source:Data(),frame:output.applying(scale),
                           inkFrame:free.renderBounds.applying(scale))
        p.show(RenderResult(pdf:sample,items:[label],failed:[]),raw:false)
        let printed=try visibleInk()
        let mask=canvas.layer.mask
        p.beginPlacement(.add(band))
        try check(p.placement != nil && !canvas.isUserInteractionEnabled && guides.isHidden,
                  "choosing a start point does not rule the rest of the paper")
        try check(try denied{try p.place(at:point(6,2))} && p.bands.isEmpty && canvas.drawing==raw,
                  "cannot replace existing free ink")
        try check(try denied{try p.place(at:point(2,8))} && p.bands.isEmpty && canvas.drawing==raw,
                  "cannot cover a typeset correction away from its source")
        try check(try denied{try p.place(at:point(2,21))} && p.bands.isEmpty,"cannot overrun the right margin")
        try p.place(at:point(2,2))
        try check(p.hasLocalBands && !p.usesGrid && p.bands==[band] && !guides.isHidden &&
                  canvas.isUserInteractionEnabled && p.placement==nil,"only the tapped strip is active")
        try check(try p.snapshot().pixels==snapshot.pixels && visibleInk().pixels==printed.pixels &&
                  canvas.layer.mask===mask && canvas.drawing==raw,"local guides do not change masks, PDF or source pixels")
        let format=UIGraphicsImageRendererFormat()
        format.scale=1;format.opaque=true
        let image=UIGraphicsImageRenderer(size:p.size,format:format).image{context in
            context.cgContext.setFillColor(UIColor.white.cgColor);context.cgContext.fill(p.rect)
            guides.layer.render(in:context.cgContext)
        }
        guard let raster=image.cgImage,let actual=try Gray(image:raster).inkBox(below:254) else {
            throw InkError.problem("Missing guide details")
        }
        try check(zone.insetBy(dx:-1,dy:-1).contains(actual.rect) && actual.width>=154 && actual.height>=50,
                  "raster shows no script marks, ruling or faint grid beyond local bounds")
        try check(try denied{try p.insertBand(band)},"overlapping guide rejected")
        p.undo()
        try check(!p.usesGrid && !p.hasLocalBands && p.drawing==raw && guides.isHidden,"undo removes only the local guide")
        p.redo()
        let previous=p.recognitionGrid.rect(band.start)
        p.configureGrid(step:80,visible:false,enabled:true)
        try check(p.gridStep==80 && !p.usesGrid && !p.gridVisible && guides.isHidden &&
                  p.recognitionGrid.rect(band.start)==previous && p.recognitionGrid.pitch(at:band.start)==52 &&
                  p.recognitionGrid.role(band.start) == .math,"changing future pitch and hiding preserves existing local geometry")
        p.undo()
        try check(p.gridStep==52 && !p.usesGrid && !p.gridVisible && guides.isHidden &&
                  p.recognitionGrid.role(band.start) == .math,"undo restores pitch independently of guide visibility")
        p.beginPlacement(.remove)
        try check(guides.isHidden,"hidden local strips stay hidden during placement")
        try p.place(at:point(2,3))
        try check(!p.hasLocalBands && !p.usesGrid && p.drawing==raw,"remove by tapping any empty column")
        p.undo()
        try check(p.hasLocalBands && !p.gridVisible,"undo retains the display preference")
        p.configureGrid(visible:true)
        var shiftedLabel=label
        shiftedLabel.frame=CGRect(x:106,y:15,width:36,height:23).applying(scale)
        p.show(RenderResult(pdf:sample,items:[shiftedLabel],failed:[]),raw:true)
        p.lasso=true
        move([0],0,104)
        try check(p.drawing==raw && p.bands==[band],"moving corrected text protects a template even when the source clears it")
        p.lasso=false
        p.show(nil,raw:false)
        draw([free]+Array(fixture.prefix(6)))
        p.beginPlacement(.remove)
        try check(try denied{try p.place(at:point(2,4))} && p.bands==[band],"empty tail cannot remove a partially written strip")
        p.cancelPlacement()
        var offsets=[CGPoint]()
        p.onMove={_,delta in offsets.append(delta)}
        p.lasso=true
        let before=p.drawing
        move([0],11.25,8.5)
        try check(offsets.last==CGPoint(x:11.25,y:8.5) && p.bands==[band] &&
                  abs(p.drawing.strokes[0].transform.tx-11.25)<0.001,"free handwriting moves without grid snapping")
        p.undo()
        try check(p.drawing==before && offsets.last==CGPoint(x:-11.25,y:-8.5),"free movement undoes exactly")
        move([0],0,-208)
        try check(canvas.drawing==before && p.drawing==before,"cannot drag free writing onto a reserved grid")
        move([1],105,52)
        try check(p.drawing==before && p.bands==[band],"partial selection cannot split the template")
        move(Array(0...6),115,51)
        try check(p.drawing==before && p.bands==[band],"mixed lasso cannot snap unrelated free strokes")
        let local=Array(1...6)
        move(local,0,208)
        try check(p.drawing==before && p.bands==[band],"moving a whole template protects free writing")
        move(local,-180,0)
        try check(p.drawing==before && p.bands==[band],"local lasso refuses off-page movement")
        let reserved=FormulaBand(start:.init(row:2,col:8),kind:.limit)
        try p.insertBand(reserved)
        move(local,4*52,0)
        try check(p.drawing==before && p.bands==[band,reserved],"a blank column of the translated template cannot cover another guide")
        p.undo()
        var pasted=before.strokes
        var extra=fixture[6]
        extra.transform = .init(translationX:0,y:-104)
        pasted.append(extra)
        draw(pasted)
        try check(p.drawing==before && p.bands==[band],"pasting ink over an existing strip is rejected")
        move(local,94,59)
        let shifted=p.drawing
        let moved=band.at(CellAddress(row:3,col:4))
        try check(p.bands==[moved] && p.hasLocalBands && !p.usesGrid && offsets.last==CGPoint(x:104,y:52) &&
                  shifted.strokes[0].transform==free.transform,"only the complete formula moves in whole cell increments")
        p.undo()
        try check(p.drawing==before && p.bands==[band] && offsets.last==CGPoint(x:-104,y:-52),"undo restores template and selection")
        p.redo()
        try check(p.drawing==shifted && p.bands==[moved],"redo restores exact local geometry")
        p.lasso=false
        p.configureGrid(visible:false)
        let id=p.pageID
        p.addPage()
        try check(!p.usesGrid && !p.hasInk && p.bands.isEmpty && p.gridVisible,
                  "new paper inherits only global settings, never a hidden local strip")
        p.go(0)
        try check(p.bands==[moved] && p.pageID==id && !p.gridVisible && !p.usesGrid && p.handwriting.strokes.count==7,
                  "switching pages restores hidden local geometry and all ordinary strokes")
        let title=CGRect(x:5,y:21,width:35,height:6)
        let pdf=UIGraphicsPDFRenderer(bounds:CGRect(x:0,y:0,width:270,height:414)).pdfData {context in
            context.beginPage()
            context.cgContext.setFillColor(UIColor.black.cgColor)
            context.cgContext.fill(title)
        }
        let file=root.appendingPathComponent("question.pdf")
        try pdf.write(to:file)
        try p.importPDF(file)
        try check(p.isPDF && !p.usesGrid && !p.hasInk && p.size.height>p.size.width,"portrait PDF starts unruled")
        draw([free])
        let pdfPixels=try visibleInk()
        p.sketching=true
        p.toggleIntegral()
        try p.place(at:point(2,2))
        try check(try !p.usesGrid && p.hasLocalBands && p.integralEnabled && visibleInk().pixels==pdfPixels.pixels,
                  "existing PDF note accepts one local integral without printing any cues")
        func sketch(_ stroke:PKStroke)->PKStroke {
            var s=stroke
            s.ink=PKInk(.monoline,color:.red)
            return s
        }
        draw([free,sketch(fixture[6])])
        for n in 0...2 {draw(p.drawing.strokes+[sketch(fixture[n])])}
        try check(p.handwriting.strokes.count==4 && p.sketches.strokes.count==1 &&
                  p.drawing.strokes.map{$0.ink.inkType}==[.pen,.monoline,.pen,.pen,.pen],
                  "sketch mode promotes just the sign and both limit strokes in the explicit integral cell")
        p.toggleIntegral()
        try check(!p.integralEnabled && p.bands.first?.isRetainedSign==true && p.hasLocalBands &&
                  guides.isHidden && !p.usesGrid,"closing the quick integral retains its role until fully erased")
        p.undo()
        try check(p.integralEnabled && !guides.isHidden,"undo re-enables only the integral cue")
        p.redo()
        let originalPDF=p.index
        p.eraser=true
        draw(Array(p.drawing.strokes.prefix(2)))
        try check(p.bands.isEmpty && !p.usesGrid && p.hasInk,"erasing the sign leaves neighboring free ink alone")
        p.undo();p.eraser=false
        try check(p.bands.first?.isRetainedSign==true && p.handwriting.strokes.count==4,"undo restores a closed integral")
        p.save()
        let cold=Paper(testFolder:base)
        try check(cold.index==originalPDF && cold.isPDF && !cold.usesGrid && cold.bands==p.bands &&
                  cold.sketches.strokes.count==1 && cold.handwriting.strokes.count==4,"PDF, sketch and retained roles survive cold launch")
        let backup=root.appendingPathComponent("local.physicsink")
        try p.backup(to:backup)
        let destination=root.appendingPathComponent("restored",isDirectory:true)
        try FileManager.default.createDirectory(at:destination,withIntermediateDirectories:false)
        let receiver=Paper(testFolder:destination)
        let n=try receiver.restore(from:backup)
        receiver.go(1)
        try check(n==p.count && receiver.bands==[moved] && !receiver.gridVisible && !receiver.usesGrid &&
                  receiver.handwriting.strokes.count==7 && receiver.pageID != id,"editable backup restores a fresh copy of the ordinary page")
        receiver.go(originalPDF+1)
        try check(receiver.isPDF && receiver.bands==p.bands && !receiver.usesGrid && !receiver.integralEnabled &&
                  receiver.handwriting.strokes.count==4 && receiver.sketches.strokes.count==1,
                  "editable backup restores the annotated PDF and its retained integral")
    }
}

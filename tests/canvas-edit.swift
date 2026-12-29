// Appended to the disposable Paper.swift only by tests/canvas-edit.zsh.
final class EditPreferences {
    static let shared=EditPreferences()
    var values:[String:Any]=["checkedBuild":"edit"]
    func set(_ value:Any,forKey key:String) {values[key]=value}
    func register(defaults:[String:Any]) {values.merge(defaults){a,_ in a}}
    func double(forKey key:String)->Double {values[key] as? Double ?? 0}
    func string(forKey key:String)->String? {values[key] as? String}
    func bool(forKey key:String)->Bool {values[key] as? Bool ?? false}
}

@main struct EditProbe {
    @MainActor static func main() async {
        do {
            guard let folder=ProcessInfo.processInfo.environment["EDIT_PROBE_ROOT"],
                  try Assets.userFolder().path==folder+"/PhysicsInk" else {throw InkError.problem("Not isolated")}
            let board=BoardSession()
            board.cellMode = .physics
            board.connect()
            try await board.paper.checkEdits(board)
            print("Canvas edits verified")
            exit(0)
        } catch {print("FAIL",error.localizedDescription);exit(1)}
    }
}
extension Paper {
    fileprivate func checkEdits(_ board:BoardSession) async throws {
        func check(_ value:Bool,_ name:String)throws {
            guard value else {throw InkError.problem(name)}
            print("PASS",name)
            fflush(stdout)
        }
        func wait() async throws {
            if board.pending {await board.testWait()}
            guard !board.pending,board.errorMessage==nil else {throw InkError.problem(board.errorMessage ?? "job pending")}
        }
        func write(_ strokes:[PKStroke])async throws {
            canvasViewDidBeginUsingTool(canvas)
            canvas.drawing=PKDrawing(strokes:strokes)
            canvasViewDrawingDidChange(canvas)
            canvasViewDidEndUsingTool(canvas)
            try await wait()
        }
        func sourceCheck(_ name:String)throws {
            let actual=try snapshot()
            guard let full=inkImage(scale:2304/max(size.width,size.height),
                                    drawing:blackDrawing(handwriting.strokes)).cgImage else {throw InkError.problem("no source")}
            let original=try Gray(blackInk:full)
            guard actual.width==original.width,actual.height==original.height else {throw InkError.problem("size mismatch")}
            var maxError=0,changed=0
            for i in original.pixels.indices where original.pixels[i] != actual.pixels[i] {
                changed+=1
                maxError=max(maxError,abs(Int(original.pixels[i])-Int(actual.pixels[i])))
            }
            print("Patch alpha",changed,maxError)
            try check(maxError<=1 && actual.inkBox()==original.inkBox(),name)
        }
        func matchesDisplay()throws->Bool {
            guard let overlay else {return false}
            let format=UIGraphicsImageRendererFormat()
            format.scale=2
            let screen=UIGraphicsImageRenderer(size:size,format:format).image {context in
                scroll.typeset.layer.render(in:context.cgContext)
            }
            guard let a=screen.cgImage,let b=image(overlay,box:.mediaBox).cgImage else {return false}
            let printed=try Gray(image:a,maxSide:3000)
            let expected=try Gray(image:b,maxSide:3000)
            var differences=0
            for i in printed.pixels.indices where abs(Int(printed.pixels[i])-Int(expected.pixels[i]))>5 {differences+=1}
            print("Different display pixels over tolerance",differences)
            return differences<10
        }
        func red(_ cg:CGImage,_ box:CGRect)->Int {
            guard let data=cg.dataProvider?.data,let p=CFDataGetBytePtr(data) else {return 0}
            var count=0
            for y in Int(box.minY)..<Int(box.maxY) {for x in Int(box.minX)..<Int(box.maxX) {
                let k=y*cg.bytesPerRow+x*4
                if Int(p[k])>Int(p[k+1])+80 && Int(p[k])>Int(p[k+2])+80 {count+=1}
            }}
            return count
        }
        func exportImage()throws->CGImage {
            let payload=try exportPDF()
            guard let provider=CGDataProvider(data:payload as CFData),let document=CGPDFDocument(provider),
                  let page=document.page(at:1),let image=PDFSheet.raster(page,size:size) else {throw InkError.problem("PDF")}
            return image
        }
        let fixture=PenFixture.gridSample().strokes
        let site=CellAddress(row:2,col:2)
        let first=Array(fixture.prefix(3))
        try await write(first)
        let slots=board.page.parts
        try check(slots.map(\.value)==["v","0","2"] && cellViews.count==1,"three independent glyphs share one on-screen cell")
        try sourceCheck("one-cell sample agrees with a full PencilKit snapshot")
        let tile=cellViews[site]
        try await write(fixture)
        try check(cellViews[site]===tile && cellViews.count>8,"untouched cell was reused")
        try check(try matchesDisplay(),"all printed cells match the vector PDF")
        try sourceCheck("multiline sample matches page coordinates")
        let old=cellViews
        var edit=board.page.parts[1]
        edit.latex="1"
        board.correct(edit)
        try await wait()
        try check(cellViews[site] !== old[site] && old.allSatisfy{$0.key==site || $0.value===cellViews[$0.key]},
                  "correction only redraws the changed cell")
        try check(try matchesDisplay(),"corrected script matches the PDF")
        let refreshed=cellViews
        invalidatePrintCache()
        edit.latex="0";board.correct(edit);try await wait()
        try check(refreshed.allSatisfy{$0.value !== cellViews[$0.key]},"typeface change invalidates every old glyph")
        let anchored=board.page.parts
        func unchanged(_ items:[Fragment])->Bool {items.allSatisfy{board.page.parts.contains($0)}}
        for idx in [2,1,0] {
            board.select(.eraser)
            var reduced=fixture
            reduced.remove(at:idx)
            try await write(reduced)
            try check(board.page.parts.count==anchored.count-1 && unchanged(anchored.filter{$0.id != anchored[idx].id}),
                      "erasing slot \(idx) leaves every other glyph locked")
            try sourceCheck("erase \(idx) does not leave old OCR pixels")
            undo();try await wait()
            try check(board.page.parts==anchored,"undo restores exact identities and slots")
            redo();try await wait()
            try check(board.page.parts.count==anchored.count-1,"redo removes only the same slot")
            undo();try await wait()
        }
        if #available(iOS 27.0,macCatalyst 27.0,*) {
            func cut(_ x:Int,_ width:CGFloat)->PKDrawing {
                let points=(0...23).map { n in
                    PKStrokePoint(location:CGPoint(x:x,y:104+n),timeOffset:Double(n)/120,
                                  size:CGSize(width:width,height:width),opacity:1,force:1,azimuth:0,altitude:.pi/2)
                }
                return PKDrawing(strokes:fixture).erasingPath(PKStrokePath(controlPoints:points,creationDate:Date()))
            }
            canvasViewDidBeginUsingTool(canvas)
            canvas.drawing=cut(148,6)
            canvasViewDrawingDidChange(canvas)
            canvas.drawing=cut(146,16)
            canvasViewDrawingDidChange(canvas)
            canvasViewDidEndUsingTool(canvas)
            try await wait()
            try check(board.page.parts.count==anchored.count-1 && unchanged(anchored.filter{$0.id != anchored[2].id}),
                      "pixel eraser leaves base and subscript intact")
            undo();try await wait()
            try check(canvas.drawing.strokes.count==fixture.count && board.page.parts==anchored,
                      "one sweep with multiple masks undoes in one step")
        }
        board.select(.writing)
        let full=cellViews.count
        scroll.frame=CGRect(x:0,y:0,width:760,height:600)
        scroll.setNeedsLayout();scroll.layoutIfNeeded()
        scroll.setZoomScale(4,animated:false)
        scroll.contentOffset=CGPoint(x:200,y:280)
        try check(cellViews.count>0 && cellViews.count<full,"zoom discards distant tiles")
        scroll.contentOffset=CGPoint(x:200,y:1550)
        try check(cellViews[site]==nil && cellViews[CellAddress(row:9,col:2)] != nil,"pan restores only the visible row")
        scroll.fit();scroll.layoutIfNeeded()
        try check(cellViews.count==full && (try matchesDisplay()),"fit restores all cells")
        let locked=board.page.parts
        let pixels=try snapshot()
        sketching=true
        choose(InkSwatch.writing[3])
        try check((canvas.tool as? PKInkingTool)?.inkType == .monoline,"sketch tool selected")
        func sketch(_ s:PKStroke)->PKStroke {
            // This is a separate user stroke, even when tracing the same
            // shape. Do not create duplicate IDs in a serialized PKDrawing.
            let p=PKStrokePath(controlPoints:Array(s.path),creationDate:s.path.creationDate.addingTimeInterval(500))
            return PKStroke(ink:PKInk(.monoline,color:InkSwatch.writing[3].color),path:p,randomSeed:120+s.randomSeed)
        }
        let line=sketch(fixture[0])
        try await write(fixture+[line])
        try check(unchanged(locked) && (try snapshot()).pixels==pixels.pixels && handwriting.strokes.count==fixture.count,
                  "red sketch inside locked text is excluded from recognition")
        let sample=CGRect(x:106,y:115,width:31,height:30)
        try check(!scroll.sketch.isHidden && scroll.sketch.layer.mask != nil && scroll.sketchImage.image != nil &&
                  red(try exportImage(),sample)>20,"masked sketch is restored in front of the print layer and exported")
        undo();try await wait()
        try check(red(try exportImage(),sample)==0 && unchanged(locked),"undo sketch preserves text")
        redo();try await wait()
        try check(red(try exportImage(),sample)>20,"redo sketch restores its color")
        let previous=index
        addPage()
        try check(cellViews.isEmpty && snapshotCache==nil && scroll.sketchImage.image==nil,"no images or snapshot carried to the next page")
        go(previous);try await wait()
        print("Reload",canvas.drawing.strokes.count,sketches.strokes.count,handwriting.strokes.count,try red(exportImage(),sample))
        try check(canvas.drawing.strokes.last?.ink.inkType == .monoline && red(try exportImage(),sample)>20,
                  "reload preserves a masked sketch")
        let yellow=PKStroke(ink:PKInk(.marker,color:.yellow),path:fixture[0].path,randomSeed:371)
        let oldInk=PKDrawing(strokes:[fixture[2],yellow]).dataRepresentation()
        try check(try Self.decodeDrawing(oldInk).strokes.map{$0.ink.inkType} == [.pen,.marker],
                  "legacy handwriting and marker keep their native types")
        try await write(canvas.drawing.strokes+[yellow])
        try check(scroll.markerImage.image != nil && scroll.sketchImage.image != nil && unchanged(locked),
                  "marker and sketch both remain visible through a glyph mask")
        // Catalyst's temporaryDirectory may ignore TMPDIR. Use the test host's
        // verified disposable home, never a global or user document folder.
        let archive=try Assets.userFolder().deletingLastPathComponent().appendingPathComponent("roundtrip.physicsink")
        try backup(to:archive)
        let base=count
        let imported=try restore(from:archive)
        go(base+previous);try await wait()
        try check(imported==base && handwriting.strokes.count==fixture.count && highlights.strokes.count==1 &&
                  sketches.strokes.count==1 && red(try exportImage(),sample)>20,
                  "editable backup round-trip preserves handwriting, sketch and marker")
        addPage()
        try await write([line])
        try check(board.page.empty && handwriting.strokes.isEmpty && scroll.sketchImage.image==nil &&
                  (try snapshot()).inkBox()==nil,"sketch alone stays raw without a second raster")
        toggleIntegral()
        try place(at:CGPoint(x:128,y:128))
        let upper=sketch(fixture[2])
        try await write([line,upper])
        try check(canvas.drawing.strokes.map{$0.ink.inkType} == [.monoline,.pen] && handwriting.strokes.count==1,
                  "activated integral promotes only its new upper-limit stroke")
        let far=sketch(fixture[6])
        try await write(canvas.drawing.strokes+[far])
        try check(canvas.drawing.strokes.last?.ink.inkType == .monoline && handwriting.strokes.count==1,
                  "an outside stroke stays raw with integral active")
        undo();try await wait();undo();try await wait()
        try check(canvas.drawing.strokes.count==1 && handwriting.strokes.isEmpty,"undo does not promote the old drawing")
        redo();try await wait();redo();try await wait()
        try check(canvas.drawing.strokes.map{$0.ink.inkType} == [.monoline,.pen,.monoline],"redo maintains both tool types")
        var locks=LockedInk()
        let map=StrokeMap(drawing:PKDrawing(strokes:first),size:size)
        locks.accept(slots,strokes:map)
        var moved=slots[2]
        moved.cell=CellMark(at:site,slot:.lower)
        moved.frame=slots[1].frame
        locks.accept([moved],strokes:map)
        try check(locks.current.first{$0.fragment.id==moved.id}?.fragment==moved,"same-ID slot edits update stored geometry")
        addPage()
        sketching=false
        scroll.frame=CGRect(x:0,y:0,width:620,height:800)
        scroll.setNeedsLayout();scroll.layoutIfNeeded()
        try await write(first)
        try check(size.width<size.height,"isolated portrait paper")
        try sourceCheck("portrait slot matches full PencilKit raster")
        releaseSnapshot()
        try check(snapshotCache==nil,"snapshot released on memory warning")
    }
}

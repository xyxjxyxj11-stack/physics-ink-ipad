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
            board.paper.configureGrid(enabled:true)
            board.cellMode = .physics
            board.connect()
            try board.paper.checkOwnership()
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
            let brush=(0...44).map { n in
                PKStrokePoint(location:CGPoint(x:121,y:107+n),timeOffset:Double(n)/120,
                              size:CGSize(width:4,height:4),opacity:1,force:1,azimuth:0,altitude:.pi/2)
            }
            let split=canvas.drawing.erasingPath(PKStrokePath(controlPoints:brush,creationDate:Date()))
            try await write(split.strokes)
            try check(split.strokes.count==fixture.count+1 && board.page.parts==anchored,
                      "a real bitmap split preserves the original glyph and its indexes")
            var proposal=split.strokes
            proposal[0].transform=proposal[0].transform.concatenating(.init(translationX:156,y:0))
            board.select(.lasso)
            try await write(proposal)
            try check(canvas.drawing.strokes[0].transform==proposal[0].transform && board.page.parts==anchored,
                      "moving just one piece never creates a second printed character")
            undo();try await wait()
            try check(canvas.drawing.strokes[0].transform==split.strokes[0].transform && board.page.parts==anchored,
                      "undo restores both masked pieces without changing the original lock")
            undo();try await wait()
            try check(canvas.drawing.strokes.count==fixture.count && board.page.parts==anchored,
                      "a second undo restores the original uncut stroke")
        }
        board.select(.writing)
        let full=cellViews.count
        scroll.frame=CGRect(x:0,y:0,width:760,height:600)
        scroll.setNeedsLayout();scroll.layoutIfNeeded()
        scroll.setZoomScale(4,animated:false)
        scroll.contentOffset=CGPoint(x:200,y:280)
        try check(cellViews.count>0 && cellViews.count<full,"zoom discards distant tiles")
        let beforeTools=canvas.drawing
        for kind in InkWidth.allCases {
            board.select(kind == .eraser ? .eraser:kind == .marker ? .marker:.writing)
            let previous=width(kind)
            var applied=[CGFloat]()
            for w in kind.widths {
                chooseWidth(w,for:kind)
                if let eraser=canvas.tool as? PKEraserTool {applied.append(eraser.width)}
                if let ink=canvas.tool as? PKInkingTool {applied.append(ink.width)}
            }
            chooseWidth(previous,for:kind)
            // PencilKit can round-trip e.g. 1.6 as 1.6000000000000003.
            let exact=applied.elementsEqual(kind.widths,by:{abs($0-$1)<1e-8})
            try check(exact && Set(applied).count==5 && canvas.drawing==beforeTools &&
                      board.page.parts==anchored && abs(scroll.zoomScale-4)<0.001,
                      "all five \(kind.rawValue) widths use paper points at 4x without changing existing ink")
        }
        board.select(.writing)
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

// Isolated stroke-map checks. Use an artificial drawing and a disposable
// metadata file in the same verified sandbox as the end-to-end probe.
extension Paper {
    fileprivate func checkOwnership() throws {
        var failed=[String]()
        func verify(_ value: Bool,_ name: String) {
            print(value ? "PASS":"FAIL",name)
            if !value {failed.append(name)}
        }
        let sample=PenFixture.gridSample().strokes
        let original=sample[0]
        let page=PKDrawing(strokes:[original])
        let at=CellAddress(row:2,col:2)
        let normal=CGAffineTransform(scaleX:1/size.width,y:1/size.height)
        let ink=original.renderBounds.applying(normal)
        let glyph=Fragment(kind:.formula,text:"",latex:"v",note:"",source:Data(),
                           frame:recognitionGrid.frame(at,slot:.base),
                           cell:CellMark(at:at,slot:.base),inkFrame:ink)
        func pixels(_ drawing:PKDrawing)throws->Gray {
            guard let cg=inkImage(scale:1,drawing:drawing).cgImage else {throw InkError.problem("No ink")}
            return try Gray(blackInk:cg)
        }
        let known=StrokeMap(drawing:page,size:size)
        func copy(_ s:PKStroke,delay:Double,offset:CGFloat=0)->PKStroke {
            let path=PKStrokePath(controlPoints:Array(s.path),
                creationDate:s.path.creationDate.addingTimeInterval(delay))
            return PKStroke(ink:PKInk(.pen,color:.red),path:path,
                            transform:.init(translationX:offset,y:0),randomSeed:s.randomSeed)
        }
        // On free paper, newly written strokes inside an existing print
        // mask must never gain ownership of the old ink underneath.
        let fresh=copy(original,delay:30)
        let pair=StrokeMap(drawing:PKDrawing(strokes:[original,fresh]),size:size)
        var left=glyph
        left.cell=nil
        var right=left
        right.id=UUID()
        var free=LockedInk()
        free.accept([left],strokes:known)
        free.accept([right],strokes:pair)
        verify(free.current.last?.paths==[InkSource(fresh)],"overlapping free ink keeps independent owners")
        _=free.remaining(try pixels(page),strokes:known)
        verify(free.current.map(\.fragment)==[left],"erasing overlapping free ink removes its own lock")
        var letters=[Fragment](),marks=[PKStroke]()
        for i in 0..<200 {
            let a=CellAddress(row:i/20,col:i%20)
            var stroke=copy(original,delay:Double(50+i))
            stroke.transform = .init(translationX:CGFloat(a.col-at.col)*gridStep,
                                     y:CGFloat(a.row-at.row)*gridStep)
            var item=glyph
            item.id=UUID()
            item.cell=CellMark(at:a,slot:.base)
            item.frame=recognitionGrid.frame(a,slot:.base)
            item.inkFrame=stroke.renderBounds.applying(normal)
            if i==0 {item.latex="P"}
            marks.append(stroke)
            letters.append(item)
        }
        let dense=PKDrawing(strokes:marks)
        let denseMap=StrokeMap(drawing:dense,size:size)
        var history=LockedInk()
        history.accept(letters,strokes:denseMap)
        history.clear()
        _=history.remaining(try pixels(dense),strokes:denseMap)
        verify(history.current.map(\.fragment)==letters,"one undo restores all 200 IDs and the first corrected glyph")
        if #available(iOS 27.0,macCatalyst 27.0,*) {
            let brush=(0...44).map {n in
                PKStrokePoint(location:CGPoint(x:121,y:107+n),timeOffset:Double(n)/120,
                              size:CGSize(width:4,height:4),opacity:1,force:1,azimuth:0,altitude:.pi/2)
            }
            let cut=page.erasingPath(PKStrokePath(controlPoints:brush,creationDate:Date()))
            let pieces=cut.strokes
            guard pieces.count==2 else {throw InkError.problem("Probe did not split the stroke")}
            var detached=pieces[0]
            let delta=CGPoint(x:156,y:0)
            detached.transform=detached.transform.concatenating(.init(translationX:delta.x,y:0))
            let moved=PKDrawing(strokes:[detached,pieces[1]])
            var fixed=LockedInk()
            fixed.accept([glyph],strokes:known)
            fixed.move([detached],by:delta,grid:recognitionGrid,drawing:moved)
            let after=fixed.remaining(try pixels(moved),strokes:StrokeMap(drawing:moved,size:size))
            verify(fixed.current.map(\.fragment)==[glyph] && after.inkBox(below:195)==nil,
                   "lassoing half of a split path does not feed a duplicate to OCR")
            fixed.move([pieces[0]],by:.init(x:-delta.x,y:0),grid:recognitionGrid,drawing:cut)
            let undone=fixed.remaining(try pixels(cut),strokes:StrokeMap(drawing:cut,size:size))
            verify(fixed.current.map(\.fragment)==[glyph] && undone.inkBox(below:195)==nil,
                   "undo reunites a split path with the stationary glyph")
            // Old systems stored only millisecond creation time and seed.
            let url=try Assets.userFolder().appendingPathComponent("legacy-ownership.json")
            defer {try? FileManager.default.removeItem(at:url)}
            let payload=try JSONEncoder().encode([InkBinding(fragment:glyph,paths:[InkSource(original)])])
            let json=try JSONSerialization.jsonObject(with:payload) as! [[String:Any]]
            var item=json[0]
            var keys=item["paths"] as! [[String:Any]]
            keys[0].removeValue(forKey:"uuid")
            item["paths"]=keys
            let old=try JSONSerialization.data(withJSONObject:[item])
            try old.write(to:url)
            func oldLocks(_ drawing:PKDrawing)throws->LockedInk {
                var value=LockedInk(file:url)
                _=value.remaining(try pixels(drawing),strokes:StrokeMap(drawing:drawing,size:size))
                return value
            }
            let revived=try oldLocks(try PKDrawing(data:cut.dataRepresentation()))
            verify(revived.current.map(\.fragment)==[glyph] && revived.ownedPaths==[InkSource(original)],
                   "an unambiguous legacy lock follows both fragments after reload")
            verify(try Data(contentsOf:url)==old,"read-only reconciliation leaves legacy metadata untouched")
            let ambiguous=PKDrawing(strokes:[original,copy(original,delay:0)])
            verify(try oldLocks(ambiguous).current.isEmpty,"identical timestamp and seed with distinct paths is ambiguous")
            verify(try oldLocks(PKDrawing(strokes:[copy(original,delay:0,offset:156)])).current.isEmpty,
                   "an unrelated far-away path cannot revive a legacy lock")
            verify(try oldLocks(PKDrawing(strokes:[fresh])).current.isEmpty,
                   "a later rewrite in the same place cannot revive a legacy lock")
            try payload.write(to:url)
            verify(try oldLocks(PKDrawing(strokes:[copy(original,delay:0)])).current.isEmpty,
                   "two modern path IDs never match by timestamp and seed alone")
        }
        guard failed.isEmpty else {throw InkError.problem(failed.joined(separator:", "))}
    }
}

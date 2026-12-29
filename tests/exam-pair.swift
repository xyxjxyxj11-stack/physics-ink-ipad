// Called only by the --pair test runner. All inputs are created by
// tools/exam_pair.py. Never touches the real application container.
extension Paper {
    static func makeExercisePair(in root:URL) async throws {
        let sources = ["01-杨氏模量.pdf","02-圆周运动.pdf"].map {root.appendingPathComponent($0)}
        let papers=try await InputReview.prepare(sources,kind:.pdf)
        let ids=["NOTE-01","NOTE-06"]
        let guides:[[FormulaBand]]=[
            [.init(start:.init(row:4,col:4),kind:.compoundFraction,count:2)],
            [.init(start:.init(row:4,col:4),kind:.stackedFraction),
             .init(start:.init(row:7,col:4),kind:.stackedFraction,count:2)]
        ]
        func fresh(_ name:String)throws->Paper {
            let local=root.appendingPathComponent(name,isDirectory:true)
            try FileManager.default.createDirectory(at:local,withIntermediateDirectories:false)
            return Paper(testFolder:local)
        }
        func check(_ ok:Bool,_ message:String)throws {
            guard ok else {throw InkError.problem(message)}
            print("PASS",message)
        }
        let book=try fresh("exercises")
        try check(try book.appendExams(papers)==2 && book.exams.count==2,"two classroom PDFs imported in a single batch")
        let expected=CGSize(width:1194,height:834)
        let box=CGRect(x:672,y:209,width:438,height:207)
        for i in ids.indices {
            book.go(1+i)
            try check(book.index==1+i && book.size==expected && !book.usesGrid && book.gridStep==52,
                      "source \(i+1) fits the 52 pt guide origins")
            for guide in guides[i] {try book.insertBand(guide)}
            guard let entry=InsertLibrary.lookup[ids[i]] else {throw PlacedFormula.unavailable}
            try book.prepareFormula(entry)
            try book.place(at:CGPoint(x:box.midX,y:box.midY))
            guard var stamp=book.formulas.first else {throw PlacedFormula.unavailable}
            stamp.tone=InsertLibrary.tones[1]
            try book.saveFormula(stamp)
            try check(box.contains(stamp.frame) && book.gridVisible && book.bands==guides[i],
                      "two separate writing and formula areas on page \(i+1)")
        }
        let result=root.appendingPathComponent("exercises.physicsink")
        let state=try book.archiveState()
        try check(state.pages.count==3 && state.drawingIDs.isEmpty,"empty answer areas, no gestures or previous work")
        let two=ArchiveState(directory:state.directory,pages:Array(state.pages.dropFirst()),selected:0,drawingIDs:[])
        try NotebookArchive.exportBook(two,to:result)
        let restore=try fresh("after")
        let original=restore.pageID
        try check(try restore.restore(from:result)==2 && restore.count==3 && restore.pageID==original,
                  "editable pair appends without moving the original page")
        for i in ids.indices {
            restore.go(1+i)
            try check(try restore.document?.title==sources[i].deletingPathExtension().lastPathComponent &&
                      restore.document?.page==1 && restore.gridVisible && restore.hasLocalBands &&
                      restore.bands==guides[i] && restore.formulas.map(\.key)==[ids[i]] &&
                      restore.snapshot().inkBox()==nil, "exact notebook, formula and guide recovery \(i+1)")
            let pdf=root.appendingPathComponent("exercise-\(i+1).pdf")
            try restore.exportPDF().write(to:pdf)
            try check(try PDFSample.colors(pdf,page:1).blue>140,"formula drawn in exported classroom exercise \(i+1)")
            let item=restore.formulas[0]
            try restore.deleteFormula(item)
            restore.undo()
            try check(restore.formulas==[item] && restore.bands==guides[i],"replaceable formula undo preserves blank writing area")
        }
        print("PASS both classroom exercises, ready for import")
    }
}

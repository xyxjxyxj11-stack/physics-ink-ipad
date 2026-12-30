// Same-file extension in the transient test target only.
extension Paper {
    static func storageChecks(_ root: URL) async throws {
        var passed = 0
        let fm = FileManager.default
        let damaged = Data("intentionally damaged".utf8)
        func check(_ result: Bool, _ label: String) throws {
            if !result { throw InkError.problem("FAIL \(label)") }
            passed += 1
            print("PASS", label)
            fflush(stdout)
        }
        func dir(_ name: String) throws -> URL {
            let url = root.appendingPathComponent(name, isDirectory: true)
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
        func ink(_ n: Int) -> PKDrawing {
            let strokes = (0..<n).map { index -> PKStroke in
                let points = (0...18).map { j in
                    PKStrokePoint(location: CGPoint(x: 35+12*index, y: 45+j), timeOffset: Double(j)/80,
                                  size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: 1)
                }
                return PKStroke(ink: PKInk(.pen, color: .blue),
                    path: PKStrokePath(controlPoints: points, creationDate: Date()))
            }
            return PKDrawing(strokes: strokes)
        }
        func write(_ paper: Paper, _ count: Int) {
            paper.canvas.delegate = nil
            paper.canvas.drawing = ink(count)
            paper.canvas.delegate = paper
            paper.canvasViewDrawingDidChange(paper.canvas)
        }
        func count(_ url: URL) throws -> Int {
            try PKDrawing(data: Data(contentsOf: url)).strokes.count
        }
        func originals(_ folder: URL) throws -> [Data] {
            try fm.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".original") }
                .map { try Data(contentsOf: folder.appendingPathComponent($0)) }
        }
        func copy(_ url: URL) -> URL {
            url.deletingLastPathComponent().appendingPathComponent(".physicsink-relief").appendingPathComponent(url.lastPathComponent)
        }

        let a = try dir("a/book"), b = try dir("b/book")
        let first = Paper(testFolder: a)
        let file = try first.file, drawing = try first.drawingURL(first.book.pages[0])
        try check(try Data(contentsOf: file) == Data(contentsOf: copy(file)), "fresh index mirrored under this notebook only")
        write(first, 1)
        first.save()
        let firstID = first.pageID, catalog = try Data(contentsOf: file)
        write(first, 3)
        first.save()
        let pen = try Data(contentsOf: drawing)
        try check(try catalog == Data(contentsOf: file) && pen == Data(contentsOf: copy(drawing)),
                  "consecutive ink saves do not rewrite the whole catalog")
        try damaged.write(to: file)
        let indexRepair = Paper(testFolder: a)
        try check(indexRepair.pageID == firstID && indexRepair.handwriting.strokes.count == 3 &&
                  indexRepair.initialError?.contains("恢复") == true, "truncated index restores latest page and warns")
        try check(try originals(a) == [damaged] && Data(contentsOf: file) == catalog,
                  "retained original bytes are discoverable and distinct from the restored index")
        try damaged.write(to: drawing)
        let inkRepair = Paper(testFolder: a)
        try check(try inkRepair.pageID == firstID && inkRepair.initialError?.contains("笔迹") == true &&
                  Data(contentsOf: drawing) == pen && originals(a).count == 2, "corrupt selected drawing restores without losing another page")
        try Data().write(to: drawing)
        let zeroInk = Paper(testFolder: a)
        try check(try zeroInk.handwriting.strokes.count == 3 && originals(a).contains(Data()),
                  "a zero-length drawing is damaged, not an intentional clear")
        try fm.removeItem(at: drawing)
        let missingInk = Paper(testFolder: a)
        try check(try missingInk.initialError?.contains("缺失") == true && Data(contentsOf: drawing) == pen,
                  "deleted drawing restored only when it was recorded")
        try fm.removeItem(at: file)
        let missingCatalog = Paper(testFolder: a)
        try check(missingCatalog.pageID == firstID && missingCatalog.initialError?.contains("恢复") == true,
                  "deleted catalog restores without a randomly named empty book")
        let second = Paper(testFolder: b)
        try check(!second.hasInk && second.pageID != firstID && !fm.fileExists(atPath: copy(drawing).deletingLastPathComponent()
                  .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(".physicsink-relief").path),
                  "identically named sibling notebooks do not share recovery data")
        write(missingCatalog, 0)
        missingCatalog.save()
        try pen.write(to: copy(drawing))
        let cleared = Paper(testFolder: a)
        try check(try !cleared.hasInk && cleared.count == 1 && count(copy(drawing)) == 0,
                  "a valid cleared drawing always wins over a stale nonempty mirror")
        let freshBook = Paper(testFolder: a)
        try check(freshBook.pageID == firstID && freshBook.count == 1 && freshBook.initialError == nil,
                  "successive cold starts reuse the same repaired catalog")

        let flags = try copy(file).deletingLastPathComponent().resourceValues(forKeys: [.isExcludedFromBackupKey])
        try check(flags.isExcludedFromBackup == true, "the local recovery folder opts out of system backups")
        try pen.write(to: copy(drawing))
        try fm.removeItem(at: drawing)
        let erased = Paper(testFolder: a)
        try check(!erased.hasInk && !fm.fileExists(atPath: drawing.path) && erased.initialError == nil,
                  "a missing deliberately cleared file must never resurrect a stale mirror")
        let linkRoot = try dir("linked/book")
        let target = copy(file).deletingLastPathComponent()
        try fm.createSymbolicLink(at: linkRoot.appendingPathComponent(".physicsink-relief"), withDestinationURL: target)
        let blockedLink = Paper(testFolder: linkRoot)
        try check(try blockedLink.storageBlocked && blockedLink.initialError != nil &&
                  !fm.fileExists(atPath: blockedLink.file.path) && Data(contentsOf: copy(drawing)) == pen,
                  "a symlink posing as a private relief area cannot import from or write into another notebook")
        let metadataRoot = try dir("metadata")
        let metadata = LocalPaperStorage(root: metadataRoot)
        let sidecar = metadataRoot.appendingPathComponent("fixed-" + UUID().uuidString + ".json")
        let missing = metadataRoot.appendingPathComponent("absent")
        try check(!metadata.missingMetadata(sidecar), "a sheet that never had metadata is still exportable")
        try fm.createSymbolicLink(at: sidecar, withDestinationURL: missing)
        try check(metadata.missingMetadata(sidecar), "a dangling layout link cannot silently disappear from a backup")
        try fm.removeItem(at: sidecar)
        let relief = try metadata.reliefFolder(create: false)
        try fm.createSymbolicLink(at: relief, withDestinationURL: missing)
        try check(metadata.missingMetadata(sidecar), "unavailable recovery storage cannot prove missing metadata was empty")
        var blocked = false
        do {
            _ = try metadata.loadMetadata(sidecar, label:"排版", hasWriting:true, decode: { $0 }, warn: { _ in })
        } catch { blocked = true }
        try check(blocked && !fm.fileExists(atPath:sidecar.path), "opening a page warns without inventing a missing sidecar")
        try fm.removeItem(at: relief)
        let recovered = try metadata.reliefFolder(create: true).appendingPathComponent(sidecar.lastPathComponent)
        try Data("[]".utf8).write(to: recovered)
        try check(!metadata.missingMetadata(sidecar), "a deliberately cleared mirror is exempt from recovery")
        let staging = try dir("staging")
        LocalPaperStorage.beforeWrite = { url in
            if url.lastPathComponent == "Pages.json" { throw CocoaError(.fileWriteOutOfSpace) }
        }
        let firstAttempt = Paper(testFolder: staging)
        write(firstAttempt, 2)
        firstAttempt.addPage()
        try check(firstAttempt.needIndexSave && firstAttempt.initialError?.contains("空间不足") == true &&
                  firstAttempt.canvas.drawing.strokes.count == 2 && firstAttempt.count == 1,
                  "failed initial catalog publication keeps the original draft for retry")
        LocalPaperStorage.beforeWrite = nil
        firstAttempt.save()
        let retryFirst = Paper(testFolder: staging)
        try check(retryFirst.pageID == firstAttempt.pageID && retryFirst.handwriting.strokes.count == 2,
                  "retry after the first write failure restores a reachable first page")

        let salvageRoot = try dir("salvage")
        let old = Paper(testFolder: salvageRoot)
        write(old, 6)
        old.addPage()
        write(old, 3)
        old.save()
        let oldIDs = Set(old.book.pages.map(\.id))
        try damaged.write(to: old.file)
        try damaged.write(to: copy(old.file))
        let salvage = Paper(testFolder: salvageRoot)
        try check(try salvage.count == 2 && Set(salvage.book.pages.map(\.id)) == oldIDs &&
                  salvage.initialError?.contains("重建") == true && originals(salvageRoot) == [damaged],
                  "two destroyed indexes recover the original local drawing identities without a detached new book")
        let total = salvage.handwriting.strokes.count
        salvage.go(1)
        try check(total + salvage.handwriting.strokes.count == 9 && !salvage.usesGrid,
                  "both recovered raw pages remain reachable without inventing cell layout")
        let singleRoot = try dir("single")
        let single = Paper(testFolder: singleRoot)
        write(single, 2)
        single.save()
        let brokenPage = try single.drawingURL(single.book.pages[0])
        try damaged.write(to: brokenPage)
        try damaged.write(to: copy(brokenPage))
        let emergency = Paper(testFolder: singleRoot)
        write(emergency, 3)
        emergency.save()
        let nextStart = Paper(testFolder: singleRoot)
        try check(try emergency.initialError?.contains("保留") == true && nextStart.count == 2 &&
                  nextStart.pageID == emergency.pageID && nextStart.handwriting.strokes.count == 3 &&
                  Data(contentsOf: brokenPage) == damaged, "all unavailable pages produce one visible, persistent last sheet")

        let pair = try dir("pair")
        let two = Paper(testFolder: pair)
        write(two, 4)
        two.addPage()
        let otherID = two.pageID
        write(two, 2)
        two.go(0)
        let lost = try two.drawingURL(two.book.pages[0])
        try damaged.write(to: lost)
        try damaged.write(to: copy(lost))
        let alternate = Paper(testFolder: pair)
        try check(alternate.pageID == otherID && alternate.count == 2 && alternate.handwriting.strokes.count == 2 &&
                  alternate.initialError?.contains("损坏") == true, "one unrecoverable page cannot lock the rest of the notebook")
        alternate.go(0)
        try check(try alternate.pageID == otherID && Data(contentsOf: lost) == damaged,
                  "navigation to an unrecoverable sheet preserves its original and the active canvas")
        try fm.removeItem(at: lost)
        try fm.removeItem(at: copy(lost))
        alternate.go(0)
        try check(alternate.pageID == otherID && alternate.initialError?.contains("缺失") == true,
                  "a missing known drawing without a backup is never treated as a blank page")

        let failures = try dir("retry")
        let live = Paper(testFolder: failures)
        live.addPage()
        let activeID = live.pageID
        write(live, 1)
        live.save()
        let activeFile = try live.drawingURL(live.book.pages[live.index])
        let oldCatalog = try Data(contentsOf: live.file)
        var warnings = [String]()
        live.onError = { warnings.append($0) }
        LocalPaperStorage.beforeWrite = { url in
            if url == activeFile { throw CocoaError(.fileWriteOutOfSpace) }
        }
        defer { LocalPaperStorage.beforeWrite = nil }
        write(live, 5)
        live.go(0)
        try check(try live.pageID == activeID && live.needDrawingSave && live.canvas.drawing.strokes.count == 5 &&
                  count(activeFile) == 1 && warnings.last?.contains("空间不足") == true,
                  "simulated ENOSPC retains the last on-disk drawing and all new in-memory strokes")
        try check(!live.safeForUpdate(), "failed saves block the safe-to-update signal")
        LocalPaperStorage.beforeWrite = nil
        live.go(0)
        try check(try live.index == 0 && count(activeFile) == 5 && !live.needDrawingSave &&
                  Data(contentsOf: live.file) == oldCatalog, "retry persists the draft before lightweight page switching")
        let selected = Paper(testFolder: failures)
        try check(selected.index == 0 && selected.count == 2 && !selected.hasInk,
                  "a lightweight selection survives a cold start without rewriting the book")
        LocalPaperStorage.beforeWrite = { url in
            if url.lastPathComponent == "selection.json" { throw CocoaError(.fileWriteVolumeReadOnly) }
        }
        live.go(1)
        try check(live.index == 0 && warnings.last?.contains("写入") == true, "read-only selection cannot detach the active canvas")
        LocalPaperStorage.beforeWrite = { url in
            if url.lastPathComponent == "Pages.json" { throw CocoaError(.fileWriteNoPermission) }
        }
        live.addPage()
        try check(live.index == 0 && live.count == 2 && live.book.pages.count == 2 &&
                  warnings.last?.contains("权限") == true, "read-only catalog rejects an uncommitted new page")
        let pdf = root.appendingPathComponent("original.pdf")
        let handout = UIGraphicsPDFRenderer(bounds: CGRect(x: 0,y: 0,width: 240,height: 300)).pdfData { context in
            context.beginPage()
            context.cgContext.fill(CGRect(x: 30, y: 35, width: 12, height: 10))
        }
        try handout.write(to: pdf)
        var refused = false
        do { try live.importPDF(pdf) } catch { refused = true }
        try check(try refused && live.count == 2 && Data(contentsOf: pdf) == handout &&
                  !fm.contentsOfDirectory(atPath: failures.path).contains { $0.hasSuffix(".pdf") },
                  "failed PDF commit leaves no orphan copy and never touches the input")
        LocalPaperStorage.beforeWrite = nil
        try live.importPDF(pdf)
        let imported = live.document!
        try damaged.write(to: imported.url)
        let badPDF = Paper(testFolder: failures)
        try check(badPDF.count == 3 && !badPDF.isPDF && badPDF.initialError?.contains("PDF") == true,
                  "unreadable PDF warns and leaves all original leaf entries available")
        try fm.removeItem(at: imported.url)
        var pdfError = ""
        badPDF.onError = { pdfError = $0 }
        badPDF.go(2)
        try check(!badPDF.isPDF && pdfError.contains("PDF"), "missing PDF source refuses navigation and reports it")

        let draft = try dir("continuous")
        let fast = Paper(testFolder: draft)
        let current = try fast.drawingURL(fast.book.pages[0])
        for i in 1...16 {
            write(fast, i)
            try await Task.sleep(nanoseconds: 80_000_000)
        }
        try check(try count(current) >= 8, "continuous 80 ms pen input has a bounded autosave checkpoint")
        fast.addPage()
        try await Task.sleep(nanoseconds: 250_000_000)
        try check(try count(current) == 16 && fast.index == 1 && !fast.hasInk,
                  "fast page change drains pending pen-up and cancelled timer cannot overwrite the next page")
        let next = try fast.drawingURL(fast.book.pages[fast.index])
        fast.canvasViewDidBeginUsingTool(fast.canvas)
        fast.canvas.delegate = nil
        fast.canvas.drawing = ink(7)
        fast.canvas.delegate = fast
        fast.save()
        try check(try fast.inStroke && !fast.safeForUpdate() && count(next) == 7,
                  "background save captures available PencilKit data before delayed delegate notification")
        fast.canvasViewDidEndUsingTool(fast.canvas)
        write(fast, 8)
        let cancelled = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            fast.save()
        }
        await cancelled.value
        let cold = Paper(testFolder: draft)
        try check(cold.pageID == fast.pageID && cold.handwriting.strokes.count == 8,
                  "cancelling the surrounding operation never discards committed pen samples")
        for _ in 0..<6 { cold.go(0); cold.go(1) }
        try check(cold.handwriting.strokes.count == 8 && cold.pageID == fast.pageID,
                  "rapid page changes keep the correct document and drawing")
        let local = try dir("local-bands")
        let plain = Paper(testFolder: local)
        let band = FormulaBand(start: .init(row: 2, col: 1), kind: .math, count: 3)
        plain.book.pages[0].bands = [band]
        plain.book.pages[0].grid = GridSettings(step: 52, visible: false, enabled: false)
        plain.needIndexSave = true
        plain.save()
        let reopen = Paper(testFolder: local)
        try check(!reopen.usesGrid && reopen.bands == [band] && reopen.count == 1,
                  "ordinary ungridded paper can retain a local formula band")
        let noRead = try dir("blocked")
        try fm.createDirectory(at: noRead.appendingPathComponent("Pages.json"), withIntermediateDirectories: false)
        let protected = Paper(testFolder: noRead)
        try check(protected.storageBlocked && !protected.safeForUpdate() && !protected.canvas.isUserInteractionEnabled &&
                  protected.initialError != nil, "unreadable catalog location does not publish a replacement book")
        print("PASS", passed, "isolated recovery checks")
    }
}

@main struct RecoveryProbe {
    @MainActor static func main() async {
        do {
            try await Paper.storageChecks(URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
        } catch { print(error.localizedDescription); exit(1) }
    }
}

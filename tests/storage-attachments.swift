// Compiled into BoardSession only by the isolated Catalyst target. These
// tests disable recognition work and exercise the actual persistence path.
extension BoardSession {
    static func metadataChecks(_ directory: URL) async throws {
        let root = try Assets.userFolder()
        guard root.path == directory.appendingPathComponent("PhysicsInk").path else {
            throw InkError.problem("Storage redirection failed")
        }
        let fm = FileManager.default
        var passed = 0
        func check(_ outcome: Bool, _ title: String) throws {
            guard outcome else { throw InkError.problem("FAIL \(title)") }
            passed += 1
            print("PASS", title)
            fflush(stdout)
        }
        let old = Paper()
        let sample = PenFixture.sample()
        old.canvas.drawing = sample
        old.canvasViewDrawingDidChange(old.canvas)
        old.save()
        let id = old.pageID
        let fixedURL = root.appendingPathComponent("fixed-" + id + ".json")
        let editsURL = try Corrections.file(id)
        let recovery = root.appendingPathComponent(".physicsink-relief")
        func mirror(_ file: URL) -> URL { recovery.appendingPathComponent(file.lastPathComponent) }
        func bytes(_ file: URL) throws -> Data { try Data(contentsOf: file) }
        let fileList = [(fixedURL, "排版记录"), (editsURL, "校对记录")]
        let damaged = Data("damaged".utf8)
        let pageInk = old.handwriting
        let map = StrokeMap(drawing: pageInk, size: old.size)
        let stroke = pageInk.strokes[0]
        let source = InkBinding.Source(stroke)
        let frame = map.areas[source]!.first!
        let item = Fragment(kind: .formula, text: "v0", latex: "v_{0}", note: "核对", source: Gray(18,10).png()!, frame: frame)
        let binding = InkBinding(fragment: item, paths: [source])
        let locks = try JSONEncoder().encode([binding])
        let edits = try JSONEncoder().encode(Corrections(values: [item]))
        try locks.write(to: fixedURL)
        try edits.write(to: editsURL)
        let session = BoardSession()
        session.connect()
        session.interrupt()
        try check(try session.pageID == id && session.fixed.current.first?.fragment == item && session.edits.values == [item] &&
                  bytes(mirror(fixedURL)) == locks && bytes(mirror(editsURL)) == edits && session.errorMessage == nil,
                  "valid old-style locks and overrides are accepted and mirrored without touching their originals")
        func reopen() {
            session.errorMessage = nil
            session.openMetadata(id)
        }
        for (url, label) in fileList {
            let original = try bytes(url)
            try damaged.write(to: url)
            if url == fixedURL {
                _ = LockedInk(file: url)
                try check(try bytes(url) == damaged, "offscreen metadata reads never repair or change a notebook")
            }
            reopen()
            try check(try bytes(url) == original && session.errorMessage?.contains(label) == true &&
                      session.fixed.current.first?.fragment == item && session.edits.values == [item],
                      "malformed \(label) restores and warns")
            try fm.removeItem(at: url)
            let backup = directory.appendingPathComponent("incomplete.physicsink")
            for background in [false,true] {
                var warning = ""
                do {
                    if background { try await session.paper.backupInBackground(to: backup) }
                    else { try session.paper.backup(to: backup) }
                } catch { warning = error.localizedDescription }
                try check(warning.contains(label) && !fm.fileExists(atPath: backup.path) && !fm.fileExists(atPath: url.path),
                          "missing \(label) cannot silently enter a partial backup, background \(background)")
            }
            reopen()
            try check(try bytes(url) == original && session.errorMessage?.contains("缺失") == true &&
                      session.errorMessage?.contains(label) == true, "missing \(label) restores and warns")
        }
        let originals = try fm.contentsOfDirectory(atPath: root.path).filter { $0.hasSuffix(".original") }
        try check(try originals.count == 2 && originals.allSatisfy { try bytes(root.appendingPathComponent($0)) == damaged },
                  "both damaged attachment originals are retained under the active notebook")
        try JSONEncoder().encode([binding,binding]).write(to: fixedURL)
        reopen()
        try check(session.fixed.current.count == 1 && session.errorMessage?.contains("恢复") == true,
                  "duplicate lock identifiers cannot crash later glyph reconciliation")

        var invalid = item
        invalid.inkFrame = CGRect(x: 1e100, y: 0, width: 3, height: 4)
        try JSONEncoder().encode([InkBinding(fragment: invalid, paths: [source])]).write(to: fixedURL)
        try JSONEncoder().encode(Corrections(values: [invalid])).write(to: editsURL)
        reopen()
        try check(session.fixed.current.first?.fragment == item && session.edits.values == [item] &&
                  session.errorMessage?.contains("排版记录") == true && session.errorMessage?.contains("校对记录") == true,
                  "invalid metadata geometry is caught before conversion to pixel coordinates")
        // Dirty writes must block destructive transitions and retry in-place.
        var revised = item
        revised.latex = "v_{1}"
        session.fixed.accept([revised], strokes: map)
        session.edits.record(revised)
        session.editsDirty = true
        LocalPaperStorage.beforeWrite = { file in
            if file == fixedURL { throw CocoaError(.fileWriteOutOfSpace) }
        }
        defer { LocalPaperStorage.beforeWrite = nil }
        session.errorMessage = nil
        session.paper.addPage()
        try check(try session.paper.pageID == id && session.editsDirty && session.fixed.current.first?.fragment == revised &&
                  session.errorMessage?.contains("排版记录") == true && bytes(fixedURL) == locks,
                  "failed lock writes keep the in-memory correction and prevent a page change")
        LocalPaperStorage.beforeWrite = { file in
            if file == editsURL { throw CocoaError(.fileWriteVolumeReadOnly) }
        }
        session.errorMessage = nil
        session.inactive()
        try check(try !session.paper.safeForUpdate() && session.editsDirty && session.errorMessage?.contains("校对记录") == true &&
                  bytes(editsURL) == edits && bytes(fixedURL) == bytes(mirror(fixedURL)),
                  "read-only overrides keep retry state across background flush while successful locks remain saved")
        LocalPaperStorage.beforeWrite = nil
        session.paper.addPage()
        session.interrupt()
        try check(!session.editsDirty && session.paper.pageID != id && session.edits.values.isEmpty && session.fixed.current.isEmpty,
                  "successful retry switches to a blank sheet with no foreign attachments")
        session.paper.go(0)
        session.interrupt()
        try check(try session.fixed.current.first?.fragment == revised && session.edits.values == [revised] &&
                  bytes(editsURL) == bytes(mirror(editsURL)), "both retried records survive a roundtrip")
        let revisedLocks = try bytes(fixedURL), revisedEdits = try bytes(editsURL)
        for (url,_) in fileList { try damaged.write(to: url); try damaged.write(to: mirror(url)) }
        reopen()
        session.fixed.accept([item], strokes: map)
        try session.saveMetadata()
        try check(try session.editsProtected && session.errorMessage?.contains("校对记录") == true &&
                  session.errorMessage?.contains("排版记录") == true && bytes(fixedURL) == damaged &&
                  bytes(editsURL) == damaged && session.paper.hasInk,
                  "double damage preserves both originals and prevents automatic layout overwrites without blocking handwriting")
        try revisedLocks.write(to: fixedURL)
        try revisedEdits.write(to: editsURL)
        reopen()
        try check(!session.editsProtected && session.fixed.current.count == 1 && session.edits.values == [revised],
                  "a valid original takes precedence after a repair")
        let marker = PKStroke(ink: PKInk(.marker, color: .yellow), path: stroke.path)
        session.paper.canvas.drawing = PKDrawing(strokes: [marker])
        session.paper.canvasViewDrawingDidChange(session.paper.canvas)
        session.interrupt()
        session.paper.save()
        try check(try session.paper.hasInk && session.paper.handwriting.strokes.isEmpty && session.fixed.current.isEmpty &&
                  session.edits.values.isEmpty && JSONDecoder().decode([InkBinding].self, from: bytes(mirror(fixedURL))).isEmpty &&
                  JSONDecoder().decode(Corrections.self, from: bytes(mirror(editsURL))).values.isEmpty,
                  "erasing all handwriting preserves marker ink and clears both derived records and their mirrors")
        session.paper.canvas.drawing = PKDrawing()
        session.paper.canvasViewDrawingDidChange(session.paper.canvas)
        session.interrupt()
        session.paper.save()
        try fm.removeItem(at: fixedURL)
        try fm.removeItem(at: editsURL)
        try revisedEdits.write(to: mirror(editsURL))
        try revisedLocks.write(to: mirror(fixedURL))
        let empty = BoardSession()
        empty.changed(immediate: true)
        empty.interrupt()
        try check(!empty.paper.hasInk && empty.pageID == id && empty.fixed.current.isEmpty && empty.edits.values.isEmpty &&
                  !fm.fileExists(atPath: fixedURL.path) && !fm.fileExists(atPath: editsURL.path),
                  "cold start after explicit erasure never resurrects stale metadata or ink")
        let clean = directory.appendingPathComponent("clear.physicsink")
        try empty.paper.backup(to: clean)
        let archive = try bytes(clean)
        try check(archive.range(of: revisedLocks) == nil && archive.range(of: revisedEdits) == nil,
                  "an intentionally blank page still exports without old metadata")
        print("PASS", passed, "isolated attachment checks")
    }
}
@main struct AttachmentProbe {
    @MainActor static func main() async {
        do { try await BoardSession.metadataChecks(URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)) }
        catch { print(error.localizedDescription); exit(1) }
    }
}

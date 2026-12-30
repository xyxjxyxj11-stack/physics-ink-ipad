// Run tests/backup-probe.zsh. Everything lives under a new test-only directory.
import Foundation
import UIKit
import PencilKit
import CryptoKit

extension Paper {
    struct BackupChecks: Codable { var values: [Fragment] }
    static func backupChecks(_ root: URL) async throws {
        let fm = FileManager.default
        var count = 0
        func check(_ accepted: Bool, _ label: String) throws {
            if !accepted { throw InkError.problem("FAIL \(label)") }
            count += 1
            print("PASS", label)
            fflush(stdout)
        }
        func needFailure(_ label: String, _ op: () throws -> Void) throws {
            do { try op() }
            catch { try check(true, label); return }
            throw InkError.problem("Unexpected success \(label)")
        }
        func directory(_ name: String) throws -> URL {
            let dir = root.appendingPathComponent(name)
            try fm.createDirectory(at: dir, withIntermediateDirectories: false)
            return dir
        }
        func snapshot(_ dir: URL) throws -> [String: Data] {
            var map = [String:Data]()
            for name in try fm.contentsOfDirectory(atPath: dir.path) where name != ".physicsink-relief" {
                map[name] = try Data(contentsOf:dir.appendingPathComponent(name))
            }
            return map
        }
        let sourceDir = try directory("original")
        let destDir = try directory("receiver")
        let a = Paper(testFolder: sourceDir)
        let localSentinel = Data("private-recovery-fixture-only".utf8)
        let relief = sourceDir.appendingPathComponent(".physicsink-relief")
        try localSentinel.write(to: relief.appendingPathComponent("sentinel"))
        let privateCopy=Data("Private font bytes must remain local".utf8)
        for filename in ["UserAuthorizedChinese-v1.font","Chinese.font"] {
            try privateCopy.write(to:sourceDir.appendingPathComponent(filename))
        }
        a.configureGrid(step: 64, visible: false, enabled: true)
        let bands=[FormulaBand(start:.init(row:0,col:1),kind:.integral,count:2,variable:.t),
                   FormulaBand(start:.init(row:2,col:5),kind:.decay)]
        for band in bands { try a.insertBand(band) }
        a.configureGrid(visible:false)
        let base = PenFixture.sample()
        let marker = PKStroke(ink: PKInk(.marker, color: .systemYellow), path: base.strokes[0].path, randomSeed: 32)
        let ink = PKDrawing(strokes: base.strokes + [marker])
        a.canvas.drawing = ink
        a.canvasViewDrawingDidChange(a.canvas)
        let first = a.book.pages[0]
        let manualURL = sourceDir.appendingPathComponent("check-" + first.id.uuidString + ".json")
        let lockURL = sourceDir.appendingPathComponent("fixed-" + first.id.uuidString + ".json")
        var crop = Gray(42, 31)
        for i in 100..<145 { crop.pixels[i] = 0 }
        var fragment = Fragment(kind:.formula,text:"v0",latex:"v_{0}",note:"已确认",source:crop.png()!,
            frame:CGRect(x:0.10,y:0.10,width:0.05,height:0.04))
        fragment.inkColor="#1954BE"
        fragment.vertical=true
        fragment.cell=CellMark(at:CellAddress(row: 1,col: 2),slot:.lower)
        fragment.inkFrame=CGRect(x:0.09,y:0.09,width:0.06,height:0.06)
        let frozen=InkBinding(fragment:fragment,paths:[InkBinding.Source(base.strokes[0])])
        try JSONEncoder().encode([frozen]).write(to:lockURL)
        try JSONEncoder().encode(BackupChecks(values:[fragment])).write(to:manualURL)
        // Deliberately skip a.save() to exercise export of the latest unsaved ink.
        let quick = root.appendingPathComponent("quick.physicsink")
        try a.backup(to:quick)
        try check(fm.fileExists(atPath:try a.drawingURL(first).path), "pen-up is flushed before backup")
        a.addPage()
        a.configureGrid(step: 44, visible: true, enabled: false)
        let pdfBytes = UIGraphicsPDFRenderer(bounds:CGRect(x:0,y:0,width:210,height:297)).pdfData { context in
            for i in 1...2 {
                context.beginPage()
                context.cgContext.setFillColor(UIColor.black.cgColor)
                context.cgContext.fill(CGRect(x:17,y:i*50,width:32,height:8))
            }
        }
        let file = root.appendingPathComponent("background.pdf")
        try pdfBytes.write(to:file)
        try a.importPDF(file)
        a.configureGrid(step: 88, visible: true, enabled: true)
        a.go(0)
        let backup = root.appendingPathComponent("lesson.physicsink")
        try a.backup(to:backup)
        let archive = try Data(contentsOf:backup)
        try check(archive.range(of: localSentinel) == nil && archive.range(of: Data(".physicsink-relief".utf8)) == nil,
                  "recovery directory and its private contents never enter a notebook backup")
        try check(archive.range(of:privateCopy)==nil && archive.range(of:Data(".font".utf8))==nil,
                  "neither personal font copy nor legacy font enters an editable backup")
        try needFailure("refuses to replace an existing export") { try a.backup(to:backup) }
        try check(try Data(contentsOf:backup) == archive, "existing export untouched")
        let b=Paper(testFolder:destDir)
        b.configureGrid(step: 76, visible: true, enabled: true)
        b.canvas.drawing=base
        b.canvasViewDrawingDidChange(b.canvas)
        b.save()
        let originalID=b.pageID
        let local=try snapshot(destDir)
        let appended=try b.restore(from:backup)
        try check(appended==4 && b.count==5 && b.index==0 && b.pageID==originalID && b.hasInk &&
                  b.canUndo && b.gridStep==76, "restore appends, leaves active page and undo history intact")
        let received=try snapshot(destDir)
        for (name,data) in local where name != "Pages.json" {
            try check(received[name]==data, "pre-existing drawing bytes unchanged")
        }
        let copy=b.book.pages[1]
        let oldNames=Set(a.book.pages.map(\.id))
        try check(Set(b.book.pages.map(\.id)).isDisjoint(with:oldNames), "all pages remapped to fresh identities")
        try check(copy.grid == first.grid && copy.portrait == first.portrait && copy.grid?.visible==false,
                  "page geometry and hidden grid restored")
        try check(copy.bands == bands && a.book.pages[1].bands == nil,"formula layout survives backup without changing the next blank page")
        let copyFixed=destDir.appendingPathComponent("fixed-" + copy.id.uuidString + ".json")
        let copyCheck=destDir.appendingPathComponent("check-" + copy.id.uuidString + ".json")
        let restored=LockedInk(file:copyFixed).current
        let edits=try JSONDecoder().decode(BackupChecks.self,from:Data(contentsOf:copyCheck))
        try check(restored.first?.fragment.cell == fragment.cell && restored.first?.fragment.vertical==true &&
                  restored.first?.fragment.inkFrame==fragment.inkFrame && restored.first?.fragment.frame==fragment.frame &&
                  restored.first?.paths==frozen.paths && edits.values.first?.latex==fragment.latex,
                  "source paths, manual corrections, script slot, ink and display boxes")
        try check(restored.first?.fragment.inkColor == "#1954BE", "ink color persists")
        try check(try Data(contentsOf:copyFixed) == Data(contentsOf:lockURL) &&
                  Data(contentsOf:copyCheck) == Data(contentsOf:manualURL), "sidecars are byte-identical")
        try check(try Data(contentsOf:b.drawingURL(copy)) == Data(contentsOf:a.drawingURL(first)), "PencilKit bytes preserved")
        let source=b.book.pages[3].source!
        let pdfURL=try b.sourceURL(source)
        try check(try b.book.pages[4].source==source && source != a.book.pages[2].source &&
                  b.book.pages[4].number==2 && b.book.pages[3].number==1 && Data(contentsOf:pdfURL)==pdfBytes &&
                  received.keys.filter({$0.hasSuffix(".pdf")}).count==1, "shared multipage PDF stored once and remapped")
        let cold=Paper(testFolder:destDir)
        cold.go(1)
        let decoded=cold.canvas.drawing.strokes
        try check(decoded.count == ink.strokes.count && decoded.last?.ink.inkType == .marker &&
                  decoded.first.map({InkBinding.Source($0)})==frozen.paths.first,
                  "cold open restores marker, original path identity and handwriting")
        cold.go(2)
        try check(!cold.isPDF && !cold.hasInk && cold.gridStep==44 && !cold.usesGrid,"empty page remains empty")
        cold.go(3)
        try check(cold.isPDF && cold.gridStep==88 && cold.usesGrid && cold.size.height > cold.size.width,
                  "portrait PDF page and grid")
        cold.go(4)
        try check(cold.isPDF && !cold.usesGrid, "second background page remains ungridded")
        try check(try cold.restore(from:backup)==4 && cold.count==9 &&
                  Set(cold.book.pages.map(\.id)).count==9 && cold.book.pages[7].source != source, "importing twice adds independent copies")
        let directoryNames=try snapshot(destDir)
        let allowed=Self.archiveNames(cold.book.pages).union(["Pages.json"])
        try check(Set(directoryNames.keys).isSubset(of:allowed), "no unindexed files after normal restore")
        // Assemble intentionally invalid containers with valid outer checksums.
        let manifestLength=archive[8..<12].reduce(0){($0<<8)|Int($1)}
        let head=archive[12..<(12+manifestLength)]
        let decodedHeader=try JSONSerialization.jsonObject(with:head) as! [String:Any]
        let content=archive[(12+manifestLength)..<(archive.count-32)]
        func malformed(_ mutate: (inout [String:Any]) -> Void, payload:Data?=nil) throws -> Data {
            var header=decodedHeader
            mutate(&header)
            let bytes=try JSONSerialization.data(withJSONObject:header,options:[.sortedKeys,.withoutEscapingSlashes])
            var data=Data(archive.prefix(8)), length=UInt32(bytes.count).bigEndian
            withUnsafeBytes(of:&length) {data.append(contentsOf:$0)}
            data.append(bytes)
            data.append(payload ?? content)
            data.append(contentsOf:SHA256.hash(data:data))
            return data
        }
        func replacing(_ kind:String, _ bytes:Data) throws -> Data {
            let items=decodedHeader["assets"] as! [[String:Any]]
            let index=items.firstIndex(where:{($0["kind"] as? String)==kind})!
            let offset=items.prefix(index).reduce(0){$0 + ($1["bytes"] as! Int)}
            var fresh=Data(content)
            fresh.replaceSubrange(offset..<(offset + (items[index]["bytes"] as! Int)),with:bytes)
            return try malformed({ header in
                var updated=items
                updated[index]["bytes"]=bytes.count
                header["assets"]=updated
            },payload:fresh)
        }
        let corrupt=root.appendingPathComponent("bad.physicsink")
        func rejects(_ data:Data, _ label:String) throws {
            try data.write(to:corrupt,options:.atomic)
            try needFailure(label) {try cold.restore(from:corrupt)}
            guard try snapshot(destDir) == directoryNames && cold.count==9 else {
                throw InkError.problem("Partial side effects after " + label)
            }
        }
        var broken=archive
        broken[broken.count-1] ^= 1
        try rejects(broken,"damaged checksum")
        try rejects(archive.dropLast(45),"truncated data")
        try rejects(Data("invalid".utf8),"wrong magic")
        try rejects(archive + Data([0]),"extra trailing bytes")
        try rejects(malformed{$0["version"]=99},"unsupported schema version")
        try rejects(malformed{$0["selected"]=99},"nonexistent selected index")
        try rejects(malformed{$0["pages"]=[] as [String]},"empty page list")
        try rejects(malformed{$0["path"]="../../Pages.json"},"unknown path field")
        try rejects(malformed{
            var pages=$0["pages"] as! [[String:Any]]
            pages[0]["id"]="../Pages.json"
            $0["pages"]=pages
        },"malicious page identifier")
        try rejects(malformed{
            var entries=$0["assets"] as! [[String:Any]]
            entries[0]["owner"]="../../target"
            $0["assets"]=entries
        },"malicious resource identifier")
        try rejects(malformed{
            var entries=$0["assets"] as! [[String:Any]]
            entries[0]["bytes"]=Int.max
            $0["assets"]=entries
        },"invalid oversized resource declaration")
        try rejects(malformed{
            var pages=$0["pages"] as! [[String:Any]]
            pages[1]["id"]=pages[0]["id"]
            $0["pages"]=pages
        },"duplicate page UUID")
        try rejects(malformed{
            var pages=$0["pages"] as! [[String:Any]]
            pages[1]["grid"]=["step":0,"enabled":true,"visible":true] as [String:Any]
            $0["pages"]=pages
        },"invalid grid pitch")
        try rejects(malformed{
            var pages=$0["pages"] as! [[String:Any]]
            var bands=pages[0]["bands"] as! [[String:Any]]
            bands[0]["count"]=Int.max
            pages[0]["bands"]=bands
            $0["pages"]=pages
        },"oversize formula layout")
        try rejects(malformed{
            var pages=$0["pages"] as! [[String:Any]]
            let bands=pages[0]["bands"] as! [[String:Any]]
            pages[0]["bands"]=bands+bands
            $0["pages"]=pages
        },"overlapping formula guides")
        try rejects(malformed{
            var pages=$0["pages"] as! [[String:Any]]
            var bands=pages[0]["bands"] as! [[String:Any]]
            bands[0]["start"]=["row":1,"col":Int.max]
            pages[0]["bands"]=bands
            $0["pages"]=pages
        },"out-of-bounds start of a formula")
        try rejects(malformed{
            var pages=$0["pages"] as! [[String:Any]]
            pages[2]["number"]=250
            $0["pages"]=pages
        },"missing PDF page")
        try rejects(malformed{
            var pages=$0["pages"] as! [[String:Any]]
            pages[3]["number"]=1
            $0["pages"]=pages
        },"duplicate source page would hide an exam row")
        try rejects(malformed{
            var pages=$0["pages"] as! [[String:Any]]
            pages[2]["pdfBytes"]=pdfBytes.count+1
            $0["pages"]=pages
        },"PDF size disagrees with manifest asset")
        try rejects(malformed{
            var pages=$0["pages"] as! [[String:Any]]
            pages[2]["pdfDigest"]=String(repeating:"0",count:64)
            $0["pages"]=pages
        },"wrong PDF fingerprint despite a valid archive checksum")
        try rejects(malformed{
            var assets=$0["assets"] as! [[String:Any]]
            let index=assets.firstIndex { $0["kind"] as? String == "pdf" }!
            assets[index]["pdfTitle"]="alternate title"
            $0["assets"]=assets
        },"a partial title cannot shadow the real cover")
        try rejects(malformed{
            var assets=$0["assets"] as! [[String:Any]]
            let index=assets.firstIndex { $0["kind"] as? String == "drawing" }!
            assets[index]["pdfTitle"]="unexpected"
            $0["assets"]=assets
        },"non-PDF attachment cannot carry exam metadata")
        try rejects(replacing("pdf",Data("invalid PDF".utf8)),"non-PDF background")
        try rejects(replacing("drawing",Data("invalid drawing".utf8)),"invalid PKDrawing")
        try rejects(replacing("corrections",Data("{}".utf8)),"invalid manual correction file")
        try rejects(replacing("corrections",JSONEncoder().encode(BackupChecks(values:[fragment,fragment]))),
                    "ambiguous duplicate corrections")
        try rejects(replacing("fixed",JSONEncoder().encode([frozen,frozen])),"duplicate locked identities")
        var bad=frozen
        bad.fragment.frame=CGRect(x: 1e25,y:0,width:1,height:1)
        try rejects(replacing("fixed",JSONEncoder().encode([bad])),"out-of-range locked geometry")
        bad=frozen
        bad.fragment.inkColor="url(external)"
        try rejects(replacing("fixed",JSONEncoder().encode([bad])),"invalid ink color")
        // A pre-grid v1 manifest has no orientation, exam metadata, guides or
        // inserted formulas. Existing writing must not switch into cell mode.
        let priorURL = root.appendingPathComponent("pre-grid.physicsink")
        let priorBytes = try malformed { header in
            let pages = header["pages"] as! [[String:Any]]
            header["pages"] = pages.map { item in item.filter { ["id","number","source"].contains($0.key) } }
        }
        try priorBytes.write(to:priorURL)
        let priorDir = try directory("pre-grid")
        let prior = Paper(testFolder:priorDir)
        try check(try prior.restore(from:priorURL) == 4, "older v1 optional fields remain optional")
        prior.go(1)
        try check(prior.hasInk && !prior.usesGrid && prior.canvas.drawing.strokes.count == ink.strokes.count,
                  "pre-grid handwriting stays in its original coordinate mode")
        prior.go(3)
        try check(prior.isPDF && prior.document?.rows.count == 2 && !prior.usesGrid,"legacy PDF pages remain editable")
        try check(prior.totalPDFBytes == pdfBytes.count &&
                  prior.knownPDFs == [SHA256.hash(data:pdfBytes).map { String(format:"%02x", $0) }.joined()],
                  "legacy v1 PDF accounting comes from the restored attachment")
        prior.save()
        let reopened = Paper(testFolder:priorDir)
        reopened.go(1)
        try check(reopened.hasInk && !reopened.usesGrid && reopened.count == 5,"cold reopen preserves legacy ink")
        let link=root.appendingPathComponent("symlink.physicsink")
        try fm.createSymbolicLink(at:link,withDestinationURL:backup)
        try needFailure("refuse indirect file via symlink") {try cold.restore(from:link)}
        // Inject an exclusive-link collision after earlier attachments have been linked.
        let staging=try cold.makeImportStage()
        let additional=try NotebookArchive.stage(backup,into:staging)
        let names=try fm.contentsOfDirectory(atPath:staging.path).sorted()
        let sentinel=destDir.appendingPathComponent(names.last!)
        let untouched=Data("existing file".utf8)
        try untouched.write(to:sentinel,options:.withoutOverwriting)
        try needFailure("exclusive-link collision during commit") { try cold.appendArchiveCopies(additional) }
        try cold.cleanImportStage()
        try check(try Data(contentsOf:sentinel)==untouched,"rollback never removes a pre-existing collision")
        try fm.removeItem(at:sentinel)
        try check(try snapshot(destDir)==directoryNames && cold.count==9,"failed transaction rolls back all new links")
        let interrupted=try cold.makeImportStage()
        _=try NotebookArchive.stage(backup,into:interrupted)
        let uncommitted=try fm.contentsOfDirectory(atPath:interrupted.path).first!
        try fm.linkItem(at:interrupted.appendingPathComponent(uncommitted),
                        to:destDir.appendingPathComponent(uncommitted))
        let restarted=Paper(testFolder:destDir)
        try check(try snapshot(destDir)==directoryNames && restarted.count==9,"cold start cleans interrupted pre-commit")
        let prepared=try restarted.makeImportStage()
        let batch=try NotebookArchive.stage(backup,into:prepared)
        try restarted.appendArchiveCopies(batch)
        let done=Paper(testFolder:destDir)
        let final=try snapshot(destDir)
        try check(done.count==13 && Set(final.keys).isSubset(of:Self.archiveNames(done.book.pages).union(["Pages.json"])) &&
                  final.keys.filter({$0.hasSuffix(".pdf")}).count==3, "cold start keeps committed pages if cleanup was interrupted")
        let asyncExport=root.appendingPathComponent("background.physicsink")
        try await a.backupInBackground(to:asyncExport)
        try check(try Data(contentsOf:asyncExport)==archive, "async export matches synchronous bytes")
        let asyncDir=try directory("async")
        let asyncPaper=Paper(testFolder:asyncDir)
        let copied=try await asyncPaper.restoreInBackground(from:asyncExport)
        try check(copied==4 && asyncPaper.count==5, "async import commits every page")
        let preserved=try snapshot(asyncDir)
        let cancelled=Task { @MainActor in try await asyncPaper.restoreInBackground(from:asyncExport) }
        cancelled.cancel()
        do { _=try await cancelled.value;throw InkError.problem("cancel ignored") }
        catch is CancellationError { try check(try snapshot(asyncDir)==preserved,"cancelled async import preserves all pages") }
        let secondExport=root.appendingPathComponent("cancelled.physicsink")
        let abort=Task { @MainActor in try await asyncPaper.backupInBackground(to:secondExport) }
        abort.cancel()
        do { try await abort.value;throw InkError.problem("export cancel ignored") }
        catch is CancellationError { try check(!fm.fileExists(atPath:secondExport.path),"cancelled export publishes no file") }
        // An untouched blank sheet and two unmarked PDF pages were valid in
        // the baseline above. Now damage or remove a *known* attachment.
        let trouble = root.appendingPathComponent("incomplete.physicsink")
        let penFile = try a.drawingURL(first)
        let background = try a.sourceURL(a.book.pages[2].source!)
        for (url, tag) in [(penFile, "笔迹"), (background, "PDF"), (manualURL, "校对记录"), (lockURL, "排版记录")] {
            let valid = try Data(contentsOf: url)
            let bad = Data("bad attachment".utf8)
            try bad.write(to: url, options: .atomic)
            var message = ""
            do { try a.backup(to: trouble) } catch { message = error.localizedDescription }
            try check(try message.contains(tag) && !fm.fileExists(atPath: trouble.path) && Data(contentsOf: url) == bad,
                      "malformed \(tag) cannot produce a partial backup or change its original")
            if url == penFile || url == background {
                try fm.removeItem(at: url)
                for asyncMode in [false, true] {
                    message = ""
                    do {
                        if asyncMode { try await a.backupInBackground(to: trouble) }
                        else { try a.backup(to: trouble) }
                    } catch { message = error.localizedDescription }
                    try check(message.contains(tag) && !fm.fileExists(atPath: trouble.path) && !a.archiveInFlight,
                              "missing \(tag) rejects incomplete backup, background \(asyncMode)")
                }
            }
            try valid.write(to: url, options: .atomic)
        }
        let ungridded = Paper(testFolder: try directory("localized"))
        ungridded.book.pages[0].grid = GridSettings(enabled: false)
        ungridded.book.pages[0].bands = bands
        ungridded.needIndexSave = true
        try ungridded.backup(to: trouble)
        let localizedCopy = Paper(testFolder: try directory("localized-copy"))
        try localizedCopy.restore(from: trouble)
        localizedCopy.go(1)
        try check(localizedCopy.bands == bands && !localizedCopy.usesGrid,
                  "local formulas on ungridded paper survive an editable archive roundtrip")
        try await checkArchiveRanges(root, pdf: file, bytes: pdfBytes, check: check)
        try checkSizeLimits(root, check:check)
        if CommandLine.arguments.contains("--large-pdf") {
            try await checkLargePDF(root, smallPDF:file, check:check)
        }
        print("Passed \(count) local archive tests.")
    }
    static func checkArchiveRanges(_ root: URL, pdf: URL, bytes: Data,
                                   check: (Bool, String) throws -> Void) async throws {
        let fm = FileManager.default
        func fresh(_ name: String) throws -> Paper {
            let dir = root.appendingPathComponent(name)
            try fm.createDirectory(at:dir,withIntermediateDirectories:false)
            return Paper(testFolder:dir)
        }
        let source = try fresh("range-source")
        let initial = source.pageID
        let review = try await InputReview.prepare([pdf], kind:.pdf)
        let preview = review.folder.url(review.accepted[0].id)
        var changed = bytes
        // PDF comments may change without affecting renderability or size.
        changed[changed.count - 2] ^= 1
        try changed.write(to:preview,options:.atomic)
        for background in [false, true] {
            var failed = false
            do {
                if background { try await source.appendExamsInBackground(review) }
                else { try source.appendExams(review) }
            } catch { failed = error.localizedDescription.contains("预览") }
            try check(failed && source.count == 1 && source.pageID == initial && !source.archiveInFlight,
                      "same-size preview change rejected, background \(background)")
        }
        try bytes.write(to:preview,options:.atomic)
        let task = Task { @MainActor in try await source.appendExamsInBackground(review) }
        task.cancel()
        do { _ = try await task.value; try check(false, "cancellation ignored") }
        catch is CancellationError { try check(source.count == 1 && !source.archiveInFlight,"cancelled exam import keeps selection") }
        let added = try await source.appendExamsInBackground(review)
        try check(added == 2 && source.index == 1 && source.document?.rows.count == 2, "verified exam installed in chosen order")
        let writer = try FileHandle(forWritingTo: preview)
        try writer.write(contentsOf:changed)
        try writer.close()
        let original = try source.sourceURL(source.book.pages[1].source!)
        try check(try Data(contentsOf:original) == bytes,"preview writes cannot mutate the committed PDF")
        let ink = PenFixture.sample()
        source.canvas.drawing = ink
        source.canvasViewDrawingDidChange(source.canvas)
        source.go(2)
        source.canvas.drawing = PKDrawing(strokes:[ink.strokes[0]])
        source.canvasViewDrawingDidChange(source.canvas)
        source.go(0)
        let subset = root.appendingPathComponent("subset.physicsink")
        for range in [-1..<1, 1..<1, 1..<4] {
            var failed = false
            do { try await source.backupInBackground(to:subset,pages:range) } catch { failed = true }
            try check(failed && !fm.fileExists(atPath:subset.path) && !source.archiveInFlight,
                      "out of range or empty subset is not published \(range)")
        }
        try await source.backupInBackground(to:subset,pages:2..<3)
        let restored = try fresh("range-receiver")
        let copies = try await restored.restoreInBackground(from:subset)
        try check(copies == 1 && restored.count == 2 && restored.index == 0, "one-page backup appends one leaf")
        restored.go(1)
        let received = try restored.sourceURL(restored.book.pages[1].source!)
        try check(try restored.document?.page == 2 && restored.document?.rows == [2:1] &&
                  restored.canvas.drawing.strokes.count == 1 && Data(contentsOf:received) == bytes,
                  "original PDF and selected ink survive a mid-exam range")
        let fingerprint = SHA256.hash(data:bytes).map { String(format:"%02x", $0) }.joined()
        let title = review.accepted[0].title
        func checkRecoveredExam(_ paper: Paper, at index: Int, _ label: String) async throws {
            let leaf = paper.book.pages[index]
            let onDisk = try fm.attributesOfItem(atPath:paper.sourceURL(leaf.source!).path)[.size] as! NSNumber
            try check(leaf.number == 2 && leaf.pdfTitle == title && paper.exams.first?.title == title,
                      label + " restores the original exam title on PDF page two")
            try check(leaf.pdfBytes == bytes.count && paper.totalPDFBytes == onDisk.intValue && onDisk.intValue == bytes.count,
                      label + " counts the original PDF size exactly once")
            let again = try await InputReview.prepare([pdf],kind:.pdf,known:paper.knownPDFs)
            try check(leaf.pdfDigest == fingerprint && paper.knownPDFs == [fingerprint] &&
                      again.files.first?.repeated == true && again.accepted.isEmpty,
                      label + " recognizes the original exam as a duplicate")
        }
        try await checkRecoveredExam(restored, at:1, "partial restore")
        restored.save()
        let cold = Paper(testFolder:root.appendingPathComponent("range-receiver"))
        try await checkRecoveredExam(cold, at:1, "cold start")
        let repacked = root.appendingPathComponent("repacked.physicsink")
        try cold.backup(to:repacked)
        let second = try fresh("range-repacked")
        try check(try second.restore(from:repacked) == 2, "whole notebook can re-export a restored partial exam")
        try await checkRecoveredExam(second, at:2, "second restore")
        let container = try Data(contentsOf:subset)
        let manifestSize = container[8..<12].reduce(0) { ($0 << 8) | Int($1) }
        let header = try JSONDecoder().decode(NotebookArchive.Manifest.self,from:container[12..<(12+manifestSize)])
        let entry = header.assets.first { $0.kind == .pdf }
        try check(header.version == 1 && entry?.pdfTitle == title && entry?.pdfDigest == fingerprint &&
                  entry?.bytes == bytes.count && header.pages[0].pdfTitle == nil &&
                  header.pages[0].pdfBytes == nil && header.pages[0].pdfDigest == nil,
                  "partial v1 metadata is confined to the single PDF entry")
        func variant(_ name: String, _ modify: (inout NotebookArchive.Entry) -> Void) throws -> URL {
            var assets = header.assets
            let i = assets.firstIndex { $0.kind == .pdf }!
            modify(&assets[i])
            let book = NotebookArchive.Manifest(version:header.version,pages:header.pages,selected:header.selected,assets:assets)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys,.withoutEscapingSlashes]
            let json = try encoder.encode(book)
            var data = Data(container.prefix(8)), length = UInt32(json.count).bigEndian
            withUnsafeBytes(of:&length) { data.append(contentsOf:$0) }
            data.append(json)
            data.append(container[(12+manifestSize)..<(container.count-32)])
            data.append(contentsOf:SHA256.hash(data:data))
            let file = root.appendingPathComponent(name+".physicsink")
            try data.write(to:file)
            return file
        }
        let staleHash = try variant("partial-stale-hash") { $0.pdfDigest = String(repeating:"0",count:64) }
        let badTitle = try variant("partial-title") { $0.pdfTitle = "invalid\nname" }
        for bad in [staleHash,badTitle] {
            var failed = false
            do { try second.restore(from:bad) } catch { failed = true }
            try check(failed && second.count == 3 && second.totalPDFBytes == bytes.count,
                      "invalid \(bad.lastPathComponent) cannot change the catalog")
        }
        let legacy = try variant("partial-old-v1") { $0.pdfTitle = nil; $0.pdfDigest = nil }
        let recovered = try fresh("range-old")
        try recovered.restore(from:legacy)
        try check(recovered.knownPDFs == [fingerprint] && recovered.totalPDFBytes == bytes.count &&
                  recovered.book.pages[1].pdfTitle == nil,
                  "legacy mid-exam v1 recovers real size and digest without inventing a title")
        let omitted = try Data(contentsOf:source.drawingURL(source.book.pages[1]))
        try check(container.range(of: omitted) == nil &&
                  container.range(of: Data(source.book.pages[1].id.uuidString.utf8)) == nil,
                  "unselected page ink and identity stay private")
        let whole = root.appendingPathComponent("whole-exam.physicsink")
        source.go(2)
        try await source.backupInBackground(to:whole,pages:1..<3)
        let data = try Data(contentsOf:whole)
        let size = data[8..<12].reduce(0){($0 << 8) | Int($1)}
        let manifest = try JSONDecoder().decode(NotebookArchive.Manifest.self, from:data[12..<(12+size)])
        try check(manifest.selected == 1 && manifest.pages.count == 2 && manifest.assets.filter{$0.kind == .pdf}.count == 1,
                  "selected index rebased and shared PDF stored only once")
        try check(manifest.assets.allSatisfy { $0.pdfTitle == nil && $0.pdfDigest == nil } &&
                  manifest.pages[0].pdfTitle == title && manifest.pages[0].pdfDigest == fingerprint,
                  "complete exams keep v1 cover metadata with no entry extensions")
        let restoredWhole = try fresh("whole-receiver")
        try restoredWhole.restore(from:whole)
        try check(restoredWhole.knownPDFs == source.knownPDFs && restoredWhole.totalPDFBytes == bytes.count &&
                  restoredWhole.exams.first?.title == source.exams.first?.title, "whole-exam duplicate detection and title restored")
        let damaged = root.appendingPathComponent("damaged-pdf.physicsink")
        try changed.write(to:original,options:.atomic)
        for range in [nil, 2..<3] as [Range<Int>?] {
            var rejected = false
            do { try await source.backupInBackground(to:damaged,pages:range) } catch { rejected = true }
            try check(rejected && !fm.fileExists(atPath:damaged.path),
                      "changed local PDF rejected even if exam cover omitted \(range != nil)")
        }
        // A sparse fixture exercises the byte ceiling without allocating a
        // large buffer or sending the placeholder through a PDF parser.
        let expanded = try FileHandle(forWritingTo:original)
        try expanded.truncate(atOffset:512 * 1_048_576 + 1)
        try expanded.close()
        var issue = ""
        do { try await source.backupInBackground(to:damaged,pages:2..<3) } catch { issue = error.localizedDescription }
        try check(issue.contains("第 3 页") && issue.contains("原 PDF") && issue.contains("512 MiB") &&
                  !fm.fileExists(atPath:damaged.path), "oversize attachment reports the original notebook page")
        let large = try fresh("many-pages")
        large.book.pages += (1...2048).map { _ in Leaf() }
        large.needIndexSave = true
        let last = root.appendingPathComponent("last.physicsink")
        issue = ""
        do { try await large.backupInBackground(to:last) } catch { issue = error.localizedDescription }
        try check(issue.contains("2,048") && !fm.fileExists(atPath:last.path), "large notebook explains the page cap")
        try await large.backupInBackground(to:last,pages:2047..<2049)
        let tail = try fresh("many-pages-tail")
        try check(try tail.restore(from:last) == 2 && tail.count == 3, "range from a 2,049-page notebook remains editable")
    }
    // Reject oversized, structurally plausible manifests before touching
    // their payload. A checksum or parser failure would not pass these tests.
    static func checkSizeLimits(_ root:URL, check:(Bool,String)throws->Void) throws {
        let mb = 1_048_576
        let dest = root.appendingPathComponent("limit-test")
        try FileManager.default.createDirectory(at:dest,withIntermediateDirectories:false)
        let paper = Paper(testFolder:dest)
        let url = root.appendingPathComponent("limits.physicsink")
        func reject(_ label:String, pdfs:[Int], extra:[(NotebookArchive.Kind,Int)] = [], orphan:Bool = false) throws {
            var pages = [Leaf]()
            var assets = [NotebookArchive.Entry]()
            for size in pdfs {
                let source = UUID()
                pages.append(orphan ? Leaf() : Leaf(source:source,number:1))
                assets.append(.init(kind:.pdf,owner:source,bytes:size))
            }
            for (kind,size) in extra {
                let page = Leaf()
                pages.append(page)
                assets.append(.init(kind:kind,owner:page.id,bytes:size))
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys,.withoutEscapingSlashes]
            let json = try encoder.encode(NotebookArchive.Manifest(version:1,pages:pages,selected:0,assets:assets))
            var header = Data("PHYINK\r\n".utf8), length = UInt32(json.count).bigEndian
            withUnsafeBytes(of:&length) { header.append(contentsOf:$0) }
            header.append(json)
            try header.write(to:url,options:.atomic)
            let output = try FileHandle(forWritingTo:url)
            try output.truncate(atOffset:UInt64(header.count + 32 + assets.reduce(0){$0 + $1.bytes}))
            try output.close()
            var issue = ""
            do { try paper.restore(from:url) } catch { issue = error.localizedDescription }
            try check(issue.contains("MiB") && paper.count == 1 && !paper.archiveInFlight, label)
        }
        try reject("ordinary PDF and assets cannot exceed the normal ceiling",
                   pdfs:[192*mb],extra:[(.drawing,32*mb),(.drawing,32*mb)])
        try reject("single PDF below the review threshold still enforces the 64 MiB extra budget",
                   pdfs:[255*mb-1],extra:[(.drawing,32*mb),(.drawing,32*mb)])
        try reject("two ordinary originals cannot share the large-PDF exception",pdfs:[128*mb,128*mb])
        try reject("one large original and one small original still have the normal ceiling",pdfs:[257*mb,1024])
        try reject("a large PDF needs a page that actually references it",pdfs:[257*mb],orphan:true)
        try reject("manifest and checksum also count against the 64 MiB allowance",
                   pdfs:[255*mb],extra:[(.drawing,32*mb),(.drawing,32*mb)])
        try reject("a single drawing is still limited to 32 MiB",pdfs:[257*mb],extra:[(.drawing,32*mb+1)])
        try reject("a single correction is still limited to 16 MiB",pdfs:[257*mb],extra:[(.corrections,16*mb+1)])
        try reject("a single lock file is still limited to 16 MiB",pdfs:[257*mb],extra:[(.fixed,16*mb+1)])
        try reject("a PDF one byte over 512 MiB is rejected",pdfs:[512*mb+1])
        try reject("container cannot exceed the physical ceiling",pdfs:[512*mb],extra:[(.drawing,32*mb),(.drawing,32*mb)])
    }

    // zsh tests/backup-probe.zsh --large-pdf. The optional disk-heavy fixture
    // writes a real PDF with a 257 MiB stream, in bounded chunks throughout.
    static func checkLargePDF(_ root:URL, smallPDF:URL, check:(Bool,String)throws->Void) async throws {
        let fm = FileManager.default
        let mb = 1_048_576
        let pdf = root.appendingPathComponent("LargeExam.pdf")
        func createOriginal() throws -> (Int, String) {
            try Data().write(to:pdf,options:.withoutOverwriting)
            let output = try FileHandle(forWritingTo:pdf)
            defer { try? output.close() }
            var hash = SHA256(), count = 0, offsets = [Int]()
            func write(_ data:Data) throws {
                try output.write(contentsOf:data)
                hash.update(data:data)
                count += data.count
            }
            func text(_ value:String) throws { try write(Data(value.utf8)) }
            func object(_ value:String) throws {
                offsets.append(count)
                try text("\(offsets.count) 0 obj\n\(value)\nendobj\n")
            }
            try text("%PDF-1.4\n")
            try object("<< /Type /Catalog /Pages 2 0 R >>")
            try object("<< /Type /Pages /Kids [3 0 R] /Count 1 >>")
            try object("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << >> /Contents 4 0 R >>")
            let ink = "0 g 24 24 100 15 re f\n"
            try object("<< /Length \(ink.utf8.count) >>\nstream\n\(ink)endstream")
            offsets.append(count)
            try text("5 0 obj\n<< /Length \(257*mb) >>\nstream\n")
            let block = Data(repeating:0x42,count:mb/4)
            for _ in 0..<(257*4) { try write(block) }
            try text("\nendstream\nendobj\n")
            let xref = count
            try text("xref\n0 6\n0000000000 65535 f \n")
            for offset in offsets { try text(String(format:"%010d 00000 n \n",offset)) }
            try text("trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n")
            try output.synchronize()
            return (count,hash.finalize().map { String(format:"%02x",$0) }.joined())
        }
        func fresh(_ name:String) throws -> Paper {
            let folder = root.appendingPathComponent(name)
            try fm.createDirectory(at:folder,withIntermediateDirectories:false)
            return Paper(testFolder:folder)
        }
        let (bytes,digest) = try createOriginal()
        let paper = try fresh("large-source")
        do {
            let review = try await InputReview.prepare([pdf],kind:.pdf)
            let count = try await paper.appendExamsInBackground(review)
            try check(count == 1 && bytes > 256*mb && review.accepted.first?.digest == digest &&
                      paper.totalPDFBytes == bytes, "real 257 MiB PDF imports with a verified fingerprint")
        }
        let strokes = PenFixture.sample()
        paper.canvas.drawing = strokes
        paper.canvasViewDrawingDidChange(paper.canvas)
        try paper.importPDF(smallPDF)
        let archive = root.appendingPathComponent("large.physicsink")
        var issue = ""
        do { try await paper.backupInBackground(to:archive) } catch { issue = error.localizedDescription }
        try check(issue.contains("256 MiB") && !fm.fileExists(atPath:archive.path),
                  "the same large exam cannot expand a two-exam backup")
        try await paper.backupInBackground(to:archive,pages:1..<2)
        let archiveBytes = try fm.attributesOfItem(atPath:archive.path)[.size] as! NSNumber
        try check(archiveBytes.intValue > bytes && archiveBytes.intValue - bytes <= 64*mb,
                  "large original and bounded extra data exported together")
        let receiver = try fresh("large-receiver")
        let restored = try await receiver.restoreInBackground(from:archive)
        receiver.go(1)
        let file = try receiver.sourceURL(receiver.book.pages[1].source!)
        let input = try FileHandle(forReadingFrom:file)
        defer { try? input.close() }
        var hash = SHA256(), actual = 0
        while let block = try autoreleasepool(invoking:{try input.read(upToCount:mb/4)}), !block.isEmpty {
            actual += block.count
            hash.update(data:block)
        }
        try check(restored == 1 && receiver.document?.title == "LargeExam" &&
                  receiver.canvas.drawing.strokes.count == strokes.strokes.count &&
                  receiver.totalPDFBytes == bytes && actual == bytes && receiver.knownPDFs == [digest] &&
                  hash.finalize().map { String(format:"%02x",$0) }.joined() == digest,
                  "large archive restores all original bytes, exam identity, and editable ink")
        let corrupt = try FileHandle(forUpdating:archive)
        let last = archiveBytes.uint64Value - 1
        try corrupt.seek(toOffset:last)
        let byte = try corrupt.read(upToCount:1)![0]
        try corrupt.seek(toOffset:last)
        try corrupt.write(contentsOf:Data([byte ^ 1]))
        try corrupt.close()
        issue = ""
        do { try await receiver.restoreInBackground(from:archive) } catch { issue = error.localizedDescription }
        try check(issue.contains("校验") && receiver.count == 2 && receiver.knownPDFs == [digest] &&
                  receiver.totalPDFBytes == bytes && !receiver.archiveInFlight,
                  "damaged large archive rolls back without replacing the restored original")
        print("LARGE PDF",bytes,"bytes; archive",archiveBytes,"bytes")
    }
}

@main struct BackupRunner {
    @MainActor static func main() async {
        do {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("BackupCheck-" + UUID().uuidString)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
            defer {try? FileManager.default.removeItem(at:folder)}
            try await Paper.backupChecks(folder)
        } catch {print("FAIL",error.localizedDescription);exit(1)}
    }
}

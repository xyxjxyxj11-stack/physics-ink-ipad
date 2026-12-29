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
        try rejects(replacing("pdf",Data("invalid PDF".utf8)),"non-PDF background")
        try rejects(replacing("drawing",Data("invalid drawing".utf8)),"invalid PKDrawing")
        try rejects(replacing("corrections",Data("{}".utf8)),"invalid manual correction file")
        try rejects(replacing("fixed",JSONEncoder().encode([frozen,frozen])),"duplicate locked identities")
        var bad=frozen
        bad.fragment.frame=CGRect(x: 1e25,y:0,width:1,height:1)
        try rejects(replacing("fixed",JSONEncoder().encode([bad])),"out-of-range locked geometry")
        bad=frozen
        bad.fragment.inkColor="url(external)"
        try rejects(replacing("fixed",JSONEncoder().encode([bad])),"invalid ink color")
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
        print("Passed \(count) local archive tests.")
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

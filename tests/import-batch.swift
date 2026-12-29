// zsh tests/backup-probe.zsh --batch. No real exam, user font or iPad needed.
import Foundation
import UIKit
import PencilKit

extension Paper {
    static func checkBatches(_ root: URL) async throws {
        let fm=FileManager.default
        var passed=0
        func check(_ ok:Bool,_ what:String)throws{
            guard ok else {throw InkError.problem("FAIL \(what)")}
            print("PASS",what);fflush(stdout);passed+=1
        }
        func rejects(_ name:String,_ perform:()throws->Void)throws{
            do {try perform()} catch {try check(true,name);return}
            throw InkError.problem("Unexpected success \(name)")
        }
        func dir(_ name:String)throws->URL{
            let url=root.appendingPathComponent(name)
            try fm.createDirectory(at:url,withIntermediateDirectories:false)
            return url
        }
        func makePaper(_ folder:URL, _ name:String, _ count:Int, _ seed:Int)throws->URL{
            let url=folder.appendingPathComponent(name+".pdf")
            try UIGraphicsPDFRenderer(bounds:CGRect(x:0,y:0,width:620,height:850)).writePDF(to:url){ctx in
                for n in 1...count {
                    var info=[String:Any]()
                    if n.isMultiple(of:2){info["Rotate"]=90}
                    ctx.beginPage(withBounds:CGRect(x:0,y:0,width:620,height:850),pageInfo:info)
                    let c=ctx.cgContext
                    c.setFillColor(UIColor.black.cgColor);c.fill(CGRect(x:seed*7,y:n+20,width:130,height:34))
                    for j in 0..<23{c.fill(CGRect(x:40,y:88+j*30,width:451,height:1))}
                }
            }
            return url
        }
        let folder=try dir("notebook"),a=Paper(testFolder:folder)
        let ink=PenFixture.sample()
        a.canvas.drawing=ink;a.canvasViewDrawingDidChange(a.canvas)
        try a.flush()
        let id=a.book.pages[0].id
        let drawing=try a.drawingURL(a.book.pages[0])
        let saved=try Data(contentsOf:drawing)
        let fileA=try makePaper(try dir("summer"),"WPH11",3,1)
        let fileB=try makePaper(try dir("winter"),"WPH11",2,2)
        let fileC=try makePaper(root,"WPH12",4,3)
        let other=root.appendingPathComponent("copy.pdf")
        try fm.copyItem(at:fileB,to:other)
        let bad=root.appendingPathComponent("invalid.pdf")
        try Data("not a pdf".utf8).write(to:bad)
        let empty=root.appendingPathComponent("empty.pdf")
        try Data().write(to:empty)
        let all=[fileA,bad,fileB,empty,other,fileC]
        var batch=try await InputReview.prepare(all,kind:.pdf)
        try check(batch.files.count==6 && batch.accepted.count==3 && batch.totalPages==9,"same names, different contents kept")
        try check(batch.files[4].repeated && !batch.files[4].selected && batch.files[4].valid,"duplicate opt-in")
        try check(!batch.files[1].valid && !batch.files[3].valid && batch.hasFailures,"corrupt and empty identified per item")
        try check(batch.accepted.allSatisfy{$0.preview != nil && $0.digest.count==64},"page one previews, content identifiers")
        try check(!batch.canSkipReview,"multi-file selection always reviewed")
        let individual=try await InputReview.prepare([fileC],kind:.pdf)
        try check(individual.canSkipReview,"one new valid PDF remains one action")
        let task=Task {try await InputReview.prepare(all,kind:.pdf){n,_ in
            if n==2 {withUnsafeCurrentTask{$0?.cancel()}}
        }}
        do { _=try await task.value;try check(false,"cancel preparation") }
        catch is CancellationError {try check(a.count==1 && a.index==0,"mid-selection cancellation changes nothing")}
        let missing=try await InputReview.prepare([fileA,fileC],kind:.pdf)
        try fm.removeItem(at:missing.folder.url(missing.files.last!.id))
        try rejects("second staged exam unavailable"){try a.appendExams(missing)}
        try check(try fm.contentsOfDirectory(atPath:folder.path).filter{$0.hasSuffix(".pdf")}.isEmpty && a.count==1,"no partial PDF committed")
        let index=try a.file,hold=root.appendingPathComponent("hold")
        try fm.moveItem(at:index,to:hold)
        try fm.createDirectory(at:index,withIntermediateDirectories:false)
        try rejects("index storage error after staging"){try a.appendExams(batch)}
        try fm.removeItem(at:index);try fm.moveItem(at:hold,to:index)
        try check(try fm.contentsOfDirectory(atPath:folder.path).filter{$0.hasSuffix(".pdf")}.isEmpty && a.count==1 && a.book.pages.count==1,"all hard links rolled back on write failure")
        try check(try Data(contentsOf:drawing)==saved && a.book.pages[0].id==id && a.hasInk,"original drawing and selected page preserved")
        batch.files.swapAt(0,5)
        batch.files[4].selected=true
        try check(try a.appendExams(batch)==11,"explicit second attempt is a separate exam")
        try check(a.index==1 && a.count==12 && a.document?.title=="WPH12" && a.document?.rows.count==4,"first in chosen order opens immediately")
        try check(a.exams.map(\.start)==[1,5,7,9] && a.exams.map(\.length)==[4,2,2,3],"independent exam ranges")
        try check(Set(a.exams.map(\.id)).count==4 && a.knownPDFs.count==3,"unique paper identities independent of digest")
        try check(a.exams.map(\.title)==["WPH12","WPH11","copy","WPH11（2）"],"same-named exams have distinct menu and sidebar titles")
        let repeated=try await InputReview.prepare([fileA],kind:.pdf,known:a.knownPDFs)
        try check(!repeated.canSkipReview && repeated.accepted.isEmpty && repeated.files[0].repeated,"known duplicate is reviewed")
        a.go(6)
        try check(a.document?.page==2 && a.document?.rows[1]==5 && a.document?.rows.count==2,"within-paper page numbering")
        try fm.removeItem(at:fileB)
        a.go(7)
        try check(a.document?.rows[1]==7 && a.document?.page==1,"independent of source after import")
        try a.flush()
        let cold=Paper(testFolder:folder)
        try check(cold.index==7 && cold.exams.map(\.title)==a.exams.map(\.title) && cold.knownPDFs==a.knownPDFs,"catalog survives restart")
        cold.go(0)
        try check(try Data(contentsOf:drawing)==saved && cold.drawing.strokes.count==ink.strokes.count,"opening and switching never alters original")
        let archive=root.appendingPathComponent("roundtrip.physicsink")
        try cold.backup(to:archive)
        let restored=Paper(testFolder:try dir("restore"))
        try restored.restore(from:archive)
        try check(restored.count==13 && restored.exams.map(\.length)==[4,2,2,3] && restored.knownPDFs==cold.knownPDFs && restored.totalPDFBytes==cold.totalPDFBytes,"metadata and editable copies roundtrip")
        let web=URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("物理板书.swiftpm/Assets/Web")
        let first=web.appendingPathComponent("ZhiMangXing-Regular.ttf")
        let faces=[first,URL(fileURLWithPath:ProcessInfo.processInfo.environment["BATCH_FONT"]!),
                   first,web.appendingPathComponent("LibreBaskerville-Regular.ttf")]
        do{ _=try await InputReview.prepare(faces,kind:.font);try check(false,"no rights")}
        catch is InkError{try check(true,"font selection refused before consent")}
        let fonts=try await InputReview.prepare(faces,kind:.font,authorized:true)
        try check(fonts.accepted.count==2 && !fonts.files[2].valid && !fonts.files[3].valid && fonts.accepted.allSatisfy{$0.preview != nil},"batch font previews, duplicates and script checks")
        try rejects("font review cannot enter exam archive"){try a.appendExams(fonts)}
        let fontRoot=try dir("approved")
        let prior=fontRoot.appendingPathComponent(InkRenderer.approvedCopy)
        let ignored=fontRoot.appendingPathComponent("Chinese.font")
        try fm.copyItem(at:first,to:ignored)
        try check(try FaceShelf.read(fontRoot).faces.isEmpty,"unconfirmed legacy font stays inactive")
        let interrupted=try await InputReview.prepare([first,faces[1]],kind:.font,authorized:true)
        try fm.removeItem(at:interrupted.folder.url(interrupted.files[1].id))
        try rejects("second staged font unavailable"){_=try FaceShelf().installing(interrupted,in:fontRoot)}
        try check(try fm.contentsOfDirectory(atPath:fontRoot.path)==["Chinese.font"],"no partial font import survives rollback")
        try fm.copyItem(at:first,to:prior)
        let previous=try FaceShelf.read(fontRoot)
        try check(previous.faces.count==1 && previous.faces[0].legacy,"approved version-one font migration")
        let review=try await InputReview.prepare([first,faces[1]],kind:.font,known:Set(previous.faces.map(\.id)),authorized:true)
        try check(review.accepted.count==1 && !review.files[0].valid,"existing approved font cannot be added twice")
        let entry=review.accepted[0]
        let newFace=UserFace(id:entry.digest,title:entry.title,legacy:false)
        let dest=newFace.url(in:fontRoot)
        try Data("interrupted".utf8).write(to:dest)
        try rejects("mismatched unpublished font copy"){_=try previous.installing(review,in:fontRoot)}
        let afterFailure=try FaceShelf.read(fontRoot)
        try check(afterFailure.faces==previous.faces && afterFailure.active==previous.active,"failed install retains approved choice")
        try fm.removeItem(at:dest)
        try fm.copyItem(at:faces[1],to:dest)
        var complete=try previous.installing(review,in:fontRoot)
        try check(complete.faces==previous.faces+[newFace] && complete.active==newFace.id,"reuse an identical copy after interruption")
        try complete.remove(newFace,in:fontRoot)
        try check(!fm.fileExists(atPath:dest.path) && fm.fileExists(atPath:prior.path) && complete.faces==previous.faces,"remove just the chosen font")
        try complete.remove(previous.faces[0],in:fontRoot)
        try check(try FaceShelf.read(fontRoot).faces.isEmpty && fm.fileExists(atPath:ignored.path),"removing last approved font cannot revive an old unconfirmed font")
        let exams=try (1...5).map {try makePaper(root,"Paper \($0)",24,$0)}
        let t0=ProcessInfo.processInfo.systemUptime
        let stack=try await InputReview.prepare(exams,kind:.pdf)
        let t1=ProcessInfo.processInfo.systemUptime
        try check(try cold.appendExams(stack)==120 && cold.document?.rows.count==24 && cold.exams.count==9,"five 24-page exams")
        let t2=ProcessInfo.processInfo.systemUptime
        print(String(format:"BATCH 5 x 24 synthetic pages, review %.1f ms, commit incl. first page %.1f ms",(t1-t0)*1000,(t2-t1)*1000))
        if let source=ProcessInfo.processInfo.environment["BATCH_SCANS"] {
            let location=URL(fileURLWithPath:source,isDirectory:true)
            let files=try fm.contentsOfDirectory(at:location,includingPropertiesForKeys:nil).sorted{$0.path<$1.path}
            let book=Paper(testFolder:try dir("scanned-notebook"))
            let t0=ProcessInfo.processInfo.systemUptime
            let exams=try await InputReview.prepare(files,kind:.pdf)
            let t1=ProcessInfo.processInfo.systemUptime
            try check(exams.totalPages==96 && exams.accepted.allSatisfy{$0.pages==24 && $0.preview != nil},"all image-only covers and page counts")
            try check(try book.appendExams(exams)==96 && book.exams.count==4 && book.index==1,"scanned papers open in order")
            let t2=ProcessInfo.processInfo.systemUptime
            book.go(96)
            try check(book.document?.title=="Exam 4" && book.document?.page==24 && !book.hasInk,"reach final scanned page without reading it as handwriting")
            let t3=ProcessInfo.processInfo.systemUptime
            print(String(format:"SCANS 4 x 24 pages / %.1f MiB / review %.1f ms / commit with first page %.1f ms / open last %.1f ms",
                         Double(book.totalPDFBytes)/1048576,(t1-t0)*1000,(t2-t1)*1000,(t3-t2)*1000))
        }
        print("PASS \(passed) batch tests")
    }
}
@main struct BatchRunner{
    @MainActor static func main() async{
        do{
            let folder=FileManager.default.temporaryDirectory.appendingPathComponent("Batch-"+UUID().uuidString)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
            defer{try? FileManager.default.removeItem(at:folder)}
            try await Paper.checkBatches(folder)
        }catch{print("FAIL",error.localizedDescription);exit(1)}
    }
}

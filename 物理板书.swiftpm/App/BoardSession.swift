import SwiftUI
import UIKit
import PencilKit

extension InkPage {
    var parts:[Fragment] {Array(rows.joined())}
    mutating func replace(_ fragment:Fragment) {
        for r in rows.indices {
            if let j=rows[r].firstIndex(where:{$0.id==fragment.id}) {
                rows[r][j]=fragment; return
            }
        }
    }
    func markingFailures(_ result:RenderResult) -> Self {
        var marked=self
        for var v in parts where result.failed.contains(v.id.uuidString) {
            v.note="未能排版，已保留笔迹"; marked.replace(v)
        }
        return marked
    }
}

/// Store only explicit corrections, never the output of a previous recognition task.
/// Require both the original ink pixels and their location to still match.
struct Corrections:Codable {
    var values=[Fragment]()
    func apply(to source:InkPage)->InkPage {
        var dest=source
        for f in source.parts {
            guard var v=values.last(where:{Self.matches($0,f)}) else {continue}
            v.id=f.id; v.frame=f.frame; dest.replace(v)
        }
        return dest
    }
    mutating func record(_ v:Fragment){
        values.removeAll{Self.matches($0,v)}
        values.append(v)
        if values.count>124 {values.removeFirst(values.count-124)}
    }
    static func matches(_ a:Fragment,_ b:Fragment)->Bool {
        !a.source.isEmpty && a.source==b.source &&
        abs(a.frame.midX-b.frame.midX)<0.003 && abs(a.frame.midY-b.frame.midY)<0.003
    }
    static func file(_ id:String)throws -> URL {
        let name=String(id.filter{$0.isLetter || $0.isNumber || $0=="-" || $0=="_"})
        guard !name.isEmpty else {throw InkError.problem("无法保存本页校对内容。")}
        return try Assets.userFolder().appendingPathComponent("check-\(name).json")
    }
}

@MainActor final class BoardSession:ObservableObject {
    let paper=Paper()
    let engine=PageEngine(assets:Assets.root)
    let renderer=InkRenderer()
    @Published var page=InkPage(rows:[])
    @Published var checking=false
    @Published var waiting=false
    @Published var raw=false {didSet {if raw != oldValue {paper.show(printed,raw:raw)}}}
    @Published var errorMessage:String?
    @Published var quickEdit:Fragment?
    @Published var status="直接书写，停笔后自动排版"
    @Published var fontLabel=""
    @Published var delay:Double=0.85 {didSet {UserDefaults.standard.set(delay,forKey:"pause")}}
    @Published var cellMode=CellMode.auto {didSet {
        UserDefaults.standard.set(cellMode.rawValue,forKey:"cellMode")
        paper.showsScriptGuides=cellMode.math
        if cellMode != oldValue && paper.usesGrid && paper.hasInk {changed(immediate:true)}
    }}
    @Published var assist=true {didSet {
        UserDefaults.standard.set(assist,forKey:"assist")
        if assist != oldValue {changed(immediate:true)}
    }}
    @Published var pencilOnly=true {didSet {
        UserDefaults.standard.set(pencilOnly,forKey:"pencilOnly")
        paper.pencilOnly=pencilOnly
    }}
    @Published var eraser=false {didSet {paper.eraser=eraser}}
    @Published var marker=false {didSet {paper.marker=marker}}
    enum Tool {case writing,marker,eraser}
    func select(_ tool:Tool) {
        eraser=tool == .eraser
        marker=tool == .marker
        if !pending {status=marker ? "记号笔不参与识别":eraser ? "完全擦掉原笔画才删除":"停笔后原位排版"}
    }
    private var job:Task<Void,Never>?
    private var pageID=""
    private var edits=Corrections()
    private var fixed=LockedInk()
    private var printed:RenderResult?
    private var generation=0
    private var lastWriting:PKDrawing?
    private var connected=false
    var pending:Bool {checking || waiting}
    init(){
        let defaults=UserDefaults.standard
        defaults.register(defaults:["pause":0.85,"assist":true,"pencilOnly":true])
        cellMode=CellMode(rawValue:defaults.string(forKey:"cellMode") ?? "") ?? .auto
        paper.showsScriptGuides=cellMode.math
        delay=max(0.45,min(2.5,defaults.double(forKey:"pause")))
        assist=defaults.bool(forKey:"assist")
        pencilOnly=defaults.bool(forKey:"pencilOnly")
        paper.pencilOnly=pencilOnly
        fontLabel=renderer.fontLabel
    }
    func connect(){
        if connected {return};connected=true
        paper.onBegin={ [weak self] in
            self?.interrupt()
            self?.status="书写中"
        }
        paper.onFingerTap={ [weak self] point in
            guard let self,!self.pending,self.quickEdit==nil,!self.raw else {return}
            let margin=CGSize(width:9/self.paper.size.width,height:9/self.paper.size.height)
            let hits=self.page.parts.filter{
                $0.frame.insetBy(dx:-margin.width,dy:-margin.height).contains(point)
            }
            self.quickEdit=hits.min { first,second in
                if first.frame.contains(point) != second.frame.contains(point) {return first.frame.contains(point)}
                return abs(first.frame.midY-point.y)<abs(second.frame.midY-point.y)
            }
        }
        paper.onChange={ [weak self] in self?.changed() }
        paper.onError={ [weak self] message in self?.errorMessage=message }
        changed(immediate:true)
        if !paper.hasInk {runCheck()}
    }
    func interrupt(){
        generation += 1
        job?.cancel();job=nil;waiting=false;checking=false
    }
    private func resetPage(){
        page=InkPage(rows:[]);printed=nil
        paper.show(nil,raw:raw)
    }
    func changed(immediate:Bool=false){
        interrupt()
        let id=paper.pageID
        if id != pageID {
            pageID=id
            lastWriting=nil
            fixed=LockedInk.load(pageID:id)
            resetPage()
            edits=(try? JSONDecoder().decode(Corrections.self,from:Data(contentsOf:Corrections.file(id)))) ?? Corrections()
        }
        if !immediate,let lastWriting,lastWriting==paper.handwriting {
            status=marker ? "已标记，原字不变":"已保留原位排版"
            return
        }
        guard paper.hasInk else {
            lastWriting=nil
            fixed.clear()
            do {try fixed.save()} catch {errorMessage=error.localizedDescription}
            resetPage()
            status=paper.isPDF ? "只排新写的笔迹，保留原题" : "直接书写，停笔后自动排版"
            return
        }
        waiting=true; status=immediate ? "准备排版" : "等待停笔"
        let ticket=generation
        job=Task { [weak self] in
            guard let self else {return}
            do {
                if !immediate && !eraser {try await Task.sleep(nanoseconds:UInt64(delay*1_000_000_000))}
                try Task.checkCancellation()
                checking=true;waiting=false;status="正在本机识别"
                let source=try paper.snapshot()
                let strokes=StrokeMap(drawing:paper.handwriting,size:paper.size)
                let fresh=fixed.remaining(source,strokes:strokes)
                try fixed.save()
                let result:InkPage
                if fresh.inkBox(below:195)==nil {result=InkPage(rows:[])}
                else if paper.usesGrid {
                    let grid=CellGrid(size:paper.size,step:paper.gridStep)
                    let occupied=Set(fixed.current.compactMap{$0.fragment.cell})
                    result=try await engine.parseCells(fresh,grid:grid,mode:cellMode,fixed:occupied,assist:assist)
                } else {result=try await engine.parse(fresh,assist:assist)}
                try Task.checkCancellation()
                guard ticket==generation,id==paper.pageID else {return}
                let retained=fixed.merge(result,source:fresh)
                try await present(strokes.colored(edits.apply(to:retained)),ticket:ticket)
                if ticket==generation {runCheck()}
            } catch is CancellationError {
                if ticket==generation {checking=false;waiting=false;status="笔迹已保留"}
            } catch {
                if ticket==generation {
                    checking=false;waiting=false;resetPage()
                    status="已保留笔迹";errorMessage=error.localizedDescription
                }
            }
        }
    }
    private func present(_ next:InkPage,ticket:Int) async throws {
        guard ticket==generation else {return}
        let result:RenderResult?
        if next.parts.contains(where:{$0.kind != .ink}) {
            result=try await renderer.render(next,size:paper.size)
        } else {result=nil}
        try Task.checkCancellation()
        guard ticket==generation else {return}
        lastWriting=paper.handwriting
        printed=result;page=result.map{next.markingFailures($0)} ?? next
        paper.show(result,raw:raw)
        if let result {
            fixed.accept(result.items,strokes:StrokeMap(drawing:paper.handwriting,size:paper.size))
            do {try fixed.save()} catch {errorMessage=error.localizedDescription}
        }
        fontLabel=renderer.fontLabel
        checking=false;waiting=false
        let n=result?.items.count ?? 0
        status=next.truncated ? "本页较密，未处理部分保留笔迹" :
            ((next.outsideGrid ?? 0)>0 ? "斜排、跨格或格外笔迹已保留" :
              (n>0 ? "已原位排版 \(n) 处" : "已保留原笔迹"))
    }
    func correct(_ v:Fragment) {
        guard page.parts.contains(where:{$0.id==v.id}) else {return}
        interrupt()
        var edited=page
        edited.replace(v)
        checking=true;status="更新排版"
        let ticket=generation
        job=Task { [weak self] in
            guard let self else {return}
            do {
                try await present(edited,ticket:ticket)
                guard ticket==generation else {return}
                if v.kind == .ink {
                    fixed.accept([v],strokes:StrokeMap(drawing:paper.handwriting,size:paper.size))
                    try fixed.save()
                }
                edits.record(v)
                try JSONEncoder().encode(edits).write(to:Corrections.file(pageID),options:.atomic)
            } catch is CancellationError {} catch {
                if ticket==generation {checking=false;status="请核对本页";errorMessage=error.localizedDescription}
            }
        }
    }
    func importFont(_ file:URL) {
        Task {
            do {
                let access=file.startAccessingSecurityScopedResource()
                defer {if access {file.stopAccessingSecurityScopedResource()}}
                let size=try file.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
                guard size<36_000_000 else {throw InkError.problem("请选择小于 36 MB 的字体文件。")}
                let data=try Data(contentsOf:file)
                try await renderer.useFont(data)
                fontLabel=renderer.fontLabel;changed(immediate:true)
            } catch {errorMessage=error.localizedDescription}
        }
    }
    func acceptPDF(_ url:URL){
        do {try paper.importPDF(url)}
        catch {errorMessage=error.localizedDescription}
    }
    func inactive(){paper.save()}
    func memoryPressure(){Task {await engine.release()}}
    // This reads only a bundled artificial worksheet. No user strokes are part of the report.
    private var completedCheck=false
    private func runCheck() {
        guard !completedCheck else {return}
        let report=URL.documentsDirectory.appendingPathComponent("InkCheck.json")
        let build=Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "dev"
        guard ProcessInfo.processInfo.arguments.contains("--ink-check") ||
              (UserDefaults.standard.string(forKey:"checkedBuild") != build) else {return}
        let ticket=generation
        job=Task { [weak self] in
            guard let self else {return}
            var checks:[String:Any]=["build":build,"fixture":"Trial.png"]
            do {
                let test=try Gray.decode(Data(contentsOf:Assets.root.appendingPathComponent("Trial.png")))
                let start=Date()
                let p=try await engine.parse(test,assist:true)
                try Task.checkCancellation()
                let r=try await renderer.render(p,size:CGSize(width:test.width,height:test.height))
                let strings=r.items.map(\.value)
                let measured=max(0,Date().timeIntervalSince(start))
                let sheetChecks=try Paper.selfCheck()
                checks["paper"]=sheetChecks
                let pins=try LockedInk.selfCheck()
                checks["locked"]=pins
                let entries=EquationBook.shared.entries
                let formulas=EquationIndex(EquationBook.shared)
                let data=entries.filter{$0.unit=="DATA"}
                let ial=entries.filter{["U1","U2","U4","U5"].contains($0.unit)}
                let safe=formulas.adjust("F=Ma",ocr:"F=ma").tex=="F=Ma" &&
                    formulas.adjust("E=mc^{3}",ocr:"E=mc²").tex=="E=mc^{3}" &&
                    formulas.adjust("V=IR",ocr:"V=IR").tex=="V=IR"
                checks["library"]=["total":entries.count,"ial":ial.count,"data":data.count,
                                   "variants":entries.reduce(0){$0+$1.aliases.count}]
                checks["greek"]=GreekSymbols.palette.count
                checks["safeEquations"]=safe
                let headers=safe && ial.count>=100 && data.count>=14 && GreekSymbols.palette.count>=48
                checks["bilingual"]=strings.contains("初速度") && strings.contains("Initial velocity")
                checks["scripts"]=strings.contains{$0.contains("_{0}") && $0.contains("^{2}")}
                checks["negativeExponent"]=strings.contains{$0.contains("^{-2}")}
                checks["latinFont"]=UIFont(name:"Baskerville-Italic",size:18) != nil
                checks["rows"]=p.rows.count;checks["typeset"]=r.items.count;checks["failed"]=r.failed.count
                checks["seconds"]=measured
                try Task.checkCancellation()
                let sample=try PenFixture.pixels()
                let penPage=try await engine.parse(sample,assist:true)
                let penPDF=try await renderer.render(penPage,size:CGSize(width:1194,height:834))
                let exact=zip(penPDF.items,PenFixture.answers).filter{$0.value==$1}.count
                checks["pencilFormulas"]=penPDF.items.map(\.value)
                checks["pencilExact"]=exact
                checks["pencilRendered"]=penPDF.items.count
                try Task.checkCancellation()
                let gridSize=CGSize(width:1194,height:834)
                let grid=CellGrid(size:gridSize,step:52)
                var bitmap=UIImage()
                UITraitCollection(userInterfaceStyle:.light).performAsCurrent {
                    bitmap=PenFixture.gridSample().image(from:CGRect(origin:.zero,size:gridSize),scale:2304/1194)
                }
                guard let cg=bitmap.cgImage else {throw InkError.problem("无法生成格纸自检。")}
                let gridPage=try await engine.parseCells(Gray(image:cg),grid:grid,mode:.physics)
                let gridPrint=try await renderer.render(gridPage,size:gridSize)
                let expected=["v","0","2","x","2","F","=","m","a",#"\omega"#,"+",#"\Delta"#,#"\theta"#,"+"]
                let gridValues=gridPrint.items.map(\.value)
                let gridPass=gridValues==expected && gridPrint.failed.isEmpty &&
                    gridPrint.items.allSatisfy { f in
                        guard let cell=f.cell else {return false}
                        return f.frame==grid.frame(cell.at,slot:cell.slot)
                    }
                checks["grid"]=gridPass
                checks["gridSymbols"]=gridValues
                let verified=["bilingual","scripts","negativeExponent","latinFont"].allSatisfy{checks[$0] as? Bool==true}
                checks["success"]=r.items.count==13 && r.failed.isEmpty && verified &&
                    !sheetChecks.values.contains(false) && !pins.values.contains(false) && headers && gridPass && penPDF.items.count==5 && exact==5
            } catch is CancellationError {return}
            catch {checks["failure"]=error.localizedDescription;checks["success"]=false}
            guard generation==ticket else {return}
            completedCheck=true
            if let data=try? JSONSerialization.data(withJSONObject:checks,options:[.sortedKeys,.prettyPrinted]){
                try? data.write(to:report,options:.atomic)
                if checks["success"] as? Bool==true {UserDefaults.standard.set(build,forKey:"checkedBuild")}
            }
        }
    }
}

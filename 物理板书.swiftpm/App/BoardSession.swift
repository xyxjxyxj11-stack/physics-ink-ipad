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
    // The copy operation cannot reproduce raw handwriting. A missing
    // exponent or limit must never silently become a different equation.
    static var layoutFailureNote:String {"未能排版，已保留笔迹"}
    var incompleteTranscription:Bool {
        truncated || (outsideGrid ?? 0)>0 || rows.contains { row in
            row.contains { $0.kind == .ink || $0.note == Self.layoutFailureNote }
        }
    }
    func markingFailures(_ result:RenderResult) -> Self {
        var marked=self
        for var v in parts where result.failed.contains(v.id.uuidString) {
            v.note=Self.layoutFailureNote; marked.replace(v)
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
            // A correction owns the content. The current recognition pass
            // owns its geometry, including freshly assigned column keys.
            v.id=f.id; v.frame=f.frame; v.inkFrame=f.inkFrame
            v.vertical=f.vertical; v.columnID=f.columnID; v.columnWord=f.columnWord
            dest.replace(v)
        }
        return dest
    }
    mutating func record(_ v:Fragment){
        values.removeAll{$0.id==v.id || Self.matches($0,v)}
        values.append(v)
        if values.count>124 {values.removeFirst(values.count-124)}
    }
    static func matches(_ a:Fragment,_ b:Fragment)->Bool {
        guard !a.source.isEmpty,a.source==b.source else {return false}
        // A new letter can have the same raster as an erased one. In grid
        // mode an explicit correction belongs to its own physical strokes.
        if a.cell != nil || b.cell != nil {
            return a.id==b.id && a.cell==b.cell && a.originalFrame==b.originalFrame
        }
        return abs(a.frame.midX-b.frame.midX)<0.003 && abs(a.frame.midY-b.frame.midY)<0.003
    }
    static func file(_ id:String)throws -> URL {
        let name=String(id.filter{$0.isLetter || $0.isNumber || $0=="-" || $0=="_"})
        guard !name.isEmpty else {throw InkError.problem("无法保存本页校对内容。")}
        return try Assets.userFolder().appendingPathComponent("check-\(name).json")
    }
}

enum DocumentTab: String, CaseIterable, Identifiable {
    case thumbnails = "缩略图", chapters = "章节", paragraphs = "段落"
    var id: String { rawValue }
}

@MainActor final class BoardSession:ObservableObject {
    let paper=Paper()
    let engine=PageEngine(assets:Assets.root)
    let renderer=InkRenderer()
    @Published var page=InkPage(rows:[])
    @Published var checking=false
    @Published var waiting=false
    @Published var raw=false {didSet {if raw != oldValue {paper.show(printed,raw:showingOriginal)}}}
    @Published var errorMessage:String?
    @Published var quickEdit:Fragment?
    @Published var status="直接书写，停笔后自动排版"
    @Published var fontLabel=""
    @Published private(set) var englishFace=NoteFace.standard
    var englishLabel:String {
        if renderer.usingPersonalEnglish,let face=renderer.activeEnglishFace {return face.title}
        return englishFace.title
    }
    @Published private(set) var printWeight=PrintWeight.regular
    @Published var controlsExpanded=false
    @Published var browsingPDF=false
    @Published var documentTab=DocumentTab.thumbnails
    @Published var delay:Double=0.85 {
        didSet {UserDefaults.standard.set(delay,forKey:"pause")}
    }
    @Published var adaptive=true {
        didSet {UserDefaults.standard.set(adaptive ? "auto":"manual",forKey:"pauseStyle")}
    }
    private var rhythm=WritingRhythm()
    private var personal=PersonalInk()
    private var inputModes=[UUID:CellMode]()
    private var learningRevision=0
    @Published private(set) var learnedCount=0
    @Published var learnLocally=true {
        didSet {
            learningRevision+=1
            UserDefaults.standard.set(learnLocally,forKey:"learnLocalInk")
        }
    }
    func clearLearning() {
        learningRevision+=1
        do {
            try personal.clear()
            learnedCount=personal.count
        } catch {errorMessage="暂时无法清除本机字形记录，请稍后重试。"}
    }
    var effectiveDelay:Double {
        adaptive ? rhythm.wait(mode:cellMode,onGrid:paper.usesGrid,mixed:mixedScripts):delay
    }
    @Published var guideLines=true {
        didSet {
            UserDefaults.standard.set(guideLines,forKey:"guideLines")
            updateRuling()
        }
    }
    private func updateRuling() {
        paper.ruling=guideLines && !sketchOnly && !formulaEnabled && cellMode == .english ? .english:nil
    }
    @Published private(set) var sketchOnly=false
    @Published private(set) var mixedScripts=false
    private var changingTools=false
    @Published var cellMode=CellMode.auto {didSet {
        if !changingTools {
            sketchOnly=false
            if cellMode.math {mixedScripts=false}
        }
        persistRecognition()
        if cellMode != oldValue && !changingTools && (paper.usesGrid || paper.hasLocalBands) && paper.hasInk {changed(immediate:true)}
    }}
    var chineseEnabled:Bool {!sketchOnly && (cellMode == .chinese || cellMode == .auto)}
    var englishEnabled:Bool {!sketchOnly && (cellMode == .english || cellMode == .auto)}
    var formulaEnabled:Bool {!sketchOnly && (cellMode.math || mixedScripts)}
    // A placement is a draft. Canceling it must leave the four language
    // switches and the pen used for a pending stroke unchanged.
    var formulaSwitchOn:Bool {
        if case .add(let band)=paper.placement,band.kind == .math {return true}
        return formulaEnabled
    }
    var drawingOnly:Bool {sketchOnly && !paper.integralEnabled}
    private func persistRecognition() {
        let store=UserDefaults.standard
        store.set(cellMode.rawValue,forKey:"cellMode")
        store.set(mixedScripts,forKey:"mixedScripts")
        store.set(sketchOnly,forKey:"sketchOnly")
        paper.showsScriptGuides=formulaEnabled
        paper.onlyTemplateInk = !sketchOnly && cellMode.math
        paper.sketching=sketchOnly
        updateRuling()
    }
    private func applyRecognition(_ mode:CellMode,mixed:Bool=false,sketch:Bool=false) {
        changingTools=true
        sketchOnly=sketch
        mixedScripts=mixed && !mode.math && !sketch
        cellMode=mode
        changingTools=false
        // Pending ink belongs to the selection used at pen lift. A switch
        // changes the next stroke, never a pending or already locked glyph.
        if !pending {
            status=drawingOnly ? "纯手写，保留图形":sketchOnly ? "只识别积分号格":"停笔后原位排版"
        }
    }
    enum RecognitionSwitch {case chinese,english,formula,integral}
    func toggle(_ item:RecognitionSwitch) {
        if item == .integral {
            if !paper.integralEnabled {prepareTemplate()}
            paper.toggleIntegral()
            if sketchOnly && !pending {status=drawingOnly ? "纯手写，保留图形":"只识别积分号格"}
            return
        }
        if item == .formula && !paper.usesGrid && !formulaEnabled {
            // Free handwriting already recognises equations. The formula
            // control only offers an optional local guide, never a whole grid.
            if case .add(let band)=paper.placement,band.kind == .math {
                paper.cancelPlacement()
            } else {
                prepareTemplate()
                paper.beginPlacement(.add(FormulaBand(start:.init(row:0,col:0),kind:.math)))
            }
            return
        }
        var cn=chineseEnabled,en=englishEnabled,math=formulaEnabled
        switch item {
        case .chinese: cn.toggle()
        case .english: en.toggle()
        case .formula: math.toggle()
        case .integral: return
        }
        let off = !cn && !en && !math
        let mode:CellMode=off ? .auto:cn && en ? .auto:cn ? .chinese:en ? .english:.physics
        applyRecognition(mode,mixed:math && (cn || en),sketch:off)
        if off && paper.placement == nil { select(.writing) }
    }
    func preferGreek(_ value:Bool) {
        let store=UserDefaults.standard
        if value {
            guard cellMode != .greek else {return}
            store.set(cellMode.rawValue,forKey:"beforeGreek")
            store.set(mixedScripts,forKey:"mixedBeforeGreek")
            store.set(sketchOnly,forKey:"sketchBeforeGreek")
            applyRecognition(.greek)
        } else if cellMode == .greek {
            let saved=CellMode(rawValue:store.string(forKey:"beforeGreek") ?? "") ?? .auto
            applyRecognition(saved == .greek ? .auto:saved,mixed:store.bool(forKey:"mixedBeforeGreek"),
                             sketch:store.bool(forKey:"sketchBeforeGreek"))
        }
    }
    func prepareTemplate() {
        // Placement suspends canvas input. Keep the current tool until the
        // target is valid, so cancelling is a true no-op even from the lasso.
        quickEdit=nil
    }
    // Stored as short, known identifiers so fonts and personal files cannot
    // enter the favourites list. The current face is always first.
    @Published private(set) var recentEnglish=[NoteFace]()
    var recentPersonalEnglish:UserFace? {
        guard renderer.usingPersonalEnglish || UserDefaults.standard.bool(forKey:"recentPersonalEnglish") else {return nil}
        return renderer.activeEnglishFace
    }
    @Published private(set) var naturalEnglish=false
    func setNaturalEnglish(_ enabled:Bool) {
        guard naturalEnglish != enabled else {return}
        naturalEnglish=enabled
        renderer.naturalEnglish=enabled
        UserDefaults.standard.set(enabled,forKey:"naturalEnglish")
        refreshLayout()
    }
    func visualFrame(_ item:Fragment)->CGRect {
        printed?.projected[item.id] ?? item.frame
    }
    private func noteRecent(_ face:NoteFace) {
        let store=UserDefaults.standard
        let names=(store.string(forKey:"recentFaces") ?? "").split(separator:"|").map(String.init)
        var list=[face]
        for id in names+[NoteFace.standard.id,"Caveat-Regular","CormorantGaramond-LightItalic"] {
            if list.count<3,let option=NoteFace.all.first(where:{$0.id==id}),!list.contains(option) {list.append(option)}
        }
        recentEnglish=list
        store.set(list.map(\.id).joined(separator:"|"),forKey:"recentFaces")
    }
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
    @Published private(set) var lasso=false
    // Grouped type can sit far from its ink. Erase and move the source,
    // then restore the user's display preference when leaving that tool.
    var editingOriginal:Bool {
        lasso || (eraser && printed?.composites.contains(where:{$0.word || $0.items.count>1})==true)
    }
    var showingOriginal:Bool {raw || editingOriginal}
    enum Tool {case writing,marker,eraser,lasso}
    func select(_ tool:Tool) {
        quickEdit=nil
        paper.cancelPlacement()
        let showingBefore=showingOriginal
        lasso = tool == .lasso
        paper.lasso = lasso
        eraser=tool == .eraser
        marker=tool == .marker
        if showingBefore != showingOriginal { paper.show(printed,raw:showingOriginal) }
        if !pending {
            status=marker ? "记号笔不参与识别":eraser ? "完全擦掉原笔画才删除":
                drawingOnly ? "纯手写，保留图形":sketchOnly ? "只识别积分号格":"停笔后原位排版"
        }
    }
    private var job:Task<Void,Never>?
    private var preparation:Task<Void,Never>?
    private var pageID=""
    private var edits=Corrections()
    private var editsDirty=false, editsProtected=false
    private var fixed=LockedInk()
    private var printed:RenderResult?
    // Only the immediately preceding, already verified layout on this sheet.
    // Deleting a newly added script or undoing an edit often returns exactly
    // to it. Never infer an identity from similar-looking strokes or text.
    private var priorPrint:(rows:[[Fragment]],bands:[FormulaBand],size:CGSize,output:RenderResult)?
    private var generation=0
    private var lastWriting:PKDrawing?
    private var printedBands=[FormulaBand]()
    private var justMoved=false
    private var connected=false
    var pending:Bool {checking || waiting}
    init(){
        let defaults=UserDefaults.standard
        defaults.register(defaults:["pause":0.85,"assist":true,"pencilOnly":true,"guideLines":true,"learnLocalInk":true])
        // Do not publish or re-save a partially hydrated group of switches.
        let initial=CellMode(rawValue:defaults.string(forKey:"cellMode") ?? "") ?? .auto
        let drawing=defaults.bool(forKey:"sketchOnly") && initial != .greek
        _cellMode=Published(initialValue:initial)
        mixedScripts=defaults.bool(forKey:"mixedScripts") && !initial.math && !drawing
        sketchOnly=drawing
        delay=max(0.20,min(2.5,defaults.double(forKey:"pause")))
        if let preference=defaults.string(forKey:"pauseStyle") {adaptive=preference=="auto"}
        else {adaptive=abs(delay-0.85)<0.001}
        learnedCount=personal.count
        learnLocally=defaults.bool(forKey:"learnLocalInk")
        guideLines=defaults.bool(forKey:"guideLines")
        persistRecognition()
        assist=defaults.bool(forKey:"assist")
        pencilOnly=defaults.bool(forKey:"pencilOnly")
        paper.pencilOnly=pencilOnly
        englishFace=NoteFace.named(defaults.string(forKey:"englishNoteFace"))
        renderer.english=englishFace
        if defaults.bool(forKey:"usePersonalEnglish"),let active=renderer.activeEnglishFace {
            do {try renderer.selectUserEnglishFace(active)}
            catch {storageNotice("个人英文字体暂不可用，已保留原笔迹和内置字体。")}
        }
        printWeight=PrintWeight(rawValue:defaults.string(forKey:"typesetWeight") ?? "") ?? .regular
        renderer.weight=printWeight
        naturalEnglish=defaults.bool(forKey:"naturalEnglish")
        renderer.naturalEnglish=naturalEnglish
        if let saved=defaults.string(forKey:"hanNoteFace") {
            renderer.selectChinese(saved=="personal" && renderer.hasPersonalFont ? nil:HanFace.named(saved) ?? .standard)
        } else if renderer.activeFace?.legacy == true {renderer.selectChinese(nil)}
        noteRecent(englishFace)
        fontLabel=renderer.fontLabel
    }
    func connect(){
        if connected {return};connected=true
        paper.onPlacementCommitted={ [weak self] band in
            guard let self else {return}
            if self.eraser || self.marker || self.lasso {self.select(.writing)}
            guard let band,self.sketchOnly,band.kind != .integralSign else {return}
            // Commit only after a successful placement. Never turn on
            // language recognition outside a formula on a free sheet.
            self.applyRecognition(.physics)
        }
        paper.onBegin={ [weak self] in
            guard let self else {return}
            quickEdit=nil
            if !eraser && !marker && !lasso && !drawingOnly {rhythm.began(at:ProcessInfo.processInfo.systemUptime)}
            interrupt()
            status=drawingOnly ? "纯手写，保留图形":"书写中"
        }
        paper.onNavigate={ [weak self] in if self?.quickEdit != nil {self?.quickEdit=nil} }
        paper.onFingerTap={ [weak self] point in
            guard let self,!self.pending,!self.showingOriginal else {return}
            let selected=quickEdit?.id
            let size=self.paper.size
            let margin=CGSize(width:9/size.width,height:9/size.height)
            let hits=self.page.parts.filter{item in
                let frame=self.visualFrame(item)
                guard frame.insetBy(dx:-margin.width,dy:-margin.height).contains(point) else {return false}
                // Never let the enlarged tap area of a base claim the empty
                // script boxes to its right. Direct taps on the glyph work.
                if !frame.contains(point),let mark=item.cell,mark.slot == .base,
                   item.role?.scripts ?? (item.kind == .formula) {
                    let cell=self.paper.recognitionGrid.rect(mark.at)
                    if cell.contains(point),point.x>cell.minX+cell.width*0.56 {return false}
                }
                return true
            }
            self.quickEdit=hits.min { first,second in
                let a=self.visualFrame(first),b=self.visualFrame(second)
                if a.contains(point) != b.contains(point) {return a.contains(point)}
                func distance(_ box:CGRect)->CGFloat {
                    let x=(box.midX-point.x)*size.width,y=(box.midY-point.y)*size.height
                    return x*x+y*y
                }
                return distance(a)<distance(b)
            }
            if let selected,quickEdit?.id==selected {quickEdit=nil}
        }
        paper.onMove={ [weak self] strokes,delta in
            guard let self, self.pageID==self.paper.pageID else {return}
            self.fixed.move(strokes,by:delta,grid:self.paper.recognitionGrid,drawing:self.paper.handwriting)
            self.justMoved=true
            self.lastWriting=nil
            self.printed=nil;self.priorPrint=nil
            self.paper.show(nil,raw:self.showingOriginal)
        }
        paper.onChange={ [weak self] in
            guard let self else {return}
            if !eraser && !marker && !lasso && !drawingOnly {rhythm.lifted(at:ProcessInfo.processInfo.systemUptime)}
            let now=self.justMoved
            self.justMoved=false
            self.changed(immediate:now)
        }
        paper.onError={ [weak self] message in self?.storageNotice(message) }
        paper.onSaveMetadata={ [weak self] in try self?.saveMetadata() }
        changed(immediate:true)
        if !paper.hasInk {
            runCheck()
            // The initial self-check already warms both engines. On later
            // launches prepare them during the time spent opening the tools.
            if completedCheck {
                preparation=Task(priority:.utility) { [engine,renderer] in
                    async let opening:Void=engine.prepareForWriting()
                    await renderer.prepareForWriting()
                    await opening
                }
            }
        }
    }
    func interrupt(){
        generation += 1
        job?.cancel();job=nil;waiting=false;checking=false
    }
    private func resetPage(){
        inputModes.removeAll(keepingCapacity:true)
        page=InkPage(rows:[]);printed=nil;priorPrint=nil
        paper.show(nil,raw:showingOriginal)
    }
    private func storageNotice(_ message: String) {
        if let old = errorMessage {
            if !old.contains(message) { errorMessage = old + "\n" + message }
        } else { errorMessage = message }
    }
    private func openMetadata(_ id: String) {
        let hasWriting = !paper.handwriting.strokes.isEmpty
        fixed = LockedInk.open(pageID: id, hasWriting: hasWriting, warn: storageNotice)
        editsDirty = false
        editsProtected = false
        do {
            let file = try Corrections.file(id)
            edits = try LocalPaperStorage(root: file.deletingLastPathComponent())
                .loadMetadata(file, label: "本页校对记录", hasWriting: hasWriting,
                    decode: { data -> Corrections in
                        let value = try JSONDecoder().decode(Corrections.self, from: data)
                        let safe = CGRect(x: -1, y: -1, width: 3, height: 3)
                        guard value.values.allSatisfy({ safe.contains($0.frame) && safe.contains($0.originalFrame) })
                        else { throw InkError.problem("本页校对位置无效。") }
                        return value
                    }, warn: storageNotice) ?? Corrections()
        } catch {
            edits = Corrections()
            editsProtected = true
            storageNotice("本页校对记录无法读取，原件已保留。请从备份添加副本后再校对。")
        }
    }
    private func saveMetadata() throws {
        guard pageID == paper.pageID else { return }
        try fixed.save(warn: storageNotice)
        if editsDirty && !editsProtected {
            let file = try Corrections.file(pageID)
            try LocalPaperStorage(root: file.deletingLastPathComponent())
                .saveMetadata(edits, to: file, label: "本页校对记录", warn: storageNotice)
            editsDirty = false
        }
    }
    func changed(immediate:Bool=false){
        interrupt()
        quickEdit=nil
        let id=paper.pageID
        if id != pageID {
            rhythm=WritingRhythm()
            quickEdit=nil
            if paper.document == nil { browsingPDF=false }
            pageID=id
            lastWriting=nil
            openMetadata(id)
            resetPage()
        }
        if paper.handwriting.strokes.isEmpty {
            // A complete erasure can leave markers or sketches behind.
            // Empty the persistent entries as well as the in-memory overlay.
            fixed.clear()
            if !edits.values.isEmpty { edits = Corrections(); editsDirty = true }
            do {try saveMetadata()} catch {storageNotice(error.localizedDescription)}
        }
        if !immediate,let lastWriting,lastWriting==paper.handwriting {
            status=marker ? "已标记，原字不变":drawingOnly ? "纯手写，保留图形":"已保留原位排版"
            return
        }
        guard paper.hasInk,!paper.handwriting.strokes.isEmpty else {
            lastWriting=nil
            resetPage()
            status=drawingOnly ? "纯手写，保留图形":paper.isPDF ? "只排新写的笔迹，保留原题" : "直接书写，停笔后自动排版"
            return
        }
        waiting=true; status=immediate ? "准备排版" : "等待停笔"
        let ticket=generation
        let scriptsAtPenLift=mixedScripts
        let formulaAtPenLift=formulaEnabled
        let selectedMode=cellMode,delay=effectiveDelay
        job=Task { [weak self] in
            guard let self else {return}
            do {
                if !immediate && !eraser {try await Task.sleep(nanoseconds:UInt64(delay*1_000_000_000))}
                try Task.checkCancellation()
                checking=true;waiting=false;status="正在本机识别"
                let source=try paper.snapshot()
                var strokes=StrokeMap(drawing:paper.handwriting,size:paper.size)
                var fresh=fixed.remaining(source,strokes:strokes)
                let owners=fixed.ownedPaths
                if !owners.isEmpty {
                    try paper.restoreOverlap(in:&fresh,owners:owners,
                                             originals:fixed.current.map{$0.fragment.originalFrame})
                }
                try saveMetadata()
                var result:InkPage
                var openLimits=Set<CellMark>()
                let nuclear=paper.bands.contains{$0.kind == .isotope || $0.kind == .decay}
                if fresh.inkBox(below:nuclear ? 235:195)==nil {result=InkPage(rows:[])}
                else if paper.usesGrid || paper.hasLocalBands {
                    var grid=paper.recognitionGrid
                    grid.mixedScripts=scriptsAtPenLift
                    var occupied=Set(fixed.current.compactMap{$0.fragment.cell})
                    if selectedMode == .auto && !scriptsAtPenLift {
                        for binding in fixed.current {
                            let f=binding.fragment
                            if f.kind == .text,let mark=f.cell,mark.slot == .whole,f.text.hasHan {
                                grid.fixedHan.insert(mark.at)
                            }
                        }
                    }
                    if paper.bands.contains(where:{$0.kind == .integral || $0.kind == .integralSign}) {
                        openLimits=fixed.openLimitTails(on:fresh,grid:grid,corrected:Set(edits.values.map(\.id)))
                        occupied.subtract(openLimits)
                    }
                    if !paper.bands.isEmpty {
                        strokes.isolated=try paper.separateIntegralPaths(&grid,page:fresh,owners:owners,fixed:occupied)
                    }
                    if grid.hasQuotient {
                        for binding in fixed.current {
                            let f=binding.fragment
                            guard f.kind != .ink,!f.inColumn else {continue}
                            if let m=f.cell,!m.slot.isScript,f.value=="=" {
                                grid.lockedSigns[m.at]=f.originalFrame.midY
                            } else if f.cell?.slot.isScript != true,FractionExpression.variable(f.value) {
                                grid.freeLetters.append(CGPoint(x:f.originalFrame.midX,y:f.originalFrame.midY))
                            }
                        }
                    }
                    if assist && (formulaAtPenLift || !paper.bands.isEmpty) {
                        if grid.hasStack {grid.checkFractionPaths(paper.handwriting)}
                        for binding in fixed.current {
                            let f=binding.fragment
                            guard f.kind == .formula,f.role==nil || f.role == .math,
                                  let mark=f.cell,mark.slot == .base else {continue}
                            if f.latex=="v",formulaAtPenLift || f.role == .math {
                                grid.fixedVelocityBases.insert(mark.at)
                            } else if f.latex=="L",grid.inStack(mark.at) {
                                grid.fixedFractionLengths.insert(mark.at)
                            }
                        }
                    }
                    if paper.usesGrid {
                        result=try await engine.parseCells(fresh,grid:grid,mode:selectedMode,fixed:occupied,assist:assist)
                    } else {
                        result=try await engine.parseMixed(fresh,grid:grid,mode:selectedMode,fixed:occupied,assist:assist)
                    }
                } else {result=try await engine.parse(fresh,assist:assist)}
                try Task.checkCancellation()
                guard ticket==generation,id==paper.pageID else {return}
                if !openLimits.isEmpty {
                    fixed.appendLimitTails(openLimits,to:&result,strokes:strokes)
                }
                let reading=learnLocally && personal.count>=3 && !result.empty
                    ? personal.apply(result,mode:selectedMode,snapshot:fresh,fixed:Set(fixed.current.compactMap{$0.fragment.cell}))
                    : result
                let retained=fixed.merge(reading,source:fresh)
                if !inputModes.isEmpty {
                    let ids=Set(retained.parts.map(\.id))
                    inputModes=inputModes.filter{ids.contains($0.key)}
                }
                for line in result.rows {for segment in line where segment.cell != nil {inputModes[segment.id]=selectedMode}}
                try await present(strokes.colored(edits.apply(to:retained),retained:fixed.current),ticket:ticket,strokes:strokes)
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
    private func present(_ next:InkPage,ticket:Int,strokes:StrokeMap?=nil) async throws {
        guard ticket==generation else {return}
        // A partial erasure can leave every locked letter untouched.
        // Keep the displayed PDF and its mask in that case.
        if let printed,printed.failed.isEmpty,next.rows==page.rows,fontLabel==renderer.fontLabel,printedBands==paper.bands {
            page=next;lastWriting=paper.handwriting
            checking=false;waiting=false;status="已保留原位排版"
            return
        }
        var result:RenderResult?
        let input=paper.handwriting
        if let priorPrint,priorPrint.size==paper.size,priorPrint.bands==paper.bands,
           priorPrint.rows==next.rows {
            result=priorPrint.output
        } else if next.rows.contains(where:{$0.contains(where:{$0.kind != .ink})}) {
            result=try await renderer.render(next,size:paper.size,bands:paper.bands)
        } else {result=nil}
        try Task.checkCancellation()
        guard ticket==generation else {return}
        guard input == paper.handwriting else {throw CancellationError()}
        lastWriting=input
        if let printed,printed.failed.isEmpty,printed.pdf.count<=1_048_576,
           printedBands==paper.bands, !renderer.usingAnyPersonal, result != nil {
            priorPrint=(page.rows,printedBands,paper.size,printed)
        } else {priorPrint=nil}
        printedBands=paper.bands
        if let items=result?.items {
            fixed.accept(items,strokes:strokes ?? StrokeMap(drawing:paper.handwriting,size:paper.size))
            result?.printedPaths=fixed.paintedPaths(items)
            do {try saveMetadata()} catch {errorMessage=error.localizedDescription}
        }
        printed=result;page=result.map{next.markingFailures($0)} ?? next
        paper.show(result,raw:showingOriginal)
        fontLabel=renderer.fontLabel
        checking=false;waiting=false
        let n=result?.items.count ?? 0
        status=next.truncated ? "本页较密，未处理部分保留笔迹" :
            ((next.outsideGrid ?? 0)>0 ? "斜排、跨格或格外笔迹已保留" :
              (n>0 ? "已原位排版 \(n) 处" : "已保留原笔迹"))
    }
    func correct(_ v:Fragment) {
        guard !editsProtected else {
            storageNotice("本页校对记录无法读取，已暂停校对以保留原件。请从备份添加副本。")
            return
        }
        guard !pending,let old=page.parts.first(where:{$0.id==v.id}),
              old.cell?.at==v.cell?.at,old.source==v.source else {return}
        guard v.cell==old.cell || !page.parts.contains(where:{$0.id != v.id && $0.cell==v.cell}) else {return}
        interrupt()
        var edited=page
        edited.replace(v)
        if old.cell != v.cell {
            edited=InkPage.mixed(edited.rows,cells:[],skipped:page.outsideGrid ?? 0,truncated:page.truncated)
        }
        checking=true;status="更新排版"
        let revision=learningRevision,trainingMode=inputModes[old.id]
        let ticket=generation
        job=Task { [weak self] in
            guard let self else {return}
            do {
                try await present(edited,ticket:ticket)
                guard ticket==generation else {return}
                if v.kind == .ink {
                    fixed.accept([v],strokes:StrokeMap(drawing:paper.handwriting,size:paper.size))
                }
                edits.record(v)
                editsDirty = true
                try saveMetadata()
                // A label is never learned merely because OCR produced it.
                // We keep the writing mode in memory for the current page
                // only. Old locked glyphs cannot silently train another mode.
                if learnLocally,revision==learningRevision,let trainingMode,
                   old.value != v.value,v.kind != .ink,old.cell==v.cell,
                   printed?.items.contains(where:{$0.id==v.id})==true {
                    do {
                        try personal.learn(before:old,after:v,mode:trainingMode,snapshot:paper.snapshot())
                        learnedCount=personal.count
                    } catch {errorMessage="改字已保存。本机字形学习暂时不可用。"}
                }
            } catch is CancellationError {} catch {
                if ticket==generation {checking=false;status="请核对本页";errorMessage=error.localizedDescription}
            }
        }
    }
    func chooseWeight(_ weight:PrintWeight) {
        guard weight != printWeight else {return}
        printWeight=weight
        renderer.weight=weight
        UserDefaults.standard.set(weight.rawValue,forKey:"typesetWeight")
        refreshLayout()
    }
    func chooseEnglish(_ choice:NoteFace) {
        guard choice != englishFace || renderer.usingPersonalEnglish, NoteFace.all.contains(choice) else {return}
        renderer.english=choice
        UserDefaults.standard.set(false,forKey:"usePersonalEnglish")
        englishFace=choice
        noteRecent(choice)
        UserDefaults.standard.set(choice.id,forKey:"englishNoteFace")
        refreshLayout()
    }
    func chooseChinese(_ choice:HanFace?) {
        guard renderer.chinese != choice,choice != nil || renderer.hasPersonalFont else {return}
        renderer.selectChinese(choice)
        UserDefaults.standard.set(renderer.chinese?.id ?? "personal",forKey:"hanNoteFace")
        fontLabel=renderer.fontLabel
        refreshLayout()
    }
    private func refreshLayout() {
        priorPrint=nil
        paper.invalidatePrintCache()
        guard paper.hasInk else {
            if !completedCheck {interrupt();runCheck()}
            return
        }
        // A typeface change must never create a new recognition decision.
        // Redraw the retained fragments in place. Pending ink is handled by
        // the normal path, which only reads the still-unlocked strokes.
        printed=nil
        if pending || page.parts.isEmpty || lastWriting != paper.handwriting {changed(immediate:true);return}
        interrupt()
        let ticket=generation,source=page
        checking=true;status="更新字形与排版"
        job=Task { [weak self] in
            guard let self else {return}
            do {try await present(source,ticket:ticket)}
            catch {
                if ticket==generation {checking=false;errorMessage=error.localizedDescription}
            }
        }
    }
    func importFonts(_ batch:InputReview) async throws {
        guard let first=batch.accepted.first else {throw FaceShelf.badData}
        try await renderer.installFonts(batch)
        rememberPersonalFace(english:first.english)
    }
    func usePersonalFace(_ face:UserFace) {
        let english=face.english == true
        do {
            if english {
                guard !(renderer.usingPersonalEnglish && face==renderer.activeEnglishFace) else {return}
                try renderer.selectUserEnglishFace(face)
            } else {
                guard !(renderer.usingPersonal && face==renderer.activeFace) else {return}
                try renderer.selectUserFace(face)
            }
            rememberPersonalFace(english:english)
        } catch {errorMessage=error.localizedDescription}
    }
    private func rememberPersonalFace(english:Bool) {
        if english {
            // An English-first batch may create the Chinese shelf as well.
            // A shelf entry is not a request to use it on the next launch.
            if UserDefaults.standard.string(forKey:"hanNoteFace") == nil {
                UserDefaults.standard.set(renderer.chinese?.id ?? "personal",forKey:"hanNoteFace")
            }
            UserDefaults.standard.set(true,forKey:"recentPersonalEnglish")
            UserDefaults.standard.set(true,forKey:"usePersonalEnglish")
            objectWillChange.send()
        } else {
            UserDefaults.standard.set("personal",forKey:"hanNoteFace")
            fontLabel=renderer.fontLabel
        }
        refreshLayout()
    }
    func removePersonalFont(_ face:UserFace) {
        do {
            let han=renderer.usingPersonal && face==renderer.activeFace
            let latin=renderer.usingPersonalEnglish && face==renderer.activeEnglishFace
            let recent=recentPersonalEnglish==face
            try renderer.removePersonalFont(face)
            if recent {UserDefaults.standard.set(false,forKey:"recentPersonalEnglish")}
            if han {
                UserDefaults.standard.set(HanFace.standard.id,forKey:"hanNoteFace")
                fontLabel=renderer.fontLabel
            }
            if latin {
                UserDefaults.standard.set(false,forKey:"usePersonalEnglish")
                renderer.english=englishFace
            }
            objectWillChange.send()
            if han || latin {refreshLayout()}
        } catch {errorMessage=error.localizedDescription}
    }
    func inactive(){priorPrint=nil;paper.save()}
    func memoryPressure(){
        priorPrint=nil
        preparation?.cancel();preparation=nil
        paper.releaseSnapshot()
        Task {await engine.release()}
    }
    // This reads only a bundled artificial worksheet. No user strokes are part of the report.
    private var completedCheck=false
    private func runCheck() {
        guard !completedCheck else {return}
        let report=URL.documentsDirectory.appendingPathComponent("InkCheck.json")
        let build=Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "dev"
        guard ProcessInfo.processInfo.arguments.contains("--ink-check") ||
              (UserDefaults.standard.string(forKey:"checkedBuild") != build) else {completedCheck=true;return}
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
                checks["latinFont"]=UIFont(name:Assets.latinPostScript,size:18) != nil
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
                try Task.checkCancellation()
                // Use exactly the same v₀² strokes, including an intentionally
                // ambiguous stem. Only the selected cell gains an integral role.
                let sign=FormulaBand(start:CellAddress(row:2,col:2),kind:.integralSign)
                let local=CellGrid(size:gridSize,step:52,bands:[sign])
                let selected=PKDrawing(strokes:Array(PenFixture.gridSample().strokes.prefix(3)))
                UITraitCollection(userInterfaceStyle:.light).performAsCurrent {
                    bitmap=selected.image(from:CGRect(origin:.zero,size:gridSize),scale:2304/1194)
                }
                guard let selectedCG=bitmap.cgImage else {throw InkError.problem("无法生成积分格自检。")}
                let signPage=try await engine.parseCells(Gray(image:selectedCG),grid:local,mode:.english,assist:false)
                let signPrint=try await renderer.render(signPage,size:gridSize)
                let integralPass=signPrint.items.map(\.value)==[#"\int"#,"0","2"] && signPrint.failed.isEmpty &&
                    signPrint.items.allSatisfy { f in
                        guard let cell=f.cell,cell.at==sign.start else {return false}
                        return f.frame==local.frame(cell.at,slot:cell.slot)
                    }
                checks["integralGrid"]=integralPass
                let verified=["bilingual","scripts","negativeExponent","latinFont"].allSatisfy{checks[$0] as? Bool==true}
                checks["success"]=r.items.count==13 && r.failed.isEmpty && verified &&
                    !sheetChecks.values.contains(false) && !pins.values.contains(false) && headers &&
                    gridPass && integralPass && penPDF.items.count==5 && exact==5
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

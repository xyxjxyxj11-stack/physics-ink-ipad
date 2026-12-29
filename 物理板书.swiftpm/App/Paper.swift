import SwiftUI
import UIKit
import PencilKit
import CoreGraphics

struct InkSwatch:Identifiable,Hashable {
    let name:String
    let id:String
    init(_ name:String,_ hex:String){self.name=name;self.id=hex}
    var color:UIColor {
        let rgb=UInt32(id.dropFirst(),radix:16) ?? 0x14202B
        return UIColor(red:CGFloat((rgb>>16)&255)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:1)
    }
    static let writing=[Self("墨黑","#14202B"),Self("蓝","#1954BE"),Self("深绿","#087263"),
                        Self("红","#C32E3D"),Self("紫","#7042AC"),Self("橙","#AD4B0B")]
    static let markers=[Self("柠檬黄","#FFDA39"),Self("薄荷绿","#82E5A4"),Self("天蓝","#7AD8F8"),
                        Self("粉红","#FF9DAE"),Self("淡紫","#C8A1F5"),Self("杏橙","#FFAB63")]
    static func selected(_ marker:Bool)->Self {
        let swatches=marker ? markers:writing
        let key=UserDefaults.standard.string(forKey:marker ? "markerTone":"writingTone")
        return swatches.first{$0.id==key} ?? swatches[0]
    }
}

/// A sibling of the ink and print layers. The guides are visible only in the
/// zooming viewport, so a snapshot or PDF can never contain the grid.
@MainActor private final class PaperGridGuides: UIView {
    override class var layerClass: AnyClass { CAShapeLayer.self }
    private var lines: CAShapeLayer { layer as! CAShapeLayer }
    private let scripts = CAShapeLayer()
    private var lastScripts = false
    private var lastStep: CGFloat = 0
    private var lastSize = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        isOpaque = false
        backgroundColor = .clear
        lines.fillColor = nil
        lines.lineWidth = 0.55
        lines.lineCap = .butt
        lines.strokeColor = UIColor(red: 0.31, green: 0.42, blue: 0.53, alpha: 0.17).cgColor
        scripts.fillColor = nil
        scripts.lineWidth = 0.5
        scripts.lineCap = .butt
        scripts.strokeColor = UIColor(red: 0.31, green: 0.42, blue: 0.53, alpha: 0.12).cgColor
        scripts.isHidden = true
        lines.addSublayer(scripts)
    }
    required init?(coder: NSCoder) { nil }
    func display(step: CGFloat, visible: Bool, showScripts: Bool) {
        isHidden = !visible
        scripts.isHidden = !visible || !showScripts
        let size = bounds.size
        guard visible, step > 0, size.width > 0, size.height > 0,
              lastStep != step || lastSize != size || showScripts != lastScripts else { return }
        lastScripts = showScripts
        lastSize = size
        lastStep = step
        let columns = Int(size.width / step), rows = Int(size.height / step)
        guard rows > 0, columns > 0 else { lines.path = nil; scripts.path = nil; return }
        let width = CGFloat(columns) * step, height = CGFloat(rows) * step
        let path = CGMutablePath()
        // A single stroked path gives every crossing the same light opacity.
        // Neither partial right-hand columns nor partial bottom rows receive lines.
        for i in 0...columns {
            let x = CGFloat(i) * step
            path.move(to: CGPoint(x: x, y: 0))
            path.addLine(to: CGPoint(x: x, y: height))
        }
        for j in 0...rows {
            let y = CGFloat(j) * step
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: width, y: y))
        }
        // Suggest the two right-hand zones without enclosing them or
        // darkening the reference grid. The central strip remains open.
        let corners = CGMutablePath()
        if showScripts {
            for row in 0..<rows {
                let top = CGFloat(row) * step
                for column in 0..<columns {
                    let left = (CGFloat(column) + 0.66) * step
                    for (end, turn) in [(0.40, 0.065), (0.60, 0.935)] {
                        let y = top + CGFloat(turn) * step
                        corners.move(to: CGPoint(x: left, y: top + CGFloat(end) * step))
                        corners.addLine(to: CGPoint(x: left, y: y))
                        corners.addLine(to: CGPoint(x: left + 0.20 * step, y: y))
                    }
                }
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scripts.frame = bounds
        scripts.path = showScripts ? corners : nil
        lines.path = path
        CATransaction.commit()
    }
}

/// Everything in this view is expressed in paper points. Zoom is applied once to
/// the stack, never independently to the PDF, replacement glyphs or Pencil ink.
@MainActor private final class PaperScroll: UIScrollView, UIScrollViewDelegate {
    let surface = UIView()
    let background = UIImageView()
    let guides = PaperGridGuides(frame: .zero)
    let highlight = UIImageView()
    let typeset = UIImageView()
    private var previousSize = CGSize.zero
    private var needsFit = true
    private var placing = false
    private var fitting = false
    var resized: (() -> Void)?

    init(canvas: PKCanvasView) {
        super.init(frame: .zero)
        delegate = self
        backgroundColor = UIColor(red: 0.915, green: 0.927, blue: 0.935, alpha: 1)
        contentInsetAdjustmentBehavior = .never
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        bouncesZoom = true
        delaysContentTouches = false
        panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        pinchGestureRecognizer?.allowedTouchTypes = panGestureRecognizer.allowedTouchTypes
        surface.backgroundColor = .white
        surface.clipsToBounds = true
        surface.overrideUserInterfaceStyle = .light
        surface.layer.allowsEdgeAntialiasing = true
        addSubview(surface)
        surface.addSubview(background)
        surface.addSubview(guides)
        surface.addSubview(highlight)
        surface.addSubview(typeset)
        surface.addSubview(canvas)
        canvas.overrideUserInterfaceStyle = .light
        canvas.isOpaque = false
        canvas.backgroundColor = .clear
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.isScrollEnabled = false
        canvas.pinchGestureRecognizer?.isEnabled = false
        canvas.bounces = false
        canvas.minimumZoomScale = 1
        canvas.maximumZoomScale = 1
    }
    required init?(coder: NSCoder) { nil }
    func place(canvas: PKCanvasView, size: CGSize) {
        placing = true
        defer { placing = false }
        minimumZoomScale = 0.03
        maximumZoomScale = 8
        setZoomScale(1, animated: false)
        surface.frame = CGRect(origin: .zero, size: size)
        for layer in surface.subviews { layer.frame = surface.bounds }
        contentSize = size
        canvas.contentSize = size
        canvas.contentOffset = .zero
        fit()
    }
    func fit() { needsFit = true; setNeedsLayout() }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard !placing, !fitting, bounds.width > 30, bounds.height > 30,
              previousSize != bounds.size || needsFit else { return }
        fitting = true
        defer { fitting = false }
        let old = previousSize
        previousSize = bounds.size
        // SwiftUI can size this view before it attaches to the window. Resolve
        // orientation during that same pass, before the first stroke is possible.
        if old != previousSize { resized?() }
        let s = surface.bounds.size
        guard s.width > 0, s.height > 0 else { return }
        let zoom = min((bounds.width - 16) / s.width, (bounds.height - 16) / s.height)
        let reset = needsFit || zoomScale <= minimumZoomScale + 0.001
        let anchor = CGPoint(x: (contentOffset.x + old.width/2) / zoomScale,
                             y: (contentOffset.y + old.height/2) / zoomScale)
        needsFit = false
        maximumZoomScale = max(4, zoom * 4)
        minimumZoomScale = zoom
        if reset { setZoomScale(zoom, animated: false) }
        centerPage()
        if reset {
            contentOffset = CGPoint(x: -contentInset.left, y: -contentInset.top)
        } else if old != previousSize {
            let x = anchor.x * zoomScale - bounds.width/2
            let y = anchor.y * zoomScale - bounds.height/2
            contentOffset = CGPoint(
                x: max(-contentInset.left, min(x, contentSize.width - bounds.width + contentInset.right)),
                y: max(-contentInset.top, min(y, contentSize.height - bounds.height + contentInset.bottom)))
        }
    }
    private func centerPage() {
        let x = max(0, (bounds.width - surface.frame.width) * 0.5)
        let y = max(0, (bounds.height - surface.frame.height) * 0.5)
        let inset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        if contentInset != inset { contentInset = inset }
    }
    func viewForZooming(in scrollView: UIScrollView) -> UIView? { surface }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { centerPage() }
}

@MainActor struct PaperView: UIViewRepresentable {
    let paper: Paper
    func makeUIView(context: Context) -> UIScrollView { paper.viewport }
    func updateUIView(_ view: UIScrollView, context: Context) {}
}

@MainActor final class Paper: NSObject, ObservableObject, PKCanvasViewDelegate {
    let canvas = PKCanvasView()
    private lazy var scroll = PaperScroll(canvas: canvas)
    fileprivate var viewport: UIScrollView { scroll }
    @Published private(set) var index = 0
    @Published private(set) var count = 1
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    @Published private(set) var hasInk = false
    @Published private(set) var isPDF = false
    @Published private(set) var gridStep: CGFloat = 52
    @Published private(set) var gridVisible = true
    @Published private(set) var usesGrid = true
    var showsScriptGuides: Bool = false {
        didSet { if showsScriptGuides != oldValue { drawGuides() } }
    }
    @Published var pencilOnly = true { didSet { configureInput() } }
    @Published var eraser = false { didSet { configureInput() } }
    @Published var marker = false { didSet { configureInput() } }
    @Published private(set) var writingTone=InkSwatch.selected(false)
    @Published private(set) var markerTone=InkSwatch.selected(true)
    var tone:InkSwatch {marker ? markerTone:writingTone}
    func choose(_ value:InkSwatch){
        guard (marker ? InkSwatch.markers:InkSwatch.writing).contains(value) else {return}
        if marker {markerTone=value} else {writingTone=value}
        UserDefaults.standard.set(value.id,forKey:marker ? "markerTone":"writingTone")
        configureInput()
    }
    // One PencilKit history includes both kinds of ink. Only the handwriting
    // layer reaches OCR and takes ownership of displayed characters.
    var handwriting:PKDrawing {
        let ink=canvas.drawing
        if !ink.strokes.contains(where:{$0.ink.inkType == .marker}) {return ink}
        return PKDrawing(strokes:ink.strokes.filter{$0.ink.inkType != .marker})
    }
    private var highlights=PKDrawing()
    private var markerClip:CGPath?
    private(set) var size = CGSize(width: 1194, height: 834)
    var pageID: String { book.pages[index].id.uuidString }
    var onChange: (() -> Void)?
    var onBegin: (() -> Void)?
    var onFingerTap: ((CGPoint) -> Void)?
    // The session reconciles locks after each edit. Existing typeset letters
    // must remain in place while another stroke passes over the same region.
    var freezeDisplay = true {
        didSet {
            if freezeDisplay && !revealed.isEmpty {
                revealed.removeAll()
                lastPoint = nil
                updateMasks()
            }
        }
    }
    @objc private func tappedPaper(_ tap:UITapGestureRecognizer) {
        guard pencilOnly,!raw,!inStroke,tap.state == .ended,size.width>0,size.height>0 else {return}
        let p=tap.location(in:canvas)
        guard rect.contains(p) else {return}
        onFingerTap?(CGPoint(x:p.x/size.width,y:p.y/size.height))
    }
    var onError: ((String) -> Void)? {
        didSet {
            if let warning = initialError, let onError {
                initialError = nil
                DispatchQueue.main.async { onError(warning) }
            }
        }
    }

    struct GridSettings: Codable, Equatable, Sendable {
        var step: CGFloat = 52
        var visible = true
        var enabled = true
        static func snap(_ value: CGFloat) -> CGFloat {
            (min(96, max(32, value)) / 4).rounded() * 4
        }
    }
    struct Leaf: Codable, Sendable {
        var id = UUID()
        var source: UUID?
        var number = 0
        // Unwritten sheets may follow orientation. The very first stroke fixes
        // the coordinate system for all future edits, rotations and corrections.
        var portrait: Bool?
        // Earlier builds centered small PDFs at 1:1. Preserve those coordinates
        // only if they already have handwriting placed against that old layout.
        var fitBackground: Bool?
        var grid: GridSettings?
    }
    private struct Book: Codable {
        var pages = [Leaf()]
        var selected = 0
        // Only explicit settings on ordinary notepaper change the default for
        // future blank pages. Opening a PDF or an old notebook never changes it.
        var blankGrid: GridSettings?
    }
    private var book = Book()
    private var initialError: String?
    private var pendingSave: Task<Void, Never>?
    private var needIndexSave = false, needDrawingSave = false
    private var archiveInFlight = false
    private var fileName = "Pages.json"
    private var previous: [PKDrawing] = [], next: [PKDrawing] = []
    private var drawing = PKDrawing()
    private var inStroke = false
    private var bgPage: CGPDFPage?
    private var legacyPlacement = false
    private var overlay: CGPDFPage?
    private var overlayBytes: Data?
    private var regions: [CGRect] = []
    private var revealed: Set<Int> = []
    private var raw = false
    private var lastPoint: CGPoint?
    private var rect: CGRect { CGRect(origin: .zero, size: size) }
    private var penPath: CGPath?, printPath: CGPath?
    private let fileManager = FileManager.default
    private let testFolder: URL?
    private var folder: URL {
        get throws {
            if let testFolder { return testFolder }
            return try Assets.userFolder()
        }
    }
    private var file: URL {
        get throws { try folder.appendingPathComponent(fileName) }
    }
    private func sourceURL(_ id: UUID) throws -> URL {
        try folder.appendingPathComponent(id.uuidString + ".pdf")
    }
    private func drawingURL(_ leaf: Leaf) throws -> URL {
        try folder.appendingPathComponent(leaf.id.uuidString + ".drawing")
    }

    override convenience init() { self.init(testFolder: nil) }
    private init(testFolder: URL?) {
        self.testFolder = testFolder
        super.init()
        canvas.drawingGestureRecognizer.addTarget(self, action: #selector(track(_:)))
        let select=UITapGestureRecognizer(target:self,action:#selector(tappedPaper(_:)))
        select.allowedTouchTypes=[NSNumber(value:UITouch.TouchType.direct.rawValue)]
        select.cancelsTouchesInView=false
        select.delaysTouchesBegan=false
        scroll.surface.addGestureRecognizer(select)
        configureInput()
        scroll.resized = { [weak self] in self?.adaptBlank() }
        do {
            let url = try file
            if fileManager.fileExists(atPath: url.path) {
                let decoded = try JSONDecoder().decode(Book.self, from: Data(contentsOf: url))
                guard decoded.pages.indices.contains(decoded.selected) else {
                    throw InkError.problem("页码索引无效。")
                }
                book = decoded
                do { try cleanImportStage() }
                catch { initialError = "上次恢复的临时副本暂时无法清理，原笔记已保留。" }
            } else { needIndexSave = true }
        } catch {
            // Do not overwrite a damaged catalog.
            fileName = "Recovery-\(UUID().uuidString).json"
            needIndexSave = true
            initialError = "无法打开原目录，已保留原文件。\(error.localizedDescription)"
        }
        do { try activate(book.selected) }
        catch {
            initialError = "已保留无法读取的页面。\(error.localizedDescription)"
            book.pages.append(Leaf())
            try? activate(book.pages.count - 1)
        }
        save()
    }
    private func configureInput() {
        canvas.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        scroll.panGestureRecognizer.minimumNumberOfTouches = pencilOnly ? 1 : 2
        if eraser { canvas.tool = PKEraserTool(.bitmap, width: 18) }
        else if marker {
            canvas.tool = PKInkingTool(.marker, color: markerTone.color.withAlphaComponent(0.65), width: 20)
        }
        else { canvas.tool = PKInkingTool(.pen, color: writingTone.color, width: 2.5) }
    }
    func fit() { scroll.fit() }
    func zoom(by multiplier:CGFloat){
        let next=max(scroll.minimumZoomScale,min(scroll.maximumZoomScale,scroll.zoomScale*multiplier))
        let center=scroll.surface.convert(CGPoint(x:scroll.bounds.midX,y:scroll.bounds.midY),from:scroll)
        let target=CGSize(width:scroll.bounds.width/max(next,0.01),height:scroll.bounds.height/max(next,0.01))
        scroll.zoom(to:CGRect(x:center.x-target.width/2,y:center.y-target.height/2,
                              width:target.width,height:target.height),animated:!UIAccessibility.isReduceMotionEnabled)
    }
    private func drawGuides() {
        scroll.guides.display(step: gridStep, visible: usesGrid && gridVisible, showScripts: showsScriptGuides)
    }
    private func applyGrid(_ settings: GridSettings) {
        if settings.step != gridStep { gridStep = settings.step }
        if settings.enabled != usesGrid { usesGrid = settings.enabled }
        if settings.visible != gridVisible { gridVisible = settings.visible }
        drawGuides()
    }
    func configureGrid(step: CGFloat? = nil, visible: Bool? = nil, enabled: Bool? = nil) {
        var settings = GridSettings(step: gridStep, visible: gridVisible, enabled: usesGrid)
        if let step, step.isFinite { settings.step = GridSettings.snap(step) }
        if let visible { settings.visible = visible }
        if let enabled { settings.enabled = enabled }
        guard settings != book.pages[index].grid else { return }
        book.pages[index].grid = settings
        if !isPDF { book.blankGrid = settings }
        needIndexSave = true
        applyGrid(settings)
        // Persist just the catalog. A display-only change must never announce
        // a new stroke, alter undo history or start another recognition pass.
        do { try writeIndex() } catch { report(error) }
    }
    private func blankSize(portrait: Bool) -> CGSize {
        portrait ? CGSize(width: 834, height: 1194) : CGSize(width: 1194, height: 834)
    }
    private func adaptBlank() {
        guard !isPDF, !hasInk, !inStroke, book.pages[index].portrait == nil,
              scroll.bounds.width > 50, scroll.bounds.height > 50,
              canvas.drawing.strokes.isEmpty else { return }
        let target = blankSize(portrait: scroll.bounds.height > scroll.bounds.width)
        if target != size {
            size = target
            scroll.place(canvas: canvas, size: size)
            drawGuides()
        }
    }
    private func report(_ error: Error) {
        if let onError { onError(error.localizedDescription) }
        else { initialError = error.localizedDescription }
    }
    private func writeIndex() throws {
        guard needIndexSave else { return }
        try JSONEncoder().encode(book).write(to: file, options: .atomic)
        needIndexSave = false
    }
    private func flush() throws {
        // UIKit can send a last pressure update after pen-up. Read the actual
        // drawing again before a page switch, even if its delegate call is late.
        if !inStroke, takeDrawing() { onChange?() }
        pendingSave?.cancel()
        pendingSave = nil
        try writeIndex()
        if needDrawingSave {
            try drawing.dataRepresentation().write(to: drawingURL(book.pages[index]), options: .atomic)
            needDrawingSave = false
        }
    }
    func safeForUpdate() -> Bool {
        guard !inStroke,!archiveInFlight else { return false }
        do { try flush();return true }
        catch { report(error);return false }
    }
    func save() {
        do { try flush() }
        catch { report(error) }
    }
    private func scheduleSave() {
        needDrawingSave = true
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 180_000_000) } catch { return }
            self?.save()
        }
    }
    private func states() {
        if canUndo != !previous.isEmpty { canUndo = !previous.isEmpty }
        if canRedo != !next.isEmpty { canRedo = !next.isEmpty }
        let marks=PKDrawing(strokes:drawing.strokes.filter{$0.ink.inkType == .marker})
        if marks != highlights {
            highlights=marks
            scroll.highlight.image=marks.strokes.isEmpty ? nil:inkImage(scale:2,drawing:marks)
        }
        let ink = !drawing.strokes.isEmpty
        if hasInk != ink { hasInk = ink }
    }
    private func activate(_ newIndex: Int) throws {
        let leaf = book.pages[newIndex]
        let url = try drawingURL(leaf)
        let value = fileManager.fileExists(atPath: url.path) ? try PKDrawing(data: Data(contentsOf: url)) : PKDrawing()
        let noInk = value.strokes.isEmpty
        let portrait = leaf.portrait ?? (noInk ? scroll.bounds.height > scroll.bounds.width
            : value.bounds.maxY > 835 && value.bounds.maxX < 836)
        var nextSize = blankSize(portrait: portrait)
        var page: CGPDFPage?
        if let id = leaf.source {
            guard let doc = CGPDFDocument(try sourceURL(id) as CFURL), let p = doc.page(at: leaf.number) else {
                throw InkError.problem("无法读取这张 PDF 底图。")
            }
            page = p
            let bounds = Self.pageSize(p)
            let ratio = bounds.width / bounds.height
            guard bounds.width > 0, bounds.height > 0, ratio.isFinite, (0.15...6.0).contains(ratio) else {
                throw InkError.problem("该 PDF 页面的尺寸不适合手写。")
            }
            let scale = 1194 / max(bounds.width, bounds.height)
            nextSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        }
        if page != nil && leaf.fitBackground == nil {
            book.pages[newIndex].fitBackground = noInk
            needIndexSave = true
        } else if page == nil && !noInk && leaf.portrait == nil {
            book.pages[newIndex].portrait = portrait
            needIndexSave = true
        }
        // Old pages do not have grid metadata. Never reinterpret existing ink
        // as cell input. New paper starts on-grid and PDF templates opt in.
        var grid = leaf.grid ?? GridSettings(enabled: noInk && page == nil)
        grid.step = GridSettings.snap(grid.step)
        if grid != leaf.grid {
            book.pages[newIndex].grid = grid
            needIndexSave = true
        }
        canvas.delegate = nil
        legacyPlacement = page != nil && book.pages[newIndex].fitBackground == false
        bgPage = page
        size = nextSize
        scroll.place(canvas: canvas, size: size)
        scroll.background.image = page.map { image($0, box: .cropBox) }
        show(nil, raw: raw)
        drawing = value
        canvas.drawing = value
        previous.removeAll(); next.removeAll()
        inStroke = false
        lastPoint = nil
        index = newIndex
        count = book.pages.count
        isPDF = page != nil
        applyGrid(grid)
        if book.selected != newIndex { needIndexSave = true }
        book.selected = index
        states()
        canvas.delegate = self
    }
    private func switchTo(_ target: Int) throws {
        guard book.pages.indices.contains(target), !inStroke else { return }
        try flush()
        try activate(target)
        save()
        onChange?()
    }
    func go(_ target: Int) {
        guard target != index else { return }
        do { try switchTo(target) } catch { report(error) }
    }
    func addPage() {
        guard !inStroke else { return }
        do {
            try flush()
            book.pages.append(Leaf(grid: book.blankGrid ?? GridSettings()))
            do { try activate(book.pages.count - 1) }
            catch { book.pages.removeLast(); throw error }
            needIndexSave = true
            save()
            onChange?()
        } catch { report(error) }
    }
    func importPDF(_ url: URL) throws {
        guard !inStroke else { throw InkError.problem("请先完成这一笔。") }
        try flush()
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let doc = CGPDFDocument(url as CFURL), doc.isUnlocked, doc.numberOfPages > 0 else {
            throw InkError.problem("请选择可打开的无密码 PDF。")
        }
        let id = UUID(), start = book.pages.count
        let copied = try sourceURL(id)
        try fileManager.copyItem(at: url, to: copied)
        book.pages.append(contentsOf: (1...doc.numberOfPages).map { Leaf(source: id, number: $0, fitBackground: true) })
        do { try activate(start) }
        catch { book.pages.removeSubrange(start...); throw error }
        needIndexSave = true
        save()
        onChange?()
    }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        inStroke = true
        if !eraser, !isPDF, book.pages[index].portrait == nil {
            // Pin geometry now, even if PencilKit delivers the stroke's final
            // force sample after a rotation or a multitasking resize.
            book.pages[index].portrait = size.height > size.width
            needIndexSave = true
        }
        onBegin?()
    }
    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        if takeDrawing() { scheduleSave() }
        inStroke = false
        lastPoint = nil
        // Final force samples can arrive after this callback.
        onChange?()
    }
    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard takeDrawing() else { return }
        scheduleSave()
        if !inStroke { onChange?() }
    }
    private func takeDrawing() -> Bool {
        let value = canvas.drawing
        guard drawing != value else { return false }
        if !isPDF, book.pages[index].portrait == nil, !value.strokes.isEmpty {
            book.pages[index].portrait = size.height > size.width
            needIndexSave = true
        }
        previous.append(drawing)
        if previous.count > 80 { previous.removeFirst() }
        next.removeAll()
        drawing = value
        states()
        needDrawingSave = true
        if !hasInk { show(nil, raw: raw) }
        return true
    }
    private func replace(_ value: PKDrawing) {
        drawing = value
        canvas.drawing = value
        if !freezeDisplay || value.strokes.isEmpty { show(nil, raw: raw) }
        states()
        scheduleSave()
        onChange?()
    }
    func undo() {
        guard !inStroke, let value = previous.popLast() else { return }
        next.append(drawing)
        replace(value)
    }
    func redo() {
        guard !inStroke, let value = next.popLast() else { return }
        previous.append(drawing)
        replace(value)
    }
    @objc private func track(_ gesture: UIGestureRecognizer) {
        guard !freezeDisplay, !raw, !regions.isEmpty, gesture.state == .began || gesture.state == .changed else {
            lastPoint = nil
            return
        }
        let p = gesture.location(in: canvas)
        let last = lastPoint ?? p
        lastPoint = p
        let hit = CGRect(x: min(p.x, last.x), y: min(p.y, last.y),
                         width: abs(p.x - last.x), height: abs(p.y - last.y)).insetBy(dx: -5, dy: -5)
        var changed = false
        for i in regions.indices where !revealed.contains(i) && regions[i].intersects(hit) {
            revealed.insert(i)
            changed = true
        }
        if changed { updateMasks() }
    }

    private func inkImage(scale: CGFloat,drawing:PKDrawing?=nil) -> UIImage {
        // Keep PencilKit's adaptive ink dark even in the system's dark mode.
        var image = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            image = (drawing ?? canvas.drawing).image(from: rect, scale: scale)
        }
        return image
    }
    func snapshot() throws -> Gray {
        let scale = 2304 / max(size.width, size.height)
        let writing=handwriting
        guard !writing.strokes.isEmpty else {
            return Gray(max(1, Int((size.width * scale).rounded())), max(1, Int((size.height * scale).rounded())))
        }
        // Normalize pigment only in the temporary recognition image. Marker
        // strokes have already been excluded by handwriting. Retain every
        // point, transform, pressure sample and bitmap erasure mask.
        let black=PKInk(.pen,color:.black)
        let contrast=PKDrawing(strokes:writing.strokes.map { original in
            var copy=original
            copy.ink=black
            return copy
        })
        let ink = inkImage(scale: scale,drawing:contrast)
        guard let cg = ink.cgImage else { throw InkError.problem("暂时无法取得笔迹。") }
        // Gray starts with an opaque white bitmap; only the original ink is composited.
        return try Gray(image: cg)
    }
    func show(_ result: RenderResult?, raw: Bool) {
        self.raw = raw
        if let result, !result.items.isEmpty,
           let provider = CGDataProvider(data: result.pdf as CFData),
           let pdf = CGPDFDocument(provider), let page = pdf.page(at: 1),
           Self.matches(page, size: size) {
            if result.pdf != overlayBytes {
                scroll.typeset.image = image(page, box: .mediaBox)
                overlayBytes = result.pdf
                revealed.removeAll()
            }
            overlay = page
            let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
            let transform = CGAffineTransform(scaleX: size.width, y: size.height)
            regions = result.items.compactMap {
                let area = $0.originalFrame.intersection(unit)
                guard !area.isEmpty else { return nil }
                return area.applying(transform).insetBy(dx: -0.9, dy: -0.9).intersection(rect)
            }
        } else {
            overlay = nil; overlayBytes = nil; scroll.typeset.image = nil
            regions.removeAll(); revealed.removeAll()
        }
        updateMasks()
    }
    private func updateMasks() {
        let visible = !raw && overlay != nil && scroll.typeset.image != nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        scroll.typeset.isHidden = !visible
        penPath = nil; printPath = nil; markerClip = nil
        if visible {
            let all = CGPath(rect: rect, transform: nil)
            let hidden = CGMutablePath(), removed = CGMutablePath()
            for i in regions.indices {
                if revealed.contains(i) { removed.addRect(regions[i].insetBy(dx: -1.3, dy: -1.3)) }
                else { hidden.addRect(regions[i]) }
            }
            // Winding subtraction keeps overlapping holes hidden along tightly spaced lines.
            if !hidden.isEmpty { penPath = all.subtracting(hidden); markerClip = hidden }
            if !removed.isEmpty { printPath = all.subtracting(removed) }
        }
        // Inside a hidden source rectangle, re-paint just the translucent
        // marker behind the typeset glyph. All other pixels remain native.
        scroll.highlight.isHidden = !visible || markerClip == nil
        scroll.highlight.layer.mask = markerClip.map(layerMask)
        canvas.layer.mask = penPath.map(layerMask)
        scroll.typeset.layer.mask = printPath.map(layerMask)
    }
    private func layerMask(_ path: CGPath) -> CAShapeLayer {
        let mask = CAShapeLayer()
        mask.frame = rect
        mask.fillColor = UIColor.black.cgColor
        mask.path = path
        return mask
    }
    private static func pageSize(_ page: CGPDFPage, box: CGPDFBox = .cropBox) -> CGSize {
        let s = page.getBoxRect(box).intersection(page.getBoxRect(.mediaBox)).size
        if page.rotationAngle % 180 == 0 { return s }
        return CGSize(width: s.height, height: s.width)
    }
    private static func matches(_ page: CGPDFPage, size: CGSize) -> Bool {
        let actual = pageSize(page, box: .mediaBox)
        guard actual.width > 0, actual.height > 0, size.width > 0, size.height > 0 else { return false }
        // A late PDF for a previous orientation must not hide the current ink.
        // The offline renderer rounds both dimensions to whole points.
        return abs((actual.width / actual.height) / (size.width / size.height) - 1) < 0.012
    }
    private func draw(_ page: CGPDFPage, box: CGPDFBox, in c: CGContext) {
        let source = Self.pageSize(page, box: box)
        guard source.width > 0, source.height > 0 else { return }
        c.saveGState()
        c.clip(to: rect)
        c.translateBy(x: 0, y: size.height)
        c.scaleBy(x: 1, y: -1)
        if legacyPlacement && box == .cropBox {
            c.concatenate(page.getDrawingTransform(box, rect: rect, rotate: 0, preserveAspectRatio: false))
        } else {
            // getDrawingTransform fits *down*, but centers small pages at 1:1.
            // Resolve rotation and CropBox in native points, then explicitly
            // project both axes into the same coordinates used by PencilKit.
            c.scaleBy(x: size.width / source.width, y: size.height / source.height)
            c.concatenate(page.getDrawingTransform(box, rect: CGRect(origin: .zero, size: source),
                                                    rotate: 0, preserveAspectRatio: false))
        }
        c.drawPDFPage(page)
        c.restoreGState()
    }
    private func image(_ page: CGPDFPage, box: CGPDFBox) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            draw(page, box: box, in: ctx.cgContext)
        }
    }
    func exportPDF() throws -> Data {
        let output = bgPage.map { Self.pageSize($0) } ?? size
        let bounds = CGRect(origin: .zero, size: output)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        let data = renderer.pdfData { ctx in
            ctx.beginPage()
            let c = ctx.cgContext
            c.scaleBy(x: output.width / size.width, y: output.height / size.height)
            c.setFillColor(UIColor.white.cgColor); c.fill(rect)
            if let bgPage { draw(bgPage, box: .cropBox, in: c) }
            if let markerClip,!highlights.strokes.isEmpty {
                c.saveGState()
                c.addPath(markerClip); c.clip()
                inkImage(scale:2.5,drawing:highlights).draw(in:rect)
                c.restoreGState()
            }
            if let overlay, !scroll.typeset.isHidden {
                c.saveGState()
                if let printPath { c.addPath(printPath); c.clip() }
                draw(overlay, box: .mediaBox, in: c)
                c.restoreGState()
            }
            if hasInk {
                c.saveGState()
                if let penPath { c.addPath(penPath); c.clip() }
                inkImage(scale: 2.5).draw(in: rect)
                c.restoreGState()
            }
        }
        guard !data.isEmpty else { throw InkError.problem("暂时无法导出这一页。") }
        return data
    }
}

extension Paper {
    /// A launch-argument diagnostic. All disk reads and writes stay inside a new
    /// temporary directory. We never construct a default Paper or use its catalog.
    static func selfCheck() throws -> [String: Bool] {
        let fm = FileManager.default
        let test = fm.temporaryDirectory.appendingPathComponent("PaperCheck-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: test, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: test) }
        let sample = Paper(testFolder: test)
        let first = sample.pageID
        var answers = [String: Bool]()
        let points: [PKStrokePoint] = (0...24).map { n in
            let x = CGFloat(240 + n * 6)
            let y = CGFloat(290 - abs(n - 12) * 9)
            return PKStrokePoint(location: CGPoint(x: x, y: y), timeOffset: Double(n) / 100,
                                 size: CGSize(width: 8, height: 8), opacity: 1, force: 1,
                                 azimuth: 0, altitude: .pi / 2)
        }
        let path = PKStrokePath(controlPoints: points, creationDate: Date())
        let stroke = PKStroke(ink: PKInk(.pen, color: .black), path: path)
        let original = PKDrawing(strokes: [stroke])
        sample.canvas.drawing = original
        sample.canvasViewDrawingDidChange(sample.canvas)
        let source = try sample.snapshot()
        answers["paperStroke"] = source.pixels.first == 255 && (source.inkBox(below: 120)?.height ?? 0) > 75
        sample.undo()
        let undone = !sample.hasInk && sample.canRedo
        sample.redo()
        answers["paperUndo"] = undone && sample.hasInk && sample.canvas.drawing == original
        let marker = CGRect(x: 268, y: 225, width: 84, height: 8)
        let layer = UIGraphicsPDFRenderer(bounds: sample.rect).pdfData { ctx in
            ctx.beginPage()
            ctx.cgContext.setFillColor(UIColor.black.cgColor)
            ctx.cgContext.fill(marker)
        }
        let frame = CGRect(x: 210, y: 150, width: 210, height: 180)
            .applying(.init(scaleX: 1 / sample.size.width, y: 1 / sample.size.height))
        let item = Fragment(kind: .formula, text: "", latex: "v_{0}", note: "", source: Data(), frame: frame)
        let result = RenderResult(pdf: layer, items: [item], failed: [])
        func bounds(_ data: Data, at output: CGSize? = nil) throws -> CGRect {
            guard let provider = CGDataProvider(data: data as CFData), let doc = CGPDFDocument(provider),
                  let page = doc.page(at: 1), let cg = PDFSheet.raster(page, size: output ?? sample.size) else {
                throw InkError.problem("自检 PDF 读取失败。")
            }
            return try Gray(image: cg).inkBox()?.rect ?? .zero
        }
        sample.show(result, raw: false)
        let printed = try bounds(sample.exportPDF())
        let masked = sample.canvas.layer.mask != nil && !sample.scroll.typeset.isHidden
        answers["paperPDF"] = !printed.isEmpty && marker.insetBy(dx: -2, dy: -2).contains(printed)
            && printed.width >= marker.width - 2 && printed.height >= marker.height - 2
        sample.show(result, raw: true)
        let renderedRaw = try bounds(sample.exportPDF())
        answers["paperRaw"] = masked && sample.canvas.layer.mask == nil && sample.scroll.typeset.isHidden
            && sample.canvas.drawing == original && renderedRaw.height > 64 && renderedRaw.width > 95
        sample.addPage()
        let blank = !sample.hasInk && sample.pageID != first
        sample.go(0)
        sample.save()
        let restored = Paper(testFolder: test)
        answers["paperRestore"] = blank && restored.index == 0 && restored.count == 2 && restored.pageID == first
            && restored.canvas.drawing.strokes.count == 1
        let sourcePDF = test.appendingPathComponent("prompt.pdf")
        try layer.write(to: sourcePDF)
        try restored.importPDF(sourcePDF)
        let after = try restored.snapshot()
        let exported = try bounds(restored.exportPDF())
        answers["paperBackground"] = restored.isPDF && after.inkBox() == nil && restored.count == 3
            && exported.width > 80 && exported.height > 6
        // The first layout may occur with no window yet. Ink in the lower
        // portrait third would be lost if the page changed to landscape.
        restored.addPage()
        let portraitID = restored.pageID
        let portrait = CGSize(width: 834, height: 1194)
        func resize(_ w: CGFloat, _ h: CGFloat) {
            restored.scroll.frame = CGRect(x: 0, y: 0, width: w, height: h)
            restored.scroll.setNeedsLayout()
            restored.scroll.layoutIfNeeded()
        }
        resize(670, 955)
        let firstSize = restored.size
        let dx: CGFloat = 271, dy: CGFloat = 755
        let standing = original.transformed(using: .init(translationX: dx, y: dy))
        restored.canvasViewDidBeginUsingTool(restored.canvas)
        restored.canvas.drawing = standing
        restored.canvasViewDidEndUsingTool(restored.canvas)
        restored.canvasViewDrawingDidChange(restored.canvas)
        restored.show(result, raw: false)
        answers["paperStaleLayer"] = restored.canvas.layer.mask == nil && restored.scroll.typeset.isHidden
        let moved = marker.offsetBy(dx: dx, dy: dy)
        let half = CGRect(x: 0, y: 0, width: portrait.width/2, height: portrait.height/2)
        let halfPDF = UIGraphicsPDFRenderer(bounds: half).pdfData { ctx in
            ctx.beginPage()
            ctx.cgContext.setFillColor(UIColor.black.cgColor)
            ctx.cgContext.fill(moved.applying(.init(scaleX: 0.5, y: 0.5)))
        }
        var verticalItem = item
        verticalItem.frame = CGRect(x: 210 + dx, y: 150 + dy, width: 210, height: 180)
            .applying(.init(scaleX: 1/portrait.width, y: 1/portrait.height))
        let projected = RenderResult(pdf: halfPDF, items: [verticalItem], failed: [])
        restored.show(projected, raw: false)
        resize(1010, 640)
        answers["paperPortrait"] = firstSize == portrait && restored.size == portrait
            && restored.canvas.bounds.size == portrait && restored.scroll.surface.bounds.size == portrait
            && restored.scroll.typeset.bounds.size == portrait
        let visible = try bounds(restored.exportPDF(), at: portrait)
        answers["paperPortraitProjection"] = moved.insetBy(dx: -2, dy: -2).contains(visible)
            && abs(visible.width - moved.width) < 2 && abs(visible.height - moved.height) < 2
            && restored.penPath?.contains(CGPoint(x: moved.midX, y: moved.midY)) == false
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            let points = (0...12).map { n in
                PKStrokePoint(location: CGPoint(x: moved.midX, y: moved.midY - 100 + CGFloat(n) * 18),
                              timeOffset: Double(n)/100, size: CGSize(width: 18, height: 18),
                              opacity: 1, force: 1, azimuth: 0, altitude: .pi/2)
            }
            let partial = standing.erasingPath(PKStrokePath(controlPoints: points, creationDate: Date()))
            let originalID = standing.strokes.first?.path.id
            restored.canvas.drawing = partial
            restored.canvasViewDrawingDidChange(restored.canvas)
            restored.undo()
            let undone = restored.canvas.drawing.strokes.first?.path.id == originalID
                && restored.canvas.layer.mask != nil && restored.canvas.drawing == standing
            restored.redo()
            let parts = restored.canvas.drawing.strokes
            answers["paperPartialUndo"] = undone && parts.count >= 2
                && parts.allSatisfy { $0.path.id == originalID } && restored.canvas.layer.mask != nil
            restored.undo()
        }
        #endif
        restored.save()
        let reopened = Paper(testFolder: test)
        let lower = try reopened.snapshot()
        answers["paperPortraitRestore"] = reopened.pageID == portraitID && reopened.size == portrait
            && (lower.inkBox()?.cy ?? 0) > lower.height * 3/4
        let native = CGSize(width: 210, height: 297)
        let prompt = CGRect(x: 16, y: 31, width: 32, height: 11)
        let small = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: native)).pdfData { ctx in
            ctx.beginPage()
            ctx.cgContext.setFillColor(UIColor.black.cgColor)
            ctx.cgContext.fill(prompt)
        }
        let smallURL = test.appendingPathComponent("small.pdf")
        try small.write(to: smallURL)
        try reopened.importPDF(smallURL)
        let end = try bounds(reopened.exportPDF(), at: native)
        answers["paperSmallPDF"] = reopened.size.height > reopened.size.width
            && prompt.insetBy(dx: -1, dy: -1).contains(end) && abs(prompt.width - end.width) <= 1
            && abs(prompt.height - end.height) <= 1
        return answers
    }
}

extension Paper {
    /// Captured only after the last pen event has reached persistent storage.
    struct ArchiveState: Sendable {
        let directory: URL
        let pages: [Leaf]
        let selected: Int
    }
    func beginArchive() throws -> ArchiveState {
        guard !archiveInFlight else { throw InkError.problem("已有备份或恢复正在进行。") }
        let state = try archiveState()
        archiveInFlight = true
        return state
    }
    func endArchive() { archiveInFlight = false }
    func archiveState() throws -> ArchiveState {
        guard !inStroke else { throw InkError.problem("请先写完当前笔画。") }
        try flush()
        return try ArchiveState(directory: folder, pages: book.pages, selected: index)
    }

    // Files within this app-owned directory are hard-linked under fresh names.
    // Committing Pages.json atomically is the single switch that publishes them.
    // The links let a restart identify precisely which files belong to an
    // interrupted import, including a failure between two individual links.
    private var importStage: URL {
        get throws { try folder.appendingPathComponent(".physicsink-import-v1", isDirectory: true) }
    }
    private static func archiveNames(_ pages: [Leaf]) -> Set<String> {
        var names = Set<String>()
        for page in pages {
            let name = page.id.uuidString
            names.insert(name + ".drawing")
            names.insert("fixed-" + name + ".json")
            names.insert("check-" + name + ".json")
            if let id = page.source { names.insert(id.uuidString + ".pdf") }
        }
        return names
    }
    func cleanImportStage() throws {
        let stage = try importStage
        guard fileManager.fileExists(atPath: stage.path) else { return }
        let attributes = try fileManager.attributesOfItem(atPath: stage.path)
        guard attributes[.type] as? FileAttributeType == .typeDirectory else {
            throw InkError.problem("临时恢复位置不可用，原笔记未变。")
        }
        let referenced = Self.archiveNames(book.pages)
        let root = try folder
        for name in try fileManager.contentsOfDirectory(atPath: stage.path) where !referenced.contains(name) {
            let local = stage.appendingPathComponent(name)
            let destination = root.appendingPathComponent(name)
            guard fileManager.fileExists(atPath: destination.path) else { continue }
            let a = try fileManager.attributesOfItem(atPath: local.path)
            let b = try fileManager.attributesOfItem(atPath: destination.path)
            guard a[.type] as? FileAttributeType == .typeRegular,
                  b[.type] as? FileAttributeType == .typeRegular,
                  let inode = a[.systemFileNumber] as? NSNumber, inode == b[.systemFileNumber] as? NSNumber,
                  let device = a[.systemNumber] as? NSNumber, device == b[.systemNumber] as? NSNumber else { continue }
            try fileManager.removeItem(at: destination)
        }
        try fileManager.removeItem(at: stage)
    }
    func makeImportStage() throws -> URL {
        guard fileName == "Pages.json" else {
            throw InkError.problem("当前笔记目录需要修复。请先导出这一份，再恢复其他笔记。")
        }
        try cleanImportStage()
        let stage = try importStage
        try fileManager.createDirectory(at: stage, withIntermediateDirectories: false)
        return stage
    }
    func appendArchiveCopies(_ copies: [Leaf]) throws {
        guard !copies.isEmpty else { throw InkError.problem("备份中没有可恢复的页面。") }
        let root = try folder
        let stage = try importStage
        let allowed = Self.archiveNames(copies)
        guard allowed.isDisjoint(with: Self.archiveNames(book.pages)) else {
            throw InkError.problem("恢复副本不能覆盖原笔记。")
        }
        var expanded = book
        expanded.pages.append(contentsOf: copies)
        let catalog = try JSONEncoder().encode(expanded)
        for name in try fileManager.contentsOfDirectory(atPath: stage.path).sorted() {
            guard allowed.contains(name) else { throw InkError.problem("备份中存在未知的页面文件。") }
            let src = stage.appendingPathComponent(name)
            let dst = root.appendingPathComponent(name)
            // linkItem is exclusive and stays on the same app-container volume.
            try fileManager.linkItem(at: src, to: dst)
        }
        try catalog.write(to: file, options: .atomic)
        book = expanded
        count = book.pages.count
        needIndexSave = false
    }
}

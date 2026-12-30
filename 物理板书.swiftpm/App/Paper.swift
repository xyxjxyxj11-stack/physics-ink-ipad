import SwiftUI
import UIKit
import PencilKit
import CoreGraphics
import PDFKit

private extension PKStroke {
    var isWriting: Bool { ink.inkType != .marker && ink.inkType != .monoline }
}

/// Widths are page points. In particular, PencilKit's pressure-dependent
/// bitmap eraser cannot be assigned a width. Use its fixed-width counterpart.
enum InkWidth:String,CaseIterable,Identifiable {
    case pen,marker,eraser
    var id:String {rawValue}
    var title:String {
        switch self {
        case .pen:return "书写粗细"
        case .marker:return "记号笔粗细"
        case .eraser:return "橡皮大小"
        }
    }
    var widths:[CGFloat] {
        switch self {
        case .pen:return [1,1.6,2.5,3.2,4]
        case .marker:return [8,13,20,30,44]
        case .eraser:
            let range=PKEraserTool.EraserType.fixedWidthBitmap.validWidthRange
            return [range.lowerBound,24,34,48,64].map {min(range.upperBound,max(range.lowerBound,$0))}
        }
    }
    var key:String {"paperWidth."+rawValue}
    var preferred:CGFloat {
        let saved=CGFloat(UserDefaults.standard.double(forKey:key))
        return widths.first {abs($0-saved)<0.001} ?? widths[self == .eraser ? 0:2]
    }
}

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
    private let reference = CAShapeLayer()
    private var lastReference:CellMode?
    private var lastKept:GridFootprint?
    private let outlines = CAShapeLayer()
    private let boxes = CAShapeLayer()
    private let notation = CAShapeLayer()
    private var labels = [UILabel]()
    private var lastBands = [FormulaBand]()
    private var lastScripts = false
    private var lastLocal = false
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
        reference.fillColor=nil
        reference.strokeColor=UIColor(red:0.17,green:0.46,blue:0.46,alpha:0.16).cgColor
        reference.lineWidth=0.55
        lines.addSublayer(reference)
        let teal = UIColor(red: 0.04, green: 0.37, blue: 0.35, alpha: 1)
        outlines.fillColor = teal.withAlphaComponent(0.043).cgColor
        outlines.strokeColor = teal.withAlphaComponent(0.33).cgColor
        outlines.lineWidth = 0.85
        boxes.fillColor = UIColor.white.withAlphaComponent(0.56).cgColor
        boxes.strokeColor = teal.withAlphaComponent(0.31).cgColor
        boxes.lineWidth = 0.65
        notation.fillColor = nil
        notation.strokeColor = teal.withAlphaComponent(0.36).cgColor
        notation.lineWidth = 0.86
        notation.lineCap = .round
        notation.lineJoin = .round
        lines.addSublayer(outlines)
        lines.addSublayer(boxes)
        lines.addSublayer(notation)
    }
    required init?(coder: NSCoder) { nil }
    func display(step:CGFloat,visible:Bool,showScripts:Bool,bands:[FormulaBand],drawing:PKDrawing,
                 ruling:CellMode?=nil,localOnly:Bool=false,kept:GridFootprint?=nil) {
        isHidden = !visible
        scripts.isHidden = !visible || !showScripts
        let size = bounds.size
        guard visible, step > 0, size.width > 0, size.height > 0,
              lastStep != step || lastSize != size || showScripts != lastScripts || bands != lastBands ||
              ruling != lastReference || lastLocal != localOnly || lastKept != kept else {return}
        lastKept=kept
        lastLocal=localOnly
        lastReference=ruling
        lastBands = bands
        lastScripts = showScripts
        lastSize = size
        lastStep = step
        let columns = Int(size.width / step), rows = Int(size.height / step)
        guard rows > 0, columns > 0 else { lines.path = nil; scripts.path = nil; return }
        let width = CGFloat(columns) * step, height = CGFloat(rows) * step
        let path = CGMutablePath()
        // A single stroked path gives every crossing the same light opacity.
        // Neither partial right-hand columns nor partial bottom rows receive lines.
        let grid=CellGrid(size:size,step:step,bands:bands,kept:kept)
        if !localOnly,kept?.cells.isEmpty == false {
            for at in grid.addresses {path.addRect(grid.pageRect(at))}
        } else if !localOnly {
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
        }
        // Local formula guides replace the page's global corner marks.
        let guides=CGMutablePath(),corners=CGMutablePath()
        if showScripts || ruling == .english {
            for at in grid.addresses where grid.role(at)==nil {
                let cell=grid.pageRect(at)
                if showScripts {
                    let zoom=CGAffineTransform(scaleX:cell.width,y:cell.height)
                    for slot in [CellSlot.upper,.lower] {
                        corners.addRect(FormulaRole.math.unit(slot).applying(zoom)
                            .offsetBy(dx:cell.minX,dy:cell.minY))
                    }
                } else {
                    // The English baselines live under PencilKit only.
                    let gap=0.04*cell.width
                    for offset:CGFloat in [0.18,0.42,0.735,0.895] {
                        let y=cell.minY+offset*cell.height
                        guides.move(to:CGPoint(x:cell.minX+gap,y:y))
                        guides.addLine(to:CGPoint(x:cell.maxX-gap,y:y))
                    }
                }
            }
        }
        for label in labels { label.removeFromSuperview() }
        labels.removeAll(keepingCapacity: true)
        let strips = CGMutablePath(), details = CGMutablePath(), marks = CGMutablePath()
        func hint(_ text:String,_ frame:CGRect,_ scale:CGFloat,variable:Bool=false) {
            let label = UILabel(frame: frame)
            label.isAccessibilityElement = false
            label.text = text
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.43
            let pointSize = frame.height * scale
            label.font = variable ? UIFont(name:Assets.latinPostScript,size:pointSize) ?? .italicSystemFont(ofSize:pointSize) :
                .systemFont(ofSize:pointSize)
            label.textColor = UIColor(red: 0.02, green: 0.32, blue: 0.30, alpha: 0.32)
            addSubview(label)
            labels.append(label)
        }
        for band in bands {
            let step=grid.pitch(at:band.start)
            let zoom=CGAffineTransform(scaleX:step,y:step)
            let x = CGFloat(band.start.col), y0 = CGFloat(band.start.row), roles = band.roles
            let zone = CGRect(x: x, y: y0, width: CGFloat(roles.count), height: CGFloat(band.rows)).applying(zoom)
            strips.addRoundedRect(in: zone.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 3, cornerHeight: 3)
            if localOnly {
                // Only the separators inside this strip are missing. Its
                // outer boundary already belongs to the rounded outline.
                for index in roles.indices.dropFirst() {
                    let divider=zone.minX+CGFloat(index)*step
                    path.move(to:CGPoint(x:divider,y:zone.minY+0.5))
                    path.addLine(to:CGPoint(x:divider,y:zone.maxY-0.5))
                }
            }
            for split in band.separators {
                let lineY=(y0+CGFloat(split))*step
                let inset=band.inset(at:split)*step
                marks.move(to:CGPoint(x:zone.minX+inset,y:lineY))
                marks.addLine(to:CGPoint(x:zone.maxX-inset,y:lineY))
                if split==2 {
                    marks.move(to:CGPoint(x:zone.minX+inset,y:lineY+0.8))
                    marks.addLine(to:CGPoint(x:zone.maxX-inset,y:lineY+0.8))
                }
            }
            for row in 0..<band.rows {
                let y=y0+CGFloat(row)
                for (offset, role) in roles.enumerated() {
                    let dx=x+CGFloat(offset)
                    for line in role.guideLines {
                        func point(_ p:CGPoint)->CGPoint { CGPoint(x:(dx+p.x)*step,y:(y+p.y)*step) }
                        guard let start=line.first else {continue}
                        marks.move(to:point(start))
                        for p in line.dropFirst() {marks.addLine(to:point(p))}
                    }
                    if let accent=role.accent {
                        hint(accent.text,accent.frame.offsetBy(dx:dx,dy:y).applying(zoom),0.85)
                    }
                    for slot in role.slots {
                        let area = role.unit(slot).offsetBy(dx:dx,dy:y).applying(zoom)
                        if slot.isScript || role == .limit { details.addRect(area) }
                        guard let text = role.hint(slot) else { continue }
                        let variable = role == .numbers || role == .x || role == .t
                        hint(text,area,slot.isScript ? 0.65:0.84,variable:variable)
                    }
                }
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        reference.frame=bounds
        reference.path=guides.isEmpty ? nil:guides
        outlines.frame = bounds
        outlines.path = strips
        boxes.frame = bounds
        boxes.path = details
        notation.frame = bounds
        notation.path = marks
        scripts.frame = bounds
        scripts.path = showScripts ? corners : nil
        lines.path = path.isEmpty ? nil:path
        CATransaction.commit()
        refreshHints(drawing)
    }
    func refreshHints(_ drawing: PKDrawing) {
        guard !labels.isEmpty else { return }
        let bounds = drawing.strokes.compactMap { $0.isWriting ? $0.renderBounds : nil }
        for label in labels {
            let area = label.frame
            label.isHidden = bounds.contains { $0.intersects(area) }
        }
    }
}

/// Persist only the viewing transform. Page coordinates and ink never change.
/// Scale relative to fit keeps the same part readable in a different split.
private struct PDFPosition: Codable, Equatable {
    let x: CGFloat, y: CGFloat, scale: CGFloat
    var valid: Bool { (0...1).contains(x) && (0...1).contains(y) && scale.isFinite && scale > 1 }
}

/// Everything in this view is expressed in paper points. Zoom is applied once to
/// the stack, never independently to the PDF, replacement glyphs or Pencil ink.
@MainActor private final class PaperScroll: UIScrollView, UIScrollViewDelegate {
    let surface = UIView()
    let background = UIImageView()
    let guides = PaperGridGuides(frame: .zero)
    let highlight = UIImageView()
    let markerImage = UIImageView()
    let typeset = UIImageView()
    let printImage = UIImageView()
    let sketch = UIImageView()
    let sketchImage = UIImageView()
    let foreground = UIImageView()
    let foregroundImage = UIImageView()
    private var formulaLayer:UIView?
    private var symbols=[UUID:FormulaImage]()
    func display(_ values:[PlacedFormula]) {
        guard !values.isEmpty else {
            symbols.removeAll()
            formulaLayer?.removeFromSuperview();formulaLayer=nil
            return
        }
        let layer: UIView
        if let formulaLayer {layer=formulaLayer}
        else {
            layer=UIView(frame:surface.bounds)
            layer.isUserInteractionEnabled=false
            surface.insertSubview(layer,aboveSubview:typeset)
            formulaLayer=layer
        }
        let ids=Set(values.map(\.id))
        for id in symbols.keys.filter({!ids.contains($0)}) {
            symbols.removeValue(forKey:id)?.removeFromSuperview()
        }
        for mark in values {
            let image=symbols[mark.id] ?? FormulaImage(frame:mark.frame)
            if image.superview==nil {
                layer.addSubview(image);symbols[mark.id]=image
            }
            image.frame=mark.frame
            image.configure(mark.key,mark.tone)
        }
    }
    var viewportChanged: (() -> Void)?
    private var previousSize = CGSize.zero
    private var needsFit = true
    private var placing = false
    private var fitting = false
    var resized: (() -> Void)?
    var settled: (() -> Void)?
    private var pendingPosition: PDFPosition?
    var position: PDFPosition? {
        guard !placing, !fitting, !needsFit, minimumZoomScale > 0, zoomScale > minimumZoomScale + 0.001,
              surface.bounds.width > 0, surface.bounds.height > 0 else { return nil }
        let point = surface.convert(CGPoint(x: bounds.midX, y: bounds.midY), from: self)
        return PDFPosition(x: min(1, max(0, point.x / surface.bounds.width)),
                           y: min(1, max(0, point.y / surface.bounds.height)),
                           scale: zoomScale / minimumZoomScale)
    }
    var laidOut: Bool {
        !placing && !fitting && !needsFit && bounds.width > 30 && bounds.height > 30
    }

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
        highlight.addSubview(markerImage)
        surface.addSubview(typeset)
        typeset.addSubview(printImage)
        surface.addSubview(sketch)
        sketch.addSubview(sketchImage)
        surface.addSubview(foreground)
        foreground.addSubview(foregroundImage)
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
    func fit(restoring position: PDFPosition? = nil) {
        pendingPosition = position
        needsFit = true
        setNeedsLayout()
    }
    private func center(on point: CGPoint) {
        let x = point.x * zoomScale - bounds.width / 2
        let y = point.y * zoomScale - bounds.height / 2
        contentOffset = CGPoint(
            x: max(-contentInset.left, min(x, contentSize.width - bounds.width + contentInset.right)),
            y: max(-contentInset.top, min(y, contentSize.height - bounds.height + contentInset.bottom)))
    }
    func focus(_ area: CGRect) {
        layoutIfNeeded()
        guard bounds.width > 60, bounds.height > 60, !area.isEmpty else { return }
        let visibleWidth=max(area.width, surface.bounds.width * 0.46)
        let visibleHeight=max(area.height, surface.bounds.height * 0.16)
        let fit=min((bounds.width-36)/visibleWidth,(bounds.height-36)/visibleHeight)
        setZoomScale(max(minimumZoomScale,min(maximumZoomScale,fit)), animated:false)
        centerPage()
        center(on: CGPoint(x: area.midX, y: area.midY))
    }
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
        if let position = pendingPosition, position.valid {
            setZoomScale(min(maximumZoomScale, zoom * position.scale), animated: false)
            centerPage()
            center(on: CGPoint(x: position.x * s.width, y: position.y * s.height))
        } else {
            if reset { setZoomScale(zoom, animated: false) }
            centerPage()
            if reset {
                contentOffset = CGPoint(x: -contentInset.left, y: -contentInset.top)
            } else if old != previousSize {
                center(on: anchor)
            }
        }
        pendingPosition = nil
        viewportChanged?()
    }
    private func centerPage() {
        let x = max(0, (bounds.width - surface.frame.width) * 0.5)
        let y = max(0, (bounds.height - surface.frame.height) * 0.5)
        let inset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        if contentInset != inset { contentInset = inset }
    }
    func viewForZooming(in scrollView: UIScrollView) -> UIView? { surface }
    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerPage()
        if !placing { viewportChanged?() }
    }
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if !placing { viewportChanged?() }
    }
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        if laidOut { settled?() }
    }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate && laidOut { settled?() }
    }
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        if laidOut { settled?() }
    }
}

@MainActor struct PaperView: UIViewRepresentable {
    let paper: Paper
    func makeUIView(context: Context) -> UIScrollView { paper.viewport }
    func updateUIView(_ view: UIScrollView, context: Context) {}
}

struct PaperDocument: Sendable, Equatable {
    let id: UUID, url: URL, rows: [Int:Int], page: Int
    var title = "PDF"
}

struct ExamSection: Identifiable, Sendable, Equatable {
    let id: UUID, title: String, start: Int
    var length: Int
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
    @Published private(set) var document: PaperDocument?
    @Published private(set) var exams = [ExamSection]()
    private var catalogSize = -1
    private(set) var knownPDFs = Set<String>()
    private(set) var totalPDFBytes = 0
    private var keptGrid:GridFootprint?
    @Published private(set) var gridStep: CGFloat = 52
    @Published private(set) var gridVisible = true
    @Published private(set) var usesGrid = true
    @Published private(set) var bands = [FormulaBand]()
    var hasLocalBands:Bool { !usesGrid && !bands.isEmpty }
    @Published private(set) var formulas=[PlacedFormula]()
    @Published var formulaSelection:PlacedFormula?
    enum Placement: Equatable {
        case add(FormulaBand)
        case equation(PlacedFormula)
        case remove
    }
    @Published private(set) var placement: Placement?
    var integralEnabled: Bool {
        if case let .add(band) = placement,band.kind == .integralSign {return true}
        return bands.contains{$0.kind == .integralSign && !$0.isRetainedSign}
    }
    func toggleIntegral() {
        if integralEnabled {
            if case let .add(band) = placement,band.kind == .integralSign {cancelPlacement()}
            let kept=bands.compactMap { band -> FormulaBand? in
                guard band.kind == .integralSign && !band.isRetainedSign else {return band}
                return occupied(band) ? band.retainingSign():nil
            }
            if kept != bands {editBands(kept,visible:gridVisible)}
        } else {
            beginPlacement(.add(FormulaBand(start:.init(row:0,col:0),kind:.integralSign)))
        }
    }
    var canChangeGrid: Bool { !hasInk && bands.isEmpty && placement == nil }
    var recognitionGrid: CellGrid { CellGrid(size: size, step: gridStep, bands: bands, kept: keptGrid) }
    private lazy var select = UITapGestureRecognizer(target: self, action: #selector(tappedPaper(_:)))
    var ruling:CellMode? {
        didSet {if oldValue != ruling {drawGuides()}}
    }
    var showsScriptGuides: Bool = false {
        didSet { if showsScriptGuides != oldValue { drawGuides() } }
    }
    @Published var pencilOnly = true { didSet { configureInput() } }
    @Published var eraser = false { didSet { configureInput() } }
    @Published var marker = false { didSet { configureInput() } }
    // On unruled sheets a formula-only switch is local. A drawing in
    // the margin must stay ink even after languages are turned on later.
    var onlyTemplateInk = false { didSet { if onlyTemplateInk != oldValue { configureInput() } } }
    private var drawsOutsideTemplates:Bool { sketching || (onlyTemplateInk && hasLocalBands) }
    var sketching = false { didSet { if sketching != oldValue { configureInput() } } }
    @Published private(set) var lassoNotice: String?
    var lasso = false { didSet { if lasso != oldValue { lassoNotice=nil; configureInput() } } }
    @Published private(set) var writingTone=InkSwatch.selected(false)
    @Published private(set) var markerTone=InkSwatch.selected(true)
    @Published private var strokeWidths=Dictionary(uniqueKeysWithValues:InkWidth.allCases.map{($0,$0.preferred)})
    func width(_ tool:InkWidth)->CGFloat {strokeWidths[tool] ?? tool.preferred}
    func chooseWidth(_ value:CGFloat,for tool:InkWidth) {
        guard tool.widths.contains(value),width(tool) != value else {return}
        strokeWidths[tool]=value
        UserDefaults.standard.set(Double(value),forKey:tool.key)
        configureInput()
    }
    var tone:InkSwatch {marker ? markerTone:writingTone}
    func choose(_ value:InkSwatch){
        guard (marker ? InkSwatch.markers:InkSwatch.writing).contains(value) else {return}
        if marker {markerTone=value} else {writingTone=value}
        UserDefaults.standard.set(value.id,forKey:marker ? "markerTone":"writingTone")
        configureInput()
    }
    // One PencilKit history includes all kinds of ink. Only the handwriting
    // layer reaches OCR and takes ownership of displayed characters.
    var handwriting:PKDrawing {
        let ink=canvas.drawing
        if ink == drawing { return writing }
        if ink.strokes.allSatisfy(\.isWriting) {return ink}
        return PKDrawing(strokes:ink.strokes.filter(\.isWriting))
    }
    private var writing=PKDrawing()
    private var snapshotCache:(ink:PKDrawing,size:CGSize,pixels:Gray)?
    func releaseSnapshot(){snapshotCache=nil}
    // Reconstructing PKDrawing(strokes:) assigns a new drawing identity, even
    // if only a highlighter was added. Stroke equality by ID alone would also
    // miss transforms, recoloring and split bitmap erasures.
    private static func sameInk(_ first:PKStroke,_ second:PKStroke)->Bool {
        if (first as PKStrokeReference) === (second as PKStrokeReference) {return true}
        guard (first.path as PKStrokePathReference) === (second.path as PKStrokePathReference),
              first.transform == second.transform,first.randomSeed == second.randomSeed,
              first.ink.inkType == second.ink.inkType,first.ink.color.isEqual(second.ink.color),
              first.mask == nil,second.mask == nil else {return false}
        #if compiler(>=6.4)
        if #available(iOS 27.0,macCatalyst 27.0,*) {
            return first.id==second.id && first.renderGroupID==second.renderGroupID && first.renderState==second.renderState
        }
        #endif
        return true
    }
    private var highlights=PKDrawing()
    private var sketches=PKDrawing()
    private var templateStart: PKDrawing?
    private var recordedStroke = false
    private var markerClip:CGPath?
    private(set) var size = CGSize(width: 1194, height: 834)
    var pageID: String { book.pages[index].id.uuidString }
    var onChange: (() -> Void)?
    // Retry any failed manual edits before a page switch, backup or update.
    var onSaveMetadata: (() throws -> Void)?
    var onBegin: (() -> Void)?
    var onMove: (([PKStroke], CGPoint) -> Void)?
    var onFingerTap: ((CGPoint) -> Void)?
    var onInsertedFormula: ((String) -> Void)?
    var onPlacementCommitted: ((FormulaBand?) -> Void)?
    var onNavigate:(()->Void)?
    @objc private func navigate(_ gesture:UIGestureRecognizer) {
        if gesture.state == .began {onNavigate?()}
    }
    func editorAnchor(for slot:CGRect)->CGRect {
        let box=slot.applying(CGAffineTransform(scaleX:size.width,y:size.height))
        let local=canvas.convert(box,to:scroll)
        return local.offsetBy(dx:-scroll.bounds.minX,dy:-scroll.bounds.minY)
    }
    @objc private func tappedPaper(_ tap:UITapGestureRecognizer) {
        guard !inStroke,tap.state == .ended,size.width>0,size.height>0 else {return}
        let p=tap.location(in:canvas)
        guard rect.contains(p) else {return}
        if placement != nil {
            do { try place(at: p) } catch { onError?(error.localizedDescription) }
            return
        }
        guard pencilOnly else {return}
        if let hit=formulas.last(where:{$0.frame.insetBy(dx:-3,dy:-3).contains(p)}) {
            formulaSelection=hit
            return
        }
        guard !raw else {return}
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
        var kept:GridFootprint?
        // Missing in versions where full-page ruling was automatic.
        // Store this per sheet, including editable copies from backups.
        var explicitMode:Bool? = true
        func valid(size:CGSize,bands:[FormulaBand])->Bool {
            guard step.isFinite,step==Self.snap(step),kept?.valid(size:size,step:step) != false else {return false}
            return bands.isEmpty || CellGrid(size:size,step:step,kept:kept).mapping(bands) != nil
        }
        static func snap(_ value: CGFloat) -> CGFloat {
            (min(96, max(32, value)) / 4).rounded() * 4
        }
    }
    struct Leaf: Codable, Sendable {
        var id = UUID()
        var source: UUID?
        // Just the first page carries a local display name and duplicate check. Never store a provider URL.
        var pdfTitle: String?
        var pdfDigest: String?
        var pdfBytes: Int?
        var number = 0
        // Unwritten sheets may follow orientation. The very first stroke fixes
        // the coordinate system for all future edits, rotations and corrections.
        var portrait: Bool?
        // Earlier builds centered small PDFs at 1:1. Preserve those coordinates
        // only if they already have handwriting placed against that old layout.
        var fitBackground: Bool?
        var grid: GridSettings?
        var bands: [FormulaBand]?
        var formulas: [PlacedFormula]?
    }
    private struct Book: Codable {
        var pages = [Leaf(grid:GridSettings(enabled:false))]
        var selected = 0
        // Only explicit settings on ordinary notepaper change the default for
        // future blank pages. Opening a PDF or an old notebook never changes it.
        var blankGrid: GridSettings?
        var newSheet:Leaf {
            var next=blankGrid ?? GridSettings(enabled:false)
            next.kept=nil
            if next.explicitMode != true {
                // Legacy pitch is still useful for optional templates.
                next=GridSettings(step:next.step,enabled:false)
            }
            return Leaf(grid:next)
        }
        // Local reliability metadata is intentionally absent from Leaf and
        // therefore from both editable backups and shared PDFs.
        var revision: UUID?
        var drawingIDs: Set<UUID>?

        // A genuinely blank page has no required PencilKit file. Forget a
        // deleted drawing as soon as its empty replacement has been saved.
        mutating func markDrawing(_ id: UUID, present: Bool) -> Bool {
            guard present != (drawingIDs?.contains(id) == true) else { return false }
            if present {
                if drawingIDs == nil { drawingIDs = [] }
                drawingIDs?.insert(id)
            } else { drawingIDs?.remove(id) }
            return true
        }
    }
    private struct Selection: Codable {
        let revision: UUID
        let page: UUID
    }
    private var book = Book()
    private var storageBlocked = false
    private var firstDirty: Date?
    private var storage: LocalPaperStorage { get throws { try LocalPaperStorage(root: folder) } }
    private var initialError: String?
    private var pendingSave: Task<Void, Never>?
    private var needIndexSave = false, needDrawingSave = false
    private var archiveInFlight = false
    private let fileName = "Pages.json"
    private struct SheetState {
        let drawing: PKDrawing
        let bands: [FormulaBand]
        let formulas: [PlacedFormula]
        let enabled: Bool
        let step: CGFloat
        let kept:GridFootprint?
    }
    private var state: SheetState { SheetState(drawing: drawing, bands: bands, formulas:formulas, enabled: usesGrid, step: gridStep, kept: keptGrid) }
    private var previous: [SheetState] = [], next: [SheetState] = []
    private var drawing = PKDrawing()
    private var inStroke = false
    private var bgPage: CGPDFPage?
    private var backgroundURL: URL? {
        didSet { if backgroundURL != oldValue { annotatedSource = nil } }
    }
    private var annotatedSource: PDFDocument?
    // View state is disposable. Keeping it out of Pages.json avoids rewriting
    // a long catalog on every pan and keeps notebook backups unchanged.
    private var positionFile: URL?
    private var savedPosition: PDFPosition?
    private func rememberPosition() {
        guard let url = positionFile, scroll.laidOut else { return }
        let value = scroll.position
        guard value != savedPosition else { return }
        do {
            if let value, value.valid {
                try JSONEncoder().encode(value).write(to: url, options: .atomic)
            } else if fileManager.fileExists(atPath: url.path) {
                try fileManager.removeItem(at: url)
            }
            savedPosition = value
        } catch {
            // A full disk must not block navigation or overwrite the notebook.
        }
    }
    private var legacyPlacement = false
    private var overlay: CGPDFPage?
    private var personalOverlay=false
    private var overlayBytes: Data?
    private var printCells=[CellAddress:[Fragment]]()
    private var cellViews=[CellAddress:UIImageView]()
    private var tileWindow=CGRect.null
    // PDF display tiles are a cache, independent of recognition addresses.
    // Keep their physical side stable across changes to the next writing size.
    private var tileSide:CGFloat=52
    private func tileRect(_ at:CellAddress)->CGRect {at.pageRect(base:tileSide)}
    private var invalidateType=false
    private var regions: [CGRect] = []
    // A completed fraction has two coordinate systems. Keep its original input
    // area for new pen strokes and its measured glyph positions for taps.
    private struct FractionArea:Equatable {
        let rects:[CGRect]
    }
    private var fractionAreas:[FractionArea]=[]
    private var printedPaths:Set<InkSource>?
    private var overlayInk=PKDrawing()
    private var preview:CAShapeLayer?
    private var trace:CGMutablePath?
    // Free writing can be typeset wider than the original stroke. Reserve
    // both areas when placing a local template or translating a selection.
    private var printedAreas:[(ink:CGRect,output:CGRect)]=[]
    private var raw = false
    private var lastPoint: CGPoint?
    private var rect: CGRect { CGRect(origin: .zero, size: size) }
    private var penPath: CGPath?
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
    // Offscreen composition does not load a catalog, attach input callbacks,
    // schedule recognition, or save ink. Even its fallback root is temporary.
    private init(exportRoot: URL) {
        testFolder = exportRoot
        super.init()
    }
    private init(testFolder: URL?) {
        self.testFolder = testFolder
        super.init()
        canvas.drawingGestureRecognizer.addTarget(self, action: #selector(track(_:)))
        select.allowedTouchTypes=[NSNumber(value:UITouch.TouchType.direct.rawValue)]
        select.cancelsTouchesInView=false
        select.delaysTouchesBegan=false
        scroll.surface.addGestureRecognizer(select)
        scroll.panGestureRecognizer.addTarget(self,action:#selector(navigate(_:)))
        scroll.pinchGestureRecognizer?.addTarget(self,action:#selector(navigate(_:)))
        configureInput()
        scroll.resized = { [weak self] in self?.adaptBlank() }
        scroll.viewportChanged = { [weak self] in self?.refreshTiles() }
        scroll.settled = { [weak self] in self?.rememberPosition() }
        openNotebook()
    }

    private func notice(_ message: String) {
        if let onError { onError(message) }
        else if let old = initialError {
            if !old.contains(message) { initialError = old + "\n" + message }
        } else { initialError = message }
    }

    private func openNotebook() {
        do {
            try loadCatalog()
            let initial = book.selected
            // A single unavailable page must not hide the other pages.
            for i in [initial] + book.pages.indices.filter({ $0 != initial }) {
                do {
                    try activate(i)
                    save()
                    return
                } catch {
                    if i == initial {
                        let reason = LocalPaperStorage.error(error, saving: false).localizedDescription
                        notice("第 \(i+1) 页暂时无法打开。\(reason)")
                    }
                }
            }
            // Every original leaf is still in the catalog. Commit exactly one
            // writable sheet before showing it, never a new detached notebook.
            book.pages.append(book.newSheet)
            try activate(book.pages.count-1, publish: true, appended: true)
            notice("原页面已全部保留，临时记录请用最后一页。")
        } catch {
            storageBlocked = true
            canvas.isUserInteractionEnabled = false
            notice(LocalPaperStorage.error(error, saving: false).localizedDescription + " 已停止写入，请检查后重新打开。")
        }
    }

    private func loadCatalog() throws {
        let store = try storage, url = try file
        func decode(_ data: Data) throws -> Book {
            let value = try JSONDecoder().decode(Book.self, from: data)
            guard value.pages.indices.contains(value.selected), Set(value.pages.map(\.id)).count == value.pages.count,
                  value.pages.allSatisfy({ $0.source == nil ? $0.number == 0 : $0.number > 0 }) else {
                throw InkError.problem("页码索引无效。")
            }
            return value
        }
        do {
            if let current = try store.load(url, label: "笔记目录", expected: true, decode: decode, warn: notice) {
                book = current
            }
        } catch let issue as LocalPaperStorage.Unavailable {
            // Pre-recovery builds may have no mirror. Salvage recognizable
            // leaves only in this notebook. Never infer which PDF a loose
            // drawing belonged to, or discard a surviving damaged original.
            let names = try fileManager.contentsOfDirectory(atPath: store.root.path).sorted()
            var pages = [Leaf]()
            var knownIDs = Set<UUID>()
            if let original = try store.bytes(url) {
                if let known = try? JSONDecoder().decode(Book.self, from: original),
                   !known.pages.isEmpty, Set(known.pages.map(\.id)).count == known.pages.count,
                   known.pages.allSatisfy({ $0.source == nil ? $0.number == 0 : $0.number > 0 }) {
                    pages = known.pages
                    knownIDs = known.drawingIDs ?? []
                }
                let name = try store.retainOriginal(url, bytes: original)
                notice("原目录无法读取。损坏原件保留为“\(name)”。")
            }
            if pages.isEmpty {
                for name in names where name.hasSuffix(".drawing") {
                    guard let id = UUID(uuidString: String(name.dropLast(8))),
                          try store.isRegular(store.root.appendingPathComponent(name)) else { continue }
                    knownIDs.insert(id)
                    pages.append(Leaf(id: id, grid: GridSettings(enabled: false)))
                }
                for name in names where name.hasSuffix(".pdf") {
                    guard let id = UUID(uuidString: String(name.dropLast(4))),
                          try store.isRegular(sourceURL(id)),
                          let pdf = CGPDFDocument(try sourceURL(id) as CFURL), pdf.isUnlocked, pdf.numberOfPages > 0 else { continue }
                    pages += (1...pdf.numberOfPages).map { Leaf(source: id, number: $0, fitBackground: true) }
                }
            }
            if !pages.isEmpty {
                book = Book(pages: pages, drawingIDs: knownIDs)
                notice("已从本机文件重建目录。请核对页序，未能确认对应关系的笔迹与题纸分开保留。")
            } else if !issue.missing {
                notice("没有找到可读页面。已保留原件，请从备份添加副本。")
            }
            needIndexSave = true
            return
        }
        if let revision = book.revision, let url = try? store.reliefFolder(create: false).appendingPathComponent("selection.json"),
           let data = try? store.bytes(url), let last = try? JSONDecoder().decode(Selection.self, from: data),
           revision == last.revision, let selected = book.pages.firstIndex(where: { $0.id == last.page }) {
            book.selected = selected
        }
        do { try cleanImportStage() }
        catch { notice("上次恢复的临时副本暂时无法清理，原笔记已保留。") }
    }

    private func configureInput() {
        templateStart = nil
        canvas.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        scroll.panGestureRecognizer.minimumNumberOfTouches = pencilOnly ? 1 : 2
        if lasso { canvas.tool = PKLassoTool() }
        else if eraser {
            canvas.tool = PKEraserTool(.fixedWidthBitmap, width: width(.eraser))
        }
        else if marker {
            canvas.tool = PKInkingTool(.marker, color: markerTone.color.withAlphaComponent(0.65), width: width(.marker))
        }
        else { canvas.tool = PKInkingTool(drawsOutsideTemplates ? .monoline : .pen, color: writingTone.color, width: width(.pen)) }
    }
    func fit() {
        scroll.fit()
        scroll.layoutIfNeeded()
        rememberPosition()
    }
    func zoom(by multiplier:CGFloat){
        let next=max(scroll.minimumZoomScale,min(scroll.maximumZoomScale,scroll.zoomScale*multiplier))
        let center=scroll.surface.convert(CGPoint(x:scroll.bounds.midX,y:scroll.bounds.midY),from:scroll)
        let target=CGSize(width:scroll.bounds.width/max(next,0.01),height:scroll.bounds.height/max(next,0.01))
        scroll.zoom(to:CGRect(x:center.x-target.width/2,y:center.y-target.height/2,
                              width:target.width,height:target.height),animated:!UIAccessibility.isReduceMotionEnabled)
    }
    private var gridSettings:GridSettings {
        GridSettings(step:gridStep,visible:gridVisible,enabled:usesGrid,kept:keptGrid)
    }
    private var draftCells:Set<CellAddress>?
    private func occupiedCells(_ grid:CellGrid,_ ink:PKDrawing,_ templates:[FormulaBand])->Set<CellAddress> {
        let boxes=usesGrid ? ink.strokes.compactMap{$0.isWriting ? $0.renderBounds:nil}:[]
        return grid.occupied(boxes,templates:templates)
    }
    private func drawGuides(_ preview:GridSettings?=nil) {
        let active=bands.filter{!$0.isRetainedSign}
        let visible=usesGrid ? (placement != nil || gridVisible):(gridVisible && !active.isEmpty)
        let settings=preview ?? gridSettings
        scroll.guides.display(step:settings.step,visible:visible,showScripts:usesGrid && showsScriptGuides,
                              bands:active,drawing:drawing,ruling:usesGrid ? ruling:nil,localOnly:!usesGrid,kept:settings.kept)
    }
    private func applyGrid(_ settings: GridSettings) {
        draftCells=nil
        keptGrid=settings.kept
        if settings.step != gridStep { gridStep = settings.step }
        if settings.enabled != usesGrid { usesGrid = settings.enabled; configureInput() }
        if settings.visible != gridVisible { gridVisible = settings.visible }
        if eraser { configureInput() }
        drawGuides()
    }
    private func resizedGrid(_ value:CGFloat)->GridSettings {
        var settings=gridSettings
        let step=GridSettings.snap(value)
        guard step != gridStep else {return settings}
        let grid=recognitionGrid
        let occupied=draftCells ?? occupiedCells(grid,drawing,bands)
        draftCells=occupied
        settings.step=step
        settings.kept=grid.footprint(for:occupied,step:step)
        return settings
    }
    // Dragging only changes the guide paths. No disk writes, OCR, page
    // mutation or undo entries until the slider is released.
    func previewGrid(step:CGFloat?) {
        guard let step,step.isFinite,!inStroke,!archiveInFlight else {
            draftCells=nil
            drawGuides()
            return
        }
        drawGuides(resizedGrid(step))
    }
    func configureGrid(step: CGFloat? = nil, visible: Bool? = nil, enabled: Bool? = nil) {
        guard !inStroke,!archiveInFlight else {previewGrid(step:nil);return}
        // PencilKit can deliver the last pressure sample after pen-up. The
        // new stroke must belong to the lattice the writer actually saw.
        if canvas.drawing != drawing {canvasViewDrawingDidChange(canvas)}
        var settings=gridSettings
        if let step,step.isFinite {settings=resizedGrid(step)}
        draftCells=nil
        if let visible { settings.visible = visible }
        if canChangeGrid, let enabled { settings.enabled = enabled }
        guard settings != book.pages[index].grid else {drawGuides();return}
        guard settings.valid(size:size,bands:bands) else {
            drawGuides()
            notice("这次格距无法保留原笔记，已维持原位。")
            return
        }
        var updated=book
        updated.pages[index].grid=settings
        // An old page can have a different mode from new paper. Changing
        // its size or visibility must never turn a blank page into a grid.
        if !isPDF && !hasLocalBands,
           (enabled != nil && canChangeGrid) || book.newSheet.grid?.enabled==settings.enabled {
            var blank=settings
            blank.kept=nil
            updated.blankGrid=blank
        }
        // Commit the reversible layout separately from the ink. If storage
        // is full a failed drag leaves the current page intact.
        do {try storeIndex(updated)} catch {drawGuides();report(error);return}
        let undoable=settings.step != gridStep && (hasInk || !bands.isEmpty)
        if undoable {remember()}
        applyGrid(settings)
        if undoable {states()}
    }
    /// A placement tap is never a stroke, even with finger drawing enabled.
    /// The enclosing scroll view keeps handling zoom and pan.
    func beginPlacement(_ intent: Placement) {
        guard !inStroke else { return }
        placement = intent
        canvas.isUserInteractionEnabled = false
        select.allowedTouchTypes = [UITouch.TouchType.direct, .pencil].map { NSNumber(value: $0.rawValue) }
        drawGuides()
    }
    func cancelPlacement() {
        guard placement != nil else { return }
        placement = nil
        canvas.isUserInteractionEnabled = true
        select.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        drawGuides()
    }
    func place(at point: CGPoint) throws {
        guard let placement, !inStroke, rect.contains(point) else { return }
        let grid=recognitionGrid
        var placedBand:FormulaBand?
        switch placement {
        case .add(let template):
            guard let start=grid.address(at:point),start.pitch==grid.activePitch else {
                throw InkError.problem("请从完整的空白格开始放置。")
            }
            let band = template.at(start)
            try insertBand(band)
            placedBand=band
        case .equation(var mark):
            mark.frame=mark.centered(at:point,in:size)
            try saveFormula(mark)
        case .remove:
            guard let start=grid.address(at:point),
                  let band = bands.first(where: { !$0.isRetainedSign && $0.contains(start) }) else {
                throw InkError.problem("请点要移除的浅绿色公式格。")
            }
            guard !occupied(band) else { throw InkError.problem("此段还有笔迹。可以隐藏格线，或擦净这一段后再移除。") }
            editBands(bands.filter { $0 != band },visible:gridVisible)
        }
        cancelPlacement()
        onPlacementCommitted?(placedBand)
    }
    func prepareFormula(_ entry:EquationEntry,replacing old:PlacedFormula?=nil) throws {
        guard !inStroke,!archiveInFlight else {throw InkError.problem("请先写完当前笔画。")}
        if let old,!formulas.contains(old) {throw InkError.problem("这条公式已经改变，请重新点选。")}
        let mark=try PlacedFormula(entry,tone:old?.tone ?? writingTone.id,step:gridStep,limit:size,replacing:old)
        guard FormulaArt.available(mark.key,tone:mark.tone) else {throw PlacedFormula.unavailable}
        if old != nil,canPlace(mark) { try saveFormula(mark);return }
        beginPlacement(.equation(mark))
    }
    private func canPlace(_ mark:PlacedFormula)->Bool {
        let target=mark.frame
        let samePlace=formulas.contains{$0.id==mark.id && $0.frame==target}
        guard rect.contains(target),
              !formulas.contains(where:{$0.id != mark.id && $0.frame.intersects(target)}),
              !bands.contains(where:{bandRect($0).intersects(target)}) else {return false}
        if samePlace {return true}
        if canvas.drawing.strokes.contains(where:{$0.ink.inkType != .marker && $0.renderBounds.intersects(target)}) {return false}
        if usesGrid {
            return !printCells.keys.contains(where:{tileRect($0).intersects(target)})
        }
        return !printedAreas.contains(where:{$0.output.intersects(target) || $0.ink.intersects(target)})
    }
    func saveFormula(_ mark:PlacedFormula) throws {
        guard canPlace(mark) else {throw InkError.problem("这里已有笔迹、公式或书写格。请点附近的空白处。")}
        var next=formulas
        if let i=next.firstIndex(where:{$0.id==mark.id}) {next[i]=mark}
        else {next.append(mark)}
        guard next != formulas else {return}
        let newKey = !formulas.contains(where:{$0.id==mark.id && $0.key==mark.key})
        try publishFormulas(next,recordUndo:true)
        if newKey {onInsertedFormula?(mark.key)}
    }
    func deleteFormula(_ mark:PlacedFormula) throws {
        guard formulas.contains(mark) else {return}
        try publishFormulas(formulas.filter{$0.id != mark.id},recordUndo:true)
    }
    // A placement is a single catalog transaction and undo step. It does
    // not modify the PencilKit drawing, OCR snapshot or lock identities.
    private func publishFormulas(_ values:[PlacedFormula],recordUndo:Bool) throws {
        guard !inStroke,!archiveInFlight else {throw InkError.problem("请先写完当前笔画。")}
        guard PlacedFormula.valid(values,in:size),values.allSatisfy({FormulaArt.available($0.key,tone:$0.tone)})
        else {throw PlacedFormula.unavailable}
        if recordUndo {try flush()}
        var updated=book
        updated.pages[index].formulas=values.isEmpty ? nil:values
        if !isPDF {updated.pages[index].portrait=size.height>size.width}
        try storeIndex(updated)
        if recordUndo {remember()}
        showFormulas(values)
        states()
    }
    private func showFormulas(_ values:[PlacedFormula]) {
        guard values != formulas else {return}
        formulas=values
        scroll.display(values)
    }
    private func bandRect(_ band:FormulaBand)->CGRect {
        let cell=cellRect(band.start)
        return CGRect(origin:cell.origin,size:CGSize(width:CGFloat(band.roles.count)*cell.width,height:CGFloat(band.rows)*cell.height))
    }
    private func occupied(_ band: FormulaBand, in strokes: [PKStroke]? = nil) -> Bool {
        let area=bandRect(band)
        return (strokes ?? canvas.drawing.strokes).contains { $0.isWriting && $0.renderBounds.intersects(area) }
    }
    func insertBand(_ template: FormulaBand) throws {
        guard !inStroke else { throw InkError.problem("请先写完当前笔画。") }
        let grid = recognitionGrid
        let band=template.at(.init(row:template.start.row,col:template.start.col,pitch:grid.activePitch))
        guard grid.mapping([band]) != nil else {
            throw InkError.problem("从起点需要 \(band.dimensions)。请移到空白处或缩短格数。")
        }
        let area=bandRect(band)
        guard grid.mapping(bands + [band]) != nil,
              !occupied(band), !formulas.contains(where:{$0.frame.intersects(area)}),
              usesGrid || !printedAreas.contains(where:{$0.output.intersects(area) || $0.ink.intersects(area)})
        else {throw InkError.problem("这段已有笔迹或公式格，请换一处空白位置。")}
        editBands(bands + [band],visible:gridVisible)
    }
    private func editBands(_ value: [FormulaBand],visible: Bool) {
        remember()
        if !isPDF { book.pages[index].portrait = size.height > size.width }
        var settings=gridSettings
        settings.visible=visible
        if keptGrid != nil,value.count<bands.count {
            let grid=recognitionGrid
            settings.kept=grid.footprint(for:occupiedCells(grid,drawing,value),step:gridStep)
        }
        setLayout(value, settings: settings)
        states()
        do { try writeIndex() } catch { report(error) }
    }
    private func setLayout(_ value: [FormulaBand], settings: GridSettings) {
        bands = value
        if !usesGrid && onlyTemplateInk {configureInput()}
        book.pages[index].bands = value.isEmpty ? nil : value
        book.pages[index].grid = settings
        needIndexSave = true
        applyGrid(settings)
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
        notice(LocalPaperStorage.error(error, saving: true).localizedDescription)
    }
    private func storeIndex(_ value: Book) throws {
        guard !storageBlocked else { throw InkError.problem("目录暂时无法读取，已停止写入以保留原件。") }
        var next = value
        next.revision = UUID()
        do { try storage.commit(JSONEncoder().encode(next), to: file, warn: notice) }
        catch { throw LocalPaperStorage.error(error, saving: true) }
        book = next
        needIndexSave = false
    }
    // PencilKit can deserialize a monoline as an ordinary fixed-width pen.
    // Reserve an otherwise unused, round-trip-stable ink type on disk. Only
    // the temporary copy changes; transforms, masks and paths stay intact.
    nonisolated private static func recode(_ value:PKDrawing,from:PKInkingTool.InkType,to:PKInkingTool.InkType)->PKDrawing {
        var strokes=value.strokes
        var changed=false
        for i in strokes.indices where strokes[i].ink.inkType == from {
            strokes[i].ink=PKInk(to,color:strokes[i].ink.color)
            changed=true
        }
        return changed ? PKDrawing(strokes:strokes):value
    }
    nonisolated static func encodeDrawing(_ value:PKDrawing)->Data {
        recode(value,from:.monoline,to:.fountainPen).dataRepresentation()
    }
    nonisolated static func decodeDrawing(_ data:Data)throws->PKDrawing {
        try recode(PKDrawing(data:data),from:.fountainPen,to:.monoline)
    }
    private func writeIndex() throws {
        if needIndexSave { try storeIndex(book) }
    }
    private func flush() throws {
        guard !storageBlocked else { throw InkError.problem("本机目录暂时不可用，请检查后重新打开。") }
        // UIKit may deliver its final pressure sample after pen-up. Capture
        // the actual canvas before backgrounding too, but never save a
        // transient, unsnapped lasso move or start OCR during a stroke.
        if (!inStroke || !lasso), takeDrawing(), !inStroke { onChange?() }
        pendingSave?.cancel()
        pendingSave = nil
        firstDirty = nil
        if needDrawingSave {
            let leaf = book.pages[index]
            do { try storage.commit(Self.encodeDrawing(drawing), to: drawingURL(leaf), warn: notice) }
            catch { throw LocalPaperStorage.error(error, saving: true) }
            needDrawingSave = false
            if book.markDrawing(leaf.id, present: !drawing.strokes.isEmpty) { needIndexSave = true }
        }
        try writeIndex()
        try onSaveMetadata?()
        rememberPosition()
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
        let since = firstDirty ?? Date()
        firstDirty = since
        // A continuous stream of pen events must not postpone the write forever.
        let delay = min(0.18, max(0, 1 + since.timeIntervalSinceNow))
        if delay == 0 { save(); return }
        pendingSave = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) } catch { return }
            self?.save()
        }
    }
    // PencilKit already displays the strokes away from the source-ink holes.
    // A blank sketch page needs neither a second image nor a full-page mask.
    private func decoration(_ ink:PKDrawing,_ layer:UIImageView,_ image:UIImageView,dirty:Bool=false) {
        var area=CGRect.null
        if markerClip != nil,!ink.strokes.isEmpty {
            let inkArea=ink.bounds.insetBy(dx:-2,dy:-2)
            for i in regions.indices where inkArea.intersects(regions[i]) {
                area=area.union(inkArea.intersection(regions[i]))
            }
        }
        guard !area.isEmpty else {
            layer.isHidden=true
            layer.layer.mask=nil
            image.image=nil
            image.frame = .zero
            return
        }
        area=area.insetBy(dx:-2,dy:-2).integral.intersection(rect)
        if dirty || area != image.frame || image.image == nil {
            image.frame=area
            image.image=inkImage(scale:2,drawing:ink,area:area)
        }
        layer.isHidden=false
        layer.layer.mask=markerClip.map(layerMask)
    }
    private func states() {
        scroll.guides.refreshHints(drawing)
        if canUndo != !previous.isEmpty { canUndo = !previous.isEmpty }
        if canRedo != !next.isEmpty { canRedo = !next.isEmpty }
        let strokes=drawing.strokes
        let marks=strokes.filter{$0.ink.inkType == .marker}
        if !marks.elementsEqual(highlights.strokes,by:Self.sameInk) {
            highlights=PKDrawing(strokes:marks)
            decoration(highlights,scroll.highlight,scroll.markerImage,dirty:true)
        }
        let paths=strokes.filter{$0.ink.inkType == .monoline}
        if !paths.elementsEqual(sketches.strokes,by:Self.sameInk) {
            sketches=PKDrawing(strokes:paths)
            decoration(sketches,scroll.sketch,scroll.sketchImage,dirty:true)
        }
        if drawing != writing {
            let onlyWriting=marks.isEmpty && paths.isEmpty
            let plain=onlyWriting ? strokes:strokes.filter(\.isWriting)
            if !plain.elementsEqual(writing.strokes,by:Self.sameInk) {
                writing=onlyWriting ? drawing:PKDrawing(strokes:plain)
            }
        }
        if markerClip != nil {refreshOverlayInk()}
        if writing.strokes.isEmpty {releaseSnapshot()}
        let ink = !strokes.isEmpty
        if hasInk != ink { hasInk = ink }
    }
    private func refreshExamList() {
        guard catalogSize != book.pages.count else { return }
        var groups = [ExamSection](), positions = [UUID:Int]()
        var bytes = 0, hashes = Set<String>()
        var used=Set<String>(), suffix=[String:Int]()
        for (i, leaf) in book.pages.enumerated() {
            guard let source = leaf.source else { continue }
            if let existing = positions[source] { groups[existing].length += 1; continue }
            let original = leaf.pdfTitle.map { String($0.prefix(140)) } ?? "PDF \(groups.count + 1)"
            // Distinguish another sitting of a paper and same-named exams
            // without changing the filenames, identity or backup metadata.
            var name=original
            while !used.insert(name).inserted {
                suffix[original,default:1]+=1
                name=original+"（"+String(suffix[original] ?? 2)+"）"
            }
            positions[source] = groups.count
            groups.append(.init(id: source, title: name, start: i, length: 1))
            if let digest = leaf.pdfDigest { hashes.insert(digest) }
            if let n = leaf.pdfBytes, n > 0 { bytes += min(n, Int.max - bytes) }
        }
        exams = groups
        knownPDFs = hashes
        totalPDFBytes = bytes
        catalogSize = book.pages.count
    }
    private func activate(_ newIndex: Int, publish: Bool = false, appended: Bool = false) throws {
        var leaf = book.pages[newIndex]
        let url = try drawingURL(leaf)
        let stored: PKDrawing?
        do {
            stored = try storage.load(url, label: "第 \(newIndex+1) 页的笔迹",
                expected: book.drawingIDs?.contains(leaf.id) == true, decode: { try Self.decodeDrawing($0) }, warn: notice)
        } catch { throw LocalPaperStorage.error(error, saving: false) }
        let value = stored ?? PKDrawing()
        let noInk = value.strokes.isEmpty
        let portrait = leaf.portrait ?? (noInk ? scroll.bounds.height > scroll.bounds.width
            : value.bounds.maxY > 835 && value.bounds.maxX < 836)
        var nextSize = blankSize(portrait: portrait)
        var page: CGPDFPage?
        var sourceFile: URL?
        if let id = leaf.source {
            let source = try sourceURL(id)
            sourceFile = source
            guard try storage.isRegular(source) else {
                throw InkError.problem("第 \(newIndex+1) 页的 PDF 底图缺失或文件类型异常。原页面已保留，请从备份添加副本。")
            }
            guard let doc = CGPDFDocument(source as CFURL), doc.isUnlocked, leaf.number >= 1,
                  leaf.number <= doc.numberOfPages, let p = doc.page(at: leaf.number) else {
                throw InkError.problem("第 \(newIndex+1) 页的 PDF 底图无法读取。原页面已保留，请从备份添加副本。")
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
        let savedFormulas=leaf.formulas ?? []
        guard PlacedFormula.valid(savedFormulas,in:nextSize),
              savedFormulas.allSatisfy({FormulaArt.available($0.key,tone:$0.tone)}) else {
            throw PlacedFormula.unavailable
        }
        var changed = false
        if page != nil && leaf.fitBackground == nil {
            leaf.fitBackground = noInk
            changed = true
        } else if page == nil && !noInk && leaf.portrait == nil {
            leaf.portrait = portrait
            changed = true
        }
        // A new page has no hidden cells. Keep the exact recognition
        // geometry of written pages and imported templates on upgrade.
        var grid = leaf.grid ?? GridSettings(enabled:false)
        grid.step = GridSettings.snap(grid.step)
        let savedBands = leaf.bands ?? []
        if grid.explicitMode != true,noInk,page == nil,savedBands.isEmpty,savedFormulas.isEmpty,
           grid.kept==nil {
            grid=GridSettings(step:grid.step,enabled:false)
        }
        guard grid.valid(size:nextSize,bands:savedBands) else {
            throw InkError.problem("此页的公式格位置无效。原笔记已保留。")
        }
        var nextBook = book
        if grid != leaf.grid { leaf.grid = grid; changed = true }
        if changed { nextBook.pages[newIndex] = leaf }
        if stored != nil, nextBook.markDrawing(leaf.id, present: !noInk) { changed = true }
        nextBook.selected = newIndex
        // Publish the destination before detaching the old canvas. Failed
        // writes leave the current view, its undo stack and selection intact.
        if publish {
            if !changed, !appended, !needIndexSave, let revision = nextBook.revision {
                let value = Selection(revision: revision, page: leaf.id)
                do { try storage.select(JSONEncoder().encode(value)) }
                catch { throw LocalPaperStorage.error(error, saving: true) }
                book = nextBook
            } else { try storeIndex(nextBook) }
        } else {
            if changed || book.selected != newIndex { needIndexSave = true }
            book = nextBook
        }
        cancelPlacement()
        canvas.delegate = nil
        writing = PKDrawing()
        templateStart = nil
        recordedStroke = false
        releaseSnapshot()
        legacyPlacement = page != nil && book.pages[newIndex].fitBackground == false
        bgPage = page
        backgroundURL = sourceFile
        size = nextSize
        scroll.place(canvas: canvas, size: size)
        positionFile = page == nil ? nil : url.deletingPathExtension().appendingPathExtension("viewport")
        savedPosition = positionFile.flatMap { file in
            guard let bytes = try? Data(contentsOf: file),
                  let value = try? JSONDecoder().decode(PDFPosition.self, from: bytes), value.valid else { return nil }
            return value
        }
        if let savedPosition { scroll.fit(restoring: savedPosition) }
        scroll.background.image = page.map { image($0, box: .cropBox) }
        show(nil, raw: raw)
        drawing = value
        canvas.drawing = value
        previous.removeAll(); next.removeAll()
        inStroke = false
        endPreview()
        index = newIndex
        count = book.pages.count
        isPDF = page != nil
        refreshExamList()
        if let source=leaf.source,let url=sourceFile {
            var rows = [Int:Int]()
            if let existing = document, existing.id == source {
                rows = existing.rows
            } else {
                for (i, other) in book.pages.enumerated() where other.source == source { rows[other.number] = i }
            }
            document=PaperDocument(id:source,url:url,rows:rows,page:leaf.number,title:exams.first{$0.id==source}?.title ?? "PDF")
        } else {document=nil}
        bands = savedBands
        formulaSelection=nil
        showFormulas(savedFormulas)
        // A full-page grid used to be automatic. Continue an old notebook
        // in free space without rewriting any original strokes, marks or
        // templates on open. Deliberately enabled PDF guides stay local.
        if grid.explicitMode != true,!isPDF,grid.enabled,grid.kept == nil {
            grid.enabled=false
        }
        applyGrid(grid)
        states()
        canvas.delegate = self
    }
    private func switchTo(_ target: Int) throws {
        guard book.pages.indices.contains(target), !inStroke else { return }
        try flush()
        try activate(target, publish: true)
        onChange?()
    }
    func go(_ target: Int) {
        guard target != index else { return }
        do { try switchTo(target) } catch { report(error) }
    }
    /// PDF entries belong to a specific imported document, not merely to a
    /// page number. Late asynchronous results cannot navigate a different PDF.
    func jump(in id:UUID,page:Int,area:CGRect?) {
        guard !inStroke,let doc=document,doc.id==id,let target=doc.rows[page] else {return}
        if let area {
            guard !area.isInfinite,!area.isNull,area.size.width>0,area.size.height>0,
                  [area.minX,area.minY,area.maxX,area.maxY].allSatisfy(\.isFinite),
                  area.width<=1.001,area.height<=1.001,
                  area.intersects(CGRect(x:0,y:0,width:1,height:1)) else {return}
        }
        cancelPlacement()
        go(target)
        guard index==target,document?.id==id,document?.page==page else {return}
        guard let area else {fit();return}
        var paperRect=rect
        if legacyPlacement,let bgPage {
            let crop=Self.pageSize(bgPage)
            let factor=min(1,min(size.width/crop.width,size.height/crop.height))
            let w=crop.width*factor,h=crop.height*factor
            paperRect=CGRect(x:(size.width-w)/2,y:(size.height-h)/2,width:w,height:h)
        }
        let targetBox=area.intersection(CGRect(x:0,y:0,width:1,height:1))
            .applying(.init(scaleX:paperRect.width,y:paperRect.height))
            .offsetBy(dx:paperRect.minX,dy:paperRect.minY)
        scroll.focus(targetBox)
        rememberPosition()
    }
    func addPage() {
        guard !inStroke else { return }
        do {
            try flush()
            book.pages.append(book.newSheet)
            do { try activate(book.pages.count - 1, publish: true, appended: true) }
            catch { book.pages.removeLast(); throw error }
            onChange?()
        } catch { report(error) }
    }
    func importPDF(_ url: URL) throws {
        try appendPDF(url, guides: nil)
    }

    func addPracticePage() throws {
        // The template and the single-page PDF are added in one transaction.
        // Ordinary PDF imports never infer a template from the file name.
        try appendPDF(Assets.root.appendingPathComponent("Practice.pdf"), guides: [
            .init(start: .init(row: 4, col: 2), kind: .math),
            .init(start: .init(row: 4, col: 13), kind: .integral),
            .init(start: .init(row: 8, col: 2), kind: .fraction, count: 3),
            .init(start: .init(row: 8, col: 13), kind: .chemistry, count: 2),
            .init(start: .init(row: 12, col: 2), kind: .decay)
        ])
    }

    private func appendPDF(_ url: URL, guides: [FormulaBand]?) throws {
        guard !inStroke else { throw InkError.problem("请先完成这一笔。") }
        try flush()
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let doc = CGPDFDocument(url as CFURL), doc.isUnlocked, doc.numberOfPages > 0 else {
            throw InkError.problem("请选择可打开的无密码 PDF。")
        }
        if guides != nil && doc.numberOfPages != 1 { throw InkError.problem("试写页不完整，未添加。") }
        let id = UUID(), start = book.pages.count
        let copied = try sourceURL(id)
        do { try fileManager.copyItem(at: url, to: copied) }
        catch { throw LocalPaperStorage.error(error, saving: true) }
        book.pages.append(contentsOf: (1...doc.numberOfPages).map {
            Leaf(source: id, pdfTitle: $0 == 1 ? (guides == nil ? String(url.deletingPathExtension().lastPathComponent.prefix(140)) : "一页试写"):nil,
                 number: $0, fitBackground: true, grid: GridSettings(enabled: false), bands: guides)
        })
        do { try activate(start, publish: true, appended: true) }
        catch {
            book.pages.removeSubrange(start...)
            try? fileManager.removeItem(at: copied)
            throw error
        }
        onChange?()
    }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        inStroke = true
        recordedStroke = false
        templateStart = drawsOutsideTemplates && !marker && !lasso && !eraser &&
            bands.contains(where: acceptsTemplateInk) ? drawing : nil
        if lasso { lassoNotice = nil }
        if !eraser, !lasso, !isPDF, book.pages[index].portrait == nil {
            // Pin geometry now, even if PencilKit delivers the stroke's final
            // force sample after a rotation or a multitasking resize.
            book.pages[index].portrait = size.height > size.width
            needIndexSave = true
        }
        onBegin?()
    }
    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        finishTemplateInk()
        if takeDrawing() { scheduleSave() }
        inStroke = false
        endPreview()
        // Final force samples can arrive after this callback.
        onChange?()
    }
    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        if lasso && inStroke { return }
        if !inStroke {finishTemplateInk()}
        guard takeDrawing() else { return }
        scheduleSave()
        if !inStroke { onChange?() }
    }
    // A sketch remains a sketch even after a guide is placed on top. Only a
    // single newly appended stroke from the active gesture can change tools.
    private func acceptsTemplateInk(_ band: FormulaBand) -> Bool {
        !band.isRetainedSign && (band.kind == .integralSign || (onlyTemplateInk && !usesGrid))
    }
    private func finishTemplateInk() {
        guard let before=templateStart, drawsOutsideTemplates, !marker, !lasso, !eraser else {return}
        let current=canvas.drawing
        if current==before {return} // PencilKit may deliver the stroke after pen-up.
        templateStart=nil
        var strokes=current.strokes
        let prior=before.strokes
        guard strokes.count==prior.count+1, var stroke=strokes.last,
              stroke.ink.inkType == .monoline,stroke.mask==nil,
              strokes.dropLast().elementsEqual(prior,by:Self.sameInk) else {return}
        guard bands.contains(where: { band in
            guard acceptsTemplateInk(band) else {return false}
            let field=bandRect(band)
            if field.contains(stroke.renderBounds) {return true}
            // Fractions reserve two slots just before the main axis for
            // an optional handwritten variable and equality (E=, F=, a=).
            guard band.start.col>=2,band.rows>1 || band.kind == .fraction else {return false}
            let gridStep=field.height/CGFloat(band.rows)
            let height=band.rows>1 ? 2*gridStep:gridStep
            let prefix=CGRect(x:field.minX-2*gridStep,y:field.midY-height/2,width:2*gridStep,height:height)
            return prefix.contains(stroke.renderBounds)
        }) else {return}
        stroke.ink=PKInk(.pen,color:stroke.ink.color)
        strokes[strokes.count-1]=stroke
        canvas.drawing=PKDrawing(strokes:strokes)
    }
    private func takeDrawing() -> Bool {
        var value = canvas.drawing
        guard drawing != value else { return false }
        draftCells=nil
        if !usesGrid,book.pages[index].grid?.enabled==true {
            // Commit the free continuation only when the user makes an edit.
            book.pages[index].grid=gridSettings
            needIndexSave=true
        }
        var movedBands=bands
        var motion: Move?
        if lasso, let move=translation(from:drawing,to:value) {
            if usesGrid || hasLocalBands || !formulas.isEmpty {
                let result=usesGrid ? snap(value,move:move):moveLocal(value,move:move)
                guard let result else {
                    canvas.drawing=drawing
                    return false
                }
                value=result.ink
                movedBands=result.bands
                motion=result.move
            } else { motion=move }
        } else if lasso,hasLocalBands,!safeLocalEdit(value) {
            lassoNotice="请套住整段公式格后平移"
            canvas.drawing=drawing
            return false
        }
        if !isPDF, book.pages[index].portrait == nil, !value.strokes.isEmpty {
            book.pages[index].portrait = size.height > size.width
            needIndexSave = true
        }
        // One eraser sweep may produce dozens of intermediate mask updates.
        // Undo restores the complete pre-gesture state in one step.
        if !inStroke || !recordedStroke {
            remember()
            recordedStroke = inStroke
        }
        if movedBands.contains(where: \.isRetainedSign) {
            let strokes=value.strokes
            movedBands.removeAll { $0.isRetainedSign && !occupied($0,in:strokes) }
        }
        var settings=gridSettings
        if let motion,motion.relayout {
            settings.kept=motion.footprint
        } else if keptGrid != nil,(eraser || value.strokes.count<drawing.strokes.count || movedBands != bands) {
            let grid=recognitionGrid
            settings.kept=grid.footprint(for:occupiedCells(grid,value,movedBands),step:gridStep)
        }
        if movedBands != bands || settings.kept != keptGrid {
            setLayout(movedBands,settings:settings)
        }
        drawing = value
        if let motion {
            if canvas.drawing != value {canvas.drawing=value}
            let strokes=value.strokes
            onMove?(motion.indices.map{strokes[$0]},motion.offset)
        }
        states()
        needDrawingSave = true
        if !hasInk { show(nil, raw: raw) }
        return true
    }
    private func remember() {
        previous.append(state)
        if previous.count > 80 { previous.removeFirst() }
        next.removeAll()
    }
    private func replace(_ value: SheetState)->Bool {
        templateStart=nil
        if formulas != value.formulas {
            do {try publishFormulas(value.formulas,recordUndo:false)}
            catch {report(error);return false}
        }
        if bands != value.bands || usesGrid != value.enabled || gridStep != value.step || keptGrid != value.kept {
            if gridStep != value.step,!isPDF,(value.enabled || value.bands.isEmpty),
               book.newSheet.grid?.enabled==value.enabled {
                book.blankGrid=GridSettings(step:value.step,visible:gridVisible,enabled:value.enabled)
            }
            setLayout(value.bands, settings: GridSettings(step: value.step, visible: gridVisible, enabled: value.enabled, kept: value.kept))
        }
        if drawing == value.drawing {
            states()
            do { try writeIndex() } catch { report(error) }
            return true
        }
        let motion=translation(from:drawing,to:value.drawing)
        drawing = value.drawing
        canvas.drawing = drawing
        if let motion {
            let strokes=drawing.strokes
            onMove?(motion.indices.map{strokes[$0]},motion.offset)
        }
        if drawing.strokes.isEmpty { show(nil, raw: raw) }
        states()
        scheduleSave()
        onChange?()
        return true
    }
    func undo() {
        cancelPlacement()
        guard !inStroke, let value = previous.popLast() else { return }
        next.append(state)
        if !replace(value) {next.removeLast();previous.append(value);states()}
    }
    func redo() {
        cancelPlacement()
        guard !inStroke, let value = next.popLast() else { return }
        previous.append(state)
        if !replace(value) {previous.removeLast();next.append(value);states()}
    }
    private struct Move {
        var indices:Set<Int>
        var offset:CGPoint
        var relayout=false
        var footprint:GridFootprint?
    }
    /// Restrict snapping to a pure translation. Scaling, copying, pasting and
    /// erasing use PencilKit's normal drawing reconciliation instead.
    private func translation(from prior:PKDrawing,to updated:PKDrawing)->Move? {
        let before=prior.strokes,after=updated.strokes
        guard !before.isEmpty,before.count==after.count else {return nil}
        func key(_ stroke:PKStroke)->AnyHashable {
            #if compiler(>=6.4)
            if #available(iOS 27.0,macCatalyst 27.0,*) {return AnyHashable(stroke.id)}
            #endif
            return AnyHashable(ObjectIdentifier(stroke.path as PKStrokePathReference))
        }
        var existing=[AnyHashable:PKStroke]()
        for s in before {
            if existing.updateValue(s,forKey:key(s)) != nil {return nil}
        }
        var indices=Set<Int>(),delta=CGPoint.zero
        for (i,stroke) in after.enumerated() {
            guard let old=existing.removeValue(forKey:key(stroke)),
                  old.path.count==stroke.path.count,old.randomSeed==stroke.randomSeed else {return nil}
            let a=old.transform,b=stroke.transform
            if a==b {continue}
            guard a.a==b.a,a.b==b.b,a.c==b.c,a.d==b.d else {return nil}
            let d=CGPoint(x:b.tx-a.tx,y:b.ty-a.ty)
            guard d.x.isFinite,d.y.isFinite,
                  indices.isEmpty || (abs(d.x-delta.x)<0.05 && abs(d.y-delta.y)<0.05) else {return nil}
            indices.insert(i)
            delta=d
        }
        return indices.isEmpty ? nil:Move(indices:indices,offset:delta)
    }
    // A lasso may also paste, resize or delete strokes. Deletion is always
    // safe. A paste/resize must not turn old freehand notes into a formula,
    // or strand the contents of a template outside their reserved slots.
    private func safeLocalEdit(_ value:PKDrawing)->Bool {
        let zones=bands.map(bandRect)
        func inside(_ strokes:[PKStroke])->[PKStroke] {
            strokes.filter{stroke in stroke.isWriting && zones.contains{$0.intersects(stroke.renderBounds)}}
        }
        let old=drawing.strokes,new=value.strokes
        let prior=inside(old),next=inside(new)
        if prior.isEmpty && next.isEmpty {return true}
        if next.count>prior.count || (next.count<prior.count && new.count>=old.count) {return false}
        // Retain stroke identity across a pure recolor. A deleted selection
        // leaves only a subset of the previous geometry in the strip.
        var byTime=Dictionary(grouping:prior,by:\.path.creationDate)
        for s in next {
            let time=s.path.creationDate
            guard let i=byTime[time]?.firstIndex(where:{ p in
                p.transform==s.transform && p.renderBounds==s.renderBounds && p.randomSeed==s.randomSeed &&
                    p.path.count==s.path.count
            }) else {return false}
            byTime[time]?.remove(at:i)
        }
        return true
    }
    private func moveLocal(_ value:PKDrawing,move:Move)->(ink:PKDrawing,bands:[FormulaBand],move:Move)? {
        let strokes=value.strokes
        let selected=move.indices.filter{strokes[$0].isWriting}
        guard !selected.isEmpty else {return (value,bands,move)}
        let zones=bands.map(bandRect)
        let targets=selected.map{strokes[$0].renderBounds}
        let initial=targets.map{$0.offsetBy(dx:-move.offset.x,dy:-move.offset.y)}
        let fixed=strokes.indices.compactMap{i -> CGRect? in
            guard !move.indices.contains(i),strokes[i].isWriting else {return nil}
            return strokes[i].renderBounds
        }
        let picked=zones.indices.filter{i in initial.contains(where:{zones[i].intersects($0)})}
        var destinations=targets,protected=fixed
        for entry in printedAreas {
            if initial.contains(where:{$0.intersects(entry.ink)}) && !fixed.contains(where:{$0.intersects(entry.ink)}) {
                if picked.isEmpty {
                    destinations.append(entry.output.offsetBy(dx:move.offset.x,dy:move.offset.y))
                }
            } else {protected.append(entry.output)}
        }
        func blocked(_ target:CGRect)->Bool {
            protected.contains(where:{$0.intersects(target)}) || formulas.contains(where:{$0.frame.intersects(target)})
        }
        if picked.isEmpty {
            // Keep exact sub-point translations in the free-writing area.
            guard destinations.allSatisfy({rect.contains($0)}) else {lassoNotice="超出纸面，已留在原位";return nil}
            for target in destinations {
                guard !zones.contains(where:{$0.intersects(target)}) else {lassoNotice="目标已有公式格，已留在原位";return nil}
                guard !blocked(target) else {lassoNotice="目标已有笔迹，已留在原位";return nil}
            }
            return (value,bands,move)
        }
        // The left side is outside the physical template. Only permit
        // it alongside its own complete fraction, never arbitrary notes.
        let labels=fractionAreas.compactMap { group -> CGRect? in
            guard group.rects.count==2,picked.contains(where:{zones[$0].contains(group.rects[0])})
            else {return nil}
            return group.rects[1]
        }
        guard initial.allSatisfy({old in picked.contains{zones[$0].contains(old)} ||
                  labels.contains{ $0.insetBy(dx:-2,dy:-2).contains(old) }}) else {
            lassoNotice="请分开套选公式格和自由笔迹"
            return nil
        }
        guard !picked.contains(where:{i in fixed.contains{zones[i].intersects($0)}}),
              !labels.contains(where:{area in fixed.contains{area.intersects($0)}}) else {
            lassoNotice="请套住整段公式格内的笔迹"
            return nil
        }
        guard let result=snap(value,move:move) else {return nil}
        // Reserve the whole destination, including as-yet empty cells and
        // glyphs whose corrected or typeset frame exceeds their ink bounds.
        guard !picked.contains(where:{blocked(bandRect(result.bands[$0]))}),
              !labels.contains(where:{blocked($0.offsetBy(dx:result.move.offset.x,dy:result.move.offset.y))}) else {
            lassoNotice="目标已有笔迹，已留在原位"
            return nil
        }
        return result
    }
    private func snap(_ value:PKDrawing,move:Move)->(ink:PKDrawing,bands:[FormulaBand],move:Move)? {
        let grid=recognitionGrid,offset=move.offset
        var strokes=value.strokes
        guard move.indices.contains(where:{strokes[$0].isWriting}) else {return (value,bands,move)}
        guard abs(offset.x)<size.width,abs(offset.y)<size.height else {lassoNotice="超出纸面，已留在原位";return nil}
        if keptGrid != nil {return snapAcrossGrids(value,move:move,grid:grid)}
        let dx=Int((offset.x/gridStep).rounded()),dy=Int((offset.y/gridStep).rounded())
        if dx==0 && dy==0 {lassoNotice="拖过半格可移到下一格";return nil}
        let snapped=CGPoint(x:CGFloat(dx)*gridStep,y:CGFloat(dy)*gridStep)
        let correction=CGAffineTransform(translationX:snapped.x-offset.x,y:snapped.y-offset.y)
        let valid=CGRect(x:0,y:0,width:CGFloat(grid.cols)*gridStep,height:CGFloat(grid.rows)*gridStep)
        var moving=Set<CellAddress>(),stationary=Set<CellAddress>()
        for i in strokes.indices {
            let selected=move.indices.contains(i)
            if selected {strokes[i].transform=strokes[i].transform.concatenating(correction)}
            guard strokes[i].isWriting else {continue}
            let bounds=strokes[i].renderBounds
            if selected && formulas.contains(where:{$0.frame.intersects(bounds)}) {lassoNotice="目标已有公式，已留在原位";return nil}
            if selected && !valid.contains(bounds) {lassoNotice="超出方格，已留在原位";return nil}
            guard !bounds.isEmpty,bounds.intersects(valid) else {continue}
            let r=bounds.intersection(valid)
            guard !r.isEmpty else {continue}
            for row in Int(r.minY/gridStep)...Int(r.maxY.nextDown/gridStep) {
                for col in Int(r.minX/gridStep)...Int(r.maxX.nextDown/gridStep) {
                    if selected {moving.insert(CellAddress(row:row-dy,col:col-dx))}
                    else {stationary.insert(CellAddress(row:row,col:col))}
                }
            }
        }
        let shifted=moving.map{CellAddress(row:$0.row+dy,col:$0.col+dx)}
        var nextBands=[FormulaBand]()
        for band in bands {
            if moving.contains(where:band.contains) && !stationary.contains(where:band.contains) {
                let dest=band.at(CellAddress(row:band.start.row+dy,col:band.start.col+dx))
                guard !stationary.contains(where:dest.contains),!formulas.contains(where:{$0.frame.intersects(bandRect(dest))}) else {lassoNotice="目标已有笔迹，已留在原位";return nil}
                nextBands.append(dest)
            } else {
                guard !shifted.contains(where:band.contains) else {lassoNotice="目标已有公式格，已留在原位";return nil}
                nextBands.append(band)
            }
        }
        guard stationary.isDisjoint(with:shifted),
              FormulaBand.mapping(nextBands,cols:grid.cols,rows:grid.rows) != nil else {
            lassoNotice="目标放不下，已留在原位"
            return nil
        }
        lassoNotice="已对齐方格"
        let ink=offset==snapped ? value:PKDrawing(strokes:strokes)
        return (ink,nextBands,Move(indices:move.indices,offset:snapped))
    }
    // Work in paper coordinates. Only the selection snaps to its own
    // original lattice, even if a second cell now has the same row/column.
    private func snapAcrossGrids(_ value:PKDrawing,move:Move,grid:CellGrid)
        ->(ink:PKDrawing,bands:[FormulaBand],move:Move)? {
        let source=drawing.strokes
        let selected=move.indices.compactMap{source[$0].isWriting ? source[$0].renderBounds:nil}
        let moving=grid.occupied(selected,templates:[])
        guard let first=moving.first, moving.allSatisfy({$0.pitch==first.pitch}) else {
            lassoNotice="请分开移动不同大小的格子"
            return nil
        }
        let side=grid.pitch(at:first)
        let dx=Int((move.offset.x/side).rounded()),dy=Int((move.offset.y/side).rounded())
        guard dx != 0 || dy != 0 else {lassoNotice="拖过半格可移到下一格";return nil}
        let delta=CGPoint(x:CGFloat(dx)*side,y:CGFloat(dy)*side)
        let correction=CGAffineTransform(translationX:delta.x-move.offset.x,y:delta.y-move.offset.y)
        let still=source.indices.compactMap{
            !move.indices.contains($0) && source[$0].isWriting ? source[$0].renderBounds:nil
        }
        // Unrecognised strokes in partial cells at the seam have no address.
        // They are still ink and must never be covered by a snapped move.
        func occupiedByInk(_ rect:CGRect)->Bool {still.contains{!$0.intersection(rect).isEmpty}}
        let stationary=grid.occupied(still,templates:[])
        let shifted=Set(moving.map{$0.offset(row:dy,col:dx)})
        lassoNotice="目标放不下，已留在原位"
        guard stationary.isDisjoint(with:shifted),shifted.allSatisfy({
            rect.contains(grid.pageRect($0)) && !occupiedByInk(grid.pageRect($0))
        }) else {return nil}
        var strokes=value.strokes
        for i in move.indices {
            strokes[i].transform=strokes[i].transform.concatenating(correction)
            if strokes[i].isWriting {
                let b=strokes[i].renderBounds
                guard rect.contains(b),!formulas.contains(where:{$0.frame.intersects(b)}) else {return nil}
            }
        }
        var nextBands=[FormulaBand]()
        var held=usesGrid ? stationary.union(shifted):Set<CellAddress>()
        for band in bands {
            let picked=moving.contains(where:band.contains) && !stationary.contains(where:band.contains)
            if picked {
                let target=band.at(band.start.offset(row:dy,col:dx))
                guard !stationary.contains(where:target.contains),!occupiedByInk(bandRect(target)),
                      !formulas.contains(where:{$0.frame.intersects(bandRect(target))}) else {return nil}
                nextBands.append(target)
            } else {
                guard !shifted.contains(where:band.contains) else {return nil}
                nextBands.append(band)
            }
            for at in grid.occupied([],templates:[band]) {
                let dest=picked ? at.offset(row:dy,col:dx):at
                if rect.contains(grid.pageRect(dest)) {held.insert(dest)}
            }
        }
        let kept=grid.footprint(for:held,step:gridStep)
        var settings=gridSettings
        settings.kept=kept
        guard settings.valid(size:size,bands:nextBands) else {return nil}
        let next=CellGrid(size:size,step:gridStep,kept:kept)
        guard held.allSatisfy(next.contains) else {return nil}
        // An inserted formula may fill the empty margin of a printed letter.
        guard !shifted.contains(where:{at in formulas.contains{$0.frame.intersects(grid.pageRect(at))}}) else {return nil}
        lassoNotice="已对齐原格"
        return (PKDrawing(strokes:strokes),nextBands,
                Move(indices:move.indices,offset:delta,relayout:true,footprint:kept))
    }
    // Old strokes stay in PencilKit's undo history. The mask only hides
    // their source pixels. Repaint any new, unbound ink inside those holes.
    private func refreshOverlayInk() {
        var strokes=[PKStroke]()
        if markerClip != nil,let printedPaths,!printedPaths.isEmpty {
            for s in writing.strokes where !printedPaths.contains(InkSource(s)) {
                let area=s.renderBounds.insetBy(dx:-1,dy:-1)
                if regions.contains(where:{area.intersects($0)}) {strokes.append(s)}
            }
        }
        let changed = !strokes.elementsEqual(overlayInk.strokes,by:Self.sameInk)
        if changed {overlayInk=PKDrawing(strokes:strokes)}
        decoration(overlayInk,scroll.foreground,scroll.foregroundImage,dirty:changed)
    }
    // During a Pencil gesture the final pressure samples may not yet be in
    // canvas.drawing. Only bridge the clipped segment, in paper coordinates.
    // Never hide or reopen a printed expression on pen-down.
    private func endPreview() {
        preview?.removeFromSuperlayer()
        preview=nil
        trace=nil
        lastPoint=nil
    }
    private func previewPoint(_ p:CGPoint) {
        guard let clip=markerClip,!raw,!eraser,!lasso,!marker else {return}
        let previous=lastPoint ?? p
        lastPoint=p
        if trace==nil {
            let hit=CGRect(x:min(p.x,previous.x),y:min(p.y,previous.y),
                           width:abs(p.x-previous.x),height:abs(p.y-previous.y))
                .insetBy(dx:-width(.pen),dy:-width(.pen))
            guard regions.contains(where:{$0.intersects(hit)}) else {return}
            let line=CAShapeLayer()
            line.frame=rect
            line.mask=layerMask(clip)
            line.lineCap = .round
            line.lineJoin = .round
            line.lineWidth=width(.pen)
            line.strokeColor=writingTone.color.cgColor
            line.fillColor=nil
            scroll.surface.layer.addSublayer(line)
            preview=line
            trace=CGMutablePath()
            trace?.move(to:previous)
        }
        trace?.addLine(to:p)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        preview?.path=trace
        CATransaction.commit()
    }
    @objc private func track(_ gesture: UIGestureRecognizer) {
        switch gesture.state {
        case .began,.changed: previewPoint(gesture.location(in:canvas))
        case .cancelled,.failed,.ended: endPreview()
        default:break
        }
    }

    /// If the writer finishes an integral and its limits before the first
    /// pause, the printed base does not exist yet. A hook and a limit may
    /// share pixels. Split only distinct PencilKit paths in a designated ∫
    /// cell. Use the normal reader for anything ambiguous or crossing a rim.
    func separateIntegralPaths(_ grid:inout CellGrid,page:Gray,owners:Set<InkSource>,
                               fixed:Set<CellMark>) throws -> [CellMark:Set<InkSource>] {
        let starts=Set(bands.lazy.filter{$0.kind == .integralSign || $0.kind == .integral}
            .map(\.start).filter{!fixed.contains(CellMark(at:$0,slot:.base))})
        guard !starts.isEmpty else {return [:]}
        var candidates=[CellAddress:[PKStroke]]()
        for stroke in handwriting.strokes {
            let b=stroke.renderBounds
            guard b.midX>=0,b.midY>=0,b.midX<size.width,b.midY<size.height else {continue}
            guard let at=grid.address(at:CGPoint(x:b.midX,y:b.midY)) else {continue}
            if starts.contains(at), !owners.contains(InkSource(stroke)) {
                candidates[at,default:[]].append(stroke)
            }
        }
        let scale=2304/max(size.width,size.height)
        var assignment=[CellMark:Set<InkSource>]()
        for (at,paths) in candidates where paths.count>=2 && paths.count<=24 {
            let cell=grid.pageRect(at),step=cell.width
            var classified=[CellSlot:[PKStroke]]()
            for path in paths {
                let b=path.renderBounds
                guard cell.contains(b) else {break}
                let slot:CellSlot
                if b.minY<cell.midY && b.maxY>cell.midY && b.height>=step*0.50 &&
                   b.midX<cell.minX+step*0.62 {slot = .base}
                else if b.midX>=cell.minX+step*0.46 && b.minX>=cell.minX+step*0.24 &&
                          (b.maxY<cell.midY || b.minY>cell.midY) {
                    slot=b.midY<cell.midY ? .upper:.lower
                } else {break}
                if fixed.contains(CellMark(at:at,slot:slot)) {break}
                classified[slot,default:[]].append(path)
            }
            guard classified[.base]?.count==1,classified.count>=2,
                  classified.values.reduce(0,{$0+$1.count})==paths.count,
                  Set(paths.map(InkSource.init)).count==paths.count else {continue}
            if let sign=classified[.base]?.first,sign.renderBounds.maxX<cell.minX+step*0.60,
               paths.filter({InkSource($0) != InkSource(sign)}).allSatisfy({$0.renderBounds.minX>cell.minX+step*0.65}) {
                continue
            }
            let tile=grid.box(at,in:page)
            guard tile.area>0 else {continue}
            let area=tile.rect.applying(.init(scaleX:1/scale,y:1/scale))
            var samples=[CellGrid.Sample]()
            for slot in [CellSlot.base,.upper,.lower] {
                guard let group=classified[slot] else {continue}
                let image=inkImage(scale:scale,drawing:blackDrawing(group),area:area)
                guard let cg=image.cgImage else {continue}
                let pixels=try Gray(blackInk:cg)
                guard let v=pixels.inkBox(below:185),
                      max(v.width,v.height)>=max(3,tile.width/(slot.isScript ? 16:12)) else {continue}
                let box=Box(tile.l+v.l,tile.t+v.t,tile.l+v.r,tile.t+v.b).shared(tile)
                guard box.area>0 else {continue}
                samples.append(.init(slot:slot,box:box,isolated:pixels.crop(v,margin:max(3,v.height/9))))
            }
            guard samples.count==classified.count else {continue}
            grid.integralSamples[at]=samples
            for (slot,strokes) in classified {
                assignment[CellMark(at:at,slot:slot)]=Set(strokes.map(InkSource.init))
            }
        }
        return assignment
    }

    /// After lock reconciliation, a rectangular OCR cutout may include a
    /// newly written limit or neighbouring letter. Restore just the strokes
    /// without an owner, in the same pixel grid as the original snapshot.
    func restoreOverlap(in fresh:inout Gray,owners:Set<InkSource>,originals:[CGRect]) throws {
        guard !owners.isEmpty,!originals.isEmpty else {return}
        let normalize=CGAffineTransform(scaleX:1/size.width,y:1/size.height)
        var additions=[PKStroke]()
        for stroke in handwriting.strokes where !owners.contains(InkSource(stroke)) {
            let area=stroke.renderBounds.insetBy(dx:-1.5,dy:-1.5).applying(normalize)
            if originals.contains(where:{$0.intersects(area)}) {additions.append(stroke)}
        }
        guard !additions.isEmpty else {return}
        let contrast=blackDrawing(additions)
        let scale=2304/max(size.width,size.height)
        let box=contrast.bounds.insetBy(dx:-2,dy:-2).intersection(rect)
            .applying(.init(scaleX:scale,y:scale)).integral
        guard !box.isEmpty else {return}
        let x=max(0,Int(box.minX)), y=max(0,Int(box.minY))
        let area=box.applying(.init(scaleX:1/scale,y:1/scale))
        guard let cg=inkImage(scale:scale,drawing:contrast,area:area).cgImage else {
            throw InkError.problem("新笔画已保留，请再试一次排版。")
        }
        let patch=try Gray(blackInk:cg)
        let w=min(patch.width,fresh.width-x),h=min(patch.height,fresh.height-y)
        guard w>0,h>0 else {return}
        for row in 0..<h {
            let start=(row+y)*fresh.width+x
            for column in 0..<w {
                let v=patch.pixels[row*patch.width+column]
                if v<fresh.pixels[start+column] {fresh.pixels[start+column]=v}
            }
        }
    }

    private func inkImage(scale: CGFloat,drawing:PKDrawing?=nil,area:CGRect?=nil) -> UIImage {
        // Keep PencilKit's adaptive ink dark even in the system's dark mode.
        var image = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            image = (drawing ?? canvas.drawing).image(from: area ?? rect, scale: scale)
        }
        return image
    }
    private func blackDrawing(_ strokes:[PKStroke])->PKDrawing {
        let black=PKInk(.pen,color:.black)
        return PKDrawing(strokes:strokes.map { stroke in
            var copy=stroke
            copy.ink=black
            return copy
        })
    }
    // Compare the complete stroke identity, transform, mask and drawing state.
    // The middle range includes both old and new bounds, so erasing, moving,
    // undoing and replacing strokes cannot leave a ghost at the old position.
    private func changedArea(_ before:[PKStroke],_ after:[PKStroke])->CGRect {
        var start=0,oldEnd=before.count,newEnd=after.count
        while start<min(oldEnd,newEnd),Self.sameInk(before[start],after[start]) {start+=1}
        while oldEnd>start,newEnd>start,Self.sameInk(before[oldEnd-1],after[newEnd-1]) {
            oldEnd-=1;newEnd-=1
        }
        var dirty=CGRect.null
        for stroke in before[start..<oldEnd] {dirty=dirty.union(stroke.renderBounds)}
        for stroke in after[start..<newEnd] {dirty=dirty.union(stroke.renderBounds)}
        return dirty.insetBy(dx:-5,dy:-5).intersection(rect)
    }
    // The long side maps to exactly 2304 pixels. PencilKit rounds the other
    // dimension up when drawing an image. Retain its full extent to avoid
    // shifting small script strokes by a fraction of a pixel on each edit.
    private func patchSnapshot(_ ink:PKDrawing,scale:CGFloat)throws->Gray? {
        let across=size.width>=size.height
        guard max(size.width,size.height)==1194 else {return nil}
        let w=Int(ceil(size.width*scale)),h=Int(ceil(size.height*scale))
        let next=ink.strokes
        // Opening a populated page has no reusable background. Rasterize
        // that page once, without allocating a second, mostly empty buffer.
        guard snapshotCache != nil || next.count<=5 else {return nil}
        let old=snapshotCache?.ink.strokes ?? []
        let dirty=changedArea(old,next)
        guard !dirty.isEmpty else {return nil}
        let pixels=dirty.applying(.init(scaleX:scale,y:scale)).integral
        let box=Box(Int(pixels.minX),Int(pixels.minY),Int(pixels.maxX),Int(pixels.maxY)).shared(Box(0,0,w,h))
        let begin=(across ? box.l:box.t)/48*48
        let end=((across ? box.r:box.b)+47)/48*48
        guard box.area>0,end>begin,end<=2304,end-begin<=1152 else {return nil}
        let x=across ? begin:0,y=across ? 0:begin
        let width=across ? end-begin:w,height=across ? h:end-begin
        let area=CGRect(x:CGFloat(x)/scale,y:CGFloat(y)/scale,
                        width:across ? CGFloat(width)/scale:size.width,
                        height:across ? size.height:CGFloat(height)/scale)
        // Include every stroke intersecting the replacement, including ink
        // underneath a stroke which has just been removed by a bitmap eraser.
        let affected=dirty.insetBy(dx:-2,dy:-2)
        let visible=next.filter{$0.renderBounds.intersects(affected)}
        let strip:Gray
        if visible.isEmpty {strip=Gray(width,height)}
        else {
            let image=inkImage(scale:scale,drawing:blackDrawing(visible),area:area)
            guard let cg=image.cgImage,cg.width==width,cg.height==height else {return nil}
            strip=try Gray(blackInk:cg)
        }
        if snapshotCache==nil {snapshotCache=(ink,size,Gray(w,h))}
        guard snapshotCache?.pixels.width==w,snapshotCache?.pixels.height==h else {return nil}
        snapshotCache?.pixels.replace(box,from:strip,x:box.l-x,y:box.t-y)
        snapshotCache?.ink=ink
        return snapshotCache?.pixels
    }
    func snapshot() throws -> Gray {
        let scale = 2304 / max(size.width, size.height)
        let writing=handwriting
        if let previous=snapshotCache,previous.ink==writing,previous.size==size {return previous.pixels}
        if snapshotCache?.size != size {releaseSnapshot()}
        guard !writing.strokes.isEmpty else {
            releaseSnapshot()
            return Gray(max(1, Int(ceil(size.width*scale))),max(1, Int(ceil(size.height*scale))))
        }
        if let updated=try patchSnapshot(writing,scale:scale) {return updated}
        // Normalize pigment only in the temporary recognition image. Marker
        // strokes have already been excluded by handwriting. Retain every
        // point, transform, pressure sample and bitmap erasure mask.
        let contrast=blackDrawing(writing.strokes)
        let ink = inkImage(scale: scale,drawing:contrast)
        guard let cg = ink.cgImage else { throw InkError.problem("暂时无法取得笔迹。") }
        // Gray starts with an opaque white bitmap; only the original ink is composited.
        let page=try Gray(blackInk:cg)
        snapshotCache=(writing,size,page)
        return page
    }
    // Keep the old frame on screen until the replacement PDF has been checked.
    func invalidatePrintCache() {invalidateType=true}
    private func cellRect(_ at:CellAddress)->CGRect {
        at.pageRect(base:keptGrid.map{CGFloat($0.base)} ?? gridStep)
    }
    private func clearTiles() {
        for view in cellViews.values {view.removeFromSuperview()}
        cellViews.removeAll()
        printCells.removeAll()
        tileWindow = .null
    }
    private func useTiles(_ items:[Fragment],groups:[PrintSpan]=[])->Bool {
        guard usesGrid else {return false}
        var grouped=[CellAddress:[Fragment]]()
        let side=keptGrid.map{CGFloat($0.base)} ?? gridStep
        let cols=Int(ceil(size.width/side)),rows=Int(ceil(size.height/side))
        func append(_ item:Fragment,in area:CGRect)->Bool {
            guard !area.isEmpty,rect.contains(area) else {return false}
            let x0=max(0,Int(floor(area.minX/side))),y0=max(0,Int(floor(area.minY/side)))
            let x1=min(cols,Int(ceil(area.maxX/side))),y1=min(rows,Int(ceil(area.maxY/side)))
            guard x0<x1,y0<y1 else {return false}
            for row in y0..<y1 {for col in x0..<x1 {
                grouped[.init(row:row,col:col),default:[]].append(item)
            }}
            return true
        }
        let zoom=CGAffineTransform(scaleX:size.width,y:size.height)
        let labels=Set(groups.flatMap{$0.leftItems.map(\.id)})
        // Centred handwritten labels cross a cell boundary. Their complete
        // print footprint is included by the group below, even in a gap.
        for item in items where !labels.contains(item.id) {
            guard let at=item.cell?.at,cellRect(at).contains(item.frame.applying(zoom)) else {return false}
            if at.pitch==nil {grouped[at,default:[]].append(item)}
            else if !append(item,in:cellRect(at)) {return false}
        }
        // A typeset group can span several cells. Its value and entire
        // footprint participate in each tile's key, including an empty middle
        // square underneath a long fraction bar.
        for group in groups {
            let area=group.frame.applying(zoom)
            var key=group.leader
            key.kind=group.math ? .formula:.text
            key.latex=group.math ? group.value:""
            key.text=group.math ? "":group.value
            key.frame=group.frame
            key.inkFrame=group.bodyFrame
            // After centering, a coloured letter can extend into a different
            // tile. An edit must invalidate every part of its fraction.
            key.source=group.fraction ? Data(group.items.map{$0.inkColor ?? ""}.joined(separator:"|").utf8):Data()
            guard append(key,in:area) else {return false}
        }
        // A cell is a complete compositing group (base plus either script).
        // Retaining the native views avoids moving or flickering other cells.
        for (at,view) in cellViews where tileSide != side || invalidateType || grouped[at] != printCells[at] {
            view.removeFromSuperview()
            cellViews.removeValue(forKey:at)
        }
        tileSide=side
        printCells=grouped
        tileWindow = .null
        scroll.printImage.image=nil
        return true
    }
    private func refreshTiles() {
        guard !raw,!printCells.isEmpty,let overlay else {return}
        // Include one neighbouring cell so slow pans do not reveal an empty
        // edge. A detached canvas and a page fitted on screen need all cells.
        var window=rect
        if scroll.bounds.width>30 && scroll.bounds.height>30 {
            let area=scroll.surface.convert(scroll.bounds,from:scroll)
            let scale=CGAffineTransform(scaleX:1/tileSide,y:1/tileSide)
            window=area.applying(scale).integral.insetBy(dx:-1,dy:-1)
                .applying(.init(scaleX:tileSide,y:tileSide)).intersection(rect)
        }
        guard window != tileWindow else {return}
        tileWindow=window
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer {CATransaction.commit()}
        for (at,view) in cellViews where !view.frame.intersects(window) {
            view.removeFromSuperview()
            cellViews.removeValue(forKey:at)
        }
        let missing=printCells.keys.filter{cellViews[$0]==nil && tileRect($0).intersects(window)}
        guard !missing.isEmpty else {return}
        // Draw the PDF once for a newly exposed block. Keep independent small
        // images so an off-screen cell never retains a full-page backing store.
        let bounds=missing.reduce(CGRect.null){$0.union(tileRect($1))}
        let batch=image(overlay,box:.mediaBox,area:bounds)
        let format=UIGraphicsImageRendererFormat()
        format.scale=2
        format.opaque=false
        let slice=UIGraphicsImageRenderer(size:CGSize(width:tileSide,height:tileSide),format:format)
        for at in missing {
            let box=tileRect(at)
            let tile=UIImageView(frame:box)
            if missing.count==1 {tile.image=batch}
            else {
                tile.image=slice.image { _ in
                    batch.draw(at:CGPoint(x:bounds.minX-box.minX,y:bounds.minY-box.minY))
                }
            }
            cellViews[at]=tile
            scroll.typeset.addSubview(tile)
        }
    }
    func show(_ result: RenderResult?, raw: Bool) {
        self.raw = raw
        endPreview()
        printedPaths=result?.printedPaths
        fractionAreas.removeAll(keepingCapacity:true)
        if let result, !result.items.isEmpty,
           let provider = CGDataProvider(data: result.pdf as CFData),
           let pdf = CGPDFDocument(provider), let page = pdf.page(at: 1),
           Self.matches(page, size: size) {
            let changed=result.pdf != overlayBytes
            overlay = page
            if changed, !useTiles(result.items,groups:result.composites) {
                clearTiles()
                let zoom = CGAffineTransform(scaleX: size.width, y: size.height)
                let range = result.items.reduce(CGRect.null) { $0.union($1.frame) }
                let occupied=result.composites.reduce(range){$0.union($1.frame)}.applying(zoom)
                let crop = occupied.insetBy(dx:-4,dy:-4).integral.intersection(rect)
                let bounds = crop.isEmpty ? rect:crop
                scroll.printImage.frame = bounds
                scroll.printImage.image = image(page, box: .mediaBox, area:bounds)
            }
            if changed {
                overlayBytes = result.pdf
                invalidateType=false
            }
            refreshTiles()
            personalOverlay = result.personalTypeface
            let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
            let transform = CGAffineTransform(scaleX: size.width, y: size.height)
            var fractionIDs=Set<UUID>()
            for group in result.composites where group.fraction {
                fractionIDs.formUnion(group.items.map(\.id))
                let occupied=group.bodyItems.compactMap(\.cell).reduce(CGRect.null){$0.union(cellRect($1.at))}
                guard !occupied.isNull else {continue}
                // Include unused columns of this fraction, but never another
                // row pair or an independently written, unrecognized term.
                // A pen touch never toggles the visibility of a template.
                var area=occupied
                if let mark=group.leader.cell,let band=bands.first(where:{$0.contains(mark.at)}),
                   band.kind == .fraction || band.rows>1 {
                    let template=bandRect(band)
                    if template.width>occupied.width+0.5 {
                        let strip=CGRect(x:template.minX,y:occupied.minY,width:template.width,height:occupied.height)
                        if !writing.strokes.contains(where:{stroke in
                            let ink=stroke.renderBounds.intersection(strip)
                            return !ink.isEmpty && !occupied.contains(ink)
                        }) {area=strip}
                    }
                }
                var parts=[area]
                if group.leftCount>0 {
                    // Open the label and quotient together. The corners
                    // above and below the label may contain other notes.
                    let box=group.frame.applying(transform)
                    let gridStep=group.leader.cell.map{cellRect($0.at).width} ?? self.gridStep
                    var lead=CGRect(x:box.minX,y:box.midY-gridStep*0.5,
                                    width:max(0,area.minX-box.minX),height:gridStep)
                    for f in group.leftItems {
                        lead=lead.union(f.originalFrame.applying(transform)).union(f.frame.applying(transform))
                        if let print=result.projected[f.id] {lead=lead.union(print.applying(transform))}
                    }
                    parts.append(lead.insetBy(dx:-1,dy:-1).intersection(rect))
                }
                fractionAreas.append(FractionArea(rects:parts))
            }
            if !usesGrid {
                printedAreas=result.items.map { item in
                    let output=result.projected[item.id] ?? item.frame
                    return (item.originalFrame.applying(transform),output.applying(transform))
                }
                for group in result.composites {
                    let ink=group.items.reduce(CGRect.null){$0.union($1.originalFrame)}
                    printedAreas.append((ink.applying(transform),group.frame.applying(transform)))
                }
            } else {printedAreas.removeAll()}
            regions = result.items.compactMap { item in
                // OCR measures the dark core of a stroke. A pale script can
                // extend beyond it. For successfully typeset operands hide
                // the original input slot as well, never the new print box or
                // an unrecognized neighbour. A manually relocated symbol can
                // have a disjoint source, which stays at its original location.
                var source=item.originalFrame
                if !fractionIDs.isEmpty,fractionIDs.contains(item.id),source.intersects(item.frame) {
                    source=source.union(item.frame)
                }
                let area = source.intersection(unit)
                guard !area.isEmpty else { return nil }
                return area.applying(transform).insetBy(dx: -0.9, dy: -0.9).intersection(rect)
            }
        } else {
            overlay = nil; personalOverlay=false; overlayBytes = nil; scroll.printImage.image = nil
            clearTiles()
            printedAreas.removeAll()
            regions.removeAll()
        }
        updateMasks()
    }
    private func updateMasks() {
        let visible = !raw && overlay != nil && (!printCells.isEmpty || scroll.printImage.image != nil)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        scroll.typeset.isHidden = !visible
        // Hide the local template and the underlying global grid together.
        // On paper, the layout now has exactly the same background as an
        // inserted formula. The overlay never enters the original drawing.
        if visible,!fractionAreas.isEmpty {
            let holes=CGMutablePath()
            for area in fractionAreas {
                for piece in area.rects {holes.addRect(piece.insetBy(dx:-0.56,dy:-0.56))}
            }
            scroll.guides.layer.mask=holes.isEmpty ? nil:layerMask(CGPath(rect:rect,transform:nil).subtracting(holes))
        } else {scroll.guides.layer.mask=nil}
        penPath = nil; markerClip = nil
        if visible {
            let all = CGPath(rect: rect, transform: nil)
            let hidden = CGMutablePath()
            for region in regions {hidden.addRect(region)}
            // Winding subtraction keeps overlapping holes hidden along tightly spaced lines.
            if !hidden.isEmpty { penPath = all.subtracting(hidden); markerClip = hidden }
        }
        // Inside a hidden source rectangle, re-paint just the translucent
        // marker behind the typeset glyph. All other pixels remain native.
        decoration(highlights,scroll.highlight,scroll.markerImage)
        // The native canvas shows drawings everywhere except under the
        // handwriting mask. Restore those pixels above the printed symbols.
        decoration(sketches,scroll.sketch,scroll.sketchImage)
        canvas.layer.mask = penPath.map(layerMask)
        refreshOverlayInk()
    }
    private func layerMask(_ path: CGPath) -> CAShapeLayer {
        let mask = CAShapeLayer()
        mask.frame = rect
        mask.fillColor = UIColor.black.cgColor
        mask.path = path
        return mask
    }
    nonisolated private static func pageSize(_ page: CGPDFPage, box: CGPDFBox = .cropBox) -> CGSize {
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
    /// Call after installing the source page's drawing transform. Core
    /// Graphics omits annotation appearances. PDFKit draws the entire page,
    /// including the crop and rotation, so undo only that native transform.
    nonisolated static func drawPDFPage(_ page: CGPDFPage, box: CGPDFBox, in context: CGContext,
                                        annotated: () -> PDFPage?) {
        var entries: CGPDFArrayRef?
        guard box == .cropBox, let dictionary = page.dictionary,
              CGPDFDictionaryGetArray(dictionary, "Annots", &entries),
              let entries, CGPDFArrayGetCount(entries) > 0,
              let original = annotated(), original.annotations.contains(where: { $0.shouldDisplay }) else {
            context.drawPDFPage(page)
            return
        }
        let native = CGRect(origin: .zero, size: pageSize(page, box: box))
        let transform = page.getDrawingTransform(box, rect: native, rotate: 0, preserveAspectRatio: false)
        context.saveGState()
        context.concatenate(transform.inverted())
        original.draw(with: .cropBox, to: context)
        context.restoreGState()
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
        Self.drawPDFPage(page, box: box, in: c) {
            guard let url = backgroundURL, page.pageNumber > 0 else { return nil }
            if annotatedSource == nil { annotatedSource = PDFDocument(url: url) }
            return annotatedSource?.page(at: page.pageNumber - 1)
        }
        c.restoreGState()
    }
    private func image(_ page: CGPDFPage, box: CGPDFBox, area: CGRect? = nil, scale:CGFloat=2) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let bounds = area ?? rect
        return UIGraphicsImageRenderer(size: bounds.size, format: format).image { ctx in
            ctx.cgContext.translateBy(x:-bounds.minX,y:-bounds.minY)
            draw(page, box: box, in: ctx.cgContext)
        }
    }
    /// A caller requesting a different display mode must not mutate the
    /// live canvas. In that case use the same isolated path as other leaves.
    func visiblePDFPage(raw requested: Bool) throws -> Data? {
        guard hasInk || !formulas.isEmpty, raw == requested else { return nil }
        return try autoreleasepool { try exportPDF() }
    }

    /// One reusable display stack for annotated non-current PDF pages.
    /// Only previously locked ink is typeset. Untouched pages bypass this
    /// entire path and stream directly from the original PDF.
    @MainActor final class PDFComposer {
        private let page: Paper
        private let source: CGPDFDocument

        init(url: URL, scratch: URL) throws {
            guard let source = CGPDFDocument(url as CFURL), source.isUnlocked else {
                throw InkError.problem("无法读取原 PDF。")
            }
            self.source = source
            page = Paper(exportRoot: scratch)
            page.backgroundURL = url
        }

        func compose(_ leaf: Leaf, ink: PKDrawing, raw: Bool,
                     render: (PKDrawing, Gray, CGSize) async throws -> RenderResult?) async throws
            -> (data: Data, fallback: Bool) {
            guard let background = source.page(at: leaf.number) else {
                throw InkError.problem("无法读取 PDF 第 \(leaf.number) 页。")
            }
            let bounds = Paper.pageSize(background)
            let ratio = bounds.width / bounds.height
            guard bounds.width.isFinite, bounds.height.isFinite, bounds.width > 0, bounds.height > 0,
                  (0.15...6).contains(ratio) else { throw InkError.problem("第 \(leaf.number) 页尺寸无效。") }
            let scale = 1194 / max(bounds.width, bounds.height)
            page.size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
            page.bgPage = background
            page.formulas=leaf.formulas ?? []
            page.legacyPlacement = !(leaf.fitBackground ?? ink.strokes.isEmpty)
            page.canvas.drawing = ink
            page.drawing = ink
            page.states()
            var layer: RenderResult?
            var fallback = false
            if !raw && !page.handwriting.strokes.isEmpty {
                do {
                    layer = try await render(page.handwriting, page.snapshot(), page.size)
                    fallback = !(layer?.failed.isEmpty ?? true)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    // No mask without a verified replacement. Keep all ink
                    // visible if a font, renderer or saved layout is unusable.
                    fallback = true
                }
            }
            try Task.checkCancellation()
            page.releaseSnapshot()
            return try autoreleasepool {
                page.show(layer, raw: raw)
                if layer?.items.isEmpty == false && page.overlay == nil { fallback = true }
                defer { page.show(nil, raw: true) }
                return (try page.exportPDF(), fallback)
            }
        }
    }

    /// A clipped-out bitmap can still bleed a fringe when a PDF viewer
    /// downsamples it. Omit it only when every stroke has a typeset owner
    /// and lies inside a hidden source area. Partial and raw pages retain
    /// the existing masked fallback, including markers and diagrams.
    private var allInkReplaced:Bool {
        guard !raw,penPath != nil,overlay != nil,!scroll.typeset.isHidden,
              let printedPaths,!printedPaths.isEmpty,!regions.isEmpty,
              highlights.strokes.isEmpty,sketches.strokes.isEmpty,
              overlayInk.strokes.isEmpty else {return false}
        return drawing.strokes.allSatisfy { stroke in
            guard stroke.isWriting,printedPaths.contains(InkSource(stroke)) else {return false}
            let box=stroke.renderBounds
            // PencilKit includes a small antialiasing apron in renderBounds.
            // Never skip an unowned stroke, even inside a printed glyph.
            return !box.isEmpty && regions.contains{$0.insetBy(dx:-1,dy:-1).contains(box)}
        }
    }

    func exportPDF() throws -> Data {
        guard PlacedFormula.valid(formulas,in:size),formulas.allSatisfy({FormulaArt.available($0.key,tone:$0.tone)})
        else {throw PlacedFormula.unavailable}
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
                if PDFSheet.canEmbed(overlay,personal:personalOverlay) {
                    draw(overlay, box: .mediaBox, in: c)
                } else {
                    image(overlay,box:.mediaBox,scale:3).draw(in:rect)
                }
                c.restoreGState()
            }
            for mark in formulas {
                FormulaArt.draw(mark.key,tone:mark.tone,in:mark.frame,on:c)
            }
            if let markerClip,!sketches.strokes.isEmpty {
                c.saveGState()
                c.addPath(markerClip); c.clip()
                inkImage(scale:2.5,drawing:sketches).draw(in:rect)
                c.restoreGState()
            }
            if let markerClip,!overlayInk.strokes.isEmpty {
                c.saveGState()
                c.addPath(markerClip); c.clip()
                inkImage(scale:2.5,drawing:overlayInk).draw(in:rect)
                c.restoreGState()
            }
            if hasInk && !allInkReplaced {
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
        let drawingIDs: Set<UUID>

        func checkMetadata(on page: Leaf, number: Int) throws {
            guard drawingIDs.contains(page.id) else { return }
            let store = LocalPaperStorage(root: directory)
            for (prefix, label) in [("fixed-", "排版记录"), ("check-", "校对记录")] {
                let file = directory.appendingPathComponent(prefix + page.id.uuidString + ".json")
                if store.missingMetadata(file) {
                    throw InkError.problem("第 \(number) 页的\(label)缺失或异常。请先打开该页，核对恢复结果后再导出。")
                }
            }
        }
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
        return try ArchiveState(directory: folder, pages: book.pages, selected: index, drawingIDs: book.drawingIDs ?? [])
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
        guard !storageBlocked else {
            throw InkError.problem("当前笔记目录需要修复。请先导出这一份，再恢复其他笔记。")
        }
        try cleanImportStage()
        let stage = try importStage
        try fileManager.createDirectory(at: stage, withIntermediateDirectories: false)
        return stage
    }
    func appendArchiveCopies(_ copies: [Leaf], openFirst: Bool = false) throws {
        guard !copies.isEmpty else { throw InkError.problem("备份中没有可恢复的页面。") }
        let root = try folder
        let stage = try importStage
        let allowed = Self.archiveNames(copies)
        guard allowed.isDisjoint(with: Self.archiveNames(book.pages)) else {
            throw InkError.problem("恢复副本不能覆盖原笔记。")
        }
        var expanded = book
        expanded.pages.append(contentsOf: copies)
        for name in try fileManager.contentsOfDirectory(atPath: stage.path).sorted() {
            guard allowed.contains(name) else { throw InkError.problem("备份中存在未知的页面文件。") }
            let src = stage.appendingPathComponent(name)
            let dst = root.appendingPathComponent(name)
            // linkItem is exclusive and stays on the same app-container volume.
            try fileManager.linkItem(at: src, to: dst)
        }
        for page in copies where fileManager.fileExists(atPath: root.appendingPathComponent(page.id.uuidString + ".drawing").path) {
            _ = expanded.markDrawing(page.id, present: true)
        }
        try Task.checkCancellation()
        if openFirst {
            let old = book
            book = expanded
            do { try activate(old.pages.count, publish: true, appended: true) }
            catch { book = old; throw error }
            onChange?()
        } else {
            try storeIndex(expanded)
            count = book.pages.count
            refreshExamList()
        }
    }
}

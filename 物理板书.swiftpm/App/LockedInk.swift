import Foundation
import PencilKit
import UIKit

extension CellGrid {
    /// Read the pen trajectory before rasterization. No points are retained.
    /// Never infer missing ink from a masked path or combine several strokes.
    mutating func checkFractionPaths(_ drawing:PKDrawing) {
        guard hasStack else {return}
        var matches=Set<CellAddress>(),visited=Set<CellAddress>()
        for stroke in drawing.strokes {
            let bounds=stroke.renderBounds
            guard let at=address(at:CGPoint(x:bounds.midX,y:bounds.midY)) else {continue}
            let cell=pageRect(at)
            guard bounds.midX>cell.minX+cell.width*0.62,bounds.midY>cell.midY,inStack(at) else {continue}
            guard visited.insert(at).inserted else {matches.remove(at);continue}
            guard stroke.mask==nil,stroke.ink.inkType == .pen else {continue}
            let path=stroke.path
            guard path.count>=5 else {continue}
            let n=min(64,path.count)
            var points=[CGPoint](),box=CGRect.null
            points.reserveCapacity(n)
            for i in 0..<n {
                let pt=path[i*(path.count-1)/(n-1)].location.applying(stroke.transform)
                let p=CGPoint(x:(pt.x-cell.minX)/cell.width,y:(pt.y-cell.minY)/cell.height)
                points.append(p)
                box=box.union(CGRect(origin:p,size:.zero))
            }
            guard box.minX>=0.62,box.maxX<1,box.minY>0.5,box.maxY<1,
                  (0.13...0.42).contains(box.height),(0.33...0.83).contains(box.width/box.height),
                  let last=points.last,let first=points.first,
                  hypot(first.x-last.x,first.y-last.y)<box.height*0.28 else {continue}
            var prior=last,area:CGFloat=0,clear=true
            for p in points {
                // A crossbar, a figure eight or a retraced line isn't a zero.
                if abs(p.x-box.midX)<box.width*0.19 && abs(p.y-box.midY)<box.height*0.19 {clear=false;break}
                area+=prior.x*p.y-p.x*prior.y
                prior=p
            }
            if clear && (0.52...0.97).contains(abs(area)/(2*box.width*box.height)) {matches.insert(at)}
        }
        lengthLoops=matches
    }
}

/// Bind glyphs to the paths that produced them, not the stroke-fragment object.
/// A bitmap eraser can split one stroke into several fragments of the same path.
struct InkBinding:Codable,Sendable {
    typealias Source=InkSource
    var fragment:Fragment
    var paths:Set<Source>
    // A multi-digit integral bound may have been written across pen lifts.
    // Keep each recognized run and its Pencil paths independently erasable.
    var limitSeries:UUID? = nil
}

struct StrokeMap {
    let areas:[InkBinding.Source:[CGRect]]
    let colors:[InkBinding.Source:String]
    var isolated=[CellMark:Set<InkSource>]()
    init(drawing:PKDrawing,size:CGSize) {
        var data=[InkBinding.Source:[CGRect]]()
        var shades=[InkBinding.Source:String]()
        var lastColor:UIColor?, lastHex:String?
        let light=UITraitCollection(userInterfaceStyle:.light)
        let scale=CGAffineTransform(scaleX:1/max(1,size.width),y:1/max(1,size.height))
        for s in drawing.strokes where s.ink.inkType != .marker && s.ink.inkType != .monoline {
            let bound=s.renderBounds.applying(scale)
            guard !bound.isEmpty,!bound.isInfinite,!bound.isNull else {continue}
            let key=InkBinding.Source(s)
            data[key,default:[]].append(bound)
            let color=s.ink.color
            if let lastHex, color.isEqual(lastColor) {shades[key]=lastHex;continue}
            var red:CGFloat=0,green:CGFloat=0,blue:CGFloat=0,alpha:CGFloat=1
            if color.resolvedColor(with:light).getRed(&red,green:&green,blue:&blue,alpha:&alpha) {
                func byte(_ v:CGFloat)->Int {Int((min(1,max(0,v))*255).rounded())}
                lastColor=color
                lastHex=String(format:"#%02X%02X%02X",byte(red),byte(green),byte(blue))
                shades[key]=lastHex
            }
        }
        areas=data
        colors=shades
    }
    func colored(_ original:InkPage,retained:[InkBinding]=[])->InkPage {
        let claimed=Set(retained.flatMap(\.paths))
        let locked=Set(retained.map{$0.fragment.id})
        if colors.isEmpty {return original}
        let unique=Set(colors.values)
        var result=original
        for r in result.rows.indices {for i in result.rows[r].indices {
            let v=result.rows[r][i]
            if v.inkColor != nil {continue}
            if unique.count==1 {result.rows[r][i].inkColor=unique.first;continue}
            var weights=[String:CGFloat]()
            let rect=v.originalFrame
            let skip=locked.contains(v.id) ? []:claimed
            for key in paths(for:v,excluding:skip) {
                guard let hex=colors[key],let sources=areas[key] else {continue}
                for area in sources {
                    let a=rect.intersection(area)
                    if !a.isEmpty {weights[hex,default:0]+=a.width*a.height}
                }
            }
            result.rows[r][i].inkColor=weights.keys.sorted().max{weights[$0,default:0]<weights[$1,default:0]}
        }}
        return result
    }
    func paths(for item:Fragment,excluding:Set<InkSource>)->Set<InkSource> {
        if let mark=item.cell,let paths=isolated[mark] {return paths.subtracting(excluding)}
        return sources(for:item.originalFrame,cell:item.cell != nil,excluding:excluding)
    }
    func touches(_ source:InkBinding.Source,_ rect:CGRect)->Bool {
        areas[source]?.contains(where:{$0.intersects(rect)})==true
    }
    func sources(for rect:CGRect,cell:Bool=false,excluding:Set<InkBinding.Source>=[])->Set<InkBinding.Source> {
        var paths=Set<InkBinding.Source>()
        var fallback=Set<InkBinding.Source>()
        for (k,values) in areas where !excluding.contains(k) {
            for r in values where r.intersects(rect) {
                let hit=rect.intersection(r)
                // A wide stroke's antialiased bounds can graze a neighbouring
                // script. Prefer owners centred in the glyph or substantially
                // covered by it. Retain the line-mode fallback for tiny marks.
                if hit.width*hit.height > (cell ? 0.48*r.width*r.height :
                    0.13*min(r.width*r.height,rect.width*rect.height)) ||
                   rect.contains(CGPoint(x:r.midX,y:r.midY)) {
                    paths.insert(k)
                } else {fallback.insert(k)}
            }
        }
        return paths.isEmpty ? fallback:paths
    }
}

struct LockedInk {
    private(set) var current=[InkBinding]()
    // Undo history exists only in memory. Only glyphs still on the page are written to disk.
    private var past=[[InkBinding]]()
    // Undo may restore an earlier glyph while the later stroke that had
    // replaced it is still present. Keep the latter available for redo but
    // never save two competing readings in the same physical cell.
    private var coveredBy=[UUID:UUID]()
    private var changed=false
    private let file:URL?
    private struct Stamp: Hashable {
        let time: Int64, seed: UInt32
        init(_ key: InkSource) { time = key.time; seed = key.seed }
    }
    private var pendingLegacy = Set<Stamp>()
    init(file:URL?=nil) {
        let values=file.flatMap { try? Self.readValidated(file:$0).current }
        self.init(destination:file,validated:values ?? [])
    }
    static func load(pageID:String)->Self {
        guard UUID(uuidString:pageID) != nil,let root=try? Assets.userFolder() else {return Self()}
        return Self(file:root.appendingPathComponent("fixed-"+pageID+".json"))
    }
    private init(destination: URL?, validated: [InkBinding]) {
        file = destination
        current = validated
        // Older runtimes already match the original time/seed pair.
        #if compiler(>=6.4)
        if #available(iOS 27.0, macCatalyst 27.0, *) {
            for binding in validated {
                for path in binding.paths where path.uuid == nil { pendingLegacy.insert(Stamp(path)) }
            }
        }
        #endif
    }
    private static func decode(_ data: Data) throws -> [InkBinding] {
        let decoded = try JSONDecoder().decode([InkBinding].self, from: data)
        let safe = CGRect(x: -1, y: -1, width: 3, height: 3)
        func valid(_ rect: CGRect) -> Bool {
            rect.size.width > 0 && rect.size.height > 0 && safe.contains(rect)
        }
        guard Set(decoded.map { $0.fragment.id }).count == decoded.count,
              decoded.allSatisfy({ binding in
                  let f = binding.fragment
                  if let at = f.cell?.at, !at.validPitch || !(0...128).contains(at.row) || !(0...128).contains(at.col) { return false }
                  return !binding.paths.isEmpty && valid(f.frame) && valid(f.originalFrame)
              })
        else { throw InkError.problem("本页排版记录无效。") }
        return decoded
    }
    /// Offscreen exports must distinguish unreadable metadata from an
    /// intentionally empty page, without seeding or repairing a mirror.
    static func readValidated(file: URL) throws -> Self {
        guard let bytes = try LocalPaperStorage(root: file.deletingLastPathComponent()).bytes(file)
        else { throw InkError.problem("本页排版记录缺失。") }
        return Self(destination: nil, validated: try decode(bytes))
    }
    @MainActor static func open(pageID: String, hasWriting: Bool, warn: (String) -> Void) -> Self {
        do {
            guard UUID(uuidString: pageID) != nil else { throw InkError.problem("页码无效。") }
            let root = try Assets.userFolder()
            let url = root.appendingPathComponent("fixed-" + pageID + ".json")
            let values = try LocalPaperStorage(root: root).loadMetadata(url, label: "本页排版记录", hasWriting: hasWriting,
                decode: decode, warn: warn)
            return Self(destination: url, validated: values ?? [])
        } catch {
            // An unreadable original cannot be replaced by a new OCR result.
            warn("本页排版记录无法读取，原件已保留。仍可书写，本次自动排版结果暂不保存。")
            return Self()
        }
    }
    @MainActor
    mutating func save(warn: ((String) -> Void)? = nil) throws {
        guard changed, let file else { return }
        try LocalPaperStorage(root: file.deletingLastPathComponent())
            .saveMetadata(current, to: file, label: "本页排版记录", warn: warn ?? { _ in })
        changed = false
    }
    private mutating func collect(_ gone:[InkBinding]){
        guard !gone.isEmpty else{return}
        changed=true
        past.append(gone)
        // Match the canvas's 80-step history and one archive page's lock
        // and image budgets. Discard whole older batches only. Even a very
        // dense page must undo its most recent erasure in full.
        var count=0,bytes=0
        for index in past.indices.reversed() {
            count+=past[index].count
            for item in past[index] {bytes+=item.fragment.source.count}
            if index<past.count-1 && (past.count-index>80 || count>4096 || bytes>16*1_048_576) {
                past.removeFirst(index+1)
                if !coveredBy.isEmpty {
                    let retained=Set(past.joined().map{$0.fragment.id})
                    coveredBy=coveredBy.filter{retained.contains($0.key)}
                }
                break
            }
        }
    }
    mutating func clear(){
        let old=current
        current.removeAll()
        collect(old)
    }
    /// Clearing the canvas before the first render moves unexamined legacy
    /// paths into undo history. Reconcile both lists when each path appears,
    /// including after an intervening stroke. A collision stays ambiguous
    /// even if a later erasure leaves just one of its candidates on paper.
    private mutating func resolveLegacySources(_ strokes: StrokeMap) {
        guard !pendingLegacy.isEmpty, !strokes.areas.isEmpty else { return }
        var candidates = [Stamp:[InkSource]]()
        // A bitmap cut may have multiple bounds, but only one source key.
        for source in strokes.areas.keys where source.uuid != nil {
            let stamp = Stamp(source)
            if pendingLegacy.contains(stamp) { candidates[stamp, default: []].append(source) }
        }
        guard !candidates.isEmpty else { return }
        pendingLegacy.subtract(candidates.keys)
        var claimed = ownedPaths
        for batch in past { for binding in batch { claimed.formUnion(binding.paths) } }
        func reconcile(_ bindings: inout [InkBinding]) {
            for index in bindings.indices {
                let rect = bindings[index].fragment.originalFrame
                bindings[index].paths = Set(bindings[index].paths.map { key in
                    guard key.uuid == nil, let matches = candidates[Stamp(key)], matches.count == 1,
                          let source = matches.first, !claimed.contains(source), strokes.touches(source, rect)
                    else { return key }
                    return source
                })
            }
        }
        reconcile(&current)
        for i in past.indices { reconcile(&past[i]) }
    }
    /// Every *surviving* stroke must go with the lasso. A deleted stroke
    /// stays in the binding for undo, but cannot pin a partly erased glyph.
    /// Count fragments too, as an eraser can split one path into two pieces.
    mutating func move(_ strokes:[PKStroke],by delta:CGPoint,grid:CellGrid,drawing:PKDrawing) {
        if !pendingLegacy.isEmpty { resolveLegacySources(StrokeMap(drawing:drawing,size:grid.size)) }
        var counts=[InkBinding.Source:Int]()
        for stroke in strokes {counts[InkBinding.Source(stroke),default:0]+=1}
        guard !counts.isEmpty else {return}
        let paths=Set(counts.keys)
        for stroke in drawing.strokes {counts[InkBinding.Source(stroke),default:0]-=1}
        func moves(_ binding:InkBinding)->Bool {
            !binding.paths.isDisjoint(with:paths) &&
            binding.paths.allSatisfy{ counts[$0,default:0]==0 }
        }
        let dx=delta.x/grid.size.width,dy=delta.y/grid.size.height
        let stationary=current.filter{!moves($0)}
        var reunited=Set<UUID>()
        for i in current.indices where moves(current[i]) {
            var v=current[i].fragment
            let ink=v.originalFrame.offsetBy(dx:dx,dy:dy)
            if let cell=v.cell {
                // Paper has already moved the reserved cells. The selection
                // snapped to its own pitch, which can differ from blank paper.
                let pitch=grid.pitch(at:cell.at)
                let dest=cell.at.offset(row:Int((delta.y/pitch).rounded()),col:Int((delta.x/pitch).rounded()))
                guard grid.contains(dest) else {continue}
                v.cell=CellMark(at:dest,slot:cell.slot)
            }
            // Preserve the actual typeset box, including centered fraction
            // labels and script slots inferred only during recognition.
            v.frame=v.frame.offsetBy(dx:dx,dy:dy)
            v.inkFrame=ink
            // Undoing a move that split a multi-stroke character can return
            // a newly recognized individual stroke to its original owner.
            // Restore only the original binding, never both at the same slot.
            if stationary.contains(where:{ prior in
                guard !prior.paths.isDisjoint(with:current[i].paths) else {return false}
                if let a=prior.fragment.cell,let b=v.cell {
                    return a.at==b.at && (a.slot==b.slot || a.slot == .whole || b.slot == .whole)
                }
                return prior.fragment.originalFrame.intersects(ink)
            }) {reunited.insert(v.id)}
            current[i].fragment=v
            changed=true
        }
        if !reunited.isEmpty {current.removeAll{reunited.contains($0.fragment.id)}}
    }
    static func pixelBox(_ rect:CGRect,in page:Gray)->Box {
        let scaled=rect.applying(.init(scaleX:CGFloat(page.width),y:CGFloat(page.height)))
        return page.bounds.shared(Box(Int(scaled.minX.rounded()),Int(scaled.minY.rounded()),
                                         Int(scaled.maxX.rounded()),Int(scaled.maxY.rounded())))
    }
    /// Return only fresh ink to the recognizer, while retaining its original
    /// coordinate system. Original PKDrawing bytes are never modified.
    mutating func remaining(_ page:Gray,strokes:StrokeMap)->Gray {
        resolveLegacySources(strokes)
        func exists(_ binding:InkBinding)->Bool {
            let rect=binding.fragment.originalFrame
            guard binding.paths.contains(where:{strokes.touches($0,rect)}) else {return false}
            return page.inkBox(Self.pixelBox(rect,in:page),below:235) != nil
        }
        var revived=past.flatMap{$0.filter(exists)}
        if !revived.isEmpty && !coveredBy.isEmpty {
            var present=Set(revived.map{$0.fragment.id})
            for item in current where exists(item) {present.insert(item.fragment.id)}
            revived.removeAll{item in coveredBy[item.fragment.id].map(present.contains) ?? false}
        }
        if !revived.isEmpty {
            let keys=Set(revived.map{$0.fragment.id})
            for key in keys {coveredBy.removeValue(forKey:key)}
            for i in past.indices {past[i].removeAll{keys.contains($0.fragment.id)}}
            past.removeAll{$0.isEmpty}
            changed=true
        }
        var keep=[InkBinding](),removed=[InkBinding]()
        for binding in current {
            if exists(binding) {keep.append(binding)} else {removed.append(binding)}
        }
        if !revived.isEmpty && !keep.isEmpty {
            let returning=Dictionary(grouping:revived.filter{$0.fragment.cell != nil},by:{$0.fragment.cell?.at})
            keep.removeAll { newer in
                guard let mark=newer.fragment.cell,let choices=returning[mark.at],
                      let original=choices.first(where:{old in
                          guard let prior=old.fragment.cell,
                                old.paths.isDisjoint(with:newer.paths),
                                old.fragment.id != newer.fragment.id else {return false}
                          // A base and its corner, or two independently
                          // erasable runs in one integral limit, coexist.
                          if let group=old.limitSeries,group==newer.limitSeries {return false}
                          return mark.slot == .whole || prior.slot == .whole || mark.slot==prior.slot
                      }) else {return false}
                coveredBy[newer.fragment.id]=original.fragment.id
                removed.append(newer)
                return true
            }
        }
        collect(removed)
        // Avoid comparing every pair of letters when restoring a whole
        // page. A revived letter cannot compete with a newer manual edit.
        if !revived.isEmpty {
            var ids=Set(keep.map{$0.fragment.id})
            var placed=[InkSource:[CGRect]]()
            for v in keep {for key in v.paths {placed[key,default:[]].append(v.fragment.frame)}}
            for v in revived where !ids.contains(v.fragment.id) {
                let rect=v.fragment.frame
                guard !v.paths.contains(where:{placed[$0]?.contains(where:rect.intersects)==true}) else {continue}
                keep.append(v)
                ids.insert(v.fragment.id)
                for key in v.paths {placed[key,default:[]].append(rect)}
            }
        }
        current=keep
        var fresh=page
        func hide(_ area:CGRect) {
            let box=page.bounds.shared(Self.pixelBox(area,in:page).expanded(1,1))
            guard box.area>0 else {return}
            let stride=page.width
            fresh.pixels.withUnsafeMutableBufferPointer { pixels in
                for y in box.t..<box.b {
                    pixels.baseAddress!.advanced(by:y*stride+box.l).update(repeating:255,count:box.width)
                }
            }
        }
        for v in current {
            let original=v.fragment.originalFrame
            hide(original)
            // Both fragments of a split PencilKit stroke share a source.
            // A lasso may move just one fragment. Keep the detached ink
            // visible on paper, without sending it back for recognition.
            for source in v.paths {
                for area in strokes.areas[source] ?? [] where !area.intersects(original) {
                    let isolated = !strokes.areas.contains { key,other in
                        !v.paths.contains(key) && other.contains(where:{$0.intersects(area)})
                    }
                    if isolated {hide(area)}
                }
            }
        }
        return fresh
    }
    // A new digit must lie strictly beside, never over, an existing limit.
    // Coordinates are in paper space. Ordinary letters, formula bases and
    // manually corrected bounds never enter this path.
    func openLimitTails(on page:Gray, grid:CellGrid, corrected:Set<UUID>) -> Set<CellMark> {
        var result=Set<CellMark>()
        for binding in combinedLimits {
            let f=binding.fragment
            guard f.role == .integral,f.kind == .formula,let mark=f.cell,mark.slot.isScript,
                  grid.role(mark.at) == .integral,!corrected.contains(f.id),
                  f.latex.hasRx(#"^[+-]?[0-9]{1,2}$"#) else {continue}
            let cell=grid.box(mark.at,in:page)
            let lane=mark.slot == .upper ? Box(cell.l,cell.t,cell.r,cell.cy):Box(cell.l,cell.cy,cell.r,cell.b)
            guard let next=page.inkBox(lane,below:185) else {continue}
            let previous=Self.pixelBox(f.originalFrame,in:page)
            let overlap=min(previous.b,next.b)-max(previous.t,next.t)
            guard next.l>=previous.r-1, next.cx>previous.r, next.r<cell.r,
                  next.l-previous.r<=cell.width/4, overlap*2>=min(previous.height,next.height),
                  next.height*2>=previous.height, next.height<=previous.height*2 else {continue}
            result.insert(mark)
        }
        return result
    }
    /// Only the new, independently owned ink was sent to the reader. If the
    /// answer isn't a digit, preserve it as raw ink and flag partial copying.
    mutating func appendLimitTails(_ marks:Set<CellMark>, to page:inout InkPage, strokes:StrokeMap) {
        guard !marks.isEmpty else {return}
        let claimed=ownedPaths
        let locks=combinedLimits
        for i in page.rows.indices {
            var rest=[Fragment]()
            for f in page.rows[i] {
                guard let mark=f.cell,marks.contains(mark) else {rest.append(f);continue}
                guard let prior=locks.first(where:{$0.fragment.cell==mark}),
                      f.kind == .formula,f.role == .integral,f.latex.hasRx(#"^[0-9]{1,2}$"#),
                      (prior.fragment.latex+f.latex).hasRx(#"^[+-]?[0-9]{2,3}$"#),
                      let index=current.firstIndex(where:{$0.fragment.id==prior.fragment.id})
                else {page.outsideGrid=(page.outsideGrid ?? 0)+1;continue}
                let sources=strokes.paths(for:f,excluding:claimed)
                guard !sources.isEmpty, sources.allSatisfy({key in
                    strokes.areas[key]?.allSatisfy({$0.midX>prior.fragment.originalFrame.maxX}) == true
                }) else {page.outsideGrid=(page.outsideGrid ?? 0)+1;continue}
                let group=current[index].limitSeries ?? prior.fragment.id
                current[index].limitSeries=group
                var tail=f
                if tail.inkColor==nil {tail.inkColor=sources.compactMap{strokes.colors[$0]}.sorted().first}
                current.append(InkBinding(fragment:tail,paths:sources,limitSeries:group))
                changed=true
            }
            page.rows[i]=rest
        }
        page.rows.removeAll{$0.isEmpty}
    }
    // The renderer, copier, and offscreen PDF export all see exactly one
    // fragment for each slot. Erasure and undo retain the individual IDs.
    private var combinedLimits:[InkBinding] {
        guard current.contains(where:{$0.limitSeries != nil}) else {return current}
        let series=Dictionary(grouping:current.filter{$0.limitSeries != nil},by:{$0.limitSeries})
        var completed=Set<UUID>(),result=[InkBinding]()
        for item in current {
            guard let group=item.limitSeries,let all=series[group],all.count>1,all.count<=3,
                  item.fragment.cell?.slot.isScript==true,
                  all.allSatisfy({$0.fragment.role == .integral && $0.fragment.kind == .formula &&
                      $0.fragment.cell==item.fragment.cell && $0.fragment.latex.utf8.count<=4}) else {
                result.append(item);continue
            }
            guard completed.insert(group).inserted else {continue}
            let parts=all.sorted{$0.fragment.originalFrame.minX<$1.fragment.originalFrame.minX}
            var joined=parts[0]
            for next in parts.dropFirst() {
                joined.paths.formUnion(next.paths)
                joined.fragment.inkFrame=joined.fragment.originalFrame.union(next.fragment.originalFrame)
                joined.fragment.latex+=next.fragment.latex
                if joined.fragment.note.isEmpty {joined.fragment.note=next.fragment.note}
            }
            result.append(joined)
        }
        return result
    }
    func merge(_ novel:InkPage,source:Gray)->InkPage {
        if novel.rows.joined().contains(where:{$0.cell != nil}) || current.contains(where:{$0.fragment.cell != nil}) {
            let locked=combinedLimits.map(\.fragment)
            let parts=Array(novel.rows.joined())+locked
            if parts.allSatisfy({$0.cell != nil}) {
                return InkPage.gridded(parts,skipped:novel.outsideGrid ?? 0,truncated:novel.truncated)
            }
            // Split fresh free writing once. Retained characters keep their
            // identity even when the new ink belongs to a nearby template.
            let free=novel.rows.map{row in
                row.filter{$0.cell==nil}.flatMap{CharacterLayout.glyphs($0,on:source)}
            }.filter{!$0.isEmpty}
            let rows=Self.mergingFree(free,with:locked.filter{$0.cell==nil})
            return InkPage.mixed(rows,cells:parts.filter{$0.cell != nil},skipped:novel.outsideGrid ?? 0,truncated:novel.truncated)
        }
        let free=novel.rows.map{ row in row.flatMap {CharacterLayout.glyphs($0,on:source)} }
        return InkPage(rows:Self.mergingFree(free,with:current.map(\.fragment)),truncated:novel.truncated,outsideGrid:novel.outsideGrid)
    }
    private static func mergingFree(_ free:[[Fragment]],with locked:[Fragment])->[[Fragment]] {
        // Keep text columns apart from neighbouring horizontal lines. Ink
        // origins vary slightly from one character to the next, so sorting
        // a column by x silently scrambles both copy and the next refresh.
        var lines=free.map{$0.filter{!$0.inColumn}}.filter{!$0.isEmpty}
        for f in locked where !f.inColumn {
            if let r=lines.firstIndex(where:{r in
                guard let other=r.first else {return false}
                let overlap=min(other.frame.maxY,f.frame.maxY)-max(other.frame.minY,f.frame.minY)
                return overlap>0.55*min(other.frame.height,f.frame.height)
            }) {lines[r].append(f)} else {lines.append([f])}
        }
        var result=lines.map{$0.sorted{$0.frame.minX<$1.frame.minX}}
        var columns=[[Fragment]](),indices=[UUID:[Int]]()
        for f in free.flatMap({$0})+locked where f.inColumn {
            let id=f.columnID ?? f.id
            // A lasso may have moved a glyph into another column.
            if let index=indices[id]?.first(where:{ index in
                let first=columns[index][0].frame
                return abs(f.frame.midX-first.midX)<max(f.frame.width,first.width)
            }) {
                columns[index].append(f)
            } else {
                indices[id,default:[]].append(columns.count)
                columns.append([f])
            }
        }
        result+=columns.map{$0.sorted{$0.frame.minY<$1.frame.minY}}
        return result.sorted{a,b in
            let y=a.map{$0.frame.midY}.min() ?? 0,z=b.map{$0.frame.midY}.min() ?? 0
            return y != z ? y<z:(a.first?.frame.minX ?? 0)<(b.first?.frame.minX ?? 0)
        }
    }
    var ownedPaths:Set<InkSource> {Set(current.flatMap(\.paths))}
    func paintedPaths(_ items:[Fragment])->Set<InkSource> {
        let ids=Set(items.map(\.id))
        return Set(combinedLimits.lazy.filter{ids.contains($0.fragment.id)}.flatMap(\.paths))
    }
    mutating func accept(_ fragments:[Fragment],strokes:StrokeMap) {
        // Never transfer the sign's stroke to a later limit merely because
        // their bounding rectangles overlap. A past binding has precedence.
        let claimed=ownedPaths
        // Only explicit corrections replace a composed bound as one unit.
        // Repainting a page or choosing a font must not collapse its digits.
        let joined=combinedLimits.filter{$0.limitSeries != nil}
        var collapsed=Set<UUID>()
        var positions=Dictionary(uniqueKeysWithValues:current.enumerated().map{($0.element.fragment.id,$0.offset)})
        for item in fragments {
            if let n=positions[item.id] {
                let original=current[n].fragment
                if let group=current[n].limitSeries,let bound=joined.first(where:{$0.fragment.id==item.id}) {
                    if item.cell==bound.fragment.cell && item.kind==bound.fragment.kind &&
                       item.latex==bound.fragment.latex {continue}
                    current[n].paths=bound.paths
                    current[n].limitSeries=nil
                    collapsed.insert(group)
                    changed=true
                }
                if item != original {
                    current[n].fragment=item;changed=true
                }
                continue
            }
            let sources=strokes.paths(for:item,excluding:claimed)
            guard !sources.isEmpty else {continue}
            current.append(InkBinding(fragment:item,paths:sources))
            positions[item.id]=current.count-1
            changed=true
        }
        if !collapsed.isEmpty {
            current.removeAll{binding in binding.limitSeries.map{collapsed.contains($0)} ?? false}
        }
    }
}

#if canImport(UIKit)
import UIKit
extension LockedInk {
    /// Independent of the user's book and the OCR weights. Two artificial Han
    /// characters exercise recognition placement, the eraser, undo and reload.
    @MainActor static func selfCheck() throws -> [String:Bool] {
        let size=CGSize(width:192,height:160)
        func path(_ a:CGPoint,_ b:CGPoint,width:CGFloat,t:Double) -> PKStrokePath {
            let points=(0...36).map { n -> PKStrokePoint in
                let q=CGFloat(n)/36
                let p=CGPoint(x:a.x+(b.x-a.x)*q,y:a.y+(b.y-a.y)*q)
                return PKStrokePoint(location:p,timeOffset:Double(n)/120,
                        size:CGSize(width:width,height:width),opacity:1,force:1,azimuth:0,altitude:.pi/2)
            }
            return PKStrokePath(controlPoints:points,creationDate:Date(timeIntervalSinceReferenceDate:t))
        }
        func line(_ x:Int,_ y:Int,_ x2:Int,_ y2:Int,_ t:Double) -> PKStroke {
            let s=path(CGPoint(x:x,y:y),CGPoint(x:x2,y:y2),width:4,t:t)
            return PKStroke(ink:PKInk(.pen,color:.black),path:s,randomSeed:7)
        }
        func pixels(_ d:PKDrawing)throws->Gray {
            var image=UIImage()
            UITraitCollection(userInterfaceStyle:.light).performAsCurrent {
                image=d.image(from:CGRect(origin:.zero,size:size),scale:1)
            }
            guard let cg=image.cgImage else {throw InkError.problem("无法生成固定位置测试页。")}
            return try Gray(image:cg)
        }
        let strokes=[line(22,64,72,64,1),line(47,38,47,91,2),line(104,47,138,47,3),line(96,81,146,81,4)]
        let original=PKDrawing(strokes:strokes)
        let bitmap=try pixels(original)
        let test=Fragment(kind:.text,text:"十二",latex:"",note:"",source:Data(),
            frame:CGRect(x:18/size.width,y:34/size.height,width:133/size.width,height:61/size.height))
        let pair=CharacterLayout.glyphs(test,on:bitmap)
        guard pair.count==2 else {return ["individualHan":false]}
        var fixed=Self()
        fixed.accept(pair,strokes:StrokeMap(drawing:original,size:size))
        func same(_ expected:[Fragment]) -> Bool {
            fixed.current.count==expected.count && expected.allSatisfy { e in
                fixed.current.contains { $0.fragment.id==e.id && $0.fragment.frame==e.frame && $0.fragment.value==e.value }
            }
        }
        func clear(_ d:PKDrawing)throws->Bool {
            try fixed.remaining(pixels(d),strokes:StrokeMap(drawing:d,size:size)).inkBox(below:195)==nil
        }
        var checks=["individualHan":same(pair) && fixed.current.allSatisfy{$0.paths.count==2}]
        if #available(iOS 27.0,macCatalyst 27.0,*) {
            let brush=path(CGPoint(x:37,y:26),CGPoint(x:37,y:100),width:10,t:6)
            let cut=original.erasingPath(brush)
            checks["splitStroke"]=try clear(cut) && same(pair) && cut.strokes.count>original.strokes.count
            checks["afterReload"]=try clear(PKDrawing(data:cut.dataRepresentation())) && same(pair)
        }
        checks["oneStrokeLeft"]=try clear(PKDrawing(strokes:Array(strokes.dropFirst()))) && same(pair)
        let after=PKDrawing(strokes:Array(strokes.dropFirst(2)))
        checks["removeOne"]=try clear(after) && same([pair[1]])
        checks["undoRemoval"]=try clear(original) && same(pair)
        checks["redoRemoval"]=try clear(after) && same([pair[1]])
        let newInk=PKDrawing(strokes:[line(22,64,72,64,7),line(47,38,47,91,8)]+Array(strokes.dropFirst(2)))
        checks["newInkAtSamePlace"]=try !clear(newInk) && same([pair[1]])
        checks["blank"]=try clear(PKDrawing()) && fixed.current.isEmpty
        return checks
    }
}
#endif

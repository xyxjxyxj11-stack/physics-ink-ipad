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
            let x=bounds.midX/step,y=bounds.midY/step
            guard x>=0,y>=0,x<CGFloat(cols),y<CGFloat(rows),
                  x-floor(x)>0.62,y-floor(y)>0.5 else {continue}
            let at=CellAddress(row:Int(y),col:Int(x))
            guard inStack(at) else {continue}
            guard visited.insert(at).inserted else {matches.remove(at);continue}
            guard stroke.mask==nil,stroke.ink.inkType == .pen else {continue}
            let path=stroke.path
            guard path.count>=5 else {continue}
            let n=min(64,path.count)
            let origin=CGPoint(x:CGFloat(at.col)*step,y:CGFloat(at.row)*step)
            var points=[CGPoint](),box=CGRect.null
            points.reserveCapacity(n)
            for i in 0..<n {
                let pt=path[i*(path.count-1)/(n-1)].location.applying(stroke.transform)
                let p=CGPoint(x:(pt.x-origin.x)/step,y:(pt.y-origin.y)/step)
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
            let skip=v.cell != nil && !locked.contains(v.id) ? claimed:[]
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
    private var past=[InkBinding]()
    private var changed=false
    private let file:URL?
    init(file:URL?=nil) {
        self.file=file
        guard let file else {return}
        if let bytes=try? Data(contentsOf:file),
           let values=try? JSONDecoder().decode([InkBinding].self,from:bytes) {
            current=values.filter{!$0.fragment.frame.isEmpty && !$0.paths.isEmpty}
        }
    }
    static func load(pageID:String)->Self {
        guard UUID(uuidString:pageID) != nil,let root=try? Assets.userFolder() else {return Self()}
        return Self(file:root.appendingPathComponent("fixed-"+pageID+".json"))
    }
    private init(destination: URL, validated: [InkBinding]) {
        file = destination
        current = validated
    }
    // Keep init(file:) and load(pageID:) read-only for offscreen PDF
    // composition, probes and callers that do not own the active notebook.
    @MainActor static func open(pageID: String, hasWriting: Bool, warn: (String) -> Void) -> Self {
        do {
            guard UUID(uuidString: pageID) != nil else { throw InkError.problem("页码无效。") }
            let root = try Assets.userFolder()
            let url = root.appendingPathComponent("fixed-" + pageID + ".json")
            let values = try LocalPaperStorage(root: root).loadMetadata(url, label: "本页排版记录", hasWriting: hasWriting,
                decode: { data -> [InkBinding] in
                    let decoded = try JSONDecoder().decode([InkBinding].self, from: data)
                    let safe = CGRect(x: -1, y: -1, width: 3, height: 3)
                    guard Set(decoded.map { $0.fragment.id }).count == decoded.count,
                          decoded.allSatisfy({ !$0.fragment.frame.isEmpty && !$0.paths.isEmpty &&
                              safe.contains($0.fragment.frame) && safe.contains($0.fragment.originalFrame) })
                    else { throw InkError.problem("本页排版记录无效。") }
                    return decoded
                }, warn: warn)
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
        past.append(contentsOf:gone)
        if past.count>180 {past.removeFirst(past.count-180)}
    }
    mutating func clear(){
        let old=current
        current.removeAll()
        collect(old)
    }
    /// Every *surviving* stroke must go with the lasso. A deleted stroke
    /// stays in the binding for undo, but cannot pin a partly erased glyph.
    /// Count fragments too, as an eraser can split one path into two pieces.
    mutating func move(_ strokes:[PKStroke],by delta:CGPoint,grid:CellGrid,drawing:PKDrawing) {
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
                let dest=CellAddress(row:cell.at.row+Int((delta.y/grid.step).rounded()),
                                     col:cell.at.col+Int((delta.x/grid.step).rounded()))
                guard (0..<grid.cols).contains(dest.col),(0..<grid.rows).contains(dest.row) else {continue}
                let oldCenter=(CGFloat(cell.at.row)+1)*grid.step/grid.size.height
                let centered=v.role==nil && cell.slot == .base && abs(v.frame.midY-oldCenter)<0.00001
                v.cell=CellMark(at:dest,slot:cell.slot)
                v.frame=grid.frame(dest,slot:cell.slot)
                if centered {v.frame.origin.y+=grid.step*0.5/grid.size.height}
            } else {v.frame=v.frame.offsetBy(dx:dx,dy:dy)}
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
        func exists(_ binding:InkBinding)->Bool {
            let rect=binding.fragment.originalFrame
            guard binding.paths.contains(where:{strokes.touches($0,rect)}) else {return false}
            return page.inkBox(Self.pixelBox(rect,in:page),below:235) != nil
        }
        let revived=past.filter(exists)
        if !revived.isEmpty {
            let keys=Set(revived.map{$0.fragment.id})
            past.removeAll{keys.contains($0.fragment.id)}
            changed=true
        }
        var keep=[InkBinding](),removed=[InkBinding]()
        for binding in current {
            if exists(binding) {keep.append(binding)} else {removed.append(binding)}
        }
        collect(removed)
        // A resurrected fragment must not compete with a newer manual edit.
        for r in revived where !keep.contains(where: {
            $0.fragment.id==r.fragment.id ||
            (!$0.paths.isDisjoint(with:r.paths) && $0.fragment.frame.intersects(r.fragment.frame))
        }) {keep.append(r)}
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
            // A lasso can detach one stroke from a locked character. Keep it
            // visible as raw ink, but don't manufacture a second character
            // while the rest of its original owner still survives.
            if v.paths.count>1 {
                for source in v.paths where !strokes.touches(source,original) {
                    for area in strokes.areas[source] ?? [] {
                        let isolated = !strokes.areas.contains { key,other in
                            !v.paths.contains(key) && other.contains(where:{$0.intersects(area)})
                        }
                        if isolated {hide(area)}
                    }
                }
            }
        }
        return fresh
    }
    func merge(_ novel:InkPage,source:Gray)->InkPage {
        if novel.rows.joined().contains(where:{$0.cell != nil}) || current.contains(where:{$0.fragment.cell != nil}) {
            let locked=current.map(\.fragment)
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
        var lines=free
        for f in locked {
            if let r=lines.firstIndex(where:{r in
                guard let other=r.first else {return false}
                let overlap=min(other.frame.maxY,f.frame.maxY)-max(other.frame.minY,f.frame.minY)
                return overlap>0.55*min(other.frame.height,f.frame.height)
            }) {lines[r].append(f)} else {lines.append([f])}
        }
        let sorted=lines.map{$0.sorted{$0.frame.minX<$1.frame.minX}}.sorted{a,b in
            (a.map{$0.frame.midY}.min() ?? 0)<(b.map{$0.frame.midY}.min() ?? 0)
        }
        return sorted
    }
    var ownedPaths:Set<InkSource> {Set(current.flatMap(\.paths))}
    func paintedPaths(_ items:[Fragment])->Set<InkSource> {
        let ids=Set(items.map(\.id))
        return Set(current.lazy.filter{ids.contains($0.fragment.id)}.flatMap(\.paths))
    }
    mutating func accept(_ fragments:[Fragment],strokes:StrokeMap) {
        // Never transfer the sign's stroke to a later limit merely because
        // their bounding rectangles overlap. A past binding has precedence.
        let claimed=ownedPaths
        var positions=Dictionary(uniqueKeysWithValues:current.enumerated().map{($0.element.fragment.id,$0.offset)})
        for item in fragments {
            if let n=positions[item.id] {
                let original=current[n].fragment
                if item != original {
                    current[n].fragment=item;changed=true
                }
                continue
            }
            let sources=strokes.paths(for:item,excluding:item.cell == nil ? []:claimed)
            guard !sources.isEmpty else {continue}
            current.append(InkBinding(fragment:item,paths:sources))
            positions[item.id]=current.count-1
            changed=true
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

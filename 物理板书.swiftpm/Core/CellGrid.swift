import Foundation

enum CellMode:String,CaseIterable,Sendable,Identifiable {
    case auto, physics, greek, chinese, english
    var id:String {rawValue}
    var label:String {
        switch self {
        case .auto: return "自动"
        case .physics: return "物理"
        case .greek: return "希腊"
        case .chinese: return "中文"
        case .english: return "英文"
        }
    }
    var math:Bool { self == .physics || self == .greek }
}

struct CellAddress:Hashable,Codable,Sendable {
    let row:Int, col:Int
    // The first lattice always uses nil. Existing locks, old files and
    // corrected characters therefore keep their original identity.
    let pitch:Int?
    init(row:Int,col:Int,pitch:Int?=nil) {
        self.row=row;self.col=col;self.pitch=pitch
    }
    var validPitch:Bool {pitch.map{(32...96).contains($0) && $0%4==0} ?? true}
    func offset(row:Int=0,col:Int=0)->Self {
        .init(row:self.row+row,col:self.col+col,pitch:pitch)
    }
    func pageRect(base:CGFloat)->CGRect {
        let side=pitch.map{CGFloat($0)} ?? base
        return CGRect(x:CGFloat(col)*side,y:CGFloat(row)*side,width:side,height:side)
    }
}

/// Only cells holding old ink or templates are archived. Unwritten cells
/// are derived from the current pitch; no screenshot or duplicate ink.
struct GridFootprint:Codable,Equatable,Sendable {
    let base:Int
    let cells:[CellAddress]

    func valid(size:CGSize,step:CGFloat)->Bool {
        guard (32...96).contains(base),base%4==0,cells.count<=37*37 else {return false}
        // All pitches are multiples of four. Occupied intervals in each
        // 4-point strip catch even tiny overlaps between different pitches.
        var strips=[Int:[Range<Int>]]()
        for a in cells {
            guard a.validPitch,a.pitch != base,(0..<37).contains(a.row),(0..<37).contains(a.col) else {return false}
            let s=a.pitch ?? base
            guard CGFloat(s) != step,CGFloat((a.col+1)*s)<=size.width,CGFloat((a.row+1)*s)<=size.height else {return false}
            let w=s/4,interval=(a.col*w)..<((a.col+1)*w)
            for j in a.row*w..<(a.row+1)*w {
                if strips[j]?.contains(where:{$0.overlaps(interval)})==true {return false}
                strips[j,default:[]].append(interval)
            }
        }
        return true
    }
}
enum CellSlot:String,Codable,Sendable {
    case whole, base, upper, lower
    var isScript:Bool {self == .upper || self == .lower}
}
struct CellMark:Hashable,Codable,Sendable {
    let at:CellAddress
    let slot:CellSlot
    var order:Int {
        switch slot {
        case .base,.whole:return 0
        case .lower:return 1
        case .upper:return 2
        }
    }
}

/// Geometry belongs to the paper, never to the screen or recognition bitmap.
/// Slots of an already placed variable never move when a new index is added.
struct CellGrid:Sendable {
    let size:CGSize
    let step:CGFloat
    private var placement:[CellAddress:FormulaRole]
    private let kept:Set<CellAddress>
    private let blocked:Set<CellAddress>
    private let retained:[CellAddress]
    let originalStep:CGFloat
    let activePitch:Int?
    var mixedScripts=false
    /// Context for a new adjacent numeral, never an instruction to reread
    /// or move handwriting already placed on this sheet.
    var fixedHan=Set<CellAddress>()
    /// Transient evidence for a fresh, faint subscript. Never restore a base
    /// from this set or use it without its surviving .base lock.
    var fixedVelocityBases=Set<CellAddress>()
    var fixedFractionLengths=Set<CellAddress>()
    // nil for image-only reads. A set, including an empty set, records
    // which fraction cells have independent path evidence on this scan.
    var lengthLoops:Set<CellAddress>?
    var hasStack:Bool {!fractionBands.isEmpty}
    private let fractionBands:[FormulaBand]
    private let equationBands:[FormulaBand]
    // Stored ink is masked out before each OCR pass. Preserve only geometry
    // for an actual sign or an already locked variable nearby.
    var lockedSigns=[CellAddress:CGFloat]()
    var freeLetters=[CGPoint]()
    var hasQuotient:Bool {!equationBands.isEmpty}
    func inStack(_ at:CellAddress)->Bool {
        role(at) == .math && fractionBands.contains{$0.contains(at)}
    }
    var cols:Int {Int(size.width/step)}
    var rows:Int {Int(size.height/step)}
    init(size:CGSize,step:CGFloat,bands:[FormulaBand]=[],kept footprint:GridFootprint?=nil) {
        self.size=size
        let side=max(10,step)
        self.step=side
        let base=footprint.map{CGFloat($0.base)} ?? side
        originalStep=base
        let active=base==side ? nil:Int(side)
        activePitch=active
        retained=footprint?.cells ?? []
        kept=Set(retained)
        var hidden=Set<CellAddress>()
        for at in retained {
            let r=at.pageRect(base:base)
            for y in Int(r.minY/side)..<Int(ceil(r.maxY/side)) {
                for x in Int(r.minX/side)..<Int(ceil(r.maxX/side)) {
                    hidden.insert(.init(row:y,col:x,pitch:active))
                }
            }
        }
        blocked=hidden
        fractionBands=bands.filter{$0.rows>1}
        equationBands=bands.filter{$0.rows>1 || $0.kind == .fraction}
        placement=[:]
        if !bands.isEmpty {placement=mapping(bands) ?? [:]}
    }
    func pitch(at:CellAddress)->CGFloat {at.pitch.map{CGFloat($0)} ?? originalStep}
    func pageRect(_ at:CellAddress)->CGRect {at.pageRect(base:originalStep)}
    func contains(_ at:CellAddress)->Bool {
        if at.pitch != activePitch {return kept.contains(at)}
        return at.row>=0 && at.col>=0 && at.row<rows && at.col<cols && !blocked.contains(at)
    }
    func mapping(_ bands:[FormulaBand])->[CellAddress:FormulaRole]? {
        let minSide=retained.isEmpty ? step:min(32,step)
        guard let fields=FormulaBand.mapping(bands,cols:Int(size.width/minSide),rows:Int(size.height/minSide)),
              fields.keys.allSatisfy(contains) else {return nil}
        return fields
    }
    var addresses:[CellAddress] {
        var all=retained
        all.reserveCapacity(rows*cols+all.count)
        for y in 0..<rows { for x in 0..<cols {
            let a=CellAddress(row:y,col:x,pitch:activePitch)
            if !blocked.contains(a) {all.append(a)}
        }}
        return all
    }
    func address(at point:CGPoint)->CellAddress? {
        guard point.x>=0,point.y>=0,point.x<size.width,point.y<size.height else {return nil}
        let a=CellAddress(row:Int(point.y/step),col:Int(point.x/step),pitch:activePitch)
        if contains(a) {return a}
        return retained.first{pageRect($0).contains(point)}
    }
    /// Visit just the rows and columns spanned by each stroke at each
    /// occupied pitch. A slider drag never has to scan a full page bitmap.
    func occupied(_ boxes:[CGRect],templates:[FormulaBand])->Set<CellAddress> {
        var used=Set(mapping(templates)?.keys.map{$0} ?? [])
        for band in templates where band.kind == .fraction || band.rows>1 {
            // E and = sit on the fraction axis, possibly between two rows.
            for dy in ((band.rows-1)/2)...(band.rows/2) {
                for dx in [-2,-1] {
                    let at=band.start.offset(row:dy,col:dx)
                    if contains(at) {used.insert(at)}
                }
            }
        }
        let pitches=Set(retained.map(\.pitch)).union([activePitch])
        let page=CGRect(origin:.zero,size:size)
        for box in boxes {
            let b=box.intersection(page)
            guard !b.isEmpty else {continue}
            for pitch in pitches {
                let side=pitch.map{CGFloat($0)} ?? originalStep
                for y in Int(b.minY/side)..<Int(ceil(b.maxY/side)) {
                    for x in Int(b.minX/side)..<Int(ceil(b.maxX/side)) {
                        let at=CellAddress(row:y,col:x,pitch:pitch)
                        if contains(at) {used.insert(at)}
                    }
                }
            }
        }
        return used
    }

    func footprint(for occupied:Set<CellAddress>,step next:CGFloat)->GridFootprint? {
        guard !occupied.isEmpty else {return nil}
        let keep=occupied.filter{pitch(at:$0) != next}
        guard !keep.isEmpty || next != originalStep else {return nil}
        let sorted=keep.sorted{ a,b in
            if a.pitch != b.pitch {return pitch(at:a)<pitch(at:b)}
            return a.row==b.row ? a.col<b.col:a.row<b.row
        }
        return GridFootprint(base:Int(originalStep),cells:sorted)
    }
    /// A partial square at a seam must stay raw. Count outside ink without
    /// copying the recognition raster, including the right and bottom edges.
    private func outsideInk(_ g:Gray)->Bool {
        let maxX=Int((CGFloat(cols)*step*CGFloat(g.width)/size.width).rounded())
        let maxY=Int((CGFloat(rows)*step*CGFloat(g.height)/size.height).rounded())
        var gaps=[Box(maxX,0,g.width,g.height),Box(0,maxY,maxX,g.height)]
        gaps+=blocked.compactMap { a in
            guard a.row<rows,a.col<cols else {return nil}
            return box(a,in:g)
        }
        var uncovered=gaps.filter{$0.area>0 && g.inkBox($0,below:185) != nil}
        for a in retained {
            if uncovered.isEmpty {return false}
            let q=box(a,in:g)
            var next=[Box]()
            for b in uncovered {
                let clip=b.shared(q)
                if clip.area<=0 {next.append(b);continue}
                for part in [Box(b.l,b.t,b.r,clip.t), Box(b.l,clip.b,b.r,b.b),
                             Box(b.l,clip.t,clip.l,clip.b), Box(clip.r,clip.t,b.r,clip.b)]
                    where part.area>0 && g.inkBox(part,below:185) != nil {next.append(part)}
            }
            uncovered=next
        }
        return !uncovered.isEmpty
    }
    func role(_ at:CellAddress)->FormulaRole? {placement[at]}
    /// With language and formula switches both on, a centered full-size
    /// letter remains text. The left writing area and its two small boxes
    /// carry the math preference. Local templates always take precedence.
    func resolving(_ tiles:[Tile],on page:Gray,mathOnly:Bool=false)->Self {
        guard mixedScripts || mathOnly else {return self}
        var copy=self
        for tile in tiles where role(tile.at)==nil {
            let p=tile.ink,q=tile.box
            if mathOnly {
                if tile.fixed.isEmpty,(p.l-q.l)*100>=q.width*60,
                   guided(tile,on:page,role:.math).contains(where:{$0.slot.isScript}) {
                    copy.placement[tile.at] = .math
                }
                continue
            }
            let inMain=(p.r-q.l)*100<=q.width*62 && (p.cx-q.l)*100<=q.width*42
            let inBoxes=(p.l-q.l)*100>=q.width*60 || p.width*100>=q.width*53
            if inMain || !tile.fixed.isEmpty || (inBoxes && guided(tile,on:page,role:.math).contains(where:{$0.slot.isScript})) {
                copy.placement[tile.at] = .math
            }
        }
        return copy
    }
    func frame(_ at:CellAddress,slot:CellSlot)->CGRect {
        let step=pitch(at:at)
        let x=CGFloat(at.col),y=CGFloat(at.row)
        let unit:CGRect
        if let role=role(at),slot != .whole {
            return role.unit(slot).offsetBy(dx:x,dy:y)
                .applying(.init(scaleX:step/size.width,y:step/size.height))
        }
        switch slot {
        case .whole: unit=CGRect(x:x+0.11,y:y+0.11,width:0.78,height:0.78)
        case .base: unit=CGRect(x:x+0.075,y:y+0.185,width:0.57,height:0.63)
        case .upper: unit=CGRect(x:x+0.66,y:y+0.065,width:0.30,height:0.33)
        case .lower: unit=CGRect(x:x+0.66,y:y+0.605,width:0.30,height:0.33)
        }
        return unit.applying(.init(scaleX:step/size.width,y:step/size.height))
    }
    func rect(_ at:CellAddress)->CGRect {
        let step=pitch(at:at)
        return CGRect(x:CGFloat(at.col)*step/size.width,y:CGFloat(at.row)*step/size.height,
               width:step/size.width,height:step/size.height)
    }
    func box(_ at:CellAddress,in page:Gray)->Box {
        let a=rect(at).applying(.init(scaleX:CGFloat(page.width),y:CGFloat(page.height)))
        return Box(Int(a.minX.rounded()),Int(a.minY.rounded()),Int(a.maxX.rounded()),Int(a.maxY.rounded())).shared(page.bounds)
    }

    struct Tile {
        let at:CellAddress,box:Box,ink:Box
        let fixed:Set<CellSlot>
    }
    struct Sample:Sendable {
        let slot:CellSlot, box:Box
        var isolated:Gray?
    }
    // Populated only for ambiguous, simultaneously written PencilKit paths.
    // Persisting viewport- or raster-specific samples would break zoom.
    var integralSamples=[CellAddress:[Sample]]()
    private func touchesEdge(_ g:Gray,_ b:Box,below cutoff:UInt8=185)->Bool {
        // A one-pixel diagonal can cross a corner without sharing a horizontal
        // or vertical edge. Check all eight neighbours at grid boundaries.
        func vertical(_ x:Int,_ outside:Int)->Bool {
            guard outside>=0, outside<g.width else {return false}
            for y in b.t..<b.b where g.pixels[y*g.width+x]<cutoff {
                for j in max(0,y-1)...min(g.height-1,y+1) where g.pixels[j*g.width+outside]<cutoff {return true}
            }
            return false
        }
        func horizontal(_ y:Int,_ outside:Int)->Bool {
            guard outside>=0,outside<g.height else {return false}
            for x in b.l..<b.r where g.pixels[y*g.width+x]<cutoff {
                for i in max(0,x-1)...min(g.width-1,x+1) where g.pixels[outside*g.width+i]<cutoff {return true}
            }
            return false
        }
        return vertical(b.l,b.l-1) || vertical(b.r-1,b.r) ||
               horizontal(b.t,b.t-1) || horizontal(b.b-1,b.b)
    }
    /// Decide direction from cell positions, never the slant of a Latin glyph,
    /// a slash, a vector arrow, or the relative positions of a base and index.
    static func diagonal(_ p:CellAddress,in all:Set<CellAddress>)->Bool {
        func has(_ r:Int,_ c:Int)->Bool {
            all.contains(p.offset(row:r,col:c))
        }
        // Adjacent text, spaced letters and aligned derivations have stronger
        // horizontal/vertical evidence than a coincidental diagonal neighbour.
        for d in [-1,1,-2,2,-3,3] where has(0,d) || has(d,0) {return false}
        for r in -3...3 where r != 0 {
            for c in -3...3 where c != 0 && has(r,c) {
                if abs(r)<=2 && abs(c)<=2 {return true}
                // Require a third collinear point for widely separated marks.
                if has(-r,-c) || has(2*r,2*c) {return true}
            }
        }
        return false
    }
    // Handwritten labels can straddle the horizontal grid edge that is
    // the main rule of a stacked quotient. Read that narrow strip as one
    // row only when real ink supports an equals sign immediately to its
    // left. The same windows split fresh ink on free paper and PDFs.
    struct EquationField {
        let at:CellAddress,box:Box
        let centered:Bool
        var pending=false
        var pairedAbove=false
    }
    /// A tall variable can straddle the physical row boundary and also
    /// extend beyond the fixed half-row window. Follow a real equals sign
    /// for the crop only. Keep the output baseline on the grid and reject
    /// unrelated ink in either of the two physical squares.
    private func shiftedLabel(_ g:Gray,upper:CellAddress,locked:Set<CellAddress>)->[EquationField]? {
        let lower=upper.offset(row:1)
        let first=upper.offset(col:-1)
        let last=lower.offset(col:-1)
        guard contains(lower),contains(first),contains(last),role(lower)==nil,role(first)==nil,role(last)==nil,
              !locked.contains(first),!locked.contains(last) else {return nil}
        let top=box(first,in:g),axis=top.b,h=top.height
        let left=top.joined(box(last,in:g))
        guard let letter=g.inkBox(left,below:185),letter.height*10<=h*9,
              !touchesEdge(g,left) else {return nil}
        let clipped=letter.t<axis && letter.b>axis &&
            (letter.t<=axis-h/2 || letter.b>=axis+h/2) &&
            g.inkBox(Box(left.l,axis-1,left.r,axis+1),below:185) != nil
        let right=box(upper,in:g).joined(box(lower,in:g))
        let sign=g.inkBox(right,below:185),existing=[upper,lower].filter{locked.contains($0)}
        let y:Int,at:CellAddress,pending:Bool
        if let held=existing.first {
            guard clipped,existing.count==1,sign==nil,let position=lockedSigns[held] else {return nil}
            y=Int((position*CGFloat(g.height)).rounded())
            at=held
            pending=false
        } else {
            guard let sign,sign.width*4>=right.width,!touchesEdge(g,right),
                  let op=GridReader.operatorSign(g,sign) else {return nil}
            if op=="-" {
                // Either bar may be written first. Measure it against the
                // actual letter, since the pair can sit between grid rows.
                // Reserve both crops during the pause, including on free
                // paper. A centred minus has no such displacement.
                let offset=abs(sign.cy-letter.cy)
                guard letter.height*3>=h,offset*4<=h,
                      abs(letter.cy-axis)*2<=h+4 else {return nil}
                if offset*24<=h {return []}
                y=min(left.b-(h+1)/2,max(left.t+h/2,letter.cy))
                pending=true
            } else {
                guard clipped,op=="=" else {return nil}
                y=sign.cy
                pending=false
            }
            // Use the same row that a later isolated '=' will land in if
            // only that sign is erased and rewritten beside the locked E.
            at=(y-axis)*4>h ? lower:upper
        }
        guard pending || abs(y-axis)*2<h,abs(letter.cy-y)*5<h else {return nil}
        let variable=Box(left.l,y-h/2,left.r,y+(h+1)/2)
        let bars=Box(right.l,variable.t,right.r,variable.b)
        guard left.shared(variable)==variable,right.shared(bars)==bars,
              variable.shared(letter)==letter,!touchesEdge(g,variable) else {return nil}
        let below=at==lower
        let label=EquationField(at:below ? last:first,box:variable,centered:!below,pending:pending,pairedAbove:below)
        guard let sign else {return [label]}
        guard bars.shared(sign)==sign,!touchesEdge(g,bars) else {return nil}
        return [EquationField(at:at,box:bars,centered:!below,pending:pending,pairedAbove:below),label]
    }
    func equationFields(_ g:Gray,fixed:Set<CellMark>)->[EquationField] {
        guard !equationBands.isEmpty,!placement.isEmpty else {return []}
        let locked=Set(fixed.map(\.at))
        var result=[EquationField]()
        for band in equationBands where band.start.col>=2 {
            let row=band.start.row+(band.rows-1)/2,col=band.start.col-1
            let stacked=band.rows>1
            let upper=CellAddress(row:row,col:col,pitch:band.start.pitch)
            guard contains(upper),contains(upper.offset(col:-1)),role(upper)==nil,
                  !stacked || (contains(upper.offset(row:1)) && contains(upper.offset(row:1,col:-1))) else {continue}
            let q=box(upper,in:g)
            guard q.height>8,q.width>8 else {continue}
            if stacked,let shifted=shiftedLabel(g,upper:upper,locked:locked) {
                result+=shifted
                continue
            }
            let axis=stacked ? q.b:q.cy
            let center=Box(q.l,axis-q.height/2,q.r,axis+(q.height+1)/2)
            var slots=[(upper,q,false)]
            if stacked {
                let lower=upper.offset(row:1)
                if role(lower)==nil {
                    slots.append((lower,box(lower,in:g),false))
                    slots.append((upper,center,true))
                }
            }
            let first=upper.offset(col:-1)
            let prior=box(first,in:g)
            let anchors=freeLetters.map{CGPoint(x:$0.x*CGFloat(g.width),y:$0.y*CGFloat(g.height))}
                .filter{$0.x>=CGFloat(prior.l) && $0.x<CGFloat(prior.r)}
            var matches=[EquationField]()
            for (at,window,centered) in slots {
                // Give the exact quarter-row tie to the half-row window.
                func aligned(_ y:Int)->Bool {
                    let distance=abs(y-window.cy)*4
                    return distance<window.height || (centered && distance==window.height)
                }
                if let y=lockedSigns[at],aligned(Int((y*CGFloat(g.height)).rounded())) {
                    matches.append(EquationField(at:at,box:window,centered:centered))
                    continue
                }
                guard !locked.contains(at),let ink=g.inkBox(window,below:185),
                      ink.width*4>=window.width,!touchesEdge(g,window),
                      aligned(ink.cy),
                      let op=GridReader.operatorSign(g,ink),op=="=" || op=="-" else {continue}
                if op=="-" {
                    // After the variable has locked, its original midline
                    // is still more precise than a nominal row centre.
                    let nearby=anchors.filter{$0.y>=CGFloat(window.t) && $0.y<CGFloat(window.b)}
                    let baseline=nearby.count==1 ? Int(nearby[0].y.rounded()):window.cy
                    let offset=abs(ink.cy-baseline)
                    guard offset*24>window.height,offset*4<=window.height else {continue}
                }
                matches.append(EquationField(at:at,box:window,centered:centered,pending:op=="-"))
            }
            let mid=Box(prior.l,center.t,prior.r,center.b)
            let complete=matches.filter{!$0.pending}
            if !complete.isEmpty {matches=complete}
            guard matches.count==1,let sign=matches.first else {continue}
            let at=sign.at.offset(col:-1)
            let variable=sign.centered ? mid:box(at,in:g)
            guard role(at)==nil || role(at) == .math else {continue}
            let ink=g.inkBox(variable,below:185)
            let priorFree=anchors.contains{variable.rect.contains($0)}
            guard locked.contains(at) || ink != nil || priorFree || (sign.centered && !sign.pending) else {continue}
            if sign.centered {
                // Don't hide an unrelated symbol in the other half of
                // either physical square or reinterpret a crossing stroke.
                let bottom=upper.offset(row:1,col:-1)
                guard role(bottom)==nil,role(at)==nil,!locked.contains(bottom),
                      !locked.contains(upper.offset(row:1)),
                      [mid,center].allSatisfy({ region in
                          g.inkBox(Box(region.l,q.t,region.r,region.t),below:185)==nil &&
                          g.inkBox(Box(region.l,region.b,region.r,min(g.height,axis+q.height)),below:185)==nil
                      }) else {continue}
            }
            // A pause between bars must not lock the first as a minus.
            // Never send an existing sign back to the recognizer.
            if !locked.contains(sign.at) {result.append(sign)}
            let previous=at.offset(col:-1)
            let besideText = !sign.centered && contains(previous) && role(previous)==nil &&
                (locked.contains(previous) || g.inkBox(box(previous,in:g),below:185) != nil)
            if !besideText,role(at)==nil,!locked.contains(at),let ink,
               !touchesEdge(g,variable),abs(ink.cy-variable.cy)*3<variable.height {
                result.append(EquationField(at:at,box:variable,centered:sign.centered,pending:sign.pending))
            }
        }
        return result
    }
    func scan(_ g:Gray,fixed:Set<CellMark>,fields:[EquationField]=[])->(tiles:[Tile],skipped:Int) {
        guard cols>0,rows>0 else {return ([],1)}
        var occupied=Set(fixed.map(\.at).filter{role($0)==nil}), found=[Tile](), rejected=0
        let prior=Dictionary(grouping:fixed,by:{$0.at})
        var reserved=Set<CellAddress>()
        for field in fields {
            reserved.insert(field.at)
            if field.centered {reserved.insert(field.at.offset(row:1))}
            if field.pairedAbove {reserved.insert(field.at.offset(row:-1))}
            if let ink=g.inkBox(field.box,below:185) {
                // A half-written equality remains visible as original ink.
                // It is omitted from text, so warn before a partial copy.
                if field.pending {rejected+=1;continue}
                found.append(Tile(at:field.at,box:field.box,ink:ink,fixed:[]))
            }
        }
        if outsideInk(g) {rejected+=1}
        for at in addresses {
            if reserved.contains(at) {continue}
            let region=box(at,in:g)
            // A faint nuclear index has the same threshold at its border
            // as inside the cell. Never read part of a crossing stroke.
            let cutoff:UInt8 = role(at) == .numbers ? 235:185
            guard let ink=g.inkBox(region,below:cutoff) else {continue}
            let locked=Set((prior[at] ?? []).map(\.slot))
            guard !locked.contains(.whole), !touchesEdge(g,region,below:cutoff),
                  max(ink.width,ink.height)>=max(4,region.width/12) else {rejected+=1;continue}
            found.append(Tile(at:at,box:region,ink:ink,fixed:locked))
            if role(at)==nil {occupied.insert(at)}
        }
        // An edit in a partially occupied cell belongs to that existing cell.
        let legal=found.filter{reserved.contains($0.at) || role($0.at) != nil || !$0.fixed.isEmpty || !Self.diagonal($0.at,in:occupied)}
        return (legal,rejected+found.count-legal.count)
    }
    /// When a base is already printed, the input image contains only new
    /// strokes. Do not cut a later limit at the old base/script boundary.
    /// Classify each whole mark by its centre. A stroke through both lanes
    /// cannot turn into two scripts, and an occupied slot stays immutable.
    private func laterScripts(_ tile:Tile,on page:Gray,integral:Bool)->[Sample] {
        let q=tile.box,p=tile.ink
        guard !tile.fixed.isSuperset(of:[.upper,.lower]) else {return []}
        let left=q.l+q.width*(integral ? 24:32)/100
        let middle=q.cy
        guard p.r>left, page.inkBox(Box(left,middle-1,q.r,middle+1),below:185)==nil else {return []}
        var result=[Sample]()
        func lane(_ slot:CellSlot,_ top:Int,_ bottom:Int) {
            guard !tile.fixed.contains(slot),
                  let part=page.inkBox(Box(q.l,top,q.r,bottom),below:185),
                  part.l>=left, (part.cx-q.l)*100>=q.width*(integral ? 46:55),
                  part.height*100<=q.height*48, max(part.width,part.height)>=max(3,q.width/16)
            else {return}
            result.append(Sample(slot:slot,box:part))
        }
        lane(.upper,q.t,middle)
        lane(.lower,middle,q.b)
        return result
    }
    /// The user selected a layout for this cell. Split by that layout even
    /// when an index was written first. Never split an uninterrupted stroke
    /// through a border into two separate, potentially locked, characters.
    private func guided(_ tile:Tile,on page:Gray,role:FormulaRole)->[Sample] {
        let q=tile.box
        let cutoff:UInt8 = role == .numbers ? 235:185
        var samples=[Sample]()
        func add(_ slot:CellSlot,_ region:Box){
            guard !tile.fixed.contains(slot),let p=page.inkBox(region,below:cutoff),
                  max(p.width,p.height)>=max(3,q.width/(slot.isScript ? 16:12)) else {return}
            samples.append(Sample(slot:slot,box:p))
        }
        func indices(_ left:Int){
            let half=q.cy
            guard page.inkBox(Box(left,half-1,q.r,half+1),below:cutoff)==nil else {return}
            add(.upper,Box(left,q.t,q.r,half))
            add(.lower,Box(left,half,q.r,q.b))
        }
        if role == .numbers || role.splitHalves {indices(q.l)}
        else if role == .condition {
            guard page.inkBox(Box(q.l,q.cy-1,q.r,q.cy+1),below:cutoff)==nil else {return []}
            add(.upper,Box(q.l,q.t,q.r,q.cy))
            add(.base,Box(q.l,q.cy,q.r,q.b))
        } else if role == .limit {
            // The printed lim and arrow are guides only. Two handwritten
            // operands occupy the lower lane, ordered variable then target.
            let y=q.t+q.height*37/100
            guard tile.ink.t>=y,page.inkBox(Box(q.cx-1,y,q.cx+1,q.b),below:cutoff)==nil else {return []}
            add(.base,Box(q.l,y,q.cx,q.b))
            add(.lower,Box(q.cx,y,q.r,q.b))
        } else if role == .summation {
            let top=q.t+q.height*3/10,bottom=q.t+q.height*7/10
            guard page.inkBox(Box(q.l,top-1,q.r,top+1),below:cutoff)==nil,
                  page.inkBox(Box(q.l,bottom-1,q.r,bottom+1),below:cutoff)==nil else {return []}
            add(.base,Box(q.l,top,q.r,bottom))
            add(.upper,Box(q.l,q.t,q.r,top))
            add(.lower,Box(q.l,bottom,q.r,q.b))
        }
        else if role.scripts {
            if tile.fixed.contains(.base) {
                return laterScripts(tile,on:page,integral:role == .integral)
            }
            let center=q.l+q.width*62/100
            let tolerance=max(1,q.width/16)
            let cuts=(0...tolerance).flatMap{[center+$0,center-$0]}
            if let split=cuts.first(where:{page.inkBox(Box($0,q.t,$0+1,q.b),below:185)==nil}) {
                add(.base,Box(q.l,q.t,split,q.b))
                indices(split)
            } else if role == .math,tile.fixed.isEmpty,
                      abs(tile.ink.cy-q.cy)*5<=q.height,abs(tile.ink.cx-q.cx)*6<=q.width,
                      GridReader.parallelBars(page,tile.ink) {
                // Both bars of a centered equality can cross the script guide.
                add(.base,q)
            } else if role == .integral && tile.ink.height*100>=q.height*60 &&
                        tile.ink.cx<q.l+q.width*62/100 && tile.ink.width*100<=q.width*65 {
                // A wide hook may run under a future bound. This is the
                // dedicated sign field, not a generic guess based on shape.
                add(.base,q)
            } else if tile.ink.cx<q.l+q.width/2 && tile.ink.r<=q.l+q.width*74/100 {
                // A slightly wide main symbol may graze an empty script box.
                add(.base,q)
            }
        } else {add(.base,q)}
        return samples
    }
    /// Find a white gap between a main glyph and its small, high or low
    /// attachments. No decision relies on whether a character looks italic.
    func samples(_ tile:Tile,on page:Gray,mode:CellMode)->[Sample] {
        if let isolated=integralSamples[tile.at],role(tile.at) == .integral {return isolated}
        if let role=role(tile.at) {return guided(tile,on:page,role:role)}
        let q=tile.box,p=tile.ink,locked=tile.fixed
        func x(_ f:Double)->Int {q.l+Int((Double(q.width)*f).rounded())}
        func y(_ f:Double)->Int {q.t+Int((Double(q.height)*f).rounded())}
        let whole=[Sample(slot:.whole,box:p)]
        if locked.contains(.base) {return laterScripts(tile,on:page,integral:false)}
        let replacingBase=locked.contains(where:{$0.isScript})
        if locked.isEmpty && (mode == .chinese || mode == .english) {return whole}
        // A surviving script reserves the right edge, even after changing
        // languages. Do not let a full-cell character cover a locked index.
        if replacingBase {
            // An index may be written first and the other index second.
            // Respect the surviving lock even if the language has changed.
            if p.l>=x(0.54) {return laterScripts(tile,on:page,integral:false)}
            if p.r<=x(0.65) {return [Sample(slot:.base,box:p)]}
        }
        if p.r<x(0.64) || p.l>x(0.54) {return whole}
        let cuts=Array(x(0.47)...x(0.77)).filter{n in
            page.inkBox(Box(n,q.t,n+1,q.b),below:185)==nil
        }.sorted{abs($0-x(0.65)) < abs($1-x(0.65))}
        for mid in cuts {
            var samples=[Sample]()
            guard let lhs=page.inkBox(Box(q.l,q.t,mid,q.b),below:185),
                  lhs.height>=q.height*24/100,lhs.cy>y(0.26),lhs.cy<y(0.74) else {continue}
            samples.append(Sample(slot:.base,box:lhs))
            let top=page.inkBox(Box(mid,q.t,q.r,y(0.50)),below:185)
            let bottom=page.inkBox(Box(mid,y(0.50),q.r,q.b),below:185)
            if let top {
                guard top.b<=y(0.47),top.cy<=y(0.335),top.cx>=x(0.65),top.height<=q.height*42/100 else {continue}
                if !locked.contains(.upper) {samples.append(Sample(slot:.upper,box:top))}
            }
            if let bottom {
                guard bottom.t>=y(0.53),bottom.cy>=y(0.665),bottom.cx>=x(0.65),bottom.height<=q.height*42/100 else {continue}
                if !locked.contains(.lower) {samples.append(Sample(slot:.lower,box:bottom))}
            }
            if samples.contains(where:{$0.slot.isScript}) {return samples}
        }
        return replacingBase ? []:whole
    }
}

extension InkPage {
    static func gridded(_ values:[Fragment],skipped:Int,truncated:Bool=false)->Self {
        let groups=Dictionary(grouping:values){ v -> CellAddress in
            if let a=v.cell?.at {return .init(row:a.row,col:0,pitch:a.pitch)}
            return .init(row:Int(v.frame.midY*10_000),col:-1)
        }
        // Two pitches may have exactly the same row and column numbers.
        // They are different lines, ordered by their actual paper positions.
        let mixed=Set(groups.keys.map(\.pitch)).count>1
        let bounds=mixed ? groups.mapValues{row in row.reduce(CGRect.null){$0.union($1.frame)}}:[:]
        let keys=groups.keys.sorted{ a,b in
            if mixed {
                let left=bounds[a] ?? .zero,right=bounds[b] ?? .zero
                if left.midY != right.midY {return left.midY<right.midY}
                if left.minX != right.minX {return left.minX<right.minX}
                if a.pitch != b.pitch {return (a.pitch ?? 0)<(b.pitch ?? 0)}
            }
            return a.row<b.row
        }
        let rows=keys.map{ k in
            (groups[k] ?? []).sorted{ a,b in
                if let u=a.cell,let v=b.cell {
                    if u.at.col != v.at.col {return u.at.col<v.at.col}
                    return u.order<v.order
                }
                return a.frame.minX<b.frame.minX
            }
        }
        return Self(rows:rows,truncated:truncated,outsideGrid:skipped)
    }
    static func transcription(_ row:[Fragment])->String {
        var line="",formula="",prev:Fragment?
        var groups=StructuredNotation.groups(row).makeIterator()
        var pending=groups.next(),next=0
        func append(_ part:String,spaced:Bool) {
            if !line.isEmpty && spaced {line+=" "}
            line+=part
        }
        func finishFormula(){
            if !formula.isEmpty {append("$"+formula+"$",spaced:true);formula=""}
        }
        for (i,v) in row.enumerated() where i>=next && v.kind != .ink {
            let group=pending?.items.first?.id==v.id ? pending:nil
            if let group {
                next=i+group.items.count
                pending=groups.next()
            }
            let last=prev?.cell,here=v.cell
            let together:Bool
            if let last,let here {together=here.at.pitch==last.at.pitch && here.at.row==last.at.row && here.at.col<=last.at.col+1}
            else {together=false}
            let upright=here==nil && v.columnID != nil && v.columnWord != nil
            if v.kind == .formula,here != nil || upright {
                let sameColumn=upright && prev?.columnID==v.columnID && prev?.columnWord==v.columnWord
                if !together && !sameColumn {finishFormula()}
                // A lone numerator or limit target is an operand, not a
                // floating exponent. Keep it legible while awaiting its mate.
                let script=v.role?.structure==nil || (v.role == .summation && last?.at==here?.at)
                if let here,group==nil && here.slot.isScript && script {
                    if prev?.cell?.at != here.at {formula+="{}"}
                    formula+=(here.slot == .lower ? "_{":"^{")+v.latex+"}"
                } else {
                    let token=group?.latex ?? v.latex
                    if formula.hasRx(#"\\[A-Za-z]+$"#) && token.first?.isLetter==true {formula+=" "}
                    formula+=token
                }
            } else {
                finishFormula()
                let contiguous=prev?.kind == .text && v.kind == .text &&
                    (together || (v.columnWord != nil && v.columnWord==prev?.columnWord) ||
                     (prev?.text.hasHan==true && v.text.hasHan && here==nil))
                append(v.copied,spaced:!contiguous)
            }
            prev=group?.items.last ?? v
        }
        finishFormula()
        return line
    }
}

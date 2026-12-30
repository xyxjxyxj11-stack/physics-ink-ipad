import Foundation

/// The input is fresh ink only. Use paper coordinates for both readers so
/// neither the crop of a guide nor its position changes a free line's frame.
extension PageEngine {
    func parseMixed(_ fresh:Gray,grid:CellGrid,mode:CellMode,fixed:Set<CellMark>,assist:Bool) async throws -> InkPage {
        try Task.checkCancellation()
        var guides=[Box]()
        if grid.rows>0 && grid.cols>0 {
            for row in 0..<grid.rows {
                try Task.checkCancellation()
                for col in 0..<grid.cols {
                    let at=CellAddress(row:row,col:col)
                    guard grid.role(at) != nil else {continue}
                    let box=grid.box(at,in:fresh)
                    if box.area>0 {guides.append(box)}
                }
            }
        }
        guard !guides.isEmpty else {return try parse(fresh,assist:assist)}
        for field in grid.equationFields(fresh,fixed:fixed) {guides.append(field.box)}
        let masks=try MixedMasks(fresh,guides)
        let free=try readBesideGuides(masks.free,guides,assist:assist)
        try Task.checkCancellation()
        let local=masks.hasCells ? try parseCells(masks.cells,grid:grid,mode:mode,fixed:fixed,assist:assist) : InkPage(rows:[])
        try Task.checkCancellation()
        return .mixed(free.rows,cells:Array(local.rows.joined()),skipped:masks.rejected+(local.outsideGrid ?? 0),
                      truncated:free.truncated || local.truncated)
    }

    /// The free equation reader can legitimately bridge a single blank box
    /// ("32 [integral] 55" becomes "3255"). Split on a *white* column in
    /// that box before OCR, keeping every pixel in exactly one input.
    private func readBesideGuides(_ free:Gray,_ guides:[Box],assist:Bool)throws->InkPage {
        guard free.inkBox(below:235) != nil else {return InkPage(rows:[])}
        var regions=[free.bounds]
        for b in guides {
            try Task.checkCancellation()
            let x=b.cx
            guard let i=regions.firstIndex(where:{$0.l<x && x<$0.r && $0.t<=b.cy && b.cy<$0.b}) else {continue}
            let r=regions[i],t=max(b.t,r.t),u=min(b.b,r.b)
            guard let a=free.inkBox(Box(max(r.l,b.l-2*b.width),t,b.l,u)),
                  let z=free.inkBox(Box(b.r,t,min(r.r,b.r+2*b.width),u)),
                  z.l-a.r<=3*b.height else {continue}
            var top=r.t,bottom=r.b
            if free.inkBox(Box(x,top,x+1,bottom),below:235) != nil {
                // A title or another line can cross the same x elsewhere.
                // Isolate the current row only when both cuts are ink-free.
                top=t
                bottom=u
                while top>r.t,free.inkBox(Box(r.l,top-1,r.r,top),below:235) != nil {top-=1}
                while bottom<r.b,free.inkBox(Box(r.l,bottom,r.r,bottom+1),below:235) != nil {bottom+=1}
                guard free.inkBox(Box(x,top,x+1,bottom),below:235)==nil else {continue}
            }
            regions.remove(at:i)
            if top>r.t {regions.append(Box(r.l,r.t,r.r,top))}
            if bottom<r.b {regions.append(Box(r.l,bottom,r.r,r.b))}
            regions.append(Box(r.l,top,x,bottom))
            regions.append(Box(x,top,r.r,bottom))
        }
        guard regions.count>1 else {return try parse(free,assist:assist)}

        var lines=[[Fragment]](),count=0,truncated=false
        for r in regions.sorted(by:{$0.t != $1.t ? $0.t<$1.t:$0.l<$1.l}) {
            try Task.checkCancellation()
            guard free.inkBox(r,below:235) != nil else {continue}
            if count>=84 || lines.count>=36 {truncated=true;break}
            let piece=try parse(free.crop(r),assist:assist)
            truncated=truncated || piece.truncated
            let w=CGFloat(free.width),h=CGFloat(free.height)
            let transform=CGAffineTransform(a:CGFloat(r.width)/w,b:0,c:0,d:CGFloat(r.height)/h,
                                            tx:CGFloat(r.l)/w,ty:CGFloat(r.t)/h)
            for local in piece.rows {
                guard count<84,lines.count<36 else {truncated=true;break}
                let row=local.map{f in
                    var result=f
                    result.frame=f.frame.applying(transform)
                    result.inkFrame=f.inkFrame?.applying(transform)
                    return result
                }
                count+=row.count
                let span=row.reduce(CGRect.null){$0.union($1.frame)}
                if !row.contains(where:{$0.vertical==true}),let i=lines.firstIndex(where:{ other in
                    guard !other.contains(where:{$0.vertical==true}) else {return false}
                    let p=other.reduce(CGRect.null){$0.union($1.frame)}
                    return (p.maxX<=span.minX || span.maxX<=p.minX) &&
                        min(p.maxY,span.maxY)-max(p.minY,span.minY)>0.55*min(p.height,span.height)
                }) {
                    lines[i]=(lines[i]+row).sorted{$0.frame.minX<$1.frame.minX}
                } else {lines.append(row)}
            }
        }
        lines.sort{($0.first?.frame.minY ?? 0)<($1.first?.frame.minY ?? 0)}
        return InkPage(rows:lines,truncated:truncated)
    }
}

private struct MixedMasks {
    var free:Gray
    var cells:Gray
    var hasCells=false
    var rejected=0

    init(_ page:Gray,_ guides:[Box]) throws {
        let w=page.width,h=page.height
        free=page
        cells=Gray(w,h)
        var ends=[Int]()
        for b in guides {
            try Task.checkCancellation()
            // Check against the intact bitmap. Masking first would turn a
            // single crossing stroke into two plausible, unrelated symbols.
            let prior=ends.count
            func edge(_ x:Int,_ y:Int) {
                guard page.pixels[y*w+x]<235 else {return}
                for j in max(0,y-1)...min(h-1,y+1) {
                    for i in max(0,x-1)...min(w-1,x+1) where i<b.l || i>=b.r || j<b.t || j>=b.b {
                        if page.pixels[j*w+i]<235 {ends.append(j*w+i)}
                    }
                }
            }
            for x in b.l..<b.r {edge(x,b.t);edge(x,b.b-1)}
            for y in b.t..<b.b {edge(b.l,y);edge(b.r-1,y)}
            let crossed=ends.count != prior
            if crossed {rejected+=1}
            for y in b.t..<b.b {
                for i in y*w+b.l..<y*w+b.r where page.pixels[i] != 255 {
                    free.pixels[i]=255
                    if !crossed {
                        cells.pixels[i]=page.pixels[i]
                        if page.pixels[i]<235 {hasCells=true}
                    }
                }
            }
        }
        // Keep the whole crossing component handwritten on the original
        // canvas. An independent word separated by white space is untouched.
        var work=0
        while let i=ends.popLast() {
            guard free.pixels[i]<235 else {continue}
            let x=i%w,y=i/w
            var l=x,r=x+1
            while l>0,free.pixels[y*w+l-1]<235 {l-=1}
            while r<w,free.pixels[y*w+r]<235 {r+=1}
            for k in l..<r {free.pixels[y*w+k]=255}
            work+=r-l
            if work>=1024 {try Task.checkCancellation();work=0}
            // Queue one seed per adjacent scanline run, keeping a thick
            // pen stroke or a filled area from growing a per-pixel stack.
            for j in [y-1,y+1] where j>=0 && j<h {
                var inside=false
                for k in max(0,l-1)...min(w-1,r) {
                    let dark=free.pixels[j*w+k]<235
                    if dark && !inside {ends.append(j*w+k)}
                    inside=dark
                }
            }
        }
    }
}

extension InkPage {
    /// Preserve the segmentation of free text, especially a vertical column
    /// which may already have been split into glyphs by the locking pass.
    static func mixed(_ rawRows:[[Fragment]],cells:[Fragment],skipped:Int,truncated:Bool)->InkPage {
        var byMark=[CellMark:Fragment]()
        for field in rawRows.joined() {if let key=field.cell {byMark[key]=field}}
        for field in cells {if let key=field.cell {byMark[key]=field}}
        let free=rawRows.map{$0.filter{$0.cell==nil}}.filter{!$0.isEmpty}
        guard !byMark.isEmpty else {return InkPage(rows:free,truncated:truncated,outsideGrid:skipped)}
        let grid=gridded(Array(byMark.values),skipped:skipped,truncated:truncated)
        guard !free.isEmpty else {return grid}

        var lines=grid.rows.map(MixedLine.init)
        let guided=lines.indices
        for row in free {
            let bounds=row.reduce(CGRect.null){$0.union($1.frame)}
            let vertical=row.contains{$0.vertical==true} || (row.count>1 &&
                row.allSatisfy{$0.frame.minX<=bounds.midX && $0.frame.maxX>=bounds.midX})
            let candidates=guided.filter{!vertical && lines[$0].accepts(bounds)}
            if let index=candidates.min(by:{abs(lines[$0].y-bounds.midY)<abs(lines[$1].y-bounds.midY)}) {
                lines[index].insert(row)
            } else {
                lines.append(MixedLine(row))
            }
        }
        lines.sort { a,b in
            if a.top != b.top {return a.top<b.top}
            return a.left<b.left
        }
        return InkPage(rows:lines.map{$0.items},truncated:truncated,outsideGrid:skipped)
    }
}

private struct MixedLine {
    var items:[Fragment]
    let y:CGFloat,height:CGFloat
    var top:CGFloat,left:CGFloat

    init(_ row:[Fragment]) {
        items=row
        let box=row.reduce(CGRect.null){$0.union($1.frame)}
        top=box.minY
        left=box.minX
        // A newly added index may be the only fresh part of a formula.
        // Recover its parent baseline from the same unit used for drawing.
        if let first=row.first,let mark=first.cell,let role=first.role {
            let unit=role.unit(mark.slot)
            height=first.frame.height/unit.height
            y=first.frame.midY+(0.5-unit.midY)*height
        } else {
            height=box.height
            y=box.midY
        }
    }
    func accepts(_ box:CGRect)->Bool {
        guard box.height<=height*1.6,abs(box.midY-y)<height*0.32 else {return false}
        // Two distinct stacked lines must never share the same row simply
        // because a large formula happens to be beside both of them.
        let other=items.filter{$0.cell==nil}
        if !other.isEmpty {
            let span=other.reduce(CGRect.null){$0.union($1.frame)}
            guard min(span.maxY,box.maxY)-max(span.minY,box.minY)>0.35*min(span.height,box.height) else {return false}
        }
        return !other.contains{$0.frame.maxX>box.minX && $0.frame.minX<box.maxX}
    }
    mutating func insert(_ row:[Fragment]) {
        // Insert the line around whole grid cells, keeping base/lower/upper
        // in transcription order even if their ink or frames overlap.
        for f in row {
            top=min(top,f.frame.minY)
            left=min(left,f.frame.minX)
            var i=items.firstIndex{$0.frame.minX>f.frame.minX} ?? items.count
            if i>0,i<items.count,let at=items[i].cell?.at {
                while i<items.count && items[i-1].cell?.at==at && items[i].cell?.at==at {i+=1}
            }
            items.insert(f,at:i)
        }
    }
}

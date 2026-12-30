import Foundation

/// In bilingual prose, a two-stroke 二 can send an entire run through
/// the equation reader. Check the original tiles together, in their
/// reading order, before accepting that interpretation. Never create
/// a fragment, move ink or revisit a locked mark.
enum GridHan {
    private typealias Tile=CellGrid.Tile

    /// A typeset equals sign or a pair of similar bars is insufficient.
    /// Require a full-sized numeral with a visibly longer lower stroke.
    private static func numeralTwo(_ page:Gray,_ tile:Tile)->Bool {
        let b=tile.ink,q=tile.box
        guard b.width*2>=q.width,b.height*3>=q.height,
              let top=page.inkBox(Box(b.l,b.t,b.r,b.cy),below:185),
              let bottom=page.inkBox(Box(b.l,b.cy,b.r,b.b),below:185)
        else {return false}
        return bottom.width*9>=top.width*10 && bottom.width*2>=q.width &&
               top.b<bottom.t && abs(top.cx-bottom.cx)*4<b.width
    }

    static func resolve(_ items:inout [Fragment],on page:Gray,tiles:[CellGrid.Tile],
                        grid:CellGrid,locked:Set<CellMark>,reader:LineReader) throws {
        guard items.count>=2 else {return}
        // An ambiguous Chinese glyph can have been formatted as a digit,
        // or a cursive horizontal stroke as a letter. Recheck at most one
        // such character, surrounded only by independently read Han.
        let latin=Set(items.indices.filter{i in
            let f=items[i],ink=f.originalFrame
            return f.kind == .text && f.text.count==1 && f.text.first?.isASCII==true &&
                (f.text.first?.isNumber==true || ink.width*grid.size.width>=3*ink.height*grid.size.height)
        })
        guard items.contains(where:{$0.kind == .ink || ["-","+","="].contains($0.latex)}) ||
              (!latin.isEmpty && items.contains(where:{$0.text.hasHan})) else {return}
        let occupied=Set(items.compactMap{$0.cell?.at}).union(locked.map(\.at))
        var map=[CellAddress:Tile](),ids=[CellAddress:Int]()
        for t in tiles where t.fixed.isEmpty {map[t.at]=t}
        for (i,f) in items.enumerated() {
            guard let m=f.cell,let t=map[m.at],f.role==nil,!m.slot.isScript,
                  f.note != "待补笔",t.ink.width*3>=t.box.width,
                  f.kind != .text || f.text.hasHan || latin.contains(i),
                  f.kind != .formula || ["-","+","="].contains(f.latex)
            else {continue}
            ids[m.at]=i
        }
        for (dr,dc) in [(0,1),(1,0)] {
            func move(_ a:CellAddress,_ n:Int)->CellAddress {a.offset(row:dr*n,col:dc*n)}
            for start in ids.keys where !occupied.contains(move(start,-1)) {
                var at=start,run=[Tile](),indexes=[Int]()
                while let index=ids[at],let tile=map[at] {
                    indexes.append(index);run.append(tile)
                    at=move(at,1)
                }
                guard (2...12).contains(run.count),!occupied.contains(at),
                      indexes.contains(where:{items[$0].kind != .text || latin.contains($0)}),
                      !run.contains(where:{t in
                          occupied.contains(t.at.offset(row:dc,col:dr)) ||
                          occupied.contains(t.at.offset(row:-dc,col:-dr))
                      }) else {continue}
                let ambiguous=indexes.filter(latin.contains)
                if !ambiguous.isEmpty {
                    guard ambiguous.count==1,
                          indexes.allSatisfy({items[$0].text.hasHan || latin.contains($0)}) else {continue}
                }
                let other=ambiguous.first.flatMap{items[$0].cell?.at}
                try Task.checkCancellation()
                guard run.allSatisfy({ grid.samples($0,on:page,mode:.auto).map(\.slot)==[.whole] }),
                      let chars=try verified(run,on:page,reader:reader,ambiguous:other),
                      zip(indexes,chars).allSatisfy({i,ch in items[i].kind != .text || latin.contains(i) || items[i].text==ch})
                else {continue}
                for (i,ch) in zip(indexes,chars) where items[i].kind != .text || latin.contains(i) {
                    guard let mark=items[i].cell else {continue}
                    items[i].kind = .text
                    items[i].text=ch
                    items[i].latex=""
                    items[i].note="结合相邻汉字，核对"+ch
                    items[i].cell=CellMark(at:mark.at,slot:.whole)
                    items[i].frame=grid.frame(mark.at,slot:.whole)
                }
            }
        }
    }

    private static func verified(_ run:[Tile],on page:Gray,reader:LineReader,ambiguous:CellAddress?) throws -> [String]? {
        var expected=[String](),strong=false
        for t in run {
            let b=t.ink,q=t.box
            let op=GridReader.operatorSign(page,b)
            if op=="=" && !numeralTwo(page,t) {return nil}
            let r=try reader.read(page.crop(b,margin:max(3,b.height/9)))
            // Cropping a long horizontal stroke down to its ink box
            // distorts its aspect ratio. Require both a complete tile and
            // the full line to support 一 before overruling a Latin guess.
            if (op==nil || op=="-"),b.width>=3*b.height,b.width*2>=q.width,
               b.height*5<=q.height,(b.cy-q.t)*100>=48*q.height,(b.cy-q.t)*100<=57*q.height,
               r.score<0.90,r.value.first?.isLetter==true,!r.value.hasHan {
                let full=try reader.read(page.crop(q))
                guard full.value=="一",full.score>=0.95 else {return nil}
                expected.append("一")
                continue
            }
            // A compact handwritten body may be narrower than half a
            // cell. Use its own proportions and exclude narrow stems.
            if t.at==ambiguous {
                guard run.count>=3,r.score>=0.92,op==nil,b.height*2>=q.height,
                      b.width*3>=b.height*2 else {return nil}
            }
            switch op {
            case "-":
                guard ["_","-","一","—"].contains(r.value),b.width*2>=q.width,
                      b.height*7<=q.height,(b.cy-q.t)*100>=48*q.height else {return nil}
                expected.append("一")
            case "+":
                guard r.value=="十",r.score>=0.75,b.width*2>=q.width,b.height*2>=q.height else {return nil}
                expected.append("十")
            case "=":
                guard r.value=="二",r.score>=0.80 else {return nil}
                strong=true
                expected.append("二")
            default:
                guard r.value.count==1,r.value.hasHan,r.score>=0.35,b.height*3>=q.height else {return nil}
                if r.score>=0.80 {strong=true}
                expected.append(r.value)
            }
        }
        guard strong else {return nil}
        let step=run.map{max($0.box.width,$0.box.height)}.max()!
        guard step<=384 else {return nil}
        var strip=Gray(step*run.count,step)
        for (i,t) in run.enumerated() {
            let q=t.box
            strip.replace(Box(i*step,0,i*step+q.width,q.height),from:page,x:q.l,y:q.t)
        }
        let line=try reader.read(strip)
        guard line.lowest>=0.75,line.score>=0.90,line.value==expected.joined() else {return nil}
        return expected
    }
}

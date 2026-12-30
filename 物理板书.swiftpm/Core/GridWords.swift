import Foundation

/// Read contiguous letters as a word, then put each character back at its original
/// address. Joining the crops is only an OCR aid. It never moves or extends a run.
enum GridWords {
    private typealias Tile = CellGrid.Tile

    /// A relation occupies its contiguous run. A space, a template or a
    /// confirmed Han boundary lets another word use the same row, even if
    /// just one letter of a vertical word aligns with an equals sign.
    static func relationCells(_ page:Gray,tiles:[CellGrid.Tile])->Set<CellAddress> {
        let signs=tiles.filter{GridReader.operatorSign(page,$0.ink)=="="}
        guard !signs.isEmpty else {return []}
        let occupied=Set(tiles.map(\.at))
        var related=Set<CellAddress>()
        for sign in signs where related.insert(sign.at).inserted {
            for direction in [-1,1] {
                var at=sign.at.offset(col:direction)
                // Allow a space either side of the sign itself. Once the
                // adjacent operand ends, another gap starts a separate run.
                if !occupied.contains(at) {at=at.offset(col:direction)}
                while occupied.contains(at) {
                    related.insert(at)
                    at=at.offset(col:direction)
                }
            }
        }
        return related
    }

    static func hints(_ page:Gray, tiles:[CellGrid.Tile], reader:LineReader,
                      mode:CellMode,related:Set<CellAddress>?=nil,prose:Bool=false,grid:CellGrid?=nil,
                      allowPunctuation:Bool=true) throws -> [CellAddress:String] {
        // Short runs are ambiguous with physics terms and products (sin, mgh).
        // Leave them to the single-cell path, including unfinished words.
        guard mode == .auto || mode == .english,tiles.count>=4 else {return [:]}
        let occupied=Dictionary(uniqueKeysWithValues:tiles.map{($0.at,$0)})
        // Equations in adjacent rows can accidentally spell a vertical word.
        // Use the same relation context as the main grid reader.
        let relations:Set<CellAddress> = mode == .auto ? (related ?? relationCells(page,tiles:tiles)):[]
        let grid=grid ?? CellGrid(size:CGSize(width:page.width,height:page.height),
                                  step:CGFloat(tiles[0].box.width))
        var result=[CellAddress:String](),conflicts=Set<CellAddress>()
        for (dr,dc) in [(0,1),(1,0)] {
            func next(_ a:CellAddress,_ delta:Int)->CellAddress {
                a.offset(row:dr*delta,col:dc*delta)
            }
            for tile in tiles where occupied[next(tile.at,-1)]==nil {
                var run=[Tile](),at=tile.at
                while let t=occupied[at] {
                    run.append(t)
                    at=next(at,1)
                }
                guard (4...24).contains(run.count) else {continue}
                try Task.checkCancellation()
                // Writing near the upper or lower guide is common. Measure
                // displacement from this run's neighbours, not the middle of
                // every square. The shift must be coherent, stay within the
                // same cells and still pass the script and operator vetoes.
                let offsets=run.map{$0.ink.cy-$0.box.cy}.sorted()
                let center=offsets[offsets.count/2]
                let height=run[0].box.height
                let shifted=abs(center)*10<=height*3 &&
                    offsets.allSatisfy { abs($0-center)*6<=height }
                // Small marks can qualify only inside a verified word.
                // Relations, script lanes and locks veto the entire run.
                let punctuation=prose && allowPunctuation ? GridEnglish(page,run:run):nil
                guard run.allSatisfy({ t in
                    !relations.contains(t.at) && t.fixed.isEmpty &&
                    (punctuation?.contains(t.at)==true || (t.ink.height*4>=t.box.height &&
                    abs(t.ink.cx-t.box.cx)*5<=t.box.width &&
                    (abs(t.ink.cy-t.box.cy)*5<=t.box.height ||
                     (shifted && abs(t.ink.cy-t.box.cy)*3<=t.box.height)) &&
                    GridReader.operatorSign(page,t.ink)==nil)) &&
                    grid.samples(t,on:page,mode:.auto).map(\.slot)==[.whole]
                }) else {continue}
                let afterSpace=occupied[next(tile.at,-2)] != nil
                var reading:[String]?
                if let punctuation {
                    reading=try punctuation.read(page,run:run,reader:reader) { part,inner in
                        try word(page,part,reader,mode,afterSpace:afterSpace || inner,prose:prose)
                    }
                    if reading==nil {continue}
                } else {reading=try word(page,run,reader,mode,afterSpace:afterSpace,prose:prose)}
                // Punctuation belongs to its own cell. If joining it to
                // a word defeated the letter model, retry just the word.
                if reading==nil,run.count>=5,let end=run.last?.ink {
                    let tail=try reader.read(page.crop(end,margin:max(3,end.height/9)))
                    if tail.score>=0.9,tail.value.count==1,"!?.,:;".contains(tail.value),
                       let chars=try word(page,Array(run.dropLast()),reader,mode,afterSpace:afterSpace,prose:prose) {
                        reading=chars+[tail.value]
                    }
                }
                guard let chars=reading else {continue}
                for (t,letter) in zip(run,chars) {
                    if let prior=result[t.at],prior != letter {conflicts.insert(t.at)}
                    result[t.at]=letter
                }
            }
        }
        for a in conflicts {result[a]=nil}
        return result
    }

    /// When a complete run isn't a Latin word, a confidently read Han cell
    /// can end one word and start another. These crops are identical to the
    /// single-cell reads below and share the reader's in-memory cache.
    static func bilingual(_ page:Gray,grid:CellGrid,tiles:[CellGrid.Tile],reader:LineReader,mode:CellMode,
                          related:Set<CellAddress>) throws -> (words:[CellAddress:String],han:Set<CellAddress>) {
        let prose=mode == .english || (mode == .auto && !grid.mixedScripts)
        let direct=try hints(page,tiles:tiles,reader:reader,mode:mode,related:related,prose:prose,grid:grid,
                             allowPunctuation:!grid.mixedScripts)
        guard mode == .auto,tiles.count>=4,tiles.count>4 || !related.isEmpty,
              direct.count<tiles.count else {return (direct,[])}
        var strong=Set<CellAddress>()
        for tile in tiles where tile.fixed.isEmpty && direct[tile.at]==nil {
            try Task.checkCancellation()
            let b=tile.ink
            guard b.height*3>=tile.box.height,b.width*3>=tile.box.width,
                  GridReader.operatorSign(page,b)==nil else {continue}
            let hit=try reader.read(page.crop(b,margin:max(3,b.height/9)))
            guard hit.score>0.70,hit.value.count==1,hit.value.hasHan,
                  !"一二十口工人入大于了米又丁八日中".contains(hit.value),
                  grid.samples(tile,on:page,mode:.auto).map(\.slot)==[.whole] else {continue}
            strong.insert(tile.at)
        }
        guard !strong.isEmpty else {return (direct,[])}
        // A lone variable that resembles a character must never escape an
        // equation. Only protect adjacent, independently recognized Han cells.
        let confirmed=strong.filter { a in
            !related.contains(a) || strong.contains(a.offset(col:-1)) || strong.contains(a.offset(col:1))
        }
        guard !confirmed.isEmpty,tiles.count-confirmed.count>=4 else {return (direct,confirmed)}
        let words=try hints(page,tiles:tiles.filter{!confirmed.contains($0.at)},reader:reader,mode:mode,prose:prose,grid:grid)
        return (words,confirmed)
    }

    // A tightly cropped comma may look like an I, a full stop like a
    // bullet. Require both the low baseline and a neighbouring full letter.
    static func lowMark(_ page:Gray,tile:CellGrid.Tile,near tiles:[CellGrid.Tile],
                        reader:LineReader)throws->String? {
        let b=tile.ink,q=tile.box
        guard b.height*5<=q.height,b.width*7<=q.width,(b.t-q.t)*5>=3*q.height,
              abs(b.cx-q.cx)*6<=q.width,
              tiles.contains(where:{$0.at.pitch==tile.at.pitch && abs($0.at.row-tile.at.row)+abs($0.at.col-tile.at.col)==1 &&
                  $0.fixed.isEmpty && $0.ink.height*3>=$0.box.height}) else {return nil}
        let ocr=try reader.read(page.crop(b,margin:max(3,b.height/9)))
        if ["●","•","."].contains(ocr.value),ocr.score>=0.45,
           b.height*4<=b.width*5,b.width*4<=b.height*5 {return "."}
        if ["I","l",","].contains(ocr.value),ocr.score>=0.9,b.height*2>=3*b.width,
           let top=page.inkBox(Box(b.l,b.t,b.r,b.cy),below:185),
           let bottom=page.inkBox(Box(b.l,b.cy,b.r,b.b),below:185),
           bottom.cx<top.cx {return ","}
        return nil
    }

    /// In bilingual mode a single letter, a short label and an acronym
    /// can all arrive one pen lift at a time. Reuse the original cell reads
    /// and decide on their layout before any of those cells are locked.
    static func resolveProse(_ items:inout [Fragment],readings:[CellAddress:Reading],
                             grid:CellGrid,locked:Set<CellMark>) {
        var candidates=[CellAddress:Int]()
        var math=Set(locked.filter{$0.slot != .whole && grid.role($0.at)==nil}.map(\.at))
        let occupied=Set(items.compactMap{$0.cell?.at}).union(locked.map(\.at))
        let han=grid.fixedHan.union(items.compactMap{$0.kind == .text && $0.text.hasHan ? $0.cell?.at:nil})
        func insideHanText(_ at:CellAddress)->Bool {
            guard !han.isEmpty else {return false}
            // A title in the previous row cannot turn the +/- in x+y or
            // x-y into a numeral. Include already locked neighbours.
            let horizontal=[at.offset(col:-1),at.offset(col:1)]
                .filter(occupied.contains)
            if !horizontal.isEmpty {return horizontal.allSatisfy(han.contains)}
            let vertical=[at.offset(row:-1),at.offset(row:1)]
                .filter(occupied.contains)
            return !vertical.isEmpty && vertical.allSatisfy(han.contains)
        }
        for (i,f) in items.enumerated() {
            guard let mark=f.cell,f.role==nil else {continue}
            let at=mark.at
            if f.kind == .formula || mark.slot.isScript {math.insert(at)}
            guard let ocr=readings[at] else {continue}
            // Leave the main writing area of a variable available for
            // subscripts or superscripts added on a later pen lift.
            let box=grid.rect(at),ink=f.originalFrame
            let x=(ink.midX-box.minX)/box.width
            // A full-height, wide capital can land a few points left of
            // centre. Require ink extending past the main variable area.
            let fullLetter=ink.width>=0.50*box.width && ink.height>=0.56*box.height &&
                ink.maxX>box.minX+0.64*box.width && f.latex.first?.isLetter==true
            guard x>=(fullLetter ? 0.34:0.41),x<=0.72 else {continue}
            // Resolve ambiguous number characters from neighbouring Chinese
            // text only. An explicit formula or relation never reaches here.
            if (f.latex=="+" || f.latex=="-"),insideHanText(at),ink.width>0.45*box.width,
               (f.latex=="+" && ocr.value=="十" && ink.height>0.42*box.height) ||
                (f.latex=="-" && ["_","-","一"].contains(ocr.value) && ink.height<0.14*box.height) {
                let high=(ink.midY-box.minY)/box.height
                if f.latex=="-",(0.33..<0.48).contains(high),ink.height<0.09*box.height {
                    // A high first stroke of 十 should still accept the
                    // vertical stroke after the recognition timer fires.
                    items[i].kind = .ink
                    items[i].text=""
                    items[i].note="待补笔"
                } else {
                    items[i].kind = .text
                    items[i].text=f.latex=="+" ? "十":"一"
                    items[i].note=f.latex=="+" ? "核对十或加号":"核对一或减号"
                }
                items[i].latex=""
                items[i].cell=CellMark(at:at,slot:.whole)
                items[i].frame=grid.frame(at,slot:.whole)
                math.remove(at)
            } else if (f.latex=="+" || f.latex=="-"),ocr.score>=0.95,ink.width>=0.55*box.width,
               !occupied.contains(at.offset(col:-1)),
               !occupied.contains(at.offset(col:1)) {
                // Avoid locking the first high stroke of 十 as a minus.
                // Kept ink remains available on the next pen lift.
                let high=(ink.midY-box.minY)/box.height
                if f.latex=="+",ocr.value=="十",ink.height>=0.55*box.height {
                    items[i].kind = .text
                    items[i].text="十"
                    items[i].note="核对十或加号"
                } else if f.latex=="-",["_","-","一"].contains(ocr.value),(0.33...0.54).contains(high),ink.height<=0.08*box.height {
                    items[i].kind = .ink
                    items[i].note="待补笔"
                } else {continue}
                items[i].latex=""
                items[i].cell=CellMark(at:at,slot:.whole)
                items[i].frame=grid.frame(at,slot:.whole)
            } else if f.kind == .formula,f.latex.count==1,let c=f.latex.first,c.isASCII,
               c.isLetter || c.isNumber || "!.,:;".contains(c) {
                candidates[at]=i
                math.remove(at)
            } else if f.kind == .ink,ocr.score>=0.78,
                      ocr.value.count==1,"?!.,:;‘’“”…".contains(ocr.value) {
                candidates[at]=i
            }
        }
        // Keep the operands of an operator or scripted base together,
        // even in a row without an equals sign. A gap or Han cell ends it.
        for first in candidates.keys {
            func move(_ n:Int)->CellAddress {first.offset(col:n)}
            guard candidates[move(-1)]==nil,!math.contains(move(-1)) else {continue}
            var run=[Int]()
            while let index=candidates[move(run.count)] {run.append(index)}
            guard !math.contains(move(run.count)),!mathWord(run.map{items[$0].value}.joined().lowercased(),prose:true) else {continue}
            for i in run {
                guard let at=items[i].cell?.at,let ocr=readings[at] else {continue}
                if items[i].kind == .ink {
                    items[i].text=ocr.value
                    items[i].note=ocr.score<0.85 ? "核对英文标点":""
                } else {items[i].text=items[i].latex}
                items[i].kind = .text
                items[i].latex=""
                items[i].cell=CellMark(at:at,slot:.whole)
                items[i].frame=grid.frame(at,slot:.whole)
            }
        }
    }

    private static func mathWord(_ lower:String,prose:Bool=false)->Bool {
        if ["sinh","cosh","tanh","arcsin","arccos","arctan","sqrt","frac","infty"].contains(lower) {return true}
        let words=["sin","cos","tan","log","exp","mgh","rms"]
        // Prefixes alone must not veto ordinary words such as "since".
        if prose {
            if words.contains(lower) {return true}
            // Protect short function arguments. A general prefix check
            // would also capture unrelated words such as "since" and "cost".
            guard (4...5).contains(lower.count),words.contains(String(lower.prefix(3))) else {return false}
            if lower=="cost" || lower=="cosy" {return false}
            return lower.dropFirst(3).allSatisfy{$0.isNumber || "xyzt".contains($0)}
        }
        return lower.count<=5 && words.contains(where:lower.hasPrefix)
    }

    // Compare a complete, straight run of newly read Han cells against
    // names in the local physics book. Every character must have direct
    // OCR support. No insertion, deletion, conversion of an entire script,
    // filling across missing cells or changes to previously locked notes.
    static func resolveHan(_ items:inout [Fragment],alternates:[CellAddress:String],titles:Set<String>) {
        guard !alternates.isEmpty,items.count>=4,!titles.isEmpty else {return}
        var map=[CellAddress:Int]()
        for (i,f) in items.enumerated() {
            guard f.kind == .text,f.role==nil,f.text.count==1,f.text.hasHan,
                  let m=f.cell,m.slot == .whole else {continue}
            guard map.updateValue(i,forKey:m.at)==nil else {return}
        }
        guard map.count>=4 else {return}
        for (dr,dc) in [(0,1),(1,0)] {
            for first in map.keys where map[first.offset(row:-dr,col:-dc)]==nil {
                var at=first,run=[CellAddress]()
                while map[at] != nil {run.append(at);at=at.offset(row:dr,col:dc)}
                guard (4...12).contains(run.count),run.contains(where:{alternates[$0] != nil}),
                      !run.contains(where:{map[$0.offset(row:dc,col:dr)] != nil || map[$0.offset(row:-dc,col:-dr)] != nil})
                else {continue}
                let ids=run.compactMap{map[$0]},original=ids.map{items[$0].text}
                let originalText=original.joined()
                var options=Set<String>()
                for title in titles where (run.count...run.count+3).contains(title.count) {
                    let term=String(title.suffix(run.count))
                    if term==originalText {options.removeAll();break}
                    let chars=term.map(String.init)
                    let differences=run.indices.filter{original[$0] != chars[$0]}
                    if differences.count<=2 && differences.allSatisfy({alternates[run[$0]]==chars[$0]}) {
                        options.insert(term)
                    }
                }
                guard options.count==1,let term=options.first else {continue}
                for (i,ch) in zip(ids,term) where items[i].text != String(ch) {
                    items[i].note="物理术语，核对 \(ch) 或 \(items[i].text)"
                    items[i].text=String(ch)
                }
            }
        }
    }

    private static func word(_ page:Gray,_ run:[Tile],_ reader:LineReader,
                             _ mode:CellMode,afterSpace:Bool,prose:Bool)throws->[String]? {
        let height=run.map{$0.ink.height}.max()!
        let pad=max(2,height/5)
        let width=run.reduce(pad){$0+$1.ink.width+pad}
        // The second pass can restore the tail of a descender that was
        // aligned with the baseline. Only the temporary OCR strip is moved.
        func read(_ tails:Set<Int>) throws -> Reading {
            let drop=tails.isEmpty ? 0:max(2,height/4)
            var line=Gray(width,height+2*pad+drop),x=pad
            for (i,t) in run.enumerated() {
                let b=t.ink,y=height+pad-b.height+(tails.contains(i) ? drop:0)
                for row in 0..<b.height {
                    let src=(b.t+row)*page.width+b.l,dst=(y+row)*width+x
                    line.pixels[dst..<(dst+b.width)]=page.pixels[src..<(src+b.width)]
                }
                x+=b.width+pad
            }
            return try reader.read(line)
        }
        var reading=try read([])
        var s=reading.value.tight
        if s.count==run.count,reading.score>=0.80,
           s.allSatisfy({$0.isASCII && ($0.isLetter || $0=="9")}),
           reading.lowest<0.72 || s.dropFirst().contains(where:{!$0.isLowercase}) {
            let chars=Array(s)
            let tails=Set(run.indices.filter { i in
                "gpqyj9".contains(chars[i].lowercased()) && run[i].ink.height*5>=height*4
            })
            if !tails.isEmpty && tails.count*2<run.count {
                let second=try read(tails)
                let candidate=second.value.tight
                // Verify every letter. A 9 is a possible g only if the
                // repeated reading actually recognizes the letter there.
                if candidate.count==s.count,second.lowest>=0.72,
                   candidate.dropFirst().allSatisfy({$0.isLowercase}),
                   candidate.lowercased()==s.lowercased().replacingOccurrences(of:"9",with:"g") {
                    reading=second
                    s=candidate
                }
            }
        }
        guard s.count==run.count,reading.score>=0.91,reading.lowest>=0.72,
              s.allSatisfy({$0.isASCII && $0.isLetter}) else {return nil}
        let lower=s.lowercased()
        if mode == .auto {
            let capitalWord=prose && s.count>=4 && s.allSatisfy({$0.isUppercase})
            guard capitalWord || s.dropFirst().allSatisfy({$0.isLowercase}),
                  lower.contains(where:{"aeiouy".contains($0)}) else {return nil}
        }
        // Protect common math function names and compact products in either mode.
        if mathWord(lower,prose:prose) {return nil}
        var chars=s.map{String($0)}
        let first=run[0].ink
        let widths=run.dropFirst().map{$0.ink.width}.sorted()
        let heights=run.dropFirst().map{$0.ink.height}.sorted()
        // The single-letter reader often says W even for a lowercase w. Only
        // reconsider case at the start of a line if the initial rises above the
        // other letters or is particularly wide after fitting into its square.
        let raised=first.height>heights[heights.count/2]
        let wide=first.width*5>=first.height*8
        if !afterSpace,(raised || wide),chars[0]==chars[0].lowercased(),
           first.width*5>=widths[widths.count/2]*7,first.width*5>=first.height*6 {
            let single=try reader.read(page.crop(first,margin:max(3,first.height/9)))
            if single.score>=0.95 && single.value==chars[0].uppercased() {chars[0]=single.value}
        }
        // In centred cells a capital P and a lowercase descender can
        // share the same height. Require strong evidence from that exact
        // cell and a matching high neighbour before restoring the case.
        if prose {
            for i in 1..<(run.count-1) where chars[i]=="p" {
                let tile=run[i],b=tile.ink
                guard b.height*10>=height*9,[run[i-1],run[i+1]].contains(where:{
                    $0.ink.height*10>=height*9 &&
                    abs(($0.ink.cy-$0.box.cy)-(b.cy-tile.box.cy))*10<=height
                }) else {continue}
                let single=try reader.read(page.crop(b,margin:max(3,b.height/9)))
                if single.score>=0.98 && single.value=="P" {chars[i]=single.value}
            }
        }
        // A capital inside a word can be flattened by the line reader.
        // A descender rises instead of dropping only when its own crop
        // supports the capital and it shares the next letter’s baseline.
        for i in 1..<(run.count-1) where "gpqy".contains(chars[i]) && "acemnorsuvwxz".contains(chars[i+1]) {
            let b=run[i].ink,next=run[i+1].ink
            guard b.height*5>=next.height*6,
                  abs((b.b-run[i].box.t)-(next.b-run[i+1].box.t))*10<=b.height else {continue}
            let single=try reader.read(page.crop(b,margin:max(3,b.height/9)))
            if single.score>=0.95 && single.value==chars[i].uppercased() {chars[i]=single.value}
        }
        return chars
    }
}

import Foundation

/// Read contiguous letters as a word, then put each character back at its original
/// address. Joining the crops is only an OCR aid. It never moves or extends a run.
enum GridWords {
    private typealias Tile = CellGrid.Tile

    static func hints(_ page:Gray, tiles:[CellGrid.Tile], reader:LineReader,
                      mode:CellMode) throws -> [CellAddress:String] {
        // Short runs are ambiguous with physics terms and products (sin, mgh).
        // Leave them to the single-cell path, including unfinished words.
        guard mode == .auto || mode == .english,tiles.count>=4 else {return [:]}
        let occupied=Dictionary(uniqueKeysWithValues:tiles.map{($0.at,$0)})
        // Equations in adjacent rows can accidentally spell a vertical word.
        // Use the same relation context as the main grid reader.
        let relations:Set<Int> = mode == .auto ?
            Set(tiles.filter{GridReader.operatorSign(page,$0.ink)=="="}.map{$0.at.row}):[]
        let grid=CellGrid(size:CGSize(width:page.width,height:page.height),
                          step:CGFloat(tiles[0].box.width))
        var result=[CellAddress:String](),conflicts=Set<CellAddress>()
        for (dr,dc) in [(0,1),(1,0)] {
            func next(_ a:CellAddress,_ delta:Int)->CellAddress {
                CellAddress(row:a.row+dr*delta,col:a.col+dc*delta)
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
                // An operator or an index vetoes the entire run. Do not break a
                // formula at '=' and then mistake one side for English.
                guard run.allSatisfy({ t in
                    !relations.contains(t.at.row) && t.fixed.isEmpty && t.ink.height*4>=t.box.height &&
                    abs(t.ink.cx-t.box.cx)*5<=t.box.width &&
                    (abs(t.ink.cy-t.box.cy)*5<=t.box.height ||
                     (shifted && abs(t.ink.cy-t.box.cy)*3<=t.box.height)) &&
                    GridReader.operatorSign(page,t.ink)==nil &&
                    grid.samples(t,on:page,mode:.auto).map(\.slot)==[.whole]
                }) else {continue}
                let afterSpace=occupied[next(tile.at,-2)] != nil
                guard let chars=try word(page,run,reader,mode,afterSpace:afterSpace) else {continue}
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
                          relations:Set<Int>) throws -> (words:[CellAddress:String],han:Set<CellAddress>) {
        let direct=try hints(page,tiles:tiles,reader:reader,mode:mode)
        guard mode == .auto,tiles.count>=4,tiles.count>4 || !relations.isEmpty,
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
            !relations.contains(a.row) ||
                strong.contains(.init(row:a.row,col:a.col-1)) ||
                strong.contains(.init(row:a.row,col:a.col+1))
        }
        guard !confirmed.isEmpty,tiles.count-confirmed.count>=4 else {return (direct,confirmed)}
        let words=try hints(page,tiles:tiles.filter{!confirmed.contains($0.at)},reader:reader,mode:mode)
        return (words,confirmed)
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
            func shift(_ a:CellAddress,_ dy:Int,_ dx:Int)->CellAddress {.init(row:a.row+dy,col:a.col+dx)}
            for first in map.keys where map[shift(first,-dr,-dc)]==nil {
                var at=first,run=[CellAddress]()
                while map[at] != nil {run.append(at);at=shift(at,dr,dc)}
                guard (4...12).contains(run.count),run.contains(where:{alternates[$0] != nil}),
                      !run.contains(where:{map[shift($0,dc,dr)] != nil || map[shift($0,-dc,-dr)] != nil})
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
                             _ mode:CellMode,afterSpace:Bool)throws->[String]? {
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
            guard s.dropFirst().allSatisfy({$0.isLowercase}),
                  lower.contains(where:{"aeiouy".contains($0)}) else {return nil}
        }
        // Protect common math function names and compact products in either mode.
        if ["sinh","cosh","tanh","arcsin","arccos","arctan","sqrt","frac","infty"].contains(lower) ||
            (s.count<=5 && ["sin","cos","tan","log","exp","mgh","rms"].contains(where:lower.hasPrefix)) {return nil}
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
        return chars
    }
}

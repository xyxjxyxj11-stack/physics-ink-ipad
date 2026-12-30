import Foundation

/// Recheck a low dot, an uncertain narrow oval or an angular four inside a short number.
/// A compact OCR crop is evidence only. Every other digit must already agree.
enum GridNumbers {
    private typealias Tile=CellGrid.Tile

    private static func strip(_ page:Gray,_ run:ArraySlice<Tile>)->Gray {
        let h=run.map(\.ink.height).max()!,pad=max(2,h/5)
        var line=Gray(run.reduce(pad){$0+$1.ink.width+pad},h+2*pad),x=pad
        for tile in run {
            let b=tile.ink
            line.replace(Box(x,h+pad-b.height,x+b.width,h+pad),from:page,x:b.l,y:b.t)
            x+=b.width+pad
        }
        return line
    }

    private static func dot(_ tile:Tile,between a:Box,and b:Box,on page:Gray)->Bool {
        let p=tile.ink,q=tile.box
        guard max(p.width,p.height)*6<=q.height,min(p.width,p.height)*4>=max(p.width,p.height)*3,
              abs(p.cx-q.cx)*5<=q.width,(p.cy-q.t)*20>=q.height*13,
              [a,b].allSatisfy({abs($0.b-p.b)*5<=$0.height && (p.cy-$0.cy)*4>=$0.height}),
              page.pixels[p.cy*page.width+p.cx]<185 else {return false}
        var dark=0
        for y in p.t..<p.b {
            for x in p.l..<p.r where page.pixels[y*page.width+x]<185 {dark+=1}
        }
        return dark*2>=p.area
    }

    // A closed four has a diagonal and a stem above the crossbar.
    // A plus sign has just one stroke there, even if its arms are tilted.
    private static func four(_ page:Gray,_ b:Box)->Bool {
        guard b.width*8<=b.height*7,b.width>=12 else {return false}
        var split=0
        for y in (b.t+b.height/4)..<(b.t+b.height/2) {
            guard let row=page.inkBox(Box(b.l,y,b.r,y+1),below:185),
                  row.width*3>=b.width,row.cx<b.cx+b.width/8 else {continue}
            var gap=0
            for x in row.l..<row.r {
                gap=page.pixels[y*page.width+x]>=185 ? gap+1:0
                if gap*8>=b.width {split+=1;break}
            }
        }
        return split*12>=b.height
    }

    static func resolve(_ items:inout [Fragment],on page:Gray,tiles:[CellGrid.Tile],grid:CellGrid,
                        locked:Set<CellMark>,reader:LineReader)throws {
        guard tiles.count>=3,items.count>=3 else {return}
        let marks=Dictionary(grouping:items.indices,by:{items[$0].cell?.at})
        let fixed=Set(locked.map(\.at))
        // Ordinary tiles arrive in row order. A gap ends the run without
        // joining neighbouring numbers, locked edits, scripts or templates.
        var start=0
        while start<tiles.count {
            var end=start+1
            while end<tiles.count,tiles[end].at==tiles[end-1].at.offset(col:1) {end+=1}
            defer {start=end}
            guard (3...16).contains(end-start) else {continue}
            let run=tiles[start..<end]
            let edges=[tiles[start].at.offset(col:-1),tiles[end-1].at.offset(col:1)]
            guard !edges.contains(where:{fixed.contains($0) || grid.role($0) != nil || marks[$0] != nil}) else {continue}
            var digits=0,expected="",changes=[(Int,String)](),point=false
            for j in run.indices {
                let tile=tiles[j],b=tile.ink,q=tile.box
                guard tile.fixed.isEmpty,!fixed.contains(tile.at),grid.role(tile.at)==nil,
                      let ids=marks[tile.at],ids.count==1,let i=ids.first,
                      items[i].role==nil,items[i].cell?.slot.isScript==false else {break}
                let f=items[i],s=f.value
                if b.height*3>=q.height,b.width*2<=b.height*3,abs(b.cy-q.cy)*4<=q.height,
                   f.kind == .formula,f.cell?.slot == .base {
                    if s.count==1,let c=s.first,c.isASCII && c.isNumber {
                        // A wide capital O may already have been misread as zero.
                        guard c != "0" || b.width*9<=b.height*10 else {break}
                        digits+=1;expected+=s
                    } else if s=="+",four(page,b) {
                        let single=try reader.read(page.crop(b,margin:max(3,b.height/9)))
                        guard single.value=="4",single.score>=0.98 else {break}
                        changes.append((i,"4"));expected+="4"
                    } else if s=="O",b.width*4<=b.height*3,!GreekSymbols.letterOval(page,b) {
                        let single=try reader.read(page.crop(b,margin:max(3,b.height/9)))
                        guard single.value=="O",single.score<0.80 else {break}
                        changes.append((i,"0"));expected+="0"
                    } else {break}
                } else if !point,j>start,j<end-1,
                          f.kind == .ink || s=="." || (f.kind == .formula && [#"\cdot"#,"-"].contains(s)),
                          dot(tile,between:tiles[j-1].ink,and:tiles[j+1].ink,on:page) {
                    point=true;expected+="."
                    if s != "." {changes.append((i,"."))}
                } else {break}
            }
            guard expected.count==run.count,!changes.isEmpty,digits>=2 || (point && digits>=1) else {continue}
            try Task.checkCancellation()
            let result=try reader.read(strip(page,run))
            guard result.value==expected,result.score>=0.96,result.lowest>=0.90 else {continue}
            for (i,value) in changes {
                if items[i].kind == .ink,let at=items[i].cell?.at {
                    items[i].kind = .formula
                    items[i].cell=CellMark(at:at,slot:.base)
                    items[i].frame=grid.frame(at,slot:.base)
                }
                items[i].latex=value
                switch value {
                case ".":items[i].note="核对小数点和乘点"
                case "4":items[i].note="核对数字 4 和加号"
                default:items[i].note="核对数字 0 和字母 O"
                }
            }
        }
    }
}

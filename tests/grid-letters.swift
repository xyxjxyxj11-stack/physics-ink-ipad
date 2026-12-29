// Exercise the actual OCR path. The test supplies only a grayscale page and a grid to parseCells.
// zsh tests/grid-letters.sh [--fixtures] builds local fonts and reports cell-by-cell accuracy.
import Foundation

private let folder=URL(fileURLWithPath:"tmp/grid-letters")
private struct Face: Decodable {
    let name:String,text:String,language:String
}
private struct Catalog:Decodable {
    let faces:[Face],digits:Int
}

private struct Example {
    let name:String
    var targets=[(CellAddress,String)]()
    var diagonal:Bool {name.hasPrefix("diagonal")}
    mutating func place(_ s:String,row:Int=1,col:Int=1,dy:Int=0,dx:Int=1) {
        for (i,ch) in s.enumerated() where !ch.isWhitespace {
            targets.append((CellAddress(row:row+i*dy,col:col+i*dx),String(ch)))
        }
    }
    func raster(_ glyphs:[String:Gray],step:Int) throws -> Gray {
        let cols=targets.map{$0.0.col}.max()!+2,rows=targets.map{$0.0.row}.max()!+2
        var image=Gray(cols*step,rows*step)
        for (at,letter) in targets {
            guard let g=glyphs[letter] else { throw InkError.problem("Missing glyph "+letter) }
            var x=at.col*step+(step-g.width)/2,y=at.row*step+(step-g.height)/2
            if name=="raised" || name=="lowered" {
                let displacement = min(step*23/100,(step-g.height)/2 - 3)
                y += (name=="raised" ? -1:1)*displacement
            } else if name=="neighbours" {
                x += (at.col.isMultiple(of:2) ? -1:1)*min(step/7,(step-g.width)/2 - 3)
                y += ((at.row+at.col)%3-1)*step/13
            } else if name=="baseline" {
                y=at.row*step+step*3/4-g.height
                if "gyp".contains(letter) {y+=step/7}
            }
            for row in 0..<g.height {
                for col in 0..<g.width {
                    image.pixels[(row+y)*image.width+x+col]=g.pixels[row*g.width+col]
                }
            }
        }
        return image
    }
    static func tests(chinese:Bool)->[Example] {
        var a=Example(name:"row"),b=Example(name:"column"),c=Example(name:"two-columns")
        a.place(chinese ? "动量守恒":"Initial velocity")
        b.place(chinese ? "加速度":"Wave",dy:1,dx:0)
        c.place(chinese ? "物理":"Wave",dy:1,dx:0)
        c.place(chinese ? "加速度":"Heat",col:2,dy:1,dx:0)
        var result=[a,b,c]
        if !chinese {
            var more=Example(name:"words"),lower=Example(name:"lowercase")
            more.place("mass force energy")
            lower.place("sound wave")
            var standalone=Example(name:"lowercase-column")
            standalone.place("wave",dy:1,dx:0)
            result += [more,lower,standalone]
            if CommandLine.arguments.contains("--extra") {
                for (name,first,second) in [("raised","Impulse","Current"),("lowered","Power","Field"),
                                            ("neighbours","Initial","velocity"),("baseline","light","density")] {
                    var extra=Example(name:name)
                    extra.place(first)
                    extra.place(second,row:2)
                    result.append(extra)
                }
            }
        }
        var adjacent=Example(name:"offset-lines")
        adjacent.place(chinese ? "加速度":"Wave")
        adjacent.place(chinese ? "物理":"Heat",row:3,col:3)
        result.append(adjacent)
        let slopes=[("pair",2,1,1),("down",4,1,1),("up",4,-1,1),("steep",3,2,1),("shallow",3,1,2),
                    ("pair-steep",2,2,1),("pair-shallow",2,1,2),("pair-wide",2,2,2),
                    ("pair-up",2,-2,1),("pair-wide-up",2,-2,2),("pair-low",2,-1,2),
                    ("long-up",3,-3,2),("long-down",3,2,3),("long",3,3,3)]
        for (name,length,dy,dx) in slopes {
            var d=Example(name:"diagonal-"+name)
            d.place(String((chinese ? "动量守恒":"Wave").prefix(length)),row:dy<0 ? 1+abs(dy)*(length-1):1,dy:dy,dx:dx)
            result.append(d)
        }
        return result
    }
}
private func checkExclusions(_ glyphs:[String:Gray],step:Int,reader:LineReader) throws {
    func hints(_ text:String,mode:CellMode = .auto,fixed:Set<CellMark>=[],script:CellSlot?=nil) throws -> [CellAddress:String] {
        var example=Example(name:"control")
        example.place(text)
        var img=try example.raster(glyphs,step:step)
        let grid=CellGrid(size:CGSize(width:img.width,height:img.height),step:CGFloat(step))
        if let script {
            let two=try glyphs["2"]!.resized(step/7,step/5)
            let left=step+3*step/4,top=step+(script == .upper ? step/10:7*step/10)
            for y in 0..<two.height {for x in 0..<two.width {
                img.pixels[(top+y)*img.width+left+x]=two.pixels[y*two.width+x]
            }}
        }
        let scan=grid.scan(img,fixed:fixed)
        if let script {
            let slots=grid.samples(scan.tiles[0],on:img,mode:.auto).map(\.slot)
            precondition(slots.contains(script),"script fixture must exercise split path")
        }
        return try GridWords.hints(img,tiles:scan.tiles,reader:reader,mode:mode)
    }
    let start=CellAddress(row:1,col:1)
    for mode:CellMode in [.auto,.english] {
        for text in ["F=ma","V=IR","mgh","sin","sinx","cosx","tanx","logx","F=mass","Ini"] {
            let result=try hints(text,mode:mode)
            precondition(result.isEmpty,"unexpected word hint for "+text)
        }
        for slot:CellSlot in [.whole,.base,.lower,.upper] {
            let found=try hints("Initial",mode:mode,fixed:[CellMark(at:start,slot:slot)])
            precondition(found[start]==nil,"word hint touched a locked cell")
        }
    }
    for mode:CellMode in [.physics,.greek,.chinese] {
        let result=try hints("Initial",mode:mode)
        precondition(result.isEmpty,"English hint in non-English mode")
    }
    var derivation=Example(name:"stacked-relations")
    for (i,letter) in "mass".enumerated() {
        derivation.place(String(letter)+"=ma",row:i+1)
    }
    let page=try derivation.raster(glyphs,step:step)
    let grid=CellGrid(size:CGSize(width:page.width,height:page.height),step:CGFloat(step))
    let blocked=try GridWords.hints(page,tiles:grid.scan(page,fixed:[]).tiles,reader:reader,mode:.auto)
    precondition(blocked.isEmpty,"variables in consecutive equations formed an English column")
    for slot:CellSlot in [.upper,.lower] {
        let result=try hints("Initial",script:slot)
        precondition(result.isEmpty,"word hint consumed a script")
    }
}
@main struct GridLettersProbe {
    static func main() async throws {
        let engine=PageEngine(assets:URL(fileURLWithPath:"物理板书.swiftpm/Assets"))
        let reader=try LineReader(URL(fileURLWithPath:"物理板书.swiftpm/Assets"))
        let catalog=try JSONDecoder().decode(Catalog.self,from:Data(contentsOf:folder.appendingPathComponent("characters.json")))
        var index=0
        print("face\tlang\tstep\tmode\tcase\texpected\tobserved\tletters\tmatched\ttext\twhole\tink\tformula\tpositions\toutside\tdiagonal-ok\tmilliseconds\tplain")
        for font in catalog.faces {
            let chinese=font.language=="chinese"
            var bitmaps=[String:Gray]()
            for ch in font.text {
                index+=1
                let png=String(format:"glyph-%0*d.png",catalog.digits,index)
                let mask=try Gray.decode(Data(contentsOf:folder.appendingPathComponent(png)))
                bitmaps[String(ch)]=mask.crop(mask.inkBox(below:185)!)
            }
            for step in [64,100] {
                var glyphs=[String:Gray]()
                // Keep x-height lower than the cap height. Centre the visible ink in each tile.
                let reference=chinese ? 0 : bitmaps["H"]!.height
                for (letter,g) in bitmaps {
                    let scale=Double(step)*0.68/Double(max(reference,g.width,g.height))
                    glyphs[letter]=try g.resized(Int((Double(g.width)*scale).rounded()),Int((Double(g.height)*scale).rounded()))
                }
                if !chinese {
                    try checkExclusions(glyphs,step:step,reader:reader)
                }
                for test in Example.tests(chinese:chinese) {
                    let img=try test.raster(glyphs,step:step)
                    let grid=CellGrid(size:CGSize(width:img.width,height:img.height),step:CGFloat(step))
                    if CommandLine.arguments.contains("--fixtures") {
                        try img.png()?.write(to:folder.appendingPathComponent("\(font.name)-\(step)-\(test.name).png"))
                    }
                    for mode:CellMode in [chinese ? .chinese:.english,.auto] {
                        let start=Date()
                        let page=try await engine.parseCells(img,grid:grid,mode:mode)
                        let elapsed=Int(Date().timeIntervalSince(start)*1000)
                        let items=Array(page.rows.joined())
                        var matched=0,text=0,positions=0,whole=0,observed=[String]()
                        for (at,letter) in test.targets {
                            let found=items.filter{$0.cell?.at==at}
                            guard let f=found.first,found.count==1 else {observed.append(found.isEmpty ? "·":"[split]");continue}
                            observed.append(f.kind == .ink ? "?":f.value)
                            let r=f.frame.applying(.init(scaleX:CGFloat(img.width),y:CGFloat(img.height)))
                            let cell=CGRect(x:at.col*step,y:at.row*step,width:step,height:step)
                            if cell.contains(r) && !r.isEmpty {positions+=1}
                            if f.value==letter {matched+=1}
                            if f.kind == .text && f.value==letter {text+=1}
                            if f.cell?.slot == .whole {whole+=1}
                        }
                        let outside=page.outsideGrid ?? -1
                        let pass=test.diagonal && items.isEmpty && outside>0
                        let ink=items.filter{$0.kind == .ink}.count
                        let math=items.filter{$0.kind == .formula}.count
                        let total=test.targets.count
                        if items.count != total {positions=0}
                        let info=[font.name,font.language,String(step),mode.rawValue,test.name,test.targets.map{$0.1}.joined(),observed.joined()]
                        let numbers=[total,matched,text,whole,ink,math,positions,outside,pass ? 1:0,elapsed].map{String($0)}
                        let plain=page.plain.replacingOccurrences(of:"\n",with:"|")
                        print((info+numbers+[plain]).joined(separator:"\t"))
                        fflush(stdout)
                    }
                }
            }
        }
    }
}

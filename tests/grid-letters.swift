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
// Exercise the candidate filter separately from recognition, including a
// different term from the raster test. No term is passed to parseCells.
private func checkHanCandidates() {
    let addresses=(1...4).map{CellAddress(row:1,col:$0)}
    let source=zip(addresses,"电场强席").map { at,ch in
        Fragment(kind:.text,text:String(ch),latex:"",note:"",source:Data([1]),
                 cell:CellMark(at:at,slot:.whole))
    }
    let next=[addresses[3]:"度"]
    func resolve(_ input:[Fragment],_ terms:Set<String>=["电场强度"],
                 _ alternatives:[CellAddress:String]=next)->[Fragment] {
        var copy=input
        GridWords.resolveHan(&copy,alternates:alternatives,titles:terms)
        return copy
    }
    let repaired=resolve(source)
    precondition(repaired.map(\.text).joined()=="电场强度" && repaired.last!.note.contains("席"))
    precondition(repaired.prefix(3).elementsEqual(source.prefix(3)) &&
                 repaired.last!.id==source.last!.id && repaired.last!.source==source.last!.source)
    precondition(resolve(source,["电场强度"],[:])==source)
    precondition(resolve(source,["电场强度"],[addresses[3]:"皮"])==source)
    precondition(resolve(source,["电场强度","电场强席"])==source)
    precondition(resolve(source,["电场强度","磁场强席"],[addresses[0]:"磁",addresses[3]:"度"])==source)
    let short=Array(source.dropFirst())
    precondition(resolve(short,["场强度"])==short)
    for index in 0..<8 {
        var altered=source
        switch index {
        case 0:altered[1].kind = .ink
        case 1:altered[1].kind = .formula
        case 2:altered[1].role = .math
        case 3:altered[1].cell=CellMark(at:addresses[1],slot:.upper)
        case 4:altered[1].text="E"
        case 5:altered.append(source[2])
        case 6:altered[1].cell=nil
        default:
            var crossing=source[1]
            crossing.cell=CellMark(at:.init(row:2,col:2),slot:.whole)
            altered.append(crossing)
        }
        precondition(resolve(altered)==altered,"incorrect term correction, case \(index)")
    }
}

private func checkHanPage(_ glyphs:[String:Gray],step:Int,engine:PageEngine,reader:LineReader) async throws {
    for vertical in [false,true] {
        var example=Example(name:"term")
        example.place("动量守恒",dy:vertical ? 1:0,dx:vertical ? 0:1)
        let image=try example.raster(glyphs,step:step)
        let grid=CellGrid(size:CGSize(width:image.width,height:image.height),step:CGFloat(step))
        var raw=[CellAddress:Reading]()
        for tile in grid.scan(image,fixed:[]).tiles {
            raw[tile.at]=try reader.read(image.crop(tile.ink,margin:max(3,tile.ink.height/9)))
        }
        precondition(raw.count==4)
        for mode:CellMode in [.auto,.chinese] {
            let page=try await engine.parseCells(image,grid:grid,mode:mode)
            let off=try await engine.parseCells(image,grid:grid,mode:mode,assist:false)
            let lock=CellMark(at:example.targets[1].0,slot:.whole)
            let held=try await engine.parseCells(image,grid:grid,mode:mode,fixed:[lock])
            let items=Array(page.rows.joined()),before=Array(off.rows.joined()),remaining=Array(held.rows.joined())
            precondition(items.count==4 && before.count==4 && remaining.count==3)
            for (at,letter) in example.targets {
                let value=items.first{$0.cell?.at==at}!
                let unassisted=before.first{$0.cell?.at==at}!
                let original=raw[at]!
                precondition(value.text==letter && value.kind == .text && value.cell?.slot == .whole)
                precondition(unassisted.text==original.value && unassisted.source==value.source &&
                             unassisted.frame==value.frame)
                if original.value != letter {
                    precondition(original.secondHan==letter && value.note.contains(original.value))
                }
                let retained=remaining.first{$0.cell?.at==at}
                precondition(at==lock.at ? retained==nil : retained?.text==original.value)
            }
        }
    }
}

// Same row, same pen. Chinese and English may touch on either side.
// A printed match alone is insufficient: a Latin variable can have the
// right character while using the wrong typeface and spacing.
private func checkBilingual(_ faces:[Face],_ pages:[Int:[String:[String:Gray]]],_ engine:PageEngine) async throws {
    let phrases=["加速度 Initial velocity","加速度Initial velocity","Initial velocity加速度",
                 "动量守恒Wave","物理energy加速度","Wave物理Heat","物理 Wave","物理wave","加速度velocity"]
    var count=0,columns=0,relations=0,controls=0
    for step in pages.keys.sorted() {
        let sheet=pages[step]!
        for cn in faces where cn.language=="chinese" {
            for en in faces where en.language=="english" {
                var glyphs=sheet[cn.name]!.merging(sheet[en.name]!,uniquingKeysWith:{x,_ in x})
                func read(_ test:Example,_ mode:CellMode = .auto,assist:Bool=true) async throws -> InkPage {
                    let img=try test.raster(glyphs,step:step)
                    let grid=CellGrid(size:CGSize(width:img.width,height:img.height),step:CGFloat(step))
                    return try await engine.parseCells(img,grid:grid,mode:mode,assist:assist)
                }
                func validate(_ text:String,vertical:Bool=false,relation:Bool=false) async throws {
                    var test=Example(name:"bilingual")
                    test.place(text,dy:vertical ? 1:0,dx:vertical ? 0:1)
                    let result=try await read(test)
                    let all=Array(result.rows.joined())
                    let trace="\(cn.name) \(en.name) \(step) \(text) -> \(result.plain)"
                    let plain=text.replacingOccurrences(of:"F=ma",with:" $F=ma$ ")
                        .trimmingCharacters(in:.whitespaces)
                    guard all.count==test.targets.count,(vertical || result.plain==plain) else {
                        throw InkError.problem("Mixed-language layout: "+trace)
                    }
                    for (at,ch) in test.targets {
                        let formula=relation && !ch.hasHan
                        guard let f=all.first(where:{$0.cell?.at==at}),f.value==ch,!f.source.isEmpty,
                              f.kind==(formula ? .formula:.text),f.cell?.slot==(formula ? .base:.whole) else {
                            throw InkError.problem("Wrong grid position or typeface at \(at): "+trace)
                        }
                    }
                }
                for text in phrases {try await validate(text);count+=1}
                for text in ["物理Wave","Wave物理"] {try await validate(text,vertical:true);columns+=1}
                for text in ["物理F=ma","物理F=ma加速度"] {try await validate(text,relation:true);relations+=1}
                if cn.name=="Hei" && en.name=="Chalkboard" {
                    // A deliberately similar glyph. Check that only the full
                    // relation can disambiguate it; never retouch a lone letter.
                    for token in ["a","V=ma"] {
                        var other=Example(name:"ambiguous")
                        other.place(token)
                        let off=try await read(other,assist:false)
                        let on=try await read(other)
                        precondition(off.rows.last?.last?.value==on.rows.last?.last?.value)
                        controls+=1
                    }
                    let real=try GreekFixtures.raster(GreekPen.shape("α"),cap:CGFloat(step)*0.56,stroke:3.4)
                    glyphs["α"]=real
                    var greek=Example(name:"greek")
                    greek.place("F=mα")
                    let eq=try await read(greek)
                    let unassisted=try await read(greek,assist:false)
                    guard eq.rows.last?.last?.value==unassisted.rows.last?.last?.value,
                          eq.rows.last?.last?.value == #"\alpha"# else {
                        throw InkError.problem("Greek alpha overwritten: "+eq.plain)
                    }
                    var alone=Example(name:"greek")
                    alone.place("α")
                    let explicit=try await read(alone,.greek)
                    precondition(explicit.rows.first?.first?.value == #"\alpha"#)
                    controls+=2
                }
            }
        }
    }
    precondition(count>0 && columns>0 && relations>0)
    let report="Mixed grid: \(count) rows, \(columns) columns, \(relations) equations beside text, \(controls) ambiguity checks\n"
    FileHandle.standardError.write(Data(report.utf8))
}

@main struct GridLettersProbe {
    static func main() async throws {
        let engine=PageEngine(assets:URL(fileURLWithPath:"物理板书.swiftpm/Assets"))
        let reader=try LineReader(URL(fileURLWithPath:"物理板书.swiftpm/Assets"))
        let catalog=try JSONDecoder().decode(Catalog.self,from:Data(contentsOf:folder.appendingPathComponent("characters.json")))
        checkHanCandidates()
        var mixed=[Int:[String:[String:Gray]]]()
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
                if CommandLine.arguments.contains("--extra") {mixed[step,default:[:]][font.name]=glyphs}
                if chinese && font.name=="Zhi" {
                    try await checkHanPage(glyphs,step:step,engine:engine,reader:reader)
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
        if !mixed.isEmpty {try await checkBilingual(catalog.faces,mixed,engine)}
    }
}

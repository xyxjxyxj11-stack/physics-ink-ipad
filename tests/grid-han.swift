import Foundation

private let folder=URL(fileURLWithPath:"tmp/grid-han")
private struct Fixture:Decodable {
    let face:String,step:Int,files:[String:String]
}
private struct Manifest:Decodable {
    let cases:[Fixture],tests:[String:[String]]
}
@main struct HanProbe {
    // Original pixels only. An isolated sign, an Arabic digit or a locked
    // part of a formula cannot become evidence for another character.
    private static func controls(_ reader:GridReader,_ glyphs:[String:Gray],_ step:Int)throws {
        func require(_ condition:Bool,_ reason:String)throws {
            if !condition {throw InkError.problem("Han control: "+reason)}
        }
        func render(_ text:String,vertical:Bool=false,shift:Int=0)->Gray {
            let cols=vertical ? 3:text.count+2,rows=vertical ? text.count+2:3
            var p=Gray(cols*step,rows*step)
            for (i,c) in text.enumerated() where c != " " {
                let g=glyphs[String(c)]!
                let x=(vertical ? 1:i+1)*step+(step-g.width)/2
                let y=(vertical ? i+1:1)*step+(step-g.height)/2+(c=="一" ? shift:0)
                p.replace(Box(x,y,x+g.width,y+g.height),from:g,x:0,y:0)
            }
            return p
        }
        func parse(_ p:Gray,_ mode:CellMode = .auto,_ mixed:Bool=false,
                   _ fixed:Set<CellMark>=[],_ assist:Bool=true)throws->[Fragment] {
            var g=CellGrid(size:CGSize(width:p.width,height:p.height),step:CGFloat(step))
            g.mixedScripts=mixed
            return Array(try reader.parse(p,grid:g,mode:mode,locked:fixed,assist:assist).rows.joined())
        }
        for vertical in [false,true] {
            let page=render("第二章",vertical:vertical)
            let old=try parse(page,.auto,false,[],false)
            let now=try parse(page)
            try require(now.map(\.text).joined()=="第二章","ordinal direction")
            try require(old.count==now.count && zip(old,now).allSatisfy{a,b in
                a.source==b.source && a.originalFrame==b.originalFrame && a.cell?.at==b.cell?.at &&
                b.kind == .text && b.cell?.slot == .whole
            },"modified source or address")
            let first=CellMark(at:CellAddress(row:1,col:1),slot:.whole)
            let locked=try parse(page,.auto,false,[first])
            try require(locked.allSatisfy{$0.cell?.at != first.at},"rewrote a lock")
            let high=try parse(render("第一",vertical:vertical,shift:-step/12))
            try require(high.last?.kind == .ink && high.last?.note=="待补笔","first stroke of 十 locked")
            let gap=try parse(render("第 二",vertical:vertical))
            try require(gap.last?.value=="=","bridged a missing cell")
            let mixed=try parse(page,.auto,true)
            try require(!mixed.contains(where:{$0.note.contains("相邻汉字")}),"mixed mode")
        }
        for text in ["1+2","2-1","1=1","1+2=3","F=ma","V=IR","物理F=ma","物理1+2","速度=距离"] {
            let page=render(text)
            let now=try parse(page)
            try require(now.map(\.value).joined()==text,"changed "+text)
            for (p,c) in zip(now,text) where "+-=".contains(c) {
                try require(p.kind == .formula && p.cell?.slot == .base,"operator layout "+text)
            }
        }
        for text in ["一","二","十","+","-","=","x+y","x-y","x=y","物理x=y"] {
            let p=render(text)
            let before=try parse(p,.auto,false,[],false)
            let after=try parse(p)
            try require(before.map(\.value)==after.map(\.value) && before.map(\.cell)==after.map(\.cell),"unrelated "+text)
        }
    }
    static func main() throws {
        let root=URL(fileURLWithPath:"物理板书.swiftpm/Assets")
        let words=try LineReader(root)
        let reader=GridReader(words:words,math:try FormulaReader(root),library:EquationIndex(EquationBook(assets:root)))
        let suite=try JSONDecoder().decode(Manifest.self,from:Data(contentsOf:folder.appendingPathComponent("cases.json")))
        print("face\tstep\tmode\tvertical\tgroup\ttext\tobserved\taccuracy\ttotal\tocr\twhole\tstrip")
        for run in suite.cases {
            let step=run.step
            let imgs=try run.files.mapValues{try Gray.decode(Data(contentsOf:folder.appendingPathComponent($0)))}
            if run.face=="Hei" {try controls(reader,imgs,step)}
            if CommandLine.arguments.contains("--controls") {continue}
            for group in suite.tests.keys.sorted() {
                for text in suite.tests[group]! {
                    for vertical in [false,true] where !vertical || (text.count>1 && group != "math") {
                        let cols=vertical ? 3:text.count+2,rows=vertical ? text.count+2:3
                        var page=Gray(cols*step,rows*step)
                        var targets=[(CellAddress,String)]()
                        for (i,ch) in text.enumerated() {
                            let a=CellAddress(row:vertical ? i+1:1,col:vertical ? 1:i+1)
                            targets.append((a,String(ch)))
                            let glyph=imgs[String(ch)]!
                            let x=step*a.col+(step-glyph.width)/2,y=step*a.row+(step-glyph.height)/2
                            for j in 0..<glyph.height {
                                for k in 0..<glyph.width {page.pixels[(y+j)*page.width+x+k]=glyph.pixels[j*glyph.width+k]}
                            }
                        }
                        let grid=CellGrid(size:CGSize(width:page.width,height:page.height),step:CGFloat(step))
                        let tiles=grid.scan(page,fixed:[]).tiles
                        let raw=try tiles.map { t -> String in
                            let r=try words.read(page.crop(t.ink,margin:max(3,t.ink.height/9)))
                            return "\(r.value):\(Int(r.score*100))\(r.secondHan ?? "")"
                        }.joined(separator:",")
                        var strip=Gray(text.count*step,step)
                        for t in tiles {
                            let index=vertical ? t.at.row-1:t.at.col-1
                            for j in 0..<step {
                                for k in 0..<step {
                                    strip.pixels[j*strip.width+index*step+k]=page.pixels[(t.box.t+j)*page.width+t.box.l+k]
                                }
                            }
                        }
                        let sr=try words.read(strip)
                        for mode:CellMode in [.auto,.chinese] where mode == .auto || text.hasHan && text.allSatisfy({!$0.isASCII}) {
                            let result=try reader.parse(page,grid:grid,mode:mode,locked:[],assist:true)
                            let parts=Array(result.rows.joined())
                            var accuracy=0,observed="",whole=""
                            for (at,ch) in targets {
                                let f=parts.filter{$0.cell?.at==at}
                                guard f.count==1,let p=f.first else {observed+="?";whole+="?";continue}
                                observed += p.kind == .ink ? "·":p.value
                                whole += p.kind == .ink ? "i":(p.kind == .text ? "t":"f")
                                if p.value==ch && (!ch.hasHan || p.kind == .text && p.cell?.slot == .whole) {accuracy+=1}
                            }
                            print([run.face,String(step),mode.rawValue,vertical ? "v":"h",group,text,observed,String(accuracy),String(text.count),raw,whole,"\(sr.value) \(Int(sr.score*100)) \(Int(sr.lowest*100))"].joined(separator:"\t"))
                            fflush(stdout)
                        }
                    }
                }
            }
        }
    }
}

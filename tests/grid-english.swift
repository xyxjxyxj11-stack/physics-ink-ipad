// Synthetic local fonts + line segments only. parseCells receives raster and grid only.
import Foundation
import CoreGraphics
import CoreText

private struct Sheet {
    let step:Int
    let vertical:Bool
    var gray:Gray
    var grid:CellGrid
    var written=[(CellAddress,Character)]()
    // Original pen paths in a cap-height coordinate system, independent
    // of font contours and OCR outputs. Only the synthetic test uses these.
    static func path(_ ch:Character)->CGPath? {
        let p=CGMutablePath()
        func point(_ x:CGFloat,_ y:CGFloat)->CGPoint {.init(x:x,y:-y)}
        func line(_ values:[CGFloat]) {
            p.move(to:point(values[0],values[1]))
            for i in stride(from:2,to:values.count,by:2) {p.addLine(to:point(values[i],values[i+1]))}
        }
        func curve(_ x:CGFloat,_ y:CGFloat,_ x1:CGFloat,_ y1:CGFloat,_ x2:CGFloat,_ y2:CGFloat) {
            p.addCurve(to:point(x,y),control1:point(x1,y1),control2:point(x2,y2))
        }
        switch ch {
        case "A":line([5,94,43,6,84,94]);line([20,62,68,61])
        case "E":line([80,8,12,9,11,94,81,93]);line([12,49,69,48])
        case "H":line([10,6,9,94]);line([78,7,78,93]);line([10,49,77,49])
        case "T":line([7,9,86,8]);line([48,9,46,94])
        case "l":line([32,5,31,90,36,92])
        case "v":line([10,34,40,92,73,33])
        case "t":line([27,12,27,76]);curve(49,90,26,95,37,97);line([6,36,49,36])
        case "e":
            line([12,64,68,61]);curve(12,64,72,21,16,17)
            curve(66,82,10,96,44,103)
        case "s":
            p.move(to:point(63,39));curve(30,61,35,20,2,49)
            curve(56,90,48,66,78,72);curve(12,83,44,99,25,98)
        default:return nil
        }
        return p
    }

    init(_ text:String,face:String,step:Int,vertical:Bool=false,stroke:Bool=false) throws {
        self.step=step;self.vertical=vertical
        gray=Gray((vertical ? 3:text.count+2)*step,(vertical ? text.count+2:3)*step)
        grid=CellGrid(size:CGSize(width:gray.width,height:gray.height),step:CGFloat(step))
        let pen=face=="pen" || face=="slant"
        let font=GreekFixtures.font(pen ? "ArialMT":face)
        let reference=pen ? 88.0:GreekFixtures.path("H",font)!.boundingBoxOfPath.height
        for (i,ch) in text.enumerated() where !ch.isWhitespace {
            let at=CellAddress(row:vertical ? i+1:1,col:vertical ? 1:i+1)
            written.append((at,ch))
            if stroke && "-.,".contains(ch) {
                let w=ch=="-" ? step*31/100:step/10
                let h=ch=="-" ? step/16:w
                let cx=(at.col*step)+step/2,cy=(at.row*step)+(ch=="-" ? step/2:step*74/100)
                for y in 0..<h {for x in 0..<w {
                    if ch=="-" || (2*x-w+1)*(2*x-w+1)+(2*y-h+1)*(2*y-h+1)<=w*w {
                        gray.pixels[(cy-h/2+y)*gray.width+cx-w/2+x]=0
                    }
                }}
                continue
            }
            guard let path=pen ? Self.path(ch):GreekFixtures.path(ch,font) else {throw InkError.problem("Missing "+String(ch))}
            let box=path.boundingBoxOfPath
            let cap=CGFloat(step)*0.65*min(1,max(box.height,box.width)/reference)
            let image=try GreekFixtures.raster(path,cap:cap,skew:face=="slant" ? 0.14:0,
                                              stroke:pen ? CGFloat(step)*0.053:0)
            let clip=image.crop(image.inkBox()!)
            let x=at.col*step+step/2-clip.width/2
            let y=at.row*step+(".,".contains(ch) ? step*74/100:step/2)-clip.height/2
            gray.replace(Box(x,y,x+clip.width,y+clip.height),from:clip,x:0,y:0)
        }
    }
}

@main private struct EnglishProbe {
    static func main() async throws {
        let assets=URL(fileURLWithPath:"物理板书.swiftpm/Assets")
        let engine=PageEngine(assets:assets)
        let reader=try LineReader(assets)
        if CommandLine.arguments.contains("--guards") {
            for input in ["A-level","Test."] {
                let sheet=try Sheet(input,face:"ArialMT",step:100,stroke:true)
                for mode:CellMode in [.auto,.english] {
                    for i in sheet.written.indices {
                        let a=sheet.written[i].0
                        for slot:CellSlot in [.base,.lower,.upper,.whole] {
                            let mark=CellMark(at:a,slot:slot)
                            let tiles=sheet.grid.scan(sheet.gray,fixed:[mark]).tiles
                            let hints=try GridWords.hints(sheet.gray,tiles:tiles,reader:reader,mode:mode,prose:true)
                            precondition(hints[a]==nil)
                            if slot != .whole {precondition(hints.isEmpty)}
                        }
                    }
                    let tiles=sheet.grid.scan(sheet.gray,fixed:[]).tiles
                    let prose=try GridWords.hints(sheet.gray,tiles:tiles,reader:reader,mode:mode,prose:true)
                    precondition(sheet.written.map{prose[$0.0] ?? "?"}.joined()==input)
                    let disabled=try GridWords.hints(sheet.gray,tiles:tiles,reader:reader,mode:mode,prose:false)
                    precondition(disabled.isEmpty)
                }
                let tiles=sheet.grid.scan(sheet.gray,fixed:[]).tiles
                for mode:CellMode in [.physics,.greek,.chinese] {
                    let excluded=try GridWords.hints(sheet.gray,tiles:tiles,reader:reader,mode:mode,prose:true)
                    precondition(excluded.isEmpty)
                }
                var mixed=sheet.grid
                mixed.mixedScripts=true
                for mode:CellMode in [.auto,.english] {
                    let blocked=try GridWords.bilingual(sheet.gray,grid:mixed,tiles:tiles,reader:reader,mode:mode,relations:[])
                    precondition(blocked.words.isEmpty)
                }
            }
            for input in ["A-level","Test.","x-energy","v-speed","A--level","A-level=0","A-level+2","A=level","F=ma","A-xyz","1.2","sinx.","cosx-sinx","mgh."] {
                var sheet=try Sheet(input,face:"ArialMT",step:100,stroke:true)
                if input=="A-level" || input=="Test." {
                    let t=sheet.written[input=="A-level" ? 1:4].0
                    let q=sheet.grid.box(t,in:sheet.gray)
                    let wide=input=="A-level"
                    for y in q.t..<q.b {for x in q.l..<q.r {
                        let mark=abs(x-q.cx)<(wide ? 30:5) && abs(y-q.cy)<4
                        sheet.gray.pixels[y*sheet.gray.width+x]=mark ? 0:255
                    }}
                }
                let tiles=sheet.grid.scan(sheet.gray,fixed:[]).tiles
                for mode:CellMode in [.auto,.english] {
                    let hints=try GridWords.hints(sheet.gray,tiles:tiles,reader:reader,mode:mode,prose:true)
                    precondition(hints.isEmpty,"unexpected text override "+input)
                }
            }
            print("PASS locked cells, prose switch, mixed mode, full minus, centred dot, functions, products, equations and decimals")
            return
        }
        let words=["A-level","X-rays","B-field","T-shirt","low-cost","high-speed","well-known","non-zero","half-life","A-level.","Test.","Heat.","Wave.","Energy.","since.","light.","Speed,","Work!","Mass?","Test","level","speed","field","energy"]
        let controls=["A-B","v-u","F-ma","s-t","m-g","x-1","0.5","-0.25","2-1","A-1","A-xyz","F=ma","mgh","sinx","sinx.","sinx-cosx","F=mass","A-field=0","x-energy","v-speed","A-mgh","B-sinx","X-2xyz","F=m-a","t-1.5","1.20","A-BCDE","a-bcde","E-mass","mass-F","force-mass","a+bcd","10.45","A--level"]
        let pen=CommandLine.arguments.contains("--pen")
        let faces=pen ? ["pen","slant"]:["ArialMT","ChalkboardSE-Regular","BradleyHandITCTT-Bold","Baskerville-Italic"]
        let header=CommandLine.arguments.contains("--compare-hints") ? "old\tnew":"exact\ttext\tcount\tskip\toutput\tforms\thints"
        print("face\tstep\tmode\tdir\tset\tinput\t"+header)
        for face in faces {
            for step in [64,100] {
                var cases=words.map{("words",$0)} + controls.map{("math",$0)}
                cases += ["A-level","Test.","Heat.","high-speed","F-ma","0.5"].map{("strokes",$0)}
                cases += ["A-level","Test.","well-known","Speed,"].map{("vertical",$0)}
                if pen {cases=["A-level","Test.","HEAT.","Test","HEAT","A-A","T-A"].map{("pen",$0)}}
                for (family,input) in cases {
                    let sheet=try Sheet(input,face:face,step:step,vertical:family=="vertical",stroke:family=="strokes" || pen)
                    let tiles=sheet.grid.scan(sheet.gray,fixed:[]).tiles
                    for mode:CellMode in [.auto,.english] {
                        if CommandLine.arguments.contains("--compare-hints") {
                            let before=try GridWords.hints(sheet.gray,tiles:tiles,reader:reader,mode:mode,prose:true,allowPunctuation:false)
                            let after=try GridWords.hints(sheet.gray,tiles:tiles,reader:reader,mode:mode,prose:true)
                            let old=sheet.written.map{before[$0.0] ?? "_"}.joined()
                            let new=sheet.written.map{after[$0.0] ?? "_"}.joined()
                            let control=family=="math" || ["F-ma","0.5","A-A","T-A"].contains(input)
                            if control {precondition(before==after,"Unexpected hint in "+face+" "+input+" -> "+new)}
                            print([face,String(step),mode.rawValue,sheet.vertical ? "col":"row",family,input,old,new].joined(separator:"\t"))
                            continue
                        }
                        let page=try await engine.parseCells(sheet.gray,grid:sheet.grid,mode:mode)
                        let parts=Array(page.rows.joined())
                        let text=sheet.written.filter{ (a,ch) in
                            parts.contains{ f in f.kind == .text && f.text==String(ch) && f.cell==CellMark(at:a,slot:.whole) &&
                                f.frame==sheet.grid.frame(a,slot:.whole) && !f.source.isEmpty }
                        }.count
                        let pass=parts.count==sheet.written.count && text==parts.count && (sheet.vertical || page.plain==input)
                        let forms=parts.map{$0.kind == .text ? "T":$0.kind == .ink ? "I":"M"}.joined()
                        let hints=try GridWords.hints(sheet.gray,tiles:tiles,reader:reader,mode:mode,prose:true)
                        let key=sheet.written.map{hints[$0.0] ?? "_"}.joined()
                        let line=[face,String(step),mode.rawValue,sheet.vertical ? "col":"row",family,input,pass ? "1":"0",String(text),String(sheet.written.count),String(page.outsideGrid ?? -1),page.plain.replacingOccurrences(of:"\n",with:"/"),forms,key]
                        print(line.joined(separator:"\t"))
                    }
                }
                fflush(stdout)
            }
        }
    }
}

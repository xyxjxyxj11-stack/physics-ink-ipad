import Foundation
import UIKit
import PencilKit

// Independent preferences. The test executable has no access to application storage.
final class ProbePreferences {
    static let shared=ProbePreferences()
    var values:[String:Any]=["checkedBuild":"bench"]
    func set(_ v:Any,forKey key:String) {values[key]=v}
    func register(defaults:[String:Any]) {values.merge(defaults){a,_ in a}}
    func double(forKey key:String)->Double {values[key] as? Double ?? 0}
    func string(forKey key:String)->String? {values[key] as? String}
    func bool(forKey key:String)->Bool {values[key] as? Bool ?? false}
}

// The runner adds these calls only to the disposable compiler inputs.
enum BenchTrace {
    private static let lock=NSLock()
    private static var totals=[String:Double](), calls=[String:Int]()
    static func now()->UInt64 {DispatchTime.now().uptimeNanoseconds}
    static func record(_ key:String,_ start:UInt64) {
        let cost=Double(now()-start)/1e6
        lock.lock()
        totals[key,default:0]+=cost
        calls[key,default:0]+=1
        lock.unlock()
    }
    static func clear(){
        lock.lock();totals.removeAll(keepingCapacity:true);calls.removeAll(keepingCapacity:true);lock.unlock()
    }
    static func finish(_ name:String,_ start:UInt64,_ end:UInt64) -> Sample {
        let stop=now()
        lock.lock();defer {lock.unlock()}
        var ms=totals
        ms["end"]=Double(stop-end)/1e6
        ms["total"]=Double(stop-start)/1e6
        return Sample(name:name,ms:ms,calls:calls)
    }
}
struct Sample:Codable {
    var name:String
    var ms:[String:Double]
    var calls:[String:Int]
    var output=[String]()
    var issues=[String]()
}
struct Report:Codable {
    var samples=[Sample]()
    var warmup=[Sample]()
}

@main struct ResponseBench {
    @MainActor static func main() async {
        do {try await run();exit(0)}
        catch {print("Benchmark failed:",error.localizedDescription);exit(1)}
    }
    @MainActor static func run() async throws {
        let env=ProcessInfo.processInfo.environment
        guard let folder=env["RESPONSE_BENCH_ROOT"],let n=Int(env["RESPONSE_BENCH_ROUNDS"] ?? ""),
              try Assets.userFolder().path==folder+"/PhysicsInk" else {throw InkError.problem("Storage isolation failed")}
        let board=BoardSession(),fixture=PenFixture.gridSample()
        let paper=board.paper,canvas=paper.canvas
        board.cellMode = .physics
        board.connect()
        // A repeat launch on blank paper. Give both versions exactly the
        // same time before the first pen stroke. Report this sample separately.
        try await Task.sleep(nanoseconds:5_000_000_000)
        paper.configureGrid(enabled:true)
        guard !paper.hasInk,paper.usesGrid,paper.gridStep==52 else {throw InkError.problem("Expected an isolated blank grid")}
        #if FRACTION_RESPONSE
        #if EQUATION_RESPONSE
        let benchBands=FractionPencil.equations,emptyCount=18,offset:Int? = -26
        #else
        let benchBands=FractionPencil.bands,emptyCount=12,offset:Int? = nil
        #endif
        let grid=CellGrid(size:paper.size,step:paper.gridStep,bands:benchBands)
        #else
        let grid=CellGrid(size:paper.size,step:paper.gridStep)
        #endif
        var report=Report()
        var warm=true
        func append(_ row:Sample) {
            if warm {report.warmup.append(row)} else {report.samples.append(row)}
            let ms=row.ms
            print(row.name,"end",String(format:"%.3f",ms["end"] ?? 0),
                  "ms",row.issues.isEmpty ? "OK":row.issues.joined(separator:","))
            fflush(stdout)
        }
        func changed(_ value:PKDrawing,_ name:String,expect:Int,keeping:[Fragment]=[],values:[String]?=nil) async throws -> [Fragment] {
            BenchTrace.clear()
            let start=BenchTrace.now()
            paper.canvasViewDidBeginUsingTool(canvas)
            canvas.drawing=value
            paper.canvasViewDrawingDidChange(canvas)
            let end=BenchTrace.now()
            paper.canvasViewDidEndUsingTool(canvas)
            if board.pending {await board.benchWait()}
            var result=BenchTrace.finish(name,start,end)
            guard !board.pending,board.errorMessage==nil else {throw InkError.problem(board.errorMessage ?? "Board job unfinished")}
            let parts=board.page.parts
            if parts.count != expect {result.issues.append("expected \(expect), got \(parts.count)")}
            if let values,parts.map(\.value) != values {result.issues.append("unexpected symbols")}
            if canvas.drawing != value {result.issues.append("original strokes changed")}
            #if FRACTION_RESPONSE
            // The eraser may intentionally show only the original strokes.
            let invalidMask=(canvas.layer.mask == nil) != board.showingOriginal
            #else
            let invalidMask=canvas.layer.mask == nil
            #endif
            if invalidMask || board.page.truncated || (board.page.outsideGrid ?? 0)>0 {result.issues.append("incorrect ink mask or skipped cells")}
            if !keeping.allSatisfy({ old in parts.contains{new in
                old.id==new.id && old.value==new.value && old.frame==new.frame && old.originalFrame==new.originalFrame &&
                old.cell==new.cell && old.inkColor==new.inkColor
            }}) {result.issues.append("a prior glyph moved or changed")}
            var marks=Set<CellMark>()
            for part in parts {
                if !paper.usesGrid {
                    let p=part.frame
                    if p.isEmpty || part.kind == .ink || part.cell != nil {result.issues.append("missing freehand glyph")}
                    result.output.append("\(p.minX),\(p.minY),\(p.width),\(p.height):\(part.value)")
                    continue
                }
                guard let c=part.cell,marks.insert(c).inserted,part.frame==grid.frame(c.at,slot:c.slot),
                      part.kind != .ink,!part.value.isEmpty else {result.issues.append("missing or misplaced glyph");continue}
                result.output.append("\(c.at.row),\(c.at.col),\(c.slot.rawValue):\(part.value)")
            }
            if name.hasPrefix("dense.") {
                let expected=["v","F","=","m","a",#"\omega"#,"+",#"\Delta"#,#"\theta"#,"v"]
                let targets=(0..<110).map{ i -> String in
                    "\(i/10+2),\(i%10+2),base:\(expected[(i+i/10)%10])"
                } + (expect==111 ? ["12,12,base:v"]:[])
                if result.output != targets {result.issues.append("unexpected dense glyph, slot or position")}
            }
            append(result)
            return parts
        }
        func snapshot(_ expected:Int,_ name:String)throws->Gray {
            BenchTrace.clear()
            let start=BenchTrace.now()
            let image=try paper.snapshot()
            var record=BenchTrace.finish(name+".snapshot",start,start)
            if image.inkBox()==nil || image.width != 2304 {record.issues.append("empty or resized page")}
            record.output=["\(image.width)x\(image.height)"]
            append(record)
            BenchTrace.clear()
            let scanStart=BenchTrace.now()
            let scan=grid.scan(image,fixed:[])
            var scanRecord=BenchTrace.finish(name+".scan",scanStart,scanStart)
            if scan.tiles.count != expected || scan.skipped != 0 {scanRecord.issues.append("unexpected grid occupancy")}
            scanRecord.output=["\(scan.tiles.count)"]
            append(scanRecord)
            return image
        }
        func pdfProof(_ parts:[Fragment],marker:Bool=false)throws {
            let raw=try paper.exportPDF()
            guard let provider=CGDataProvider(data:raw as CFData),let doc=CGPDFDocument(provider),
                  doc.numberOfPages==1,let page=doc.page(at:1),let cg=PDFSheet.raster(page,size:paper.size) else {
                throw InkError.problem("Invalid exported page")
            }
            let bitmap=try Gray(image:cg)
            if marker {
                guard let rgba=cg.dataProvider?.data,let p=CFDataGetBytePtr(rgba) else {throw InkError.problem("Missing marker pixels")}
                var yellow=0
                for y in 123...136 {for x in 95...248 {
                    let k=y*cg.bytesPerRow+4*x
                    if p[k] > 190 && p[k+1] > 165 && Int(p[k])>Int(p[k+2])+28 {yellow+=1}
                }}
                guard yellow>100 else {throw InkError.problem("Missing highlight in exported page")}
            }
            for part in parts {
                guard bitmap.inkBox(LockedInk.pixelBox(part.frame,in:bitmap),below:210) != nil else {
                    throw InkError.problem("Blank glyph in exported page")
                }
            }
        }
        func clone(_ index:Int,_ ordinal:Int,_ offset:CGPoint=CGPoint.zero)->PKStroke {
            let source=fixture.strokes[index]
            let date=Date(timeIntervalSinceReferenceDate:20_000+Double(ordinal))
            let path=PKStrokePath(controlPoints:Array(source.path),creationDate:date)
            var result=PKStroke(ink:source.ink,path:path,randomSeed:source.randomSeed)
            result.transform=CGAffineTransform(translationX:offset.x,y:offset.y)
            return result
        }
        // Ten columns of different handwriting shapes with fractional placement
        // variation. Every symbol has independent PencilKit paths, even on repeats.
        func dense(_ round:Int)->[PKStroke] {
            let groups=[[0],[6,7,8],[9,10],[11],[12],[13],[14,15],[16],[17,18],[0]]
            var strokes=[PKStroke]()
            for cell in 0..<110 {
                let row=cell/10+2,col=cell%10+2
                for i in groups[(cell+cell/10)%10] {
                    let rect=fixture.strokes[i].renderBounds
                    let dx=CGFloat((cell*13+round*7)%23-11)/24
                    let dy=CGFloat((cell*5+round*3)%17-8)/20
                    let offset=CGPoint(x:(CGFloat(col)-floor(rect.midX/52))*52+dx,y:(CGFloat(row)-floor(rect.midY/52))*52+dy)
                    strokes.append(clone(i,round*1000+strokes.count+100,offset))
                }
            }
            return strokes
        }
        func highlight(_ round:Int)->PKStroke {
            let points=(0...80).map { i in
                PKStrokePoint(location:CGPoint(x:92+2*i,y:130),timeOffset:Double(i)/120,
                    size:CGSize(width:20,height:20),opacity:1,force:1,azimuth:0,altitude:.pi/2)
            }
            let path=PKStrokePath(controlPoints:points,creationDate:Date(timeIntervalSinceReferenceDate:30_000+Double(round)))
            return PKStroke(ink:PKInk(.marker,color:.yellow),path:path,randomSeed:123)
        }
        for round in 0...n {
            warm=round==0
            print(warm ? "Warming models and renderer":"Round \(round)/\(n)")
            if round>0 {paper.addPage();paper.configureGrid(enabled:true)}
            board.select(.writing)
            #if FRACTION_RESPONSE
            // Feed each version exactly the same strokes, including the final
            // subscript. Keep ink coordinates and identities as invariants,
            // while deliberately allowing the printed appearance to change.
            for band in benchBands {
                try paper.insertBand(band)
                if board.pending {await board.benchWait()}
            }
            let ink=FractionPencil.sample(scriptWidth:round%2==0 ? 1.95:2.5,leadOffset:offset)
            let strokes=ink.strokes.enumerated().compactMap{$0.offset==8 ? nil:$0.element}
            let before=PKDrawing(strokes:strokes)
            let old=try await changed(before,"fractions.three",expect:emptyCount)
            let indexed=PKDrawing(strokes:strokes+[ink.strokes[8]])
            let all=try await changed(indexed,"fractions.addZero",expect:emptyCount+1,keeping:old)
            guard FractionStack.groups(board.page,bands:paper.bands).map(\.latex)==FractionPencil.latex
            else {throw InkError.problem("Changed nested or scripted ratio")}
            _=try await changed(indexed,"fractions.unchanged",expect:emptyCount+1,keeping:all)
            board.select(.eraser)
            _=try await changed(before,"fractions.eraseZero",expect:emptyCount,keeping:old)
            board.select(.writing)
            guard canvas.layer.mask != nil && !board.showingOriginal else {throw InkError.problem("Lost overlay after editing")}
            #else
            let first=clone(0,round*1000),upper=clone(2,round*1000+1)
            let v=PKDrawing(strokes:[first])
            let base=try await changed(v,"single.v",expect:1,values:["v"])
            _=try snapshot(1,"single")
            _=try await changed(v,"single.unchanged",expect:1,keeping:base)
            let squared=PKDrawing(strokes:[first,upper])
            let pair=try await changed(squared,"locked.addUpper2",expect:2,keeping:base,values:["v","2"])
            if InkPage.transcription(pair) != "$v^{2}$" {throw InkError.problem("Wrong superscript layout")}
            board.select(.eraser)
            _=try await changed(v,"locked.eraseUpper2",expect:1,keeping:base)
            if #available(iOS 27.0,macCatalyst 27.0,*) {
                let points=(0...7).map { n in
                    PKStrokePoint(location:CGPoint(x:114,y:123+n),timeOffset:Double(n)/120,
                        size:CGSize(width:6,height:6),opacity:1,force:1,azimuth:0,altitude:.pi/2)
                }
                let brush=PKStrokePath(controlPoints:points,creationDate:Date(timeIntervalSinceReferenceDate:50_000+Double(round)))
                let partial=v.erasingPath(brush)
                guard partial != v else {throw InkError.problem("Eraser did not cut the test path")}
                _=try await changed(partial,"locked.partialErase",expect:1,keeping:base)
            }
            board.select(.writing)
            paper.addPage()
            let shift=CGPoint(x:Double((round*23)%31)/37,y:Double((round*17)%29)/37)
            let varied=PKDrawing(strokes:[clone(0,round*1000+2,shift)])
            _=try await changed(varied,"single.varied",expect:1,values:["v"])
            paper.addPage()
            let mixed=try await changed(fixture,"mixed.14",expect:14,
                values:["v","0","2","x","2","F","=","m","a",#"\omega"#,"+",#"\Delta"#,#"\theta"#,"+"])
            if warm {try pdfProof(mixed)}
            paper.addPage()
            let strokes=dense(round)
            let many=PKDrawing(strokes:strokes)
            let prior=try await changed(many,"dense.110",expect:110)
            let before=try snapshot(110,"dense")
            _=try await changed(many,"dense.unchanged",expect:110,keeping:prior)
            let fresh=clone(0,round*1000+998,CGPoint(x:520+shift.x,y:520+shift.y))
            let plain=try await changed(PKDrawing(strokes:strokes+[fresh]),"dense.addOne",expect:111,keeping:prior)
            if warm {try pdfProof(plain)}
            board.select(.eraser)
            _=try await changed(many,"dense.eraseOne",expect:110,keeping:prior)
            board.select(.marker)
            let marker=highlight(round)
            let marked=PKDrawing(strokes:strokes+[marker])
            _=try await changed(marked,"dense.marker",expect:110,keeping:prior)
            guard try paper.snapshot().pixels==before.pixels else {throw InkError.problem("Marker changed OCR image")}
            _=try await changed(marked,"dense.markedUnchanged",expect:110,keeping:prior)
            board.select(.writing)
            let newV=clone(0,round*1000+999,CGPoint(x:520,y:520))
            let added=try await changed(PKDrawing(strokes:strokes+[marker,newV]),"dense.markedAdd",expect:111,keeping:prior)
            if warm {try pdfProof(added,marker:true)}
            board.select(.eraser)
            _=try await changed(marked,"dense.markedErase",expect:110,keeping:prior)
            board.select(.writing)
            paper.addPage()
            paper.configureGrid(enabled:false)
            let lines=try await changed(PenFixture.sample(),"freehand.5",expect:5,values:PenFixture.answers)
            if warm {try pdfProof(lines)}
            paper.addPage()
            paper.configureGrid(enabled:true)
            board.cellMode = .auto
            let auto=try await changed(fixture,"mixed.auto",expect:14)
            guard auto.dropLast().map(\.value)==mixed.dropLast().map(\.value),["十","+"].contains(auto.last?.value ?? "") else {
                throw InkError.problem("Automatic mode changed the worksheet")
            }
            if warm {try pdfProof(auto)}
            paper.addPage()
            board.cellMode = .chinese
            let han=try await changed(PKDrawing(strokes:Array(fixture.strokes.suffix(2))),"single.han",expect:1,values:["十"])
            guard han.first?.kind == .text,han.first?.cell?.slot == .whole else {throw InkError.problem("Missing Chinese glyph")}
            if warm {try pdfProof(han)}
            paper.addPage()
            board.cellMode = .physics
            let down=fixture.strokes[6...12].map { s -> PKStroke in
                var moved=s
                let offset=(floor(s.renderBounds.midX/52)-2)*52
                moved.transform=CGAffineTransform(translationX:-offset,y:offset)
                return moved
            }
            let column=try await changed(PKDrawing(strokes:down),"vertical.4",expect:4,values:["F","=","m","a"])
            guard column.compactMap({$0.cell?.at})==(4...7).map({CellAddress(row:$0,col:2)}) else {
                throw InkError.problem("Vertical formula changed direction")
            }
            if warm {try pdfProof(column)}
            #endif
            paper.save()
        }
        try JSONEncoder().encode(report).write(to:URL(fileURLWithPath:folder).appendingPathComponent("response.json"),options:.atomic)
    }
}

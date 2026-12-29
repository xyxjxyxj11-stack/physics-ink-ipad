import Foundation
import UIKit
import PencilKit

final class ProbePreferences {
    static let shared=ProbePreferences()
    var values:[String:Any]=["checkedBuild":"index-test","cellMode":"physics","pauseStyle":"manual","pause":0.20]
    func set(_ value:Any,forKey key:String) {values[key]=value}
    func register(defaults:[String:Any]) {values.merge(defaults){v,_ in v}}
    func double(forKey key:String)->Double {values[key] as? Double ?? 0}
    func string(forKey key:String)->String? {values[key] as? String}
    func bool(forKey key:String)->Bool {values[key] as? Bool ?? false}
}

@main struct MovingIndex {
    // A thin O at exactly the failing position is also a useful negative
    // control. Preserve it when its owner is P, capital V, or an unknown lock.
    static func controls(_ image:Gray,_ grid:CellGrid,_ at:CellAddress,_ reader:GridReader)throws {
        let cell=grid.box(at,in:image)
        let split=cell.l+cell.width*62/100
        let base=Box(cell.l,cell.t,split,cell.b)
        let upper=Box(split,cell.t,cell.r,cell.cy)
        let lower=Box(split,cell.cy,cell.r,cell.b)
        func clear(_ image:inout Gray,_ box:Box) {
            for y in box.t..<box.b { for x in box.l..<box.r {image.pixels[y*image.width+x]=255} }
        }
        func add(_ symbol:Character,to page:inout Gray,_ region:Box,height:Int)throws {
            let font=GreekFixtures.font("HelveticaNeue")
            guard let path=GreekFixtures.path(symbol,font) else {throw InkError.problem("Missing synthetic glyph")}
            let art=try GreekFixtures.raster(path,cap:115)
            let crop=art.crop(art.inkBox()!)
            let width=min(region.width-8,Int(Double(height)*Double(crop.width)/Double(crop.height)))
            let ink=try crop.resized(width,height)
            clear(&page,region)
            for y in 0..<height {for x in 0..<width {
                page.pixels[(region.cy-height/2+y)*page.width+region.cx-width/2+x]=ink.pixels[y*width+x]
            }}
        }
        var seen=0
        func verify(_ name:String,_ ink:Gray,_ layout:CellGrid,_ expected:[String],
                    fixed:Set<CellMark>=[],assist:Bool=true)throws {
            let result=try reader.parse(ink,grid:layout,mode:.physics,locked:fixed,assist:assist)
            let fields=Array(result.rows.joined())
            print(name,fields.map(\.value))
            fflush(stdout)
            if fields.map(\.value) != expected || fields.contains(where:{$0.cell.map(fixed.contains)==true}) {
                print("CONTROL FAILURE",name,"expected",expected)
                seen+=1
            }
        }
        var fixed=grid
        fixed.fixedVelocityBases=[at]
        let lock=CellMark(at:at,slot:.base)
        var script=image
        clear(&script,upper)
        try verify("v with lower only",script,grid,["v","0"])
        clear(&script,base)
        try verify("prior v",script,fixed,["0"],fixed:[lock])
        try verify("unknown prior",script,grid,["O"],fixed:[lock])
        try verify("assistance off",script,fixed,["O"],fixed:[lock],assist:false)
        var neighbor=grid
        neighbor.fixedVelocityBases=[CellAddress(row:at.row,col:at.col-1)]
        try verify("adjacent prior",script,neighbor,["O"],fixed:[lock])
        for symbol:Character in ["P","V"] {
            var label=image
            try add(symbol,to:&label,base,height:65)
            try verify(String(symbol)+"_O^2",label,grid,[String(symbol),"O","2"])
            clear(&label,upper)
            try verify(String(symbol)+"_O",label,fixed,[String(symbol),"O"])
        }
        for symbol:Character in ["C","Q","7"] {
            var custom=image
            try add(symbol,to:&custom,lower,height:24)
            try verify("custom "+String(symbol),custom,grid,["v",String(symbol),"2"])
        }
        var body=Gray(image.width,image.height)
        try add("O",to:&body,base,height:52)
        try verify("capital O",body,grid,["O"])
        let chemistry=CellGrid(size:grid.size,step:grid.step,bands:[FormulaBand(start:at,kind:.chemistry)])
        try verify("oxygen",body,chemistry,[#"\mathrm{O}"#])
        guard seen==0 else {throw InkError.problem("Failed \(seen) controls")}
    }

    @MainActor static func sequential(_ cases:[(CellAddress,[PKStroke])]) async throws {
        let board=BoardSession()
        board.cellMode = .physics
        board.connect()
        let paper=board.paper,canvas=paper.canvas
        var previous=[Fragment](),history=[PKStroke]()
        for (site,strokes) in cases {
            for count in 1...3 {
                paper.canvasViewDidBeginUsingTool(canvas)
                history.append(strokes[count-1])
                canvas.drawing=PKDrawing(strokes:history)
                paper.canvasViewDrawingDidChange(canvas)
                paper.canvasViewDidEndUsingTool(canvas)
                for _ in 0..<400 {
                    if !board.pending {break}
                    try await Task.sleep(nanoseconds:25_000_000)
                }
                let current=board.page.parts.filter{$0.cell?.at==site}
                print("separate pen lift",site,count,current.map(\.value))
                guard !board.pending,board.errorMessage==nil,
                      current.map(\.value)==Array(["v","0","2"].prefix(count)),
                      previous.allSatisfy(board.page.parts.contains) else {
                    throw InkError.problem(board.errorMessage ?? "Sequential edit changed a lock or index")
                }
                previous=board.page.parts
            }
        }
    }
    @MainActor static func loopControls(_ reader:GridReader,_ paper:Paper)throws {
        let at=CellAddress(row:7,col:4)
        let guide=FormulaBand(start:.init(row:4,col:4),kind:.compoundFraction,count:2)
        let original=FractionPencil.sample().strokes
        var loop=original[8]
        loop.transform=CGAffineTransform(translationX:156,y:156)
        let geometry=CellGrid(size:paper.size,step:52,bands:[guide])
        func pen(_ path:[(Int,Int)])->PKStroke {
            let points=path.enumerated().map { (i,p) in
                PKStrokePoint(location:CGPoint(x:p.0+208,y:p.1+364),timeOffset:Double(i)/120,
                              size:CGSize(width:2,height:2),opacity:1,force:1,azimuth:0,altitude:1.2)
            }
            return PKStroke(ink:PKInk(.pen,color:.black),path:PKStrokePath(controlPoints:points,creationDate:Date()))
        }
        func verify(_ name:String,_ strokes:[PKStroke],expected:Bool=false)throws {
            var grid=geometry
            grid.checkFractionPaths(PKDrawing(strokes:strokes))
            let expectedCells:Set<CellAddress> = expected ? [at]:[]
            guard grid.lengthLoops==expectedCells else {throw InkError.problem("Wrong loop: "+name)}
            print("PASS trajectory",name)
        }
        try verify("translated L index",[loop],expected:true)
        try verify("open C",[pen([(46,34),(42,33),(37,34),(36,38),(36,43),(39,46),(43,47),(46,46)])])
        try verify("round O",[pen([(40,33),(46,35),(48,40),(46,45),(41,47),(36,45),(34,40),(35,35),(40,33)])])
        try verify("figure eight",[pen([(41,33),(37,36),(41,40),(46,44),(41,47),(36,44),(41,40),(45,36),(41,33)])])
        try verify("theta bar",[loop,pen([(36,40),(39,40),(42,40),(44,40),(46,40)])])
        try verify("Q tail",[pen([(41,33),(46,37),(46,44),(41,47),(36,44),(36,37),(41,33),(42,42),(47,48)])])
        try verify("single dot",[pen([(40,42),(41,42),(41,43),(40,43),(40,42)])])
        var moved=loop
        moved.transform=moved.transform.translatedBy(x:-52,y:0)
        try verify("outside the template",[moved])
        moved=loop
        moved.transform=moved.transform.translatedBy(x:0,y:-26)
        try verify("upper index",[moved])
        var marker=loop;marker.ink=PKInk(.marker,color:.yellow)
        try verify("marker",[marker])
        let clipped=PKStroke(ink:loop.ink,path:loop.path,transform:loop.transform,
                             mask:UIBezierPath(rect:CGRect(x:87,y:242,width:7,height:14)))
        try verify("masked index",[clipped])
        var grid=geometry
        paper.canvas.drawing=PKDrawing(strokes:[loop])
        let image=try paper.snapshot()
        grid.checkFractionPaths(paper.handwriting)
        let lock=CellMark(at:at,slot:.base)
        func read(_ g:CellGrid,_ assist:Bool)throws->[String] {
            try reader.parse(image,grid:g,mode:.physics,locked:[lock],assist:assist).rows.joined().map(\.value)
        }
        let unknown=try read(grid,true)
        grid.fixedFractionLengths=[at]
        let disabled=try read(grid,false)
        let enabled=try read(grid,true)
        guard unknown==["O"],disabled==unknown,enabled==["0"] else {
            throw InkError.problem("A known L and assistance are both required at the formerly ambiguous site")
        }
        print("PASS known L, unknown owner and assistance-off controls",unknown,disabled,enabled)
    }
    @MainActor static func lengths(_ reader:GridReader,_ paper:Paper)throws {
        try loopControls(reader,paper)
        let source=FractionPencil.sample().strokes
        let grid=CellGrid(size:paper.size,step:52)
        var misses=0,count=0
        for phase in 0..<4 {
            var strokes=[PKStroke](),bands=[FormulaBand](),cells=[CellAddress]()
            for row in stride(from:phase+3,to:grid.rows,by:4) {
                for col in 0..<grid.cols {
                    let at=CellAddress(row:row,col:col)
                    cells.append(at)
                    bands.append(.init(start:.init(row:row-3,col:col),kind:.compoundFraction,count:1))
                    for index in [7,8] {
                        var next=source[index]
                        next.transform=CGAffineTransform(translationX:CGFloat(col-1)*52,y:CGFloat(row-4)*52)
                        strokes.append(next)
                    }
                }
            }
            var placement=CellGrid(size:paper.size,step:52,bands:bands)
            paper.canvas.drawing=PKDrawing(strokes:strokes)
            placement.checkFractionPaths(paper.handwriting)
            guard placement.lengthLoops==Set(cells) else {throw InkError.problem("Missing fresh loop trajectory")}
            let ink=try paper.snapshot()
            let together=try reader.parse(ink,grid:placement,mode:.auto,locked:[],assist:true)
            let pairs=Dictionary(grouping:together.rows.joined(),by:{$0.cell!.at})
            let locked=Set(cells.map{CellMark(at:$0,slot:.base)})
            placement.fixedFractionLengths=Set(cells)
            paper.canvas.drawing=PKDrawing(strokes:strokes.enumerated().compactMap{$0.offset%2==1 ? $0.element:nil})
            placement.checkFractionPaths(paper.handwriting)
            guard placement.lengthLoops==Set(cells) else {throw InkError.problem("Missing delayed loop trajectory")}
            let late=try reader.parse(paper.snapshot(),grid:placement,mode:.auto,locked:locked,assist:true)
            let sub=Dictionary(grouping:late.rows.joined(),by:{$0.cell!.at})
            for at in cells {
                let a=pairs[at] ?? [],b=sub[at] ?? []
                count+=1
                if a.map(\.value) != ["L","0"] || a.compactMap({$0.cell?.slot}) != [.base,.lower] ||
                        b.map(\.value) != ["0"] || b.first?.cell?.slot != .lower {
                    print("L0 MISS",at.row,at.col,a.map(\.value),b.map(\.value))
                    misses+=1
                }
            }
            print("lengths",count,"miss",misses);fflush(stdout)
        }
        guard count==(grid.rows-3)*grid.cols,misses==0 else {throw InkError.problem("Length index moved or changed")}
    }
    @MainActor static func main() async throws {
        guard let home=ProcessInfo.processInfo.environment["INDEX_HOME"],try Assets.userFolder().path==home+"/PhysicsInk" else {
            throw InkError.problem("Storage isolation failed")
        }
        let paper=Paper()
        let grid=CellGrid(size:paper.size,step:52)
        let words=try LineReader(Assets.root),math=try FormulaReader(Assets.root)
        let reader=GridReader(words:words,math:math,library:EquationIndex(EquationBook(assets:Assets.root)))
        if CommandLine.arguments.contains("--lengths") {try lengths(reader,paper);return}
        var seed:UInt32=3000
        var glyph=PenFixture.gridSample().strokes
        func stroke(_ index:Int,_ at:CellAddress)->PKStroke {
            seed+=1
            let path=PKStrokePath(controlPoints:Array(glyph[index].path),creationDate:Date(timeIntervalSinceReferenceDate:Double(seed)))
            var s=PKStroke(ink:PKInk(.pen,color:.black),path:path,randomSeed:seed)
            s.transform=CGAffineTransform(translationX:CGFloat(at.col-2)*52,y:CGFloat(at.row-2)*52)
            return s
        }
        var total=0,miss=0
        func check(_ image:Gray,_ addresses:[CellAddress],_ title:String) throws {
            let page=try reader.parse(image,grid:grid,mode:.physics,locked:[],assist:true)
            guard !page.truncated,page.outsideGrid==0 else {throw InkError.problem("Truncated or skipped glyph")}
            let bySite=Dictionary(grouping:page.rows.joined(),by:{$0.cell!.at})
            var lower=0,upper=0,base=0,fail=0
            for at in addresses {
                let items=bySite[at] ?? []
                if items.first(where:{$0.cell?.slot == .lower})?.value=="0" {lower+=1}
                if items.first(where:{$0.cell?.slot == .upper})?.value=="2" {upper+=1}
                if items.first(where:{$0.cell?.slot == .base})?.value=="v" {base+=1}
                let correctlyPlaced=items.allSatisfy{f in
                    guard let mark=f.cell,mark.at==at else {return false}
                    return f.frame==grid.frame(at,slot:mark.slot) && grid.rect(at).contains(f.originalFrame)
                }
                if items.map(\.value) != ["v","0","2"] || items.compactMap({$0.cell?.slot}) != [.base,.lower,.upper] || !correctlyPlaced {
                    print("FAIL",title,at.row,at.col,items.map(\.value),items.map(\.note))
                    fail+=1
                }
            }
            print(title,"total",addresses.count,"base",base,"lower",lower,"upper",upper,"miss",fail)
            total+=addresses.count
            miss+=fail
            fflush(stdout)
        }
        let site=CellAddress(row:5,col:15)
        var locked=[PKStroke]()
        for r in 2...12 {for c in 2...11 {locked.append(stroke(0,.init(row:r,col:c)))}}
        paper.canvas.drawing=PKDrawing(strokes:locked)
        _=try paper.snapshot()
        let target=(0..<3).map{stroke($0,site)}
        let narrow=CellAddress(row:8,col:14)
        try await sequential([(site,target),(narrow,(0..<3).map{stroke($0,narrow)})])
        for i in 1...3 {
            paper.canvas.drawing=PKDrawing(strokes:locked+target.prefix(i))
            let page=try paper.snapshot()
            if i==3 {try check(page,[site],"locked-neighbours")}
        }
        paper.canvas.drawing=PKDrawing(strokes:target)
        let single=try paper.snapshot()
        try check(single,[site],"isolated")
        let out=try reader.parse(single,grid:grid,mode:.physics,locked:[],assist:true)
        print("single",out.plain)
        try controls(single,grid,site,reader)
        if CommandLine.arguments.contains("--controls-only"),miss==0 {return}
        for w in [1.95,2.5] {
            glyph=PenFixture.gridSample(scriptWidth:w).strokes
            for half in 0..<2 {
                var strokes=[PKStroke](),coordinates=[CellAddress]()
                for r in half*8..<(half+1)*8 {for c in 0..<grid.cols {
                    let at=CellAddress(row:r,col:c)
                    coordinates.append(at)
                    for n in 0..<3 {strokes.append(stroke(n,at))}
                }}
                paper.canvas.drawing=PKDrawing(strokes:strokes)
                let page=try paper.snapshot()
                try check(page,coordinates,"width-\(w)-\(half)")
            }
        }
        print("summary",total,miss)
        guard miss==0 else {throw InkError.problem("Unexpected position-dependent result")}
    }
}

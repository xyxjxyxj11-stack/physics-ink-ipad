// Generated glyphs and the bundled CoreML models. No saved user ink.
import Foundation
import CoreText
import UIKit
import PencilKit

private struct NotationFixture {
    let step=100
    let grid:CellGrid
    var page=Gray(1100,600)
    var expected=[Fragment]()
    static func band(_ row:Int,_ col:Int,_ kind:FormulaBand.Kind,_ width:Int=1)->FormulaBand {
        FormulaBand(start:CellAddress(row:row,col:col),kind:kind,count:width)
    }
    static let bands=[
        band(1,1,.fraction,3),band(1,4,.fraction),band(1,6,.radical,3),
        band(2,1,.vector),band(2,3,.overline,2),band(2,6,.dot),band(2,8,.doubleDot),
        band(3,1,.derivative),band(3,3,.secondDerivative),
        band(4,1,.summation),band(4,3,.limit),band(4,6,.condition),band(5,1,.fraction,3)
    ]
    init() throws {
        grid=CellGrid(size:CGSize(width:page.width,height:page.height),step:CGFloat(step),bands:Self.bands)
        try put(1,1,"a",.upper)
        try put(1,2,"+",.upper)
        try put(1,2,"c",.lower)
        try put(1,3,"b",.upper)
        try put(1,4,"2",.upper)
        try put(1,4,"3",.lower)
        try put(1,6,"x")
        try put(1,7,"-")
        try put(1,8,"2")
        try put(2,1,"v")
        try put(2,3,"A")
        try put(2,4,"B")
        try put(2,6,"x")
        try put(2,8,"x")
        try put(3,1,"y",.upper)
        try put(3,1,"x",.lower)
        try put(3,3,"y",.upper)
        try put(3,3,"x",.lower)
        try put(4,1,"S",.base,#"\sum"#)
        try put(4,1,"n",.upper)
        try put(4,1,"i=1",.lower)
        try put(4,3,"x")
        try put(4,3,"0",.lower)
        try put(4,6,"=",.base,#"\to"#)
        try put(4,6,"加热",.upper,#"\text{加热}"#)
        try put(5,1,"C",.upper)
        try put(5,2,"=",.upper)
        try put(5,3,"2",.upper)
        try put(5,1,"3",.lower)
        try put(5,2,"-",.lower)
        try put(5,3,"2",.lower)
    }
    private mutating func put(_ row:Int,_ col:Int,_ text:String,_ slot:CellSlot = .base,_ answer:String?=nil)throws {
        let mark=CellMark(at:CellAddress(row:row,col:col),slot:slot)
        guard let role=grid.role(mark.at) else {throw InkError.problem("Invalid fixture")}
        let frame=grid.frame(mark.at,slot:slot)
        let box=frame.applying(.init(scaleX:CGFloat(page.width),y:CGFloat(page.height)))
        let font=GreekFixtures.font(text.hasHan ? "PingFangSC-Regular":"ArialMT")
        let path=CGMutablePath()
        var x:CGFloat=0
        for letter in text {
            guard let glyph=GreekFixtures.path(letter,font) else {throw InkError.problem("Missing glyph \(letter)")}
            let r=glyph.boundingBoxOfPath
            path.addPath(glyph,transform:.init(translationX:x-r.minX,y:0))
            x+=r.width+7
        }
        let mask=try GreekFixtures.raster(path,cap:118)
        let crop=mask.crop(mask.inkBox()!)
        // Match the actual x-height. Making every lowercase c as tall as C
        // would deliberately remove an important visual cue from the input.
        let letterScale:CGFloat = text.count==1 && text.first?.isLowercase==true
            ? min(1,path.boundingBoxOfPath.height/CTFontGetCapHeight(font)):1
        let scale=min(box.width*0.84/CGFloat(crop.width),box.height*0.85*letterScale/CGFloat(crop.height))
        let image=try crop.resized(max(2,Int(scale*CGFloat(crop.width))),max(2,Int(scale*CGFloat(crop.height))))
        let left=Int(box.midX)-image.width/2,top=Int(box.midY)-image.height/2
        for y in 0..<image.height {for x in 0..<image.width {
            page.pixels[(top+y)*page.width+left+x]=image.pixels[y*image.width+x]
        }}
        expected.append(Fragment(kind:.formula,text:"",latex:answer ?? text,note:"",source:Data(),
                                 frame:frame,cell:mark,role:role))
    }
}

@main private enum NotationChecks {
    static let latex=[
        #"\frac{a+b}{c}"#,#"\frac{2}{3}"#,#"\sqrt{x-2}"#,
        #"\vec{v}"#,#"\overline{AB}"#,#"\dot{x}"#,#"\ddot{x}"#,
        #"\frac{\mathrm{d}y}{\mathrm{d}x}"#,#"\frac{\mathrm{d}^{2}y}{\mathrm{d}x^{2}}"#,
        #"\sum_{i=1}^{n}"#,#"\lim_{x\to 0}"#,#"\xrightarrow{\text{加热}}"#,
        #"\frac{C=2}{3-2}"#
    ]
    static func check(_ pass:Bool,_ text:String)throws {
        guard pass else {throw InkError.problem(text)}
        print("PASS",text)
        fflush(stdout)
    }
    @MainActor static func pencil(_ engine:PageEngine) async throws {
        let bands=[NotationFixture.band(1,1,.fraction,3),NotationFixture.band(1,5,.vector),
                   NotationFixture.band(1,7,.radical),NotationFixture.band(1,8,.fraction)]
        let size=CGSize(width:520,height:208)
        let grid=CellGrid(size:size,step:52,bands:bands)
        let ink=PenFixture.gridSample().strokes
        var strokes=[PKStroke]()
        func write(_ indices:[Int],_ col:Int,_ slot:CellSlot,fullHeight:Bool=false) {
            let glyph=indices.map{ink[$0]}
            let frame=grid.frame(CellAddress(row:1,col:col),slot:slot)
                .applying(.init(scaleX:size.width,y:size.height))
            let box=PKDrawing(strokes:glyph).bounds
            // Keep the original 52 pt fixture's lowercase x-height. Its v
            // spans 23 of the 33 available points, its 2 fills a script slot.
            let naturalHeight:CGFloat=indices == [0] && !fullHeight ? 33:box.height/0.85
            let scale=min(frame.width*0.85/box.width,frame.height/naturalHeight)
            let t=CGAffineTransform(a:scale,b:0,c:0,d:scale,tx:frame.midX-box.midX*scale,ty:frame.midY-box.midY*scale)
            for sample in glyph {
                let path=PKStrokePath(controlPoints:Array(sample.path),
                    creationDate:Date(timeIntervalSinceReferenceDate:Double(strokes.count)+5000))
                strokes.append(PKStroke(ink:sample.ink,path:path,transform:t,randomSeed:UInt32(strokes.count)+100))
            }
        }
        func read() async throws -> InkPage {
            guard let raster=PKDrawing(strokes:strokes).image(from:CGRect(origin:.zero,size:size),scale:2).cgImage else {
                throw InkError.problem("No PencilKit raster")
            }
            return try await engine.parseCells(Gray(blackInk:raster),grid:grid,mode:.physics)
        }
        write([2],2,.lower)
        let half=try await read()
        try check(half.plain=="$2$" && half.rows.flatMap(StructuredNotation.groups).isEmpty,
                  "denominator-first PencilKit input stays independent")
        write([0],1,.upper)
        write([14,15],2,.upper)
        write([2],3,.upper)
        write([0],5,.base)
        write([2],7,.base)
        write([0],8,.upper,fullHeight:true)
        write([2],8,.lower)
        let whole=try await read()
        print("PENCIL",whole.plain)
        try check(whole.rows.flatMap(StructuredNotation.groups).map(\.latex)==[
                    #"\frac{v+2}{2}"#,#"\vec{v}"#,#"\sqrt{2}"#,#"\frac{V}{2}"#],
                  "52-point PencilKit strokes distinguish v and V in fractions beside vector and radical templates")
    }
    @MainActor static func run() async throws {
        guard let root=ProcessInfo.processInfo.environment["NOTATION_HOME"],
              try Assets.userFolder().path==root+"/PhysicsInk" else {throw InkError.problem("Unverified test home")}
        let fixture=try NotationFixture()
        let bands=NotationFixture.bands
        let restored=try JSONDecoder().decode([FormulaBand].self,from:JSONEncoder().encode(bands))
        try check(restored==bands && FormulaBand.mapping(restored,cols:11,rows:6) != nil,
                  "all eleven template kinds survive Codable persistence")
        try check(FormulaBand.mapping(bands+[bands[0]],cols:11,rows:6)==nil &&
                  FormulaBand.mapping([NotationFixture.band(4,10,.radical,2)],cols:11,rows:6)==nil,
                  "overlapping and out-of-page templates are rejected")
        let legacy=Data(#"{"start":{"row":1,"col":1},"kind":"decay","count":1,"variable":"x"}"#.utf8)
        try check(try JSONDecoder().decode(FormulaBand.self,from:legacy).roles==[.numbers,.element,.arrow,.numbers,.element,.plus,.numbers,.element],
                  "legacy decay roles remain byte-compatible")
        let ideal=InkPage.gridded(fixture.expected,skipped:0)
        let groups=ideal.rows.flatMap(StructuredNotation.groups)
        print(ideal.plain)
        try check(groups.map(\.latex)==latex && ideal.plain.contains(#"$\frac{a+b}{c}\frac{2}{3}$"#),
                  "exact transcription including adjacent independent fractions")
        try check(groups.flatMap(\.items)==Array(ideal.rows.joined()) &&
                  groups.allSatisfy({g in g.items.allSatisfy{g.frame.contains($0.frame)}}) &&
                  groups.indices.allSatisfy({i in !groups.dropFirst(i+1).contains{$0.frame.intersects(groups[i].frame)}}),
                  "each original identity contributes once in its own printable area")
        let first=groups[0].items
        let single=first.filter{$0.cell?.at.col==2}
        let short=StructuredNotation.groups(single)
        try check(short.count==1 && short[0].frame.width*3<groups[0].frame.width,
                  "a single occupied column creates a short line that grows with the expression")
        let upper=first.filter{$0.cell?.slot == .upper}
        try check(StructuredNotation.groups(upper).isEmpty && !InkPage.transcription(upper).contains("frac") &&
                  !InkPage.transcription(upper).contains("^"),"an unfinished numerator does not invent a denominator or exponent")
        var obstacle=first
        obstacle[1].kind = .ink
        try check(StructuredNotation.groups(obstacle).isEmpty,"unreadable ink is never covered by the combined expression")
        var neighbour=first[0]
        neighbour.id=UUID()
        neighbour.cell=CellMark(at:CellAddress(row:1,col:0),slot:.base)
        neighbour.role=nil
        try check(StructuredNotation.groups([neighbour]+first).isEmpty,"reject a region occupied by an unrelated corrected glyph")
        var corrected=groups[0].items
        corrected[0].latex="z"
        try check(InkPage.transcription(corrected)==#"$\frac{z+b}{c}$"#,"correcting a child immediately updates the expression")
        let engine=PageEngine(assets:Assets.root)
        let blank=try await engine.parseCells(Gray(1100,600),grid:fixture.grid,mode:.physics)
        try check(blank.empty && blank.plain.isEmpty,"blank templates contain no generated symbols")
        let actual=try await engine.parseCells(fixture.page,grid:fixture.grid,mode:.chinese)
        print("MODEL\n"+actual.plain)
        let recognized=Array(actual.rows.joined())
        try check(Set(recognized.compactMap(\.cell))==Set(fixture.expected.compactMap(\.cell)) &&
                  actual.outsideGrid==0,"every physical sample reached the intended slot")
        for f in recognized {
            if let expected=fixture.expected.first(where:{$0.cell==f.cell}),expected.value != f.value {
                print("DIFF",f.cell!,expected.value,f.value,f.note)
            }
        }
        let renderer=InkRenderer()
        let result=try await renderer.render(actual,size:fixture.grid.size)
        try check(result.items==recognized && result.composites.count==groups.count && result.failed.isEmpty,
                  "actual model fragments survive grouped rendering, identity and PDF validation")
        try check(result.projected.count==recognized.count && result.projected.values.allSatisfy{!$0.isEmpty},
                  "every rendered template symbol retains a correction target")
        let repeated=try await renderer.render(actual,size:fixture.grid.size)
        try check(repeated.projected==result.projected && repeated.items==recognized,
                  "cached structured layout retains complete geometry")
        try result.pdf.write(to:URL(fileURLWithPath:root).appendingPathComponent("notation.pdf"))
        try check(actual.rows.flatMap(StructuredNotation.groups).map(\.latex)==latex,"CoreML reads the generated template worksheet")
        try await pencil(engine)
    }
    @MainActor static func main() async {
        do {try await run();exit(0)}
        catch {print("FAIL",error.localizedDescription);exit(1)}
    }
}

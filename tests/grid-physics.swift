// Synthetic typography, independent labels. Does not use or upload any real notes.
import Foundation
import CoreGraphics

private struct CellWorksheet {
    let edge:Int
    var page:Gray
    var grid:CellGrid {CellGrid(size:CGSize(width:page.width,height:page.height),step:CGFloat(edge))}
    init(_ step:Int,_ rows:Int=6,_ cols:Int=10) {edge=step;page=Gray(cols*step+step/2,rows*step+step/2)}
    mutating func paste(_ source:Gray,_ row:Int,_ col:Int,_ slot:CellSlot)throws {
        let xr=slot.isScript ? 0.81:0.375,yr=slot == .upper ? 0.23:slot == .lower ? 0.775:0.5
        let centerX=Int(Double(edge)*(Double(col)+xr)),centerY=Int(Double(edge)*(Double(row)+yr))
        let size=Double(edge)*(slot.isScript ? 0.255:0.51)
        let scale=size/Double(max(source.width,source.height))
        let g=try source.resized(max(1,Int(Double(source.width)*scale)),max(1,Int(Double(source.height)*scale)))
        for i in 0..<g.height {for j in 0..<g.width {
            let k=(centerY+i-g.height/2)*page.width+centerX+j-g.width/2
            page.pixels[k]=min(page.pixels[k],g.pixels[i*g.width+j])
        }}
    }
    mutating func write(_ text:String,_ row:Int,_ column:Int,font:String) throws {
        let f=GreekFixtures.font(font)
        var col=column,whereNext=CellSlot.base
        for ch in text {
            if ch=="_" {whereNext = .lower;continue}
            if ch=="^" {whereNext = .upper;continue}
            guard let path=GreekFixtures.path(ch,f) else {throw InkError.problem("Missing "+String(ch)+" in "+font)}
            let original=try GreekFixtures.raster(path,cap:82)
            try paste(original.crop(original.inkBox()!),row,whereNext.isScript ? col-1:col,whereNext)
            if !whereNext.isScript {col+=1}
            whereNext = .base
        }
    }
}
@main struct GridPhysicsTests {
    static func main()async throws {
        let engine=PageEngine(assets:URL(fileURLWithPath:"物理板书.swiftpm/Assets"))
        let dir=URL(fileURLWithPath:"tmp/grid-physics")
        let values=["v_0^2","x^2","F=ma","E=mc^2","P=IV","v^2=u^2+2as"]
        let expected=["v_{0}^{2}","x^{2}","F=ma","E=mc^{2}","P=IV","v^{2}=u^{2}+2as"]
        var report=[String:Int](),total=0
        for (index,font) in ["Georgia-Italic","Palatino-Italic","HelveticaNeue","TimesNewRomanPS-ItalicMT","STIXGeneral-Italic","Baskerville-Italic"].enumerated() {
            var sample=CellWorksheet([88,102,112][index%3])
            for (n,v) in values.enumerated(){try sample.write(v,n,0,font:font)}
            try sample.page.png()?.write(to:dir.appendingPathComponent(font+".png"))
            for mode in [CellMode.auto,.physics] {
                let result=try await engine.parseCells(sample.page,grid:sample.grid,mode:mode)
                precondition((result.outsideGrid ?? 0)==0)
                for i in values.indices {
                    let row=result.rows.first(where:{$0.first?.cell?.at.row==i}) ?? []
                    let key=InkPage.transcription(row).replacingOccurrences(of:"$",with:"")
                    let ok=key==expected[i]
                    if ok {report[mode.rawValue,default:0]+=1}
                    total+=1
                    print([font,mode.rawValue,values[i],key,ok ? "ok":"miss",row.filter{$0.showCheck}.map(\.value).joined(separator:" ")].joined(separator:"\t"))
                    for item in row {
                        guard let mark=item.cell else {fatalError("Missing cell")}
                        precondition(item.frame==sample.grid.frame(mark.at,slot:mark.slot))
                        precondition(sample.grid.rect(mark.at).contains(item.frame))
                    }
                }
            }
        }
        let face="Palatino-Italic"
        var previous=CellWorksheet(100)
        try previous.write("v_0^2",1,2,font:face)
        let at=CellAddress(row:1,col:2)
        let base=CellMark(at:at,slot:.base)
        let subs=try await engine.parseCells(previous.page,grid:previous.grid,mode:.physics,fixed:[base])
        let marks=Set(subs.rows.joined().compactMap{$0.cell?.slot})
        print("existing-base",marks,subs.plain)
        var diagonal=CellWorksheet(92)
        for i in 0..<4 {try diagonal.write("E",i,i,font:face)}
        let diag=try await engine.parseCells(diagonal.page,grid:diagonal.grid,mode:.physics)
        precondition(diag.empty && diag.outsideGrid==4)
        var outside=CellWorksheet(82)
        for y in 109...118 {for x in 48...243 {outside.page.pixels[y*outside.page.width+x]=30}}
        for y in (82*6+5)...(82*6+34) {for x in 7...28 {outside.page.pixels[y*outside.page.width+x]=0}}
        let cross=try await engine.parseCells(outside.page,grid:outside.grid,mode:.physics)
        precondition(cross.empty && (cross.outsideGrid ?? 0)>=4)
        print("PASS diagonal, cross-cell strokes, margins, fixed coordinates")
        print("Result",report,"total",total)
    }
}

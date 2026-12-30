import Foundation
import UIKit
import PencilKit

// Deterministic handwritten paths on real 52 pt PencilKit paper. All letters
// are independent strokes, including scribed 2 and 0 in the corner slots.
enum FractionPencil {
    static let step:CGFloat=52
    static let size=CGSize(width:520,height:312)
    static let bands=[
        FormulaBand(start:CellAddress(row:1,col:1),kind:.compoundFraction,count:2),
        FormulaBand(start:CellAddress(row:1,col:5),kind:.stackedFraction,count:2),
        FormulaBand(start:CellAddress(row:3,col:5),kind:.stackedFraction,count:1)
    ]
    static let latex=[#"\frac{\frac{F}{A}}{\frac{\Delta L}{L_{0}}}"#,#"\frac{mv^{2}}{r}"#,#"\frac{v^{2}}{r}"#]
    static let equations=bands.map{$0.at(CellAddress(row:$0.start.row,col:$0.start.col+2))}
    static let whole=zip(["E=","F=","a="],latex).map{$0+$1}
    @MainActor static func sample(scriptWidth:CGFloat=1.95,leadOffset:Int?=nil)->PKDrawing {
        var strokes=[PKStroke]()
        func pen(_ row:Int,_ col:Int,_ path:[(Int,Int)],_ thickness:CGFloat=2.5) {
            var points=[PKStrokePoint]()
            for i in 1..<path.count {
                let a=path[i-1],b=path[i]
                let n=max(2,max(abs(b.0-a.0),abs(b.1-a.1)))
                for j in (i==1 ? 0:1)...n {
                    let k=CGFloat(j)/CGFloat(n)
                    let p=CGPoint(x:CGFloat(col*52+a.0)+CGFloat(b.0-a.0)*k,y:CGFloat(row*52+a.1)+CGFloat(b.1-a.1)*k)
                    let w=thickness*(1+0.08*cos(Double(points.count)*0.28))
                    points.append(PKStrokePoint(location:p,timeOffset:Double(points.count)/240,size:CGSize(width:w,height:w),
                         opacity:1,force:0.82,azimuth:0.5,altitude:1.2))
                }
            }
            let time=Date(timeIntervalSinceReferenceDate:2000+Double(strokes.count)*0.6)
            strokes.append(PKStroke(ink:PKInk(.pen,color:.black),path:PKStrokePath(controlPoints:points,creationDate:time),
                                    randomSeed:UInt32(800+strokes.count)))
        }
        func r(_ row:Int) {pen(row,5,[(11,16),(11,36),(11,26),(14,21),(18,17),(22,16),(26,17)])}
        func v2(_ row:Int,_ col:Int) {
            pen(row,col,[(6,16),(10,20),(16,36),(18,37),(20,35),(26,24),(30,15)])
            pen(row,col,[(36,8),(38,5),(41,4),(45,5),(46,8),(44,11),(36,18),(41,18),(47,17)],scriptWidth)
        }
        // F / A
        pen(1,1,[(9,10),(8,24),(7,41)])
        pen(1,1,[(7,11),(31,10)])
        pen(1,1,[(8,25),(25,24)])
        pen(2,1,[(5,40),(11,22),(17,10),(19,10),(25,26),(30,40)])
        pen(2,1,[(10,29),(27,28)])
        // ΔL / L₀
        pen(3,1,[(5,39),(18,12),(31,39),(5,39)])
        pen(3,2,[(8,10),(7,39),(30,39)])
        pen(4,1,[(9,10),(8,40),(28,39)])
        pen(4,1,[(42,33),(39,33),(36,37),(36,43),(38,46),(42,47),(46,44),(47,39),(46,35),(42,33)],scriptWidth)
        // mv² / r, then v² / r written from the denominator up.
        pen(1,5,[(5,16),(5,38),(6,24),(10,17),(14,16),(17,19),(17,37),(18,23),(21,17),(26,16),(29,20),(30,36),(32,37)])
        v2(1,6)
        r(2)
        r(4)
        v2(3,5)
        if let y=leadOffset {
            for i in strokes.indices {strokes[i].transform=CGAffineTransform(translationX:2*step,y:0)}
            func label(_ row:Int,_ col:Int,_ line:[(Int,Int)]) {
                pen(row,col,line.map{($0.0,$0.1+y-26)})
            }
            func sign(_ row:Int,_ col:Int) {
                label(row,col,[(9,21),(21,21),(36,20)])
                label(row,col,[(9,31),(21,31),(36,30)])
            }
            label(3,1,[(9,10),(8,24),(7,41)])
            label(3,1,[(7,11),(31,10)])
            label(3,1,[(8,25),(25,24)])
            label(3,1,[(7,40),(29,39)])
            sign(3,2)
            label(2,5,[(9,10),(8,24),(7,41)])
            label(2,5,[(7,11),(31,10)])
            label(2,5,[(8,25),(25,24)])
            sign(2,6)
            label(4,5,[(26,22),(22,17),(16,16),(11,19),(7,26),(7,32),(10,36),(15,36),(21,32),(25,25),(27,16),(25,30),(26,35),(31,36)])
            sign(4,6)
        }
        return PKDrawing(strokes:strokes)
    }
}

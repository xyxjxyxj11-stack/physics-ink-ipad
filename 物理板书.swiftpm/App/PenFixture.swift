import UIKit
import PencilKit
/// Deterministic vector strokes for an isolated device diagnostic. No user drawing.
enum PenFixture {
  static let answers=["v_{0}", "x^{2}", "F=ma", "v^{2}=v_{0}^{2}", "x_{0}=x^{2}"]
  @MainActor static func pixels() throws -> Gray {
    let rect=CGRect(x:0,y:0,width:1194,height:834)
    var image=UIImage()
    UITraitCollection(userInterfaceStyle:.light).performAsCurrent {
        image=sample().image(from:rect,scale:2304/rect.width)
    }
    guard let bitmap=image.cgImage else {throw InkError.problem("无法生成自检笔迹。")}
    return try Gray(image:bitmap)
  }
  @MainActor static func sample() -> PKDrawing {
    var strokes = [PKStroke]()
    func line(_ startX:Int, _ startY:Int, _ path:[(Int,Int)], width:CGFloat=3.4) {
      var points=[PKStrokePoint]()
      for i in 0..<path.count-1 {
        let a=path[i], b=path[i+1]
        let n=max(2,max(abs(a.0-b.0),abs(a.1-b.1))/2)
        for j in 0..<(i==path.count-2 ? n+1:n) {
          let f = CGFloat(j)/CGFloat(n)
          let p=CGPoint(x:CGFloat(startX+a.0)+f*CGFloat(b.0-a.0), y:CGFloat(startY+a.1)+f*CGFloat(b.1-a.1))
          let w=width*(0.92+0.14*sin(Double(points.count)*0.7))
          points.append(PKStrokePoint(location:p,timeOffset:Double(points.count)/240,size:CGSize(width:w,height:w),opacity:1,force:0.9,azimuth:0.5,altitude:1.2))
        }
      }
      let p=PKStrokePath(controlPoints:points,creationDate:Date(timeIntervalSinceReferenceDate: Double(strokes.count) / 2))
      strokes.append(PKStroke(ink:PKInk(.pen,color:.black),path:p,randomSeed: 17))
    }
    func v(_ x:Int,_ y:Int) {line(x,y,[(0,3),(5,9),(14,32),(18,32),(24,19),(33,2)])}
    func zero(_ x:Int,_ y:Int) {line(x,y,[(9,0),(4,1),(1,5),(0,12),(2,18),(5,21),(10,20),(14,15),(15,9),(13,4),(9,0)],width:2.8)}
    func sq(_ x:Int,_ y:Int) {line(x,y,[(0,4),(4,0),(10,-1),(14,3),(13,7),(4,17),(0,19),(16,18)],width:2.7)}
    func x(_ x:Int,_ y:Int) {line(x,y,[(0,0),(25,28)]);line(x,y,[(27,0),(1,29)])}
    func eq(_ x:Int,_ y:Int) {line(x,y,[(0,10),(26,9)]);line(x,y,[(0,20),(27,21)])}
    func f(_ x:Int,_ y:Int) {line(x,y,[(3,1),(0,39)]);line(x,y,[(0,2),(30,0)]);line(x,y,[(2,19),(23,18)])}
    func ma(_ x:Int,_ y:Int) {
       line(x,y,[(3,1),(1,28),(3,11),(8,3),(14,1),(18,6),(18,28),(19,9),(23,5),(29,2),(34,5),(35,26),(38,27)])
       line(x+47,y,[(18,6),(12,3),(7,6),(3,14),(2,22),(5,27),(11,26),(16,20),(20,12),(21,1),(20,16),(22,26),(27,25)])
    }
    v(120,80);zero(158,106)
    x(120,200);sq(154,190)
    f(120,310);eq(165,319);ma(210,320)
    v(120,450);sq(158,436);eq(202,450);v(256,450);zero(292,476);sq(295,431)
    x(120,580);zero(151,604);eq(194,583);x(243,582);sq(278,566)
    return PKDrawing(strokes: strokes)
  }

  /// Independent PencilKit fixture on 52 pt paper. Strokes 0, 1 and 2
  /// deliberately represent three separate pen lifts in the same cell.
  @MainActor static func gridSample(scriptWidth:CGFloat=1.95) -> PKDrawing {
    var strokes=[PKStroke]()
    func pen(_ row:Int,_ col:Int,_ vertices:[(Int,Int)],_ width:CGFloat=2.6) {
      var points=[PKStrokePoint]()
      for i in 1..<vertices.count {
        let a=vertices[i-1],b=vertices[i]
        let steps=max(2,max(abs(a.0-b.0),abs(a.1-b.1)))
        for j in (i==1 ? 0:1)...steps {
          let ratio=CGFloat(j)/CGFloat(steps)
          let point=CGPoint(x:CGFloat(52*col+a.0)+CGFloat(b.0-a.0)*ratio,
                            y:CGFloat(52*row+a.1)+CGFloat(b.1-a.1)*ratio)
          let w=width*(0.98+0.08*sin(Double(points.count)*0.32))
          points.append(PKStrokePoint(location:point,timeOffset:Double(points.count)/240,
            size:CGSize(width:w,height:w),opacity:1,force:0.88,azimuth:0.5,altitude:1.2))
        }
      }
      let time=Date(timeIntervalSinceReferenceDate:1_000+Double(strokes.count)/2)
      let path=PKStrokePath(controlPoints:points,creationDate:time)
      strokes.append(PKStroke(ink:PKInk(.pen,color:.black),path:path,randomSeed:UInt32(strokes.count+29)))
    }
    let squared=[(36,8),(38,5),(41,4),(45,5),(46,8),(44,11),(36,18),(41,18),(47,17)]
    // v₀²   x²
    pen(2,2,[(5,15),(9,18),(15,34),(17,37),(20,36),(24,29),(30,14)])
    pen(2,2,[(42,33),(39,33),(36,37),(36,43),(38,46),(42,47),(46,44),(47,39),(46,35),(42,33)],scriptWidth)
    pen(2,2,squared,scriptWidth)
    pen(2,3,[(6,14),(17,25),(29,38)])
    pen(2,3,[(29,14),(21,21),(6,38)])
    pen(2,3,squared,scriptWidth)
    // F = m a
    pen(4,2,[(9,10),(8,24),(7,41)])
    pen(4,2,[(7,11),(31,10)])
    pen(4,2,[(8,25),(25,24)])
    pen(4,3,[(5,21),(31,20)])
    pen(4,3,[(5,31),(31,31)])
    pen(4,4,[(5,16),(5,38),(6,24),(10,17),(14,16),(17,19),(17,37),(18,23),(21,17),(26,16),(29,20),(30,36),(32,37)])
    pen(4,5,[(24,20),(20,16),(15,16),(10,20),(7,26),(7,33),(10,37),(15,37),(20,32),(24,23),(25,15),(24,29),(25,36),(30,37)])
    // ω + Δ θ
    pen(6,2,[(10,14),(6,22),(5,29),(7,35),(10,38),(14,37),(17,32),(18,23),(18,32),(21,37),(25,38),(29,35),(31,28),(30,21),(27,14)])
    pen(6,3,[(6,26),(30,26)])
    pen(6,3,[(18,14),(18,38)])
    pen(6,4,[(5,39),(18,12),(32,39),(5,39)])
    pen(6,5,[(19,11),(14,13),(10,20),(9,30),(11,37),(15,40),(20,39),(24,34),(27,24),(26,16),(23,12),(19,11)])
    pen(6,5,[(10,26),(26,25)])
    // Chinese 十, also usable as a distinct mathematical cross in physics mode.
    pen(9,2,[(8,23),(43,22)])
    pen(9,2,[(25,8),(24,44)])
    return PKDrawing(strokes:strokes)
  }
}

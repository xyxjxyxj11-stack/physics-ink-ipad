import UIKit
import PencilKit

/// Synthetic vector strokes only. The labels below are test expectations and are
/// never sent to the app or to either recognizer.
@MainActor struct ScienceInk {
    struct Group {
        let row:Int, col:Int, label:String, strokes:[PKStroke]
        var box:CGRect {strokes.reduce(CGRect.null){$0.union($1.renderBounds)}}
    }
    typealias Path=[(Int,Int)]
    private(set) var groups=[Group]()
    private var serial=0
    private let narrow:CGFloat
    let size=CGSize(width:1194,height:834)
    init(narrow:CGFloat=2.5) {
        self.narrow=narrow
        let square=[(36,8),(38,5),(41,4),(45,5),(46,8),(44,11),(36,18),(41,18),(47,17)]
        let zero=[(42,33),(39,33),(36,37),(36,43),(38,46),(42,47),(46,44),(47,39),(46,35),(42,33)]
        let x=[[(6,14),(17,25),(29,38)],[(29,14),(21,21),(6,38)]]
        let d=[[(26,22),(22,19),(16,19),(11,22),(7,28),(7,34),(10,38),(15,39),(21,36),(24,31),(27,10),(25,35),(26,39),(29,39)]]
        let h=[[(7,11),(6,41)],[(28,10),(27,41)],[(6,26),(28,25)]]
        // A bounded integral, with its own limits and a second squared variable.
        add(1,1,"∫",[[(28,10),(26,8),(23,8),(21,10),(19,16),(16,33),(14,40),(11,44),(8,44),(5,42)]])
        add(1,1,"0",[zero],narrow)
        add(1,1,"1",[[(38,8),(42,5),(42,19)]],narrow)
        add(1,2,"x",x)
        add(1,2,"2",[square],narrow)
        add(1,3,"d",d)
        add(1,4,"x",x)
        // Distinct, independently erasable indices.
        add(3,1,"v",[[(5,15),(9,18),(15,34),(17,37),(20,36),(24,29),(30,14)]])
        add(3,1,"0",[zero],narrow)
        add(3,1,"2",[square],narrow)
        // Chemical element case must survive both rendering and copying.
        add(5,1,"H",h)
        add(5,1,"2",[square.map{($0.0,$0.1+29)}],narrow)
        add(5,2,"O",[[(17,10),(11,12),(7,17),(5,25),(6,33),(10,39),(16,41),(23,39),(28,33),(30,24),(28,17),(24,12),(17,10)]])
        // Nuclear notation. The mass number sits ABOVE the atomic number.
        isotope(1,"238","92")
        add(7,2,"U",[[(10,10),(10,28),(12,35),(16,40),(23,42),(31,41),(37,37),(40,31),(41,10)]])
        add(7,3,"→",[[(6,26),(45,25)],[(34,15),(45,25),(33,36)]])
        isotope(4,"234","90")
        add(7,5,"Th",[[(5,11),(23,10)],[(15,11),(14,40)],[(28,10),(27,41),(28,29),(31,23),(36,21),(41,22),(44,27),(44,40)]])
        add(7,6,"+",[[(10,26),(42,26)],[(26,11),(25,41)]])
        isotope(7,"4","2")
        add(7,8,"He",[[(7,11),(6,40)],[(23,10),(22,40)],[(6,25),(22,25)],[(28,31),(44,28),(43,24),(40,22),(35,22),(30,26),(28,32),(30,37),(35,40),(40,40),(45,37)]])
        // Separate differential bands.
        add(9,1,"d",d)
        add(9,2,"x",x)
        add(11,1,"∂",[[(12,12),(16,10),(21,11),(26,14),(29,20),(29,27),(26,34),(22,39),(17,41),(12,40),(8,37),(7,33),(8,28),(13,24),(19,23),(25,25),(28,29)]])
        add(11,2,"x",x)
    }
    private mutating func add(_ row:Int,_ col:Int,_ label:String,_ paths:[Path],_ width:CGFloat=2.6) {
        var strokes=[PKStroke]()
        for path in paths {
            var points=[PKStrokePoint]()
            for i in 1..<path.count {
                let a=path[i-1],b=path[i]
                let steps=max(2,max(abs(a.0-b.0),abs(a.1-b.1)))
                for j in (i==1 ? 0:1)...steps {
                    let ratio=CGFloat(j)/CGFloat(steps)
                    let location=CGPoint(x:CGFloat(52*col+a.0)+CGFloat(b.0-a.0)*ratio,
                                         y:CGFloat(52*row+a.1)+CGFloat(b.1-a.1)*ratio)
                    let w=width*(0.98+0.08*sin(Double(points.count)*0.32))
                    points.append(PKStrokePoint(location:location,timeOffset:Double(points.count)/240,
                        size:CGSize(width:w,height:w),opacity:1,force:0.88,azimuth:0.5,altitude:1.2))
                }
            }
            let date=Date(timeIntervalSinceReferenceDate:20_000+Double(serial)/2)
            let stroke=PKStrokePath(controlPoints:points,creationDate:date)
            strokes.append(PKStroke(ink:PKInk(.pen,color:.black),path:stroke,randomSeed:UInt32(100+serial)))
            serial+=1
        }
        groups.append(Group(row:row,col:col,label:label,strokes:strokes))
    }
    private mutating func isotope(_ col:Int,_ top:String,_ bottom:String) {
        let numeral:[Character:[Path]]=[
            "0":[[(5,0),(2,1),(0,5),(0,10),(2,14),(6,15),(9,12),(10,7),(9,3),(7,1),(5,0)]],
            "2":[[(0,4),(2,1),(5,0),(9,1),(10,4),(8,7),(0,15),(5,15),(10,14)]],
            "3":[[(0,2),(4,0),(8,1),(9,4),(8,6),(4,7),(8,8),(10,10),(9,13),(6,15),(2,15),(0,13)]],
            "4":[[(7,0),(0,10),(10,10)],[(8,0),(8,15)]],
            "8":[[(5,7),(1,4),(2,1),(5,0),(8,1),(9,4),(7,6),(2,9),(0,12),(2,15),(6,15),(9,14),(10,11),(8,9),(5,7)]],
            "9":[[(9,5),(7,1),(4,0),(1,2),(0,5),(2,8),(6,8),(9,5),(9,9),(7,13),(4,15),(1,14)]]
        ]
        for (s,y) in [(top,5),(bottom,32)] {
            var paths=[Path]()
            for (index,c) in s.enumerated() {
                let start=21-7*(s.count-1)+14*index
                for shape in numeral[c]! {paths.append(shape.map{(start+$0.0,y+$0.1)})}
            }
            add(7,col,s,paths,narrow)
        }
    }
    func drawing(_ include:(Group)->Bool = {_ in true})->PKDrawing {
        PKDrawing(strokes:groups.filter(include).flatMap(\.strokes))
    }
    func scan()throws {
        guard let root=Bundle.main.resourceURL?.appendingPathComponent("Assets") else {throw InkError.problem("Missing assets")}
        let math=try FormulaReader(root),ocr=try LineReader(root)
        var image=UIImage()
        UITraitCollection(userInterfaceStyle:.light).performAsCurrent {
            image=drawing().image(from:CGRect(origin:.zero,size:size),scale:2304/size.width)
        }
        guard let bitmap=image.cgImage else {throw InkError.problem("No test drawing")}
        let page=try Gray(image:bitmap)
        let scale=CGAffineTransform(scaleX:CGFloat(page.width)/size.width,y:CGFloat(page.height)/size.height)
        let levels:[UInt8]=CommandLine.arguments.contains("--thresholds") ? [185,215,235,248] : [185]
        for group in groups {
            let rect=group.box.applying(scale).integral
            let region=Box(Int(rect.minX),Int(rect.minY),Int(rect.maxX),Int(rect.maxY))
            for level in levels {
                guard let b=page.inkBox(region,below:level) else {print("Empty",group.label);continue}
                let g=page.crop(b,margin:max(3,b.height/9))
                let m=try math.read(g), t=try ocr.read(g)
                print("scan",group.row,group.col,group.label,level,b.width,b.height,m.value,m.score,t.value,t.score)
            }
        }
        fflush(stdout)
    }
}

#if !SCIENCE_SCAN_ONLY
extension ScienceInk {
    static let bands:[FormulaBand]=[
        FormulaBand(start:.init(row:1,col:1),kind:.integral),
        FormulaBand(start:.init(row:3,col:1),kind:.math),
        FormulaBand(start:.init(row:5,col:1),kind:.chemistry,count:2),
        FormulaBand(start:.init(row:7,col:1),kind:.decay),
        FormulaBand(start:.init(row:9,col:1),kind:.differential),
        FormulaBand(start:.init(row:11,col:1),kind:.partial),
        // Empty controls must never print their placeholders.
        FormulaBand(start:.init(row:13,col:1),kind:.integral,count:2,variable:.t),
        FormulaBand(start:.init(row:13,col:7),kind:.isotope),
        FormulaBand(start:.init(row:13,col:10),kind:.reaction,count:2),
        FormulaBand(start:.init(row:13,col:16),kind:.partial,variable:.custom)
    ]
}
#endif

#if !SCIENCE_SCAN_ONLY
extension ScienceInk {
    /// Independent same-height strokes for a test that replaces each letter
    /// through the real correction UI model and toggles word spacing.
    func practice(_ cols:[Int],row:Int=4)->PKDrawing {
        guard let source=groups.first(where:{$0.label=="H"}) else {return PKDrawing()}
        var result=[PKStroke]()
        for column in cols {
            for (i,s) in source.strokes.enumerated() {
                let date=s.path.creationDate.addingTimeInterval(Double(column*10+i+200))
                let path=PKStrokePath(controlPoints:Array(s.path),creationDate:date)
                let offset=CGAffineTransform(translationX:CGFloat(column-source.col)*52+7,y:CGFloat(row-source.row)*52)
                result.append(PKStroke(ink:s.ink,path:path,transform:offset,mask:nil,randomSeed:s.randomSeed+UInt32(column*10+i)))
            }
        }
        return PKDrawing(strokes:result)
    }
}
#endif

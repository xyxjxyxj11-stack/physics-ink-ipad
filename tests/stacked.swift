/// Regression checks for preserving line breaks in compact handwritten derivations.
/// Run from the project root with zsh tests/stacked.sh.
import Foundation

struct Lines {
    let name:String
    var paper:Gray
    var wanted=[Box]()
    init(_ name:String,height:Int=670,width:Int=880) {self.name=name;paper=Gray(width,height)}
    mutating func write(_ im:Gray,at x:Int,gap:Int) {
        let y=(wanted.last?.b ?? 35)+gap
        precondition(y+im.height<paper.height && x+im.width<paper.width)
        for iy in 0..<im.height {
            for ix in 0..<im.width {
                let i=(iy+y)*paper.width+x+ix
                paper.pixels[i]=min(paper.pixels[i],im.pixels[iy*im.width+ix])
            }
        }
        let q=im.inkBox(below:185)!
        wanted.append(Box(x+q.l,y+q.t,x+q.r,y+q.b))
    }
}
private func clip(_ source:Gray)->Gray {source.crop(source.inkBox(below:185)!)}
private func load(_ label:String,scaled k:CGFloat=1.0) throws -> Gray {
    let url=URL(fileURLWithPath:"tests/fixtures/"+label+".png")
    let src=clip(try Gray.decode(Data(contentsOf:url)))
    guard k != 1 else {return src}
    return clip(try src.resized(Int(CGFloat(src.width)*k),Int(CGFloat(src.height)*k)))
}
private func ink(_ seq:[(Int,Int,Gray)]) -> Gray {
    let w=seq.map{$0.0+$0.2.width}.max()!,h=seq.map{$0.1+$0.2.height}.max()!
    var plane=Gray(w,h)
    for (x,y,part) in seq {
        for j in 0..<part.height {for i in 0..<part.width {
            let k=(y+j)*w+x+i;plane.pixels[k]=min(plane.pixels[k],part.pixels[j*part.width+i])
        }}
    }
    return clip(plane)
}
private func samples() throws -> [Lines] {
    var pages=[Lines]()
    let hand=try load("h03",scaled:0.59),large=try load("h03",scaled:0.88)
    let printLaw=try load("z04",scaled:0.83)
    let accel=try load("h00",scaled:0.59),gravity=try load("h01",scaled:0.53)
    let ek=try load("h02",scaled:0.60)
    let script=try load("h05",scaled:0.60)
    let frac=try load("z09",scaled:0.66),wave=try load("z12",scaled:0.63)
    let gravitation=try load("z06",scaled:0.64),suvat=try load("z13",scaled:0.66)
    let energy=try load("z07",scaled:0.80),short=try load("h03",scaled:0.39)
    let tall=try load("z06",scaled:0.98),shortEk=try load("h02",scaled:0.32)
    // Crop the = ma continuation of F = ma, with its own left anchor.
    let continuation=clip(hand.crop(Box(hand.width/4,0,hand.width,hand.height)))
    let bar=Gray(98,3,fill:16)
    let compactFraction=ink([(11,0,script),(0,script.height+8,bar),(11,script.height+18,script)])
    for gap in [1,2,4,6,9,13,20,30] {
        for (name,content) in [
            ("laws",[(64,hand),(64,hand),(64,hand)]),
            ("derive",[(64,hand),(119,continuation),(119,continuation)]),
            ("fractions",[(65,frac),(64,wave),(63,frac)]),
            ("stackedFractions",[(111,compactFraction),(111,compactFraction)]),
            ("mixed",[(53,hand),(41,ek),(63,printLaw),(55,energy)]),
            ("multi",[(61,accel),(93,gravity),(116,ek),(80,hand)]),
            ("print",[(54,gravitation),(54,suvat),(54,energy)]),
            ("ratios",[(60,tall),(68,short),(55,shortEk)]),
            ("ratios2",[(80,short),(90,tall),(107,short)]),
            ("ratios3",[(80,short),(90,compactFraction),(107,short)]),
            ("bare",[(65,script),(63,script),(67,script)]),
            ("steps",[(43,large),(245,hand),(205,energy)])
        ] {
            var p=Lines(name+"-"+String(gap),height:gap<=4 ? 1810 : 670)
            for (x,g) in content {p.write(g,at:x,gap:gap)}
            pages.append(p)
        }
    }
    for gap in [0,-1,-3] {
        var p=Lines("touch-\(gap)")
        p.write(hand,at:64,gap:8)
        p.write(hand,at:64,gap:gap)
        p.write(hand,at:64,gap:gap)
        pages.append(p)
    }
    for gap in [0,-1,-3] {
        var p=Lines("cont-\(gap)")
        p.write(hand,at:64,gap:8)
        p.write(continuation,at:120,gap:gap)
        p.write(continuation,at:121,gap:gap)
        pages.append(p)
    }
    // Single line controls. Preserve genuine stacked expressions as one object.
    for (i,im) in [hand,accel,gravity,ek,frac,wave,gravitation,suvat,compactFraction].enumerated() {
        var p=Lines("single-\(i)")
        p.write(im,at:64,gap:11)
        pages.append(p)
    }
    return pages
}
@main struct Stacked {
    static func main() throws {
        var total=0,good=0,off=[String]()
        for p in try samples() {
            let bands=PageLayout.bands(PageLayout.clean(p.paper))
            let matching=bands.count==p.wanted.count && zip(bands,p.wanted).allSatisfy { a,b in
                abs(a.l-b.l)<=5 && abs(a.r-b.r)<=5 && abs(a.t-b.t)<=4 && abs(a.b-b.b)<=4
            }
            if matching {good+=1} else {off.append(p.name)}
            total+=1
            if CommandLine.arguments.contains("--verbose") || !matching {
                let show:([Box])->String={ $0.map{"\($0.t)..\($0.b)@\( $0.l)-\( $0.r)"}.joined(separator:" ") }
                print(matching ? "ok":"FAIL",p.name,show(p.wanted),"=>",show(bands))
            }
            if CommandLine.arguments.contains("--fixtures") {
                try p.paper.png()?.write(to:URL(fileURLWithPath:"tmp/stacked/"+p.name+".png"))
            }
        }
        print("Correct line count and positions",good,"/",total)
        if CommandLine.arguments.contains("--strict"),!off.isEmpty {throw InkError.problem("Line regression: "+off.joined(separator:", "))}
    }
}

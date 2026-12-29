// Compiles with the app Core sources. Run from project root; see handmath.sh.
import Foundation
private struct Fixture:Decodable {let id:String,file:String,style:String,expected:String}
private func exact(_ raw:String)->String {
    raw.replacingRx(#"\\(?:mathrm|operatorname|text|mathit|mathbf)\{([a-zA-Z]+)\}"#,"$1")
       .replacingRx(#"\\(?:left|right|,|;|!)"#,"").replacingOccurrences(of:" ",with:"")
       .replacingRx(#"\\[dt]frac"#,#"\\frac"#)
       .replacingRx(#"([_\^])\{([a-zA-Z0-9])\}"#,"$1$2")
}
private func hintSlope(_ g:Gray)->Double {
    let box=g.inkBox()!
    guard box.width>box.height*2 else {return 0}
    var centroids=[(Double,Double)]()
    let step=max(3,box.width/16)
    for x in stride(from:box.l,to:box.r,by:step) {
        if let b=g.inkBox(Box(x,box.t,min(x+step,box.r),box.b)) {
            centroids.append((Double(b.cx),Double(b.cy)))
        }
    }
    var slopes=[Double]()
    for a in centroids {for b in centroids where b.0-a.0>Double(box.width)/3 {
        slopes.append((b.1-a.1)/(b.0-a.0))
    }}
    guard slopes.count>3 else {return 0}
    let slope=slopes.sorted()[slopes.count/2]
    return min(0.10,max(-0.10,slope))
}
private func adjusted(_ image:Gray,slope:Double,slant:Double=0) -> Gray {
    let w=image.width,h=image.height, midX=Double(w)/2,midY=Double(h)/2
    let extX=Int(ceil(midY*abs(slant)))+1,extY=Int(ceil(midX*abs(slope)))+1
    var out=Gray(w+2*extX,h+2*extY)
    for y in 0..<out.height {for x in 0..<out.width {
        let xx=Double(x-extX),yy=Double(y-extY)
        let ix=xx-slant*(yy-midY),iy=yy+slope*(xx-midX)
        let lx=Int(ix.rounded(.down)),ly=Int(iy.rounded(.down))
        if lx<0 || ly<0 || lx>=w-1 || ly>=h-1 {continue}
        let p=ly*w+lx
        let dx=ix-Double(lx),dy=iy-Double(ly)
        let l=Double(image.pixels[p])*(1-dx)+Double(image.pixels[p+1])*dx
        let u=Double(image.pixels[p+w])*(1-dx)+Double(image.pixels[p+w+1])*dx
        out.pixels[y*out.width+x]=UInt8(clamping:Int(l*(1-dy)+u*dy))
    }}
    return out
}
@main struct HandBench {
    static func main() async throws {
        let root=URL(fileURLWithPath:CommandLine.arguments.contains("--custom") ? "tmp/handmath/custom" :
                     CommandLine.arguments.contains("--ial") ? "tmp/handmath/ial":"tmp/handmath")
        let base=URL(fileURLWithPath:"物理板书.swiftpm/Assets")
        let list=try JSONDecoder().decode([Fixture].self,from:Data(contentsOf:root.appendingPathComponent("cases.json")))
        let engine=PageEngine(assets:base)
        if !CommandLine.arguments.contains("--sweep") || CommandLine.arguments.contains("--engine") {
            print("name\texpected\tactual\tmatch\tbands\titems\tflagged\tocr\tmilliseconds")
            for item in list {
                let g=try Gray.decode(Data(contentsOf:root.appendingPathComponent(item.file)))
                let t=Date()
                let p=try await engine.parse(g)
                let ms=Int(Date().timeIntervalSince(t)*1000)
                let items=Array(p.rows.joined())
                let value=items.map{$0.kind == .ink ? "[ink]" : ($0.kind == .text ? "T:"+$0.text : $0.latex)}.joined(separator:"|")
                let same=exact(value)==exact(item.expected)
                let ocr=items.map{$0.text}.joined(separator:"|")
                print([item.id,item.expected,value,same ? "1":"0",String(p.rows.count),String(items.count),String(p.reviewCount),ocr,String(ms)].joined(separator:"\t"))
                fflush(stdout)
            }
            return
        }
        let line=try LineReader(base),equations=try FormulaReader(base)
        print("name\texpected\tstyle\tvariant\tvalue\tmatch\trank\tscore\tlowest\thint\tslope")
        for item in list {
            let page=try Gray.decode(Data(contentsOf:root.appendingPathComponent(item.file)))
            let box=page.inkBox()!,g=page.crop(box,margin:max(2,box.height/10))
            let hint=try line.read(g).value
            let slope=hintSlope(g)
            let aligned=adjusted(g,slope:slope)
            let tests:[(String,Gray,Double)]=[
                ("tight",g,0),("small",g,0.045),("mid",g,0.085),("wide",g,0.15),("wider",g,0.23),
                ("deskew",aligned,0),("aligned",aligned,0.055),("deslant",adjusted(g,slope:slope,slant:0.10),0.025),
                ("stretch",try g.resized(g.width,Int(Double(g.height)*1.18)),0.025)]
            for (label,im,margin) in tests {
                let read=try equations.read(im,margin:Int((Double(box.height)*margin).rounded()))
                let v=Physics.refine(Physics.tidy(read.value),evidence:hint,assist:true).0
                let same=exact(v)==exact(item.expected)
                let rank=Physics.rank(read,hint)
                let row=[item.id,item.expected,item.style,label,v,same ? "1":"0",String(rank),String(read.score),String(read.lowest),hint,String(slope)]
                print(row.joined(separator:"\t"))
            }
            fflush(stdout)
        }
    }
}

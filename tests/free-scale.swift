// Geometry is checked independently of the model's choice of glyph.
import Foundation
import ImageIO

@main struct FreeScaleTests {
    private static func glyph(_ ch:Character,_ h:Int,font:String="HelveticaNeue",skew:CGFloat=0)throws->Gray {
        guard let path=GreekFixtures.path(ch,GreekFixtures.font(font)) else {
            throw InkError.problem("No local glyph for "+String(ch))
        }
        let source=try GreekFixtures.raster(path,cap:132,skew:skew)
        let ink=source.crop(source.inkBox(below:185)!)
        let sample=try ink.resized(max(1,ink.width*h/ink.height),h)
        return sample.crop(sample.inkBox(below:185)!)
    }
    private static func arrange(_ samples:[Gray],gaps:[Int],offset:[Int])->(Gray,[Box]) {
        let base=samples.map(\.height).max()!+60
        let width=samples.reduce(40){$0+$1.width}+gaps.reduce(0,+)
        var page=Gray(width,base+60),x=20,boxes=[Box]()
        for (i,image) in samples.enumerated() {
            let y=base-image.height+offset[i]
            let box=Box(x,y,x+image.width,y+image.height)
            page.replace(box,from:image,x:0,y:0)
            boxes.append(box)
            x+=image.width+(i<gaps.count ? gaps[i]:0)
        }
        return (page,boxes)
    }
    private static func pixels(_ page:InkPage,_ input:Gray)->[Box] {
        page.rows.joined().map { f in
            let r=f.frame.applying(.init(scaleX:CGFloat(input.width),y:CGFloat(input.height)))
            return Box(Int(r.minX.rounded()),Int(r.minY.rounded()),Int(r.maxX.rounded()),Int(r.maxY.rounded()))
        }
    }
    private static func require(_ ok:Bool,_ name:String) throws {
        if !ok {throw InkError.problem(name)}
    }
    static func main() async throws {
        let engine=PageEngine(assets:URL(fileURLWithPath:"物理板书.swiftpm/Assets"))
        var positive=0,negative=0
        func check(_ samples:[Gray],_ gaps:[Int],_ offsets:[Int],_ label:String,split:Bool=false)throws {
            let (page,boxes)=arrange(samples,gaps:gaps,offset:offsets)
            guard let all=page.inkBox(below:185) else {throw InkError.problem(label)}
            let got=FreeScale.split(page,parts:[all])
            try require(got==(split ? boxes:[all]),"\(label) wanted \(split ? boxes:[all]), got \(got)")
            if split {positive+=1} else {negative+=1}
        }
        // Large and small bodies, both writing orders, different baselines.
        for (ch,font):(Character,String) in [("A","HelveticaNeue"),("8","ArialMT"),
                                            ("A","ChalkboardSE-Regular"),("物","STHeitiSC-Light")] {
            for height in [60,100,150] {
                let large=try glyph(ch,height,font:font)
                let small=try glyph(ch,height/3,font:font,skew:0.06)
                let same=try glyph(ch,3*height/4,font:font)
                for shift in [-height/20,0,height/20] {
                    try check([small,large],[height*2/3],[shift,0],"small then large \(font) \(ch) \(height)",split:true)
                    try check([large,small],[height*2/3],[0,shift],"large then small \(font) \(ch) \(height)",split:true)
                }
                try check([same,large],[height],[0,0],"comparable heights")
                try check([large,small],[height/4],[0,0],"close lettering")
                try check([large,small],[height*2/3],[0,-height/3],"raised suffix")
                try check([large,small],[height*2/3],[0,height/5],"dropped suffix")
            }
        }
        let a=try glyph("A",117),little=try glyph("A",35)
        let eight=try glyph("8",183),tiny=try glyph("8",35)
        let dot=try glyph(".",34),two=try glyph("2",43)
        try check([dot,eight],[100],[0,0],"decimal point")
        try check([tiny,Gray(2,2,fill:0),eight],[48,50],[0,0,0],"tiny decimal point")
        try check([a,two],[65],[0,-53],"superscript")
        try check([a,two],[70],[0,22],"subscript")
        try check([little,a,little],[100,100],[0,0,0],"mixed triple",split:true)
        let force=try Array("Force").map{try glyph($0,$0=="F" ? 88:60)}
        try check(force,[6,7,5,6],[0,0,0,0,0],"English word")
        let han=try glyph("物",112,font:"STHeitiSC-Light")
        try check([han],[],[0],"Han radicals")
        let smallTop=try glyph("a",36),smallBase=try glyph("b",36)
        var stack=Gray(92,109)
        for (i,image) in [smallTop,Gray(92,4,fill:0),smallBase].enumerated() {
            let left=(stack.width-image.width)/2,top=[0,51,73][i]
            stack.replace(Box(left,top,left+image.width,top+image.height),from:image,x:0,y:0)
        }
        try check([little,stack],[94],[0,0],"ruled fraction")
        try check([stack,little],[94],[0,0],"fraction before text")
        for mark in ["h05","z02","z06","z07","z09","z12","z13","z14"] {
            let src=try Gray.decode(Data(contentsOf:URL(fileURLWithPath:"tests/fixtures/"+mark+".png")))
            let b=src.inkBox(below:185)!
            try require(FreeScale.split(src,parts:[b])==[b],"formula split "+mark)
            negative+=1
        }
        print("PASS",positive,"different sizes and",negative,"controls")
        let (pair,expected)=arrange([little,a,tiny,eight],gaps:[100,300,100],offset:[0,0,0,0])
        for assist in [true,false] {
            let parsed=try await engine.parse(pair,assist:assist)
            try require(pixels(parsed,pair)==expected,"page-level size split \(pixels(parsed,pair))")
            try require(parsed.rows.joined().allSatisfy{!$0.source.isEmpty},"missing original ink")
            print("PASS original boxes with assist",assist,parsed.plain)
        }
        // Optionally run against the combined 2400 x 500 specimen with
        // Force and an indexed equation to the right of the four sizes.
        if let arg=CommandLine.arguments.dropFirst().first {
            let url=URL(fileURLWithPath:arg)
            let image=CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(url as CFURL,nil)!,0,nil)!
            for size in [2400,2304,1600,1200,960,768,600] {
                let input=try Gray(image:image,maxSide:size)
                let clean=PageLayout.clean(input)
                let original=PageLayout.parts(clean,clean.inkBox(below:185)!,gap:0.36)
                let result=try await engine.parse(input)
                try require(original.count==8 && pixels(result,input)==original,"specimen at \(size) got \(pixels(result,input))")
                print("PASS specimen",size,original.map(\.height),result.plain)
            }
        }
    }
}

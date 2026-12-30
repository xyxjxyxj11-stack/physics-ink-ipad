import Foundation

/// Locate valleys between glyphs on the original page. Pixel coordinates are
/// never rotated and no recognized position is inferred from page orientation.
enum CharacterLayout {
    static func cells(_ g:Gray, _ box:Box, count:Int, vertical:Bool)->[Box] {
        guard count>=2,count<=64,box.width>0,box.height>0,g.bounds.shared(box)==box else {return []}
        let start=vertical ? box.t:box.l, length=vertical ? box.height:box.width
        let span=vertical ? box.width:box.height
        let pitch=Double(length)/Double(count)
        guard pitch>5 else {return []}
        var density=[Int](repeating:0,count:length)
        for y in box.t..<box.b {
            let offset=y*g.width
            for x in box.l..<box.r where g.pixels[offset+x]<185 {
                density[(vertical ? y:x)-start]+=1
            }
        }
        var breaks=[0]
        for i in 1..<count {
            let ideal=Double(i)*pitch
            let lo=max((breaks.last ?? 0)+max(3,Int(pitch*0.47)),Int(ideal-pitch*0.32))
            let hi=min(length-2,Int(ideal+pitch*0.32))
            guard lo<=hi else {return []}
            var best=Double.greatestFiniteMagnitude,edge=lo
            for j in lo...hi {
                let densityCost=Double(2*density[j]+density[j-1]+density[j+1])/Double(span*4)
                let posCost=abs(Double(j)-ideal)/pitch
                let cost=densityCost+0.19*posCost
                if cost<best {edge=j;best=cost}
            }
            guard density[edge]*10<=max(span*3,30) else {return []}
            breaks.append(edge)
        }
        breaks.append(length)
        var tiles=[Box]()
        for i in 0..<count {
            let p=start+breaks[i],q=start+breaks[i+1]
            let region=vertical ? Box(box.l,p,box.r,q):Box(p,box.t,q,box.b)
            guard let ink=g.inkBox(region,below:185),ink.area>5 else {return []}
            tiles.append(region)
        }
        return tiles
    }

    /// Build a horizontal recognition-only strip from top-to-bottom glyphs.
    /// This never becomes the output frame.
    static func columnStrips(_ g:Gray,_ box:Box,measuredCount:Int?=nil) throws -> [(Int,Gray)] {
        let ratio=Double(box.height)/Double(max(box.width,1))
        guard ratio>=1.48,ratio<28,box.width>=12 else {return []}
        let n=max(2,Int(ratio.rounded()))
        var samples=[(Int,Gray)]()
        var counts=[n,n-1,n+1]
        if let measuredCount,!counts.contains(measuredCount) {counts.append(measuredCount)}
        for count in counts where count>=2 && count<=24 {
            let shape=ratio/Double(count)
            guard shape>0.66,shape<1.48 || count==measuredCount else {continue}
            let tiles=cells(g,box,count:count,vertical:true)
            if tiles.count != count {continue}
            // A measured Latin column may include a narrow I, i or l.
            let minWidth = count==measuredCount ? max(2,box.width/13):max(3,Int(Double(box.width)*0.22))
            var strip=Gray(count*54+6,60),valid=true
            for (k,tile) in tiles.enumerated() {
                guard let ink=g.inkBox(tile,below:185),ink.height>=max(3,Int(Double(tile.height)*0.22)),
                    ink.width>=minWidth else {valid=false;break}
                let f=48.0/Double(max(ink.width,ink.height))
                let w=max(1,Int(Double(ink.width)*f)),h=max(1,Int(Double(ink.height)*f))
                let crop=try g.crop(ink).resized(w,h)
                let a=k*54+(54-w)/2+3,b=(60-h)/2
                for y in 0..<h {for x in 0..<w {
                    strip.pixels[(y+b)*strip.width+a+x]=crop.pixels[y*w+x]
                }}
            }
            if valid {samples.append((count,strip))}
        }
        return samples
    }
    /// Fixed-width Han tiles leave large gaps around I, i and l. Repack
    /// the same ink for a Latin-only second read, keeping the vertical
    /// positions of the dot and stem inside each tile.
    static func compactColumn(_ strip:Gray,count:Int)->Gray? {
        guard (2...24).contains(count),strip.width==count*54+6,strip.height==60 else {return nil}
        var packed=Gray(strip.width,strip.height),left=4
        for i in 0..<count {
            let band=Box(3+i*54,0,3+(i+1)*54,60)
            guard let mark=strip.inkBox(band,below:220),mark.width<=48 else {return nil}
            packed.replace(Box(left,0,left+mark.width,60),from:strip,x:mark.l,y:0)
            left+=mark.width+4
        }
        return packed.crop(Box(0,0,left,60))
    }
    static func glyphs(_ f:Fragment,on page:Gray)->[Fragment] {
        let vertical=f.vertical==true
        guard f.kind == .text, (2...42).contains(f.text.count),
              (vertical || f.text.allSatisfy({String($0).hasHan})) else {return [f]}
        let logical=f.frame.applying(.init(scaleX:CGFloat(page.width),y:CGFloat(page.height)))
        let box=page.bounds.shared(Box(Int(logical.minX.rounded()),Int(logical.minY.rounded()),
                                       Int(logical.maxX.rounded()),Int(logical.maxY.rounded())))
        let array=Array(f.text)
        let tiles=cells(page,box,count:array.count,vertical:vertical)
        guard tiles.count==array.count else {return [f]}
        var result=[Fragment]()
        for (ch,cell) in zip(array,tiles) {
            guard let tight=page.inkBox(cell,below:193) else {return [f]}
            var part=f;part.id=UUID()
            part.text=String(ch);part.vertical=nil
            if vertical {
                part.columnID=f.columnID ?? f.id
                part.columnWord=f.id
            }
            // Segmentation boxes include the whitespace up to the next
            // glyph. Only the original visible ink determines print size.
            part.frame=tight.rect.applying(.init(scaleX:1/CGFloat(page.width),y:1/CGFloat(page.height)))
            part.inkFrame=part.frame
            part.source=page.crop(tight,margin:max(2,min(tight.width,tight.height)/9)).png() ?? Data()
            result.append(part)
        }
        // A short, round mark in a column of numbers can be a lowercase o.
        // Keep the text and geometry intact. Mark only that glyph for review.
        if vertical,f.cell==nil,f.note.isEmpty,array.count>=3,array.contains("0"),
           array.allSatisfy({$0.isASCII && $0.isNumber}),
           let tallest=result.map({$0.frame.height}).max() {
            for i in result.indices where array[i]=="0" && result[i].frame.height*5<=tallest*4+1e-7 {
                result[i].note="这个圆比其他数字矮，请核对 0 和字母 o"
            }
        }
        return result
    }
}

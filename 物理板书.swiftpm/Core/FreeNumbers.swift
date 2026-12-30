import Foundation

/// Free writing only. A replacement changes the text, never the bounds or
/// the source image. Do not assume a pitch or cut across touching strokes.
enum FreeNumbers {
    // Keep small pen taps. General page segmentation discards tiny components.
    private static func marks(_ image:Gray,_ ink:Box)->[Box] {
        var start:Int?,parts=[Box]()
        for x in ink.l...ink.r {
            if x<ink.r,image.inkBox(Box(x,ink.t,x+1,ink.b),below:185) != nil {
                if start==nil {start=x}
            } else if let left=start {
                guard let part=image.inkBox(Box(left,ink.t,x,ink.b),below:185),
                      part.area>=4,parts.count<20 else {return []}
                parts.append(part)
                start=nil
            }
        }
        return parts
    }

    private static func decimal(_ image:Gray,_ point:Box,_ a:Box,_ b:Box)->Bool {
        let short=min(point.width,point.height),long=max(point.width,point.height)
        guard short>=2,short*4>=long*3,long*4<=min(a.height,b.height),
              [a,b].allSatisfy({abs($0.b-point.b)*5<=$0.height && (point.cy-$0.cy)*4>=$0.height}),
              image.pixels[point.cy*image.width+point.cx]<185 else {return false}
        var dark=0
        for y in point.t..<point.b {
            for x in point.l..<point.r where image.pixels[y*image.width+x]<185 {dark+=1}
        }
        return 2*dark>=point.area
    }

    /// Preserve the height of a single, compact dot between numbers. The
    /// same mark may mean multiplication or a raised decimal separator.
    /// Output the mark as written, without evaluating either interpretation.
    private static func middleDot(_ image:Gray,_ boxes:[Box],line:Reading,item:Fragment,reader:LineReader)throws->String? {
        guard item.kind == .text,line.score>=0.82,line.lowest>=0.50,
              (3...17).contains(boxes.count) else {return nil}
        let token=line.value.tight
        guard token.hasRx(#"^[0-9]{1,14}(?:[.:][0-9]{1,14})?$"#) else {return nil}
        let numbers=token.filter(\.isNumber)
        guard numbers.count+1==boxes.count,
              let index=boxes.indices.min(by:{boxes[$0].height<boxes[$1].height}),
              index>0,index<boxes.count-1 else {return nil}
        let dot=boxes[index],a=boxes[index-1],b=boxes[index+1]
        let h=min(a.height,b.height),w=max(dot.width,dot.height)
        guard h>=14,min(dot.height,dot.width)>=2,w*10<=3*h,
              min(dot.height,dot.width)*3>=w*2,
              dot.l-a.r<=h,b.l-dot.r<=h,
              [a,b].allSatisfy({abs($0.cy-dot.cy)*6<=$0.height}),
              boxes.enumerated().allSatisfy({k,g in
                  k==index || (g.height*3>=h*2 && g.height*2<=h*3 && abs(g.cy-dot.cy)*5<=h)
              }) else {return nil}
        for y in dot.t..<dot.b {
            guard image.inkBox(Box(dot.l,y,dot.r,y+1),below:185) != nil else {return nil}
        }
        var ink=0
        for y in dot.t..<dot.b {
            for x in dot.l..<dot.r where image.pixels[y*image.width+x]<185 {ink+=1}
        }
        guard ink*2>=dot.area else {return nil}
        let left=String(numbers.prefix(index)),right=String(numbers.dropFirst(index))
        if token==numbers {
            guard line.score>=0.97,line.lowest>=0.8 else {return nil}
            if item.latex.tight != left+#"\cdot"#+right {
                guard min(dot.height,dot.width)>=3 else {return nil}
                let clean=boxes.enumerated().compactMap{$0.offset==index ? nil:$0.element}
                let second=try check(image,clean,height:h,point:nil,reader:reader)
                guard second.score>=0.98,second.lowest>=0.92,second.value.tight==numbers else {return nil}
            }
        } else if token != left+"."+right && token != left+":"+right {return nil}
        return left+"·"+right
    }

    // Repack only the temporary OCR input. A small physical dot can disappear
    // at model resolution. Enlarge its own pixels, never synthesize a mark.
    private static func check(_ image:Gray,_ boxes:[Box],height:Int,point:Int?,reader:LineReader)throws->Reading {
        let pad=max(2,height/7),size=max(2,height/9)
        var pieces=[Gray]()
        for (i,b) in boxes.enumerated() {
            let tile=image.crop(b)
            if point==i,max(b.width,b.height)<size {
                let scale=Double(size)/Double(max(b.width,b.height))
                pieces.append(try tile.resized(Int((Double(b.width)*scale).rounded()),
                                               Int((Double(b.height)*scale).rounded())))
            } else {pieces.append(tile)}
        }
        let h=pieces.map(\.height).max()!
        var line=Gray(pieces.reduce(pad){$0+$1.width+pad},h+2*pad),x=pad
        for piece in pieces {
            line.replace(Box(x,h+pad-piece.height,x+piece.width,h+pad),from:piece,x:0,y:0)
            x+=piece.width+pad
        }
        return try reader.read(line)
    }

    static func refine(_ item:inout Fragment,image:Gray,ink:Box,line:Reading,reader:LineReader)throws {
        guard item.kind != .ink,item.cell==nil,item.role==nil,!item.inColumn,
              (2...26).contains(line.value.count),line.score>=0.82,line.lowest>=0.50,
              line.value.first?.isNumber==true else {return}
        let token=line.value.tight
        let boxes=marks(image,ink)
        if let middle=try middleDot(image,boxes,line:line,item:item,reader:reader) {
            item.text=middle
            item.note="点在数字中部，按原位置保留为 ·"
            return
        }
        guard line.score>=0.90,token.hasRx(#"^[0-9]{1,14}(?:\.[0-9]{1,10})?[A-Za-z]{0,2}$"#) else {return}
        let number=String(token.prefix{!$0.isLetter}),suffix=String(token.dropFirst(number.count))
        let n=boxes.count-suffix.count
        guard n>=number.count,n<=number.count+1,n>=1 else {return}
        let heights=boxes.prefix(n).map(\.height).sorted()
        let h=heights[n/2]
        guard h>=12 else {return}
        var point:Int?
        for i in 0..<n {
            let b=boxes[i]
            if b.height*3<h {
                guard point==nil,i>0,i<n-1,decimal(image,b,boxes[i-1],boxes[i+1]) else {return}
                point=i
            } else {
                guard b.height*3>=h*2,b.height*2<=h*3,b.width*2<=b.height*3 else {return}
            }
            // Retain visibly separated values, including grouped figures.
            if i>0,(b.l-boxes[i-1].r-1)*5>2*h {return}
        }
        let feet=boxes.prefix(n).map(\.b)
        guard let low=feet.min(),let high=feet.max(),(high-low)*4<=h else {return}
        var value=number,restored=false
        if let point {
            if n==number.count+1,!number.contains(".") {
                value.insert(".",at:value.index(value.startIndex,offsetBy:point))
                restored=true
            } else if n != number.count || Array(number)[point] != "." {return}
        } else if n != number.count || number.contains(".") {return}
        if !suffix.isEmpty {
            // Measure the gap to a baseline suffix. Leave raised or lowered
            // letters to the formula reader, and preserve separate units.
            guard (boxes[n].l-boxes[n-1].r)*3>=h,
                  boxes[n...].allSatisfy({$0.height*2>=h && $0.height*2<=3*h && abs($0.b-high)*3<=h}),
                  suffix.count<2 || (boxes[n+1].l-boxes[n].r)*3<=h else {return}
            let separated=line.value.hasRx(#"[A-Za-z]\s+[A-Za-z]$"#)
            value+=" "+(separated ? suffix.map(String.init).joined(separator:" "):suffix)
        }
        guard value != item.value,restored || line.lowest>=0.57 else {return}
        if item.kind == .formula || restored {
            // Verify every isolated digit before changing a formula or
            // restoring a mark. Never borrow a digit from the other model.
            let missed=restored && item.kind == .text
            guard !item.latex.contains("="),missed || line.score>=0.96 else {return}
            for (i,ch) in value.prefix(n).enumerated() where ch != "." {
                let b=boxes[i]
                let read=try reader.read(image.crop(b,margin:max(3,b.height/9)))
                guard read.value==String(ch),read.score>=0.76 else {return}
            }
            let confirmed=try check(image,boxes,height:h,point:point,reader:reader)
            guard confirmed.value.tight==value.tight,confirmed.score>=0.95,confirmed.lowest>=0.80 else {return}
            // With weak first-pass evidence, accept a decimal only if every
            // character is independently clear in the reassembled strip.
            if line.score<0.96 || line.lowest<0.57 {
                guard confirmed.score>=0.99,confirmed.lowest>=0.95 else {return}
            }
            item.note=restored ? "核对细小的小数点":"核对数字和公式"
            item.kind = .text
            item.latex=""
        }
        item.text=value
    }
}

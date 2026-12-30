import Foundation

extension FreeStacks {
    /// One unlabelled stack with exactly three isolated symbols. Reading
    /// top to bottom gives their order but not the order of the divisions.
    static func refineNested(_ item:inout Fragment,image:Gray,box:Box,words:LineReader,math:FormulaReader) throws {
        let tex=item.latex
        guard item.kind == .formula,item.cell==nil,tex.hasPrefix(#"\frac{"#),tex.count<=32,
              box.width>=26,box.height>=48,box.height>box.width else {return}
        func fraction(_ a:String,_ b:String)->String {"\\frac{"+a+"}{"+b+"}"}
        let old=tex.replacingOccurrences(of:#"\frac"#,with:"").filter{$0.isLetter || $0.isNumber}.map(String.init)
        if old.count==2 {
            guard tex==fraction(old[0],old[1]) else {return}
        } else {
            guard old.count==3 else {return}
            let lower=fraction(old[1],old[2])
            guard tex==fraction(fraction(old[0],old[1]),old[2]) ||
                  tex==fraction(old[0],lower) || tex==fraction(old[0],"-"+lower) else {return}
        }
        var rows=[Box](),start:Int?
        for y in box.t...box.b {
            if y<box.b,image.inkBox(Box(box.l,y,box.r,y+1),below:185) != nil {
                if start==nil {start=y}
            } else if let t=start {
                guard rows.count<5,let b=image.inkBox(Box(box.l,t,box.r,y),below:185) else {return}
                rows.append(b);start=nil
            }
        }
        guard rows.count==5 else {return}
        let top=rows[1].width<rows[3].width
        let inner=top ? rows[1]:rows[3],outer=top ? rows[3]:rows[1]
        let symbols=[rows[0],rows[2],rows[4]],i=top ? 0:1,j=top ? 2:0
        let heights=symbols.map(\.height),short=heights.min()!,tall=heights.max()!
        guard short>=12,short*2>=tall,inner.width>=16,
              outer.width==box.width,outer.width*5>=inner.width*7,
              abs(inner.cx-outer.cx)*6<=outer.width,abs(symbols[j].cx-outer.cx)*5<=outer.width,
              symbols[j].width*3<outer.width*2,
              [symbols[i],symbols[i+1]].allSatisfy({abs($0.cx-inner.cx)*5<=inner.width && $0.width*6<=inner.width*5}),
              zip(rows,rows.dropFirst()).allSatisfy({($1.t-$0.b)*3<=tall*2}),
              symbols.allSatisfy({$0.width>=4 && $0.width*2<3*$0.height && PageLayout.parts(image,$0,gap:0.01)==[$0]})
              else {return}
        // Require a single continuous stroke across every column. Reject
        // separate minus signs, pairs of parallel lines and dotted leaders.
        for rule in [inner,outer] {
            guard rule.height*5<=rule.width,rule.height*2<short else {return}
            for x in rule.l..<rule.r {
                var ink=false,ended=false
                for y in rule.t..<rule.b {
                    if image.pixels[y*image.width+x]<185 {
                        if ended {return}
                        ink=true
                    } else if ink {ended=true}
                }
                if !ink {return}
            }
        }
        func crop(_ q:Box)->Gray {image.crop(q,margin:max(2,q.height/10))}
        var atoms=[String]()
        for q in symbols {
            let letter=try words.read(crop(q))
            guard letter.score>=0.93,letter.value.hasRx(#"^[0-9A-Za-z]$"#) else {return}
            atoms.append(letter.value)
        }
        // Only discard a suspected extra dash when the main rule itself
        // contradicts the parsed grouping and all three symbols agree.
        guard !tex.contains("-") || (top && atoms==old) else {return}
        let sub=fraction(atoms[i],atoms[i+1])
        let result=top ? fraction(sub,atoms[j]):fraction(atoms[j],sub)
        guard result != tex else {return}
        if old.count==2 || top != tex.hasPrefix(#"\frac{\frac{"#) {
            item.note="分数线与识别层次不一致，请核对内外分式和变量"
        }
        let cut=crop(symbols[i].joined(inner).joined(symbols[i+1]))
        let part=try math.read(cut)
        guard part.score>=0.92,Physics.tidy(part.value)==sub else {return}

        // Never infer a letter or change case from an isolated symbol.
        // A missed digit needs agreement between the local readings.
        if old.count==2 {
            guard let missing=atoms.indices.first(where:{k in
                var check=atoms;check.remove(at:k)
                return old==check && atoms[k].first?.isNumber==true
            }) else {return}
            if missing==j {
                let outerSymbol=try math.read(crop(symbols[j]))
                guard outerSymbol.score>0.80,GridReader.shortMath(outerSymbol.value)==atoms[j] else {return}
            }
        } else if old != atoms {
            // A straight top stroke can be a genuine Z. Require a rounded
            // top, a separate digit reading and two agreeing subfractions.
            let changed=atoms.indices.filter{old[$0] != atoms[$0]}
            guard changed.count==1,let k=changed.first,k != j,
                  old[k].lowercased()=="z",atoms[k]=="2" else {return}
            let glyph=symbols[k]
            guard let cap=image.inkBox(Box(glyph.l,glyph.t,glyph.r,glyph.t+glyph.height/7),below:185),
                  cap.width*10<glyph.width*9 else {return}
            let digit=try math.read(crop(symbols[k])),retry=try math.read(cut,margin:max(2,cut.height/24))
            guard digit.score>=0.90,GridReader.shortMath(digit.value)==atoms[k],
                  retry.score>=0.95,Physics.tidy(retry.value)==sub else {return}
        }
        guard Physics.valid(result) else {return}
        item.latex=result
        item.note="已按长分数线排版，请核对内外分式和变量大小写"
    }
}

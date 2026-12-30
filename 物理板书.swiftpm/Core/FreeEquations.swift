import Foundation

/// Geometric and OCR checks on unruled equations at their original location.
enum FreeEquations {
    /// The horizontal strip exists only for OCR. Each upright symbol keeps
    /// its own source, frame and correction target in the original column.
    static func upright(_ page:Gray,rows:[Box],words:LineReader,math:FormulaReader) throws -> [Fragment]? {
        guard let first=rows.first,rows.count<=7,
              let marks=PageLayout.uprightRelation(page,rows.dropFirst().reduce(first){$0.joined($1)}),
              let h=marks.map(\.height).max() else {return nil}
        let gap=max(2,h/6)
        var strip=Gray(marks.reduce(gap){$0+$1.width+gap},h+2*gap),x=gap
        for (i,b) in marks.enumerated() {
            let y=gap+(i==1 ? (h-b.height)/2:h-b.height)
            strip.replace(Box(x,y,x+b.width,y+b.height),from:page,x:b.l,y:b.t)
            x+=b.width+gap
        }
        let read=try words.read(strip),value=read.value.tight
        guard read.score>0.97,read.lowest>0.90,value.count==marks.count,
              value.hasRx(#"^[A-Za-z]=(?:[A-Za-z]{1,4}|[0-9]{1,4})$"#),
              // Without a baseline reference, a row of straight strokes or
              // circles cannot establish whether it is numeric or alphabetic.
              !value.dropFirst(2).allSatisfy({"Il1Oo0".contains($0)}) else {return nil}
        let column=UUID(),scale=CGAffineTransform(scaleX:1/CGFloat(page.width),y:1/CGFloat(page.height))
        var result=[Fragment](),confirmed=true
        for (c,b) in zip(value,marks) {
            let crop=page.crop(b,margin:max(2,b.height/10))
            if c != "=" {
                let single=try words.read(crop)
                if single.value.hasHan && single.score>0.85 {return nil}
                if single.value.tight != String(c) || single.score<=0.92 {confirmed=false}
            }
            result.append(Fragment(kind:.formula,text:"",latex:String(c),note:c=="=" ? "核对竖式等号和变量":"",
                                   source:crop.png() ?? Data(),frame:b.rect.applying(scale),vertical:true,
                                   columnID:column,columnWord:column))
        }
        if !confirmed {
            let equation=try math.read(strip,margin:gap)
            guard equation.score>0.90,equation.lowest>0.75,Physics.tidy(equation.value)==value else {return nil}
        }
        return result
    }

    static func refine(_ item:inout Fragment,image:Gray,box:Box,line:Reading,
                       words:LineReader,math:FormulaReader) throws {
        guard item.kind == .formula,item.cell==nil,item.latex.count<=48 else {return}
        let tex=item.latex,hint=line.value.tight
        func crop(_ b:Box)->Gray {image.crop(b,margin:max(2,b.height/10))}
        func pieces()->[Box] {PageLayout.parts(image,box,gap:0.012)}
        func replace(_ answer:String,_ reason:String) {
            guard tex != answer,Physics.valid(answer) else {return}
            item.latex=answer
            item.note=reason
        }

        if tex.contains("frac") {
            if let checked=try verifiedRatio(tex,image:image,box:box,words:words,math:math) {
                replace(checked,"按分数线上下的独立笔迹核对字母和大小写")
            }
            return
        }

        // One non-case substitution in a short, simple product. Match the
        // line reading, both RHS readers and the actual disputed character.
        if tex.contains("=") {
            guard tex != hint,tex.count==hint.count,line.score>0.90,
                  tex.hasRx(#"^[A-Za-z]=[A-Za-z]{2,4}$"#),
                  hint.hasRx(#"^[A-Za-z]=[A-Za-z]{2,4}$"#) else {return}
            let a=Array(tex),b=Array(hint)
            let changes=a.indices.filter{a[$0] != b[$0]}
            guard changes.count==1,let k=changes.first,k>=2,
                  a[k].lowercased() != b[k].lowercased() else {return}
            let boxes=pieces()
            guard boxes.count==a.count,GridReader.operatorSign(image,boxes[1])=="=",
                  boxes.dropFirst(2).allSatisfy({$0.height*2>=box.height}) else {return}
            let rhs=crop(boxes.dropFirst(3).reduce(boxes[2]){$0.joined($1)})
            let target=String(hint.dropFirst(2)),joined=try words.read(rhs)
            guard joined.value.tight==target,joined.score>=0.93 else {return}
            let letter=try words.read(crop(boxes[k]))
            guard letter.value==String(b[k]),letter.score>=0.93 else {return}
            let symbol=try math.read(rhs)
            guard symbol.score>=0.70,EquationSpelling.key(symbol.value)==target else {return}
            replace(hint,"按右侧独立笔迹核对 "+String(b[k])+" 和 "+String(a[k]))
            return
        }

        // An isolated integral, one integrand and a differential have four
        // independent ink columns. Never infer limits from the integrand.
        if tex.hasPrefix(#"\int"#),hint.hasPrefix("∫"),line.score>=0.75 {
            guard let head=tex.range(of:#"^\\int(?:\\limits)?(?:_\{[0-9]{1,2}\}\^\{(?:[0-9]{1,2}|[A-Za-z]|[0-9][a-z]{2,6})\})?"#,options:.regularExpression) else {return}
            let old=String(tex[head.upperBound...]).tight
            guard old.hasRx(#"^(?:[0-9A-Za-z]|\\times)(?:\\times|\\int)?[A-Za-z]{1,3}$"#) else {return}
            let shapes=pieces()
            if let body=try integralBody(image,shapes,prefix:String(tex[head]),old:old,hint:hint,words:words) {
                replace(String(tex[head])+" "+body,"按独立笔迹核对被积式和微分变量")
                return
            }
            guard shapes.count==4 else {return}
            let sign=shapes[0],f=shapes[1],d=shapes[2],v=shapes[3]
            guard sign.height*2>=d.height*3,f.height*2>=d.height,
                  abs(v.cy-d.cy)*3<d.height,abs(f.cy-d.cy)*3<d.height,
                  d.l-f.r>v.l-d.r, d.l-f.r<2*d.height else {return}
            var prefix=String(tex[head])
            let suffixRead=String(hint.suffix(3)).replacingOccurrences(of:"×",with:"x")
            guard suffixRead.hasRx(#"^[0-9a-z]d[a-z]$"#) else {return}
            // A letter is a valid limit. Two independently read marks must
            // confirm a digit, plus a separate full reading for single letters.
            if prefix.hasRx(#"[A-Za-z]\}$"#) {
                guard let index=prefix.firstIndex(of:"^"),
                      let (low,high)=limits(image,sign) else {return}
                let a=try words.read(crop(low)),b=try words.read(crop(high))
                let shown=String(prefix[prefix.index(index,offsetBy:2)...].dropLast())
                let lower=String(prefix[..<index])
                guard a.score>0.95,b.score>0.97,a.value.hasRx(#"^[0-9]$"#),b.value.hasRx(#"^[0-9]$"#),
                      lower.hasSuffix("_{"+a.value+"}") else {return}
                let adjusted=lower+"^{"+b.value+"}"
                if shown.count==1 {
                    let other=try math.read(image,margin:max(1,box.height/22))
                    guard other.score>0.88,Physics.tidy(other.value).hasPrefix(adjusted) else {return}
                } else if !shown.hasPrefix(b.value) {return}
                prefix=adjusted
            }
            let tail=try words.read(crop(f.joined(d).joined(v)))
            let read=tail.value.tight
            guard read.count==3,tail.score>=0.80,read.hasRx(#"^[0-9a-zA-Z]d[a-z]$"#),
                  read.lowercased()==suffixRead,let first=suffixRead.first,let last=suffixRead.last,
                  old != suffixRead || prefix != String(tex[head]) else {return}
            // A capital on the shorter read is ambiguous. Require the
            // lowercase form on the full line and visibly smaller ink.
            if read != suffixRead {
                guard "acemnorsuvwxz".contains(first),f.height*100<=d.height*93,
                      tail.score>=0.83 else {return}
            }
            // Cross-shaped x can appear as a multiplication mark in the
            // original line. Require the explicit letter on a shorter read.
            guard !"acemnorsuvwxz".contains(first) || f.height*100<d.height*94,
                  !"acemnorsuvwxz".contains(last) || v.height*100<d.height*94 else {return}
            let differential=try words.read(crop(d.joined(v)))
            guard differential.value.tight==String(suffixRead.dropFirst()),differential.score>=0.78 else {return}
            let middle=try words.read(crop(d)),body=try words.read(crop(f))
            guard middle.value=="d",middle.score>=0.95,
                  body.value.lowercased()==String(first),body.score>=0.78 else {return}
            if first.isNumber && (body.score<0.95 || tail.score<0.93) {return}
            let reason=prefix==String(tex[head]) ? "按独立笔迹核对被积式和微分变量":"按独立笔迹核对积分限、被积式和微分变量"
            replace(prefix+" "+suffixRead,reason)
            return
        }

        guard tex.count<=32,tex.contains("_") || tex.hasPrefix(#"\sqrt"#) else {return}
        // Only two columns, with two smaller, vertically separated marks
        // sharing the same x range beside a taller variable.
        let columns=pieces()
        guard columns.count==2 else {return}
        let a=columns[0],b=columns[1]
        guard a.height>=16,b.t<a.t,b.b>a.b,b.height*4>=a.height*5,
              b.width<=a.width,b.l-a.r<a.height/2,
              let top=image.inkBox(Box(b.l,b.t,b.r,b.cy),below:185),
              let bottom=image.inkBox(Box(b.l,b.cy,b.r,b.b),below:185),
              bottom.t-top.b>=max(2,a.height/10),
              max(top.height,bottom.height)*5<4*a.height,min(top.height,bottom.height)*3>=a.height,
              top.cy<a.t+a.height/3,bottom.cy>a.t+2*a.height/3,
              min(top.r,bottom.r)>max(top.l,bottom.l) else {return}
        if try FreeScriptPair.refine(&item,image:image,base:a,top:top,bottom:bottom,line:line,words:words,math:math) {return}
        if !hint.contains("|"),!hint.hasPrefix("V"),tex.hasPrefix(#"\left|"#),tex.hasSuffix(#"\right|"#),
           let corrected=Physics.openVCorrection(String(tex.dropFirst(#"\left|"#.count).dropLast(#"\right|"#.count)),image:image) {
            replace(corrected,"原笔迹无绝对值竖线，请核对变量和角标")
            return
        }
        // A genuine radical has a roof joining the two columns. A detached
        // open V and two verified digits may instead be a scripted variable.
        if tex.hasRx(#"^\\sqrt\{[oO0]\}$"#),hint.count==2,let base=hint.first,
           "vV".contains(base),let numeral=hint.last?.wholeNumberValue,
           GridReader.shapeV(image,a) {
            let letter=try words.read(crop(a)),high=try words.read(crop(top)),low=try words.read(crop(bottom))
            guard letter.score>0.95,letter.value.lowercased()==base.lowercased(),
                  high.score>0.95,high.value==String(numeral),low.score>0.95,low.value=="0",
                  bottom.height*4>=bottom.width*5 else {return}
            let symbol=try math.read(crop(a))
            guard GridReader.shortMath(symbol.value)==String(base) || PageLayout.openVWithScript(image) else {return}
            replace(String(base)+"_{"+low.value+"}^{"+high.value+"}","核对大写 V、小写 v 与两处角标")
            return
        }
        guard hint.count==2,let base=hint.first,base.isASCII,base.isLetter,
              let numeral=hint.last?.wholeNumberValue,let original=tex.first,
              tex.hasRx(#"^[a-zA-Z]_\{[0-9oO]\}\^\{[0-9]\}$"#),
              original.lowercased()==base.lowercased() else {return}
        let written=String(tex.dropFirst(3).prefix(1))
        let lower=base.isLowercase && original.isUppercase && line.score>=0.58 &&
            a.height*100<=b.height*64 && "acemnorsuvwxz".contains(base)
        guard lower || written.lowercased()=="o" else {return}
        let high=try words.read(crop(top)),low=try words.read(crop(bottom))
        guard high.score>0.92,low.score>0.92,high.value.hasRx(#"^[0-9]$"#),low.value.hasRx(#"^[0-9]$"#),
              [high.value,low.value].contains(String(numeral)),
              tex.hasSuffix("^{"+high.value+"}") else {return}
        if written != low.value {
            // An explicit letter o is valid. A confident opposing read of
            // the lower mark outweighs the numeric context of the exponent.
            guard written.lowercased()=="o",low.value=="0",low.score>=0.97,
                  bottom.height*4>=bottom.width*5 else {return}
            let other=try math.read(crop(bottom))
            guard other.score<0.90 || GridReader.shortMath(other.value)=="0" else {return}
        }
        let result=String(lower ? base:original)+"_{"+low.value+"}^{"+high.value+"}"
        replace(result,"按上下两处独立笔迹核对角标和变量大小写")
    }
}

extension FreeEquations {
    /// Keep the student's literal ratio. Only amend a single isolated token
    /// if the other row, the bar and the original left side are all visible.
    private static func verifiedRatio(_ tex:String,image:Gray,box:Box,words:LineReader,math:FormulaReader) throws -> String? {
        guard tex.hasRx(#"^[A-Za-z]=\\[td]?frac\{[0-9]?[A-Za-z]\}\{[A-Za-z0-9]\}$"#) else {return nil}
        let chunks=tex.components(separatedBy:"{")
        let numerator=String(chunks[1].dropLast()),denominator=String(chunks[2].dropLast())
        guard numerator=="p" || numerator.count==2 || denominator=="P",
              let parts=PageLayout.separatedRatio(image),let top=parts.top,let bottom=parts.bottom else {return nil}
        let cols=PageLayout.parts(image,box,gap:0.036)
        guard cols.count==3,GridReader.operatorSign(image,cols[1])=="=",
              top.height>=18,bottom.height>=18 else {return nil}
        func crop(_ b:Box)->Gray {image.crop(b,margin:max(2,b.height/10))}
        func answer(_ upper:String,_ lower:String)->String {chunks[0]+"{"+upper+"}{"+lower+"}"}
        // Compare height with an ascender or capital on the opposite side.
        // On a capital P the bowl ends around mid-height, leaving a bare
        // lower stem. The longer, narrower p retains its bowl farther down.
        func lowBowl(_ b:Box)->Bool {
            let probe=Box(b.cx,b.t+b.height*4/7,b.r,b.b)
            return image.inkBox(probe,below:185) != nil
        }
        if numerator=="p" || numerator.count==2 {
            guard denominator.hasRx(#"^[A-Z0-9bdfhklt]$"#),
                  top.height*100>=bottom.height*92,top.height*100<=bottom.height*108 else {return nil}
            let above=try words.read(crop(top)),candidate=above.value.tight
            guard above.score>=0.96,candidate != numerator,candidate.count==numerator.count,
                  candidate.hasRx(#"^[0-9]?[a-zA-Z]$"#) else {return nil}
            if numerator.count==1 {
                guard candidate==numerator.uppercased(),top.width*5>=top.height*3,!lowBowl(top) else {return nil}
            } else {
                // A coefficient and a letter must agree with both readers.
                guard numerator.first==candidate.first,candidate.lowercased() != numerator.lowercased() else {return nil}
            }
            let below=try words.read(crop(bottom))
            guard below.value.tight==denominator,below.score>=0.94 else {return nil}
            let letter=try math.read(crop(top))
            guard letter.score>=0.9,GridReader.shortMath(letter.value)==candidate else {return nil}
            let pair=try math.read(crop(cols[2]))
            guard pair.score>=0.95,Physics.tidy(pair.value)==String(answer(candidate,denominator).dropFirst(2)) else {return nil}
            return answer(candidate,denominator)
        }
        if denominator=="P",numerator.hasRx(#"^[A-Z0-9bdfhklt]$"#),
           bottom.height*100>=top.height*120,bottom.height*100<=top.height*140,
           bottom.width*10<bottom.height*7,lowBowl(bottom),
           let tail=image.inkBox(Box(bottom.l,bottom.t+bottom.height*7/10,bottom.r,bottom.b),below:185),
           tail.r-bottom.l<bottom.width/3 {
            let above=try words.read(crop(top)),below=try words.read(crop(bottom))
            guard above.value.tight==numerator,above.score>=0.95,below.value.lowercased()=="p",
                  below.value=="p" || below.score<0.78 else {return nil}
            return answer(numerator,"p")
        }
        return nil
    }
}

extension FreeEquations {
    /// A detached mark is evidence only if it is separated from both the
    /// tall sign and the opposite limit, including on the diagonals.
    static func limits(_ g:Gray,_ sign:Box)->(lower:Box,upper:Box)? {
        guard sign.height>=36,sign.width>=16,sign.area<=100_000 else {return nil}
        var raster=g.crop(sign), found=[Box]()
        let w=raster.width,h=raster.height
        for i in raster.pixels.indices where raster.pixels[i]<185 {
            var stack=[i],b=Box(i%w,i/w,i%w+1,i/w+1)
            raster.pixels[i]=255
            while let next=stack.popLast() {
                let x=next%w,y=next/w
                b=b.joined(Box(x,y,x+1,y+1))
                for yy in max(0,y-1)...min(h-1,y+1) {
                    for xx in max(0,x-1)...min(w-1,x+1) where raster.pixels[yy*w+xx]<185 {
                        raster.pixels[yy*w+xx]=255
                        stack.append(yy*w+xx)
                    }
                }
            }
            if b.area>8 {found.append(Box(b.l+sign.l,b.t+sign.t,b.r+sign.l,b.b+sign.t))}
            if found.count>3 {return nil}
        }
        guard found.count==3 else {return nil}
        found.sort{$0.cy<$1.cy}
        let upper=found[0],s=found[1],lower=found[2]
        guard s.height*5>=sign.height*4,upper.cx>s.cx,lower.cx>s.cx,
              upper.cy<s.t+s.height/3,lower.cy>s.b-s.height/3,
              min(upper.height,lower.height)*7>=s.height,
              max(upper.height,lower.height)*5<=s.height*2 else {return nil}
        return (lower,upper)
    }
}

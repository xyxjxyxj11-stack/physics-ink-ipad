import Foundation

/// Called only after finding one base and two small, vertically separated
/// marks on its right. A real radical roof would bridge the column gap.
enum FreeScriptPair {
    static func refine(_ item:inout Fragment,image:Gray,base:Box,top:Box,bottom:Box,
                       line:Reading,words:LineReader,math:FormulaReader) throws -> Bool {
        let tex=item.latex,hint=line.value.tight
        let radical=tex.hasRx(#"^\\sqrt\{[o0-9]\}$"#)
        let broken=tex.hasPrefix(#"\boldsymbol{"#) && tex.contains(#"\}}_"#)
        let bars=tex.hasPrefix(#"\left|\_"#) && tex.hasSuffix(#"\right|"#)
        let conflict=tex.hasRx(#"^V_\{[0-9]\}\^\{[0-9]\}$"#) && hint.hasPrefix("v")
        guard radical || broken || bars || conflict,
              hint.count<=3,!hint.hasHan,!hint.hasRx(#"[=+\-|]"#),
              min(top.height,bottom.height)*4>=max(top.height,bottom.height)*3,
              abs(top.cx-bottom.cx)*2<=max(top.width,bottom.width) else {return false}
        let span=bottom.b-top.t
        // Leave the middle range alone. Height can veto an OCR result,
        // but never establishes case without a matching read of the pair.
        let small=base.height*5<=span*3
        guard small || base.height*8>=span*5 else {return false}
        if !broken && !GridReader.shapeV(image,base) {return false}
        func crop(_ q:Box)->Gray {image.crop(q,margin:max(2,q.height/10))}
        let letter=try words.read(crop(base)),high=try words.read(crop(top)),low=try words.read(crop(bottom))
        guard letter.score>=0.90,letter.value.hasRx(#"^[a-zA-Z]$"#),
              high.score>=0.96,low.score>=0.94,
              high.value.hasRx(#"^[0-9]$"#),low.value.hasRx(#"^[0-9]$"#) else {return false}
        let key=letter.value.lowercased(),suffix="_{"+low.value+"}^{"+high.value+"}"
        if broken {
            guard tex.hasSuffix(suffix),tex.lowercased().contains("{"+key+#"\}}"#) else {return false}
        } else {
            guard key=="v" else {return false}
            if radical && !tex.hasSuffix("{"+low.value+"}") && !(low.value=="0" && tex.hasSuffix("{o}")) {return false}
            if conflict && (!small || !tex.hasSuffix(suffix)) {return false}
            if bars && !tex.hasSuffix("^{"+high.value+#"}\right|"#) {return false}
        }
        if low.value=="0" {
            // A broad oval can be a literal o or O. Keep those readings.
            guard bottom.height*2>=bottom.width*3 else {return false}
            let other=try math.read(crop(bottom))
            guard other.score<0.90 || GridReader.shortMath(other.value)=="0" else {return false}
        }
        // Read the raised pair with the lower mark removed, leaving the
        // base's descender and every source pixel in the saved note intact.
        let q=base.joined(top)
        var joined=Gray(q.width,q.height)
        for b in [base,top] {
            let box=Box(b.l-q.l,b.t-q.t,b.r-q.l,b.b-q.t)
            joined.replace(box,from:image,x:b.l,y:b.t)
        }
        func raised(_ divisor:Int)throws->String? {
            let r=try words.read(joined.crop(joined.bounds,margin:max(2,q.height/divisor)))
            let value=r.value.tight
            guard r.score>=0.70,value.count==2,let digit=value.last?.wholeNumberValue,
                  String(digit)==high.value else {return nil}
            return String(value.prefix(1))
        }
        let actual=small ? key:key.uppercased()
        if small {
            guard "acemnorsuvwxz".contains(key) else {return false}
            let first=try raised(10)
            if first != actual {
                guard bars,first=="∨",try raised(5)==actual else {return false}
            }
            if broken || conflict || bars {
                let fresh=try words.read(crop(base.joined(bottom).joined(top)))
                guard fresh.value.tight.first==actual.first,
                      fresh.value.tight.last?.wholeNumberValue==Int(high.value) else {return false}
            } else if hint.hasPrefix(key.uppercased()) {return false}
        } else {
            guard letter.value==actual,!hint.hasPrefix(key),try raised(4)==actual else {return false}
        }
        let answer=actual+suffix
        guard answer != tex,Physics.valid(answer) else {return false}
        item.latex=answer
        item.note="按分开的笔迹排版，请核对变量大小写和两处角标"
        return true
    }
}

import Foundation

/// Limit repairs to recognized operators. Never supply operands from a
/// formula table. Independently read the same ink with less padding.
enum FreeOperators {
    static func reread(_ current:Reading,hint:String,image:Gray,math:FormulaReader)throws->Reading? {
        let raw=hint.tight,original=Physics.tidy(current.value)
        if original.hasPrefix(#"\sum"#),raw.hasPrefix("∑") || raw.hasPrefix("Σ") {
            let broken=original.contains("_limits")
            // The decoder can emit the upper limit twice, once on the
            // baseline and once above. Require a real gap there, and an
            // independent reading of the lower bound and body.
            let repeated=original.hasRx(#"^\\sum ([a-zA-Z])_\{[a-zA-Z]=[0-9]+\}\^\{\1\}"#)
            if !broken,!repeated {
                // Verify a raised numeral when text and formula OCR disagree
                // about whether it repeats the preceding letter.
                if original.hasRx(#"([a-zA-Z])\^\{\1\}$"#),let digit=raw.last,digit.isASCII,digit.isNumber,
                   let mark=original.lastIndex(of:"^"),let base=original[..<mark].last,
                   raw.hasSuffix(String(base)+String(digit)) {
                    let fresh=try math.read(image,margin:2)
                    let expected=String(original[..<mark])+"^{"+String(digit)+"}"
                    if fresh.score>0.94,Physics.tidy(fresh.value)==expected {return fresh}
                }
                return nil
            }
            func repaired(_ reading:Reading)->Reading? {
                let value=Physics.tidy(reading.value)
                guard reading.score>=0.91,Physics.valid(value),!Physics.leakedStyle(value),
                      value.hasRx(#"^\\sum(?:\\limits)?_\{[a-zA-Z]=-?[0-9]+\}\^\{[a-zA-Z0-9]+\}.+"#) else {return nil}
                if repeated {
                    let target=original.replacingRx(#"^\\sum [a-zA-Z]_"#, #"\\sum_"#)
                    guard value.replacingOccurrences(of:#"\limits"#,with:"")==target else {return nil}
                }
                return reading
            }
            for margin in [2,max(3,image.height/10),1] {
                try Task.checkCancellation()
                if let good=repaired(try math.read(image,margin:margin)) {return good}
            }
            guard repeated,current.score>=0.92,let q=image.inkBox(below:185) else {return nil}
            let parts=PageLayout.parts(image,q,gap:0.01)
            guard parts.count>=4,parts[0].height*4>=q.height*3 else {return nil}
            // A wide upper limit may project into the equals column. Check
            // the lower line by itself and make sure the middle is empty.
            let lower=Box(parts[0].r,q.cy+q.height/25,q.r,q.b)
            let limits=PageLayout.parts(image,lower,gap:0.01)
            guard limits.count>=3,
                  PageLayout.hasEqualities(image,lower,count:1,requireLabel:false),
                  GridReader.operatorSign(image,limits[1])=="=",
                  let upper=image.inkBox(Box(parts[0].r,q.t,limits[2].r,q.cy-q.height/12),below:185),
                  upper.height*2<q.height,upper.width*2<q.height,
                  image.inkBox(Box(parts[0].r,q.cy-q.height/12,limits[2].r,lower.t),below:185)==nil,
                  let begin=original.range(of:"_{"),let end=original.range(of:"}^{"),
                  begin.upperBound<end.lowerBound,raw.dropFirst().hasPrefix(original[begin.upperBound..<end.lowerBound]) else {return nil}
            var answer=current
            answer.value=#"\sum\limits"#+original[begin.lowerBound...]
            return answer
        }

        // Some models omit the empty TeX base needed for a left isotope
        // index. Require the entire equation, arrow direction, symbols and
        // all mass/charge digits to agree on two independent crops.
        guard raw.contains("→"),raw.contains("+"),raw.hasRx(#"[0-9]{1,3}[A-Z]"#),
              !Physics.valid(original) || original.contains("{}_{")==false else {return nil}
        func isotope(_ reading:Reading)->Reading? {
            guard reading.score>=0.95 else {return nil}
            var s=Physics.tidy(reading.value).replacingOccurrences(of:#"\rightarrow"#,with:#"\to"#)
            // Both orders encode the same two labels to the left of a
            // nucleus. Canonicalize only complete digit pairs.
            if s.hasPrefix(#"\{}"#) {s.removeFirst()}
            s=s.replacingRx(#"\^\{([0-9]{1,3})\}_\{([0-9]{1,3})\}"#,"_{$2}^{$1}")
            let nuclide=#"(?:\{\})?_\{[0-9]{1,3}\}\^\{[0-9]{1,3}\}\\mathrm\{[A-Z][a-z]?\}"#
            guard s.hasRx("^"+nuclide+#"\\to"# + nuclide + #"(?:\+"# + nuclide + "){1,3}$") else {return nil}
            var fixed=reading
            fixed.value=s.replacingRx(#"(?<!\{\})_\{"#,"{}_{")
            return fixed
        }
        var seen=Set<String>()
        for margin in [1,2,3,4] {
            try Task.checkCancellation()
            guard let a=isotope(try math.read(image,margin:margin)),Physics.valid(a.value) else {continue}
            if !seen.insert(a.value).inserted {return a}
        }
        return nil
    }

    /// A recognizer which emphatically read a capital O twice, with a wide,
    /// open counter, has more evidence than a generic initial-value prior.
    static func wideLetterIndex(_ tex:String,reading:Reading,image:Gray,box:Box,math:FormulaReader)throws->Bool {
        guard reading.score>=0.96,tex.hasRx(#"^[A-Za-z]_\{O\}(?:\^\{[0-9]+\})?$"#),
              Physics.tidy(reading.value)==tex,box.width>=22,box.height>=22 else {return false}
        // The base can overhang the subscript. Split on a real gap
        // below the midline instead of assuming a fixed corner.
        let lower=Box(box.l,box.cy,box.r,box.b)
        let pieces=PageLayout.parts(image,lower,gap:0.01)
        guard pieces.count>=2,let tail=pieces.last,tail.cx>box.cx else {return false}
        let top=tex.contains("^") ? box.cy:box.t+box.height/4
        let region=Box(tail.l,top,box.r,box.b)
        guard let q=image.inkBox(region,below:185),q.t>top,
              q.height>=10,q.width*100>q.height*66,q.width*4<q.height*5,
              image.inkBox(q.expanded(-q.width/3,-q.height/3),below:185)==nil,
              let head=image.inkBox(Box(q.l,q.t,q.r,q.t+q.height/4),below:185),
              let foot=image.inkBox(Box(q.l,q.b-q.height/4,q.r,q.b),below:185),
              q.width*100>q.height*85 || (head.cx-foot.cx)*10>q.width else {return false}
        let second=try math.read(image,margin:2)
        return second.score>=0.96 && Physics.tidy(second.value)==tex
    }
}

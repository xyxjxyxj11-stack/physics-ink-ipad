import Foundation
import Vision
import CoreML

/// Serialize the model predictions. The cache contains only the current session.
actor PageEngine {
    private let assets:URL
    private lazy var library=EquationIndex(EquationBook(assets:assets))
    private var lines:LineReader?, equations:FormulaReader?
    private struct Key:Hashable {var width:Int; var bytes:Data; var assist:Bool}
    private var results=[Key:Fragment]()
    private var readings=[Key:Reading]()
    init(assets:URL){self.assets=assets}
    private func load() throws {
        if lines==nil {lines=try LineReader(assets)}
        if equations==nil {equations=try FormulaReader(assets)}
    }
    // The page can already accept ink while the local models are opening.
    // A failure here is retried and reported by the actual recognition call.
    func prepareForWriting() {
        guard !Task.isCancelled else {return}
        do {try load()} catch {return}
        if !Task.isCancelled {_ = library}
    }
    func release() { results.removeAll();readings.removeAll();lines=nil;equations=nil }
    func reset() {results.removeAll();readings.removeAll();lines?.reset();equations?.reset()}
    private func text(_ g:Gray) throws -> Reading {
        let key=Key(width:g.width,bytes:Data(g.pixels),assist:false)
        if let found=readings[key] {return found}
        var r=try lines?.read(g) ?? .empty
        if r.score < 0.5,!PageLayout.fractionStroke(g,g.inkBox() ?? g.bounds),let cg=g.image() {
            let ocr=VNRecognizeTextRequest()
            ocr.recognitionLevel = .accurate
            ocr.recognitionLanguages=["zh-Hans","en-US"]
            ocr.usesLanguageCorrection=false
            try? VNImageRequestHandler(cgImage:cg).perform([ocr])
            if let top=ocr.results?.first?.topCandidates(1).first,!top.string.isEmpty,top.confidence>r.score {
                r=Reading(value:top.string,score:top.confidence,lowest:min(0.4,top.confidence))
            }
        }
        if readings.count>=64 {readings.removeAll(keepingCapacity:true)}
        readings[key]=r
        return r
    }
    private func cut(_ page:Gray,_ box:Box)->Gray {page.crop(box,margin:max(2,box.height/10))}
    /// Handwriting OCR often flattens an inline index to "Vo" or "Ek".
    /// Only separate a suffix whose size and vertical offset also indicate a script.
    private func scriptSuffix(_ g:Gray,_ row:Box,_ value:String)->[Box]? {
        guard (value.academicWord || value.hasHan), row.width>row.height*3,
              value.tight.hasRx(#"[a-zA-Z∨√][0-9₀-₉⁰¹²³⁴⁵⁶⁷⁸⁹okpxtynOm。.]$"#) else {return nil}
        let parts=PageLayout.parts(g,row,gap:0.23)
        guard parts.count>=2,let tail=parts.last,tail.width<tail.height*2 else {return nil}
        let image=cut(g,tail)
        guard PageLayout.script(image) != nil || PageLayout.openVWithScript(image) else {return nil}
        let caption=parts.dropLast().reduce(parts[0]){$0.joined($1)}
        return [caption,tail]
    }
    private func regions(_ g:Gray,_ row:Box) throws -> [Box] {
        if PageLayout.isDiagram(g,row) || row.width<9 || row.height<9 || row.height>row.width*3 {return [row]}
        let chunks=PageLayout.parts(g,row)
        if chunks.count<2 {
            guard row.width>row.height*3 else {return [row]}
            let raw=try text(cut(g,row)).value
            if Physics.intactEquation(raw,on:g,in:row) {return [row]}
            if let suffix=scriptSuffix(g,row,raw) {return suffix}
            if !(raw.hasHan || (raw.academicWord && !raw.hasRx(#"(?i)^[a-z](?:max|min|rms|avg)\s*="#))) || !raw.hasMath {return [row]}
            // A small gap can separate the last word of a caption from a formula.
            let detail=PageLayout.parts(g,row,gap:0.25)
            return detail.count>=2 && detail.count<18 ? try combine(g,detail) : [row]
        }
        if chunks.count>19 {return [row]}
        let whole=try text(cut(g,row)).value
        if Physics.intactEquation(whole,on:g,in:row) {return [row]}
        if !whole.hasHan && whole.hasMath && !whole.academicWord {return [row]}
        return try combine(g,chunks)
    }
    private func combine(_ g:Gray,_ chunks:[Box]) throws -> [Box] {
        var segmented=[Box](), pending:Box?
        for part in chunks {
            try Task.checkCancellation()
            let r=try text(cut(g,part))
            let isText=Physics.isProse(r.value) && (!r.value.hasMath || r.value.hasHan || r.score > 0.9)
            if isText {
                if let b=pending {segmented.append(b);pending=nil}
                segmented.append(contentsOf:scriptSuffix(g,part,r.value) ?? [part])
            } else if let b=pending,part.l-b.r>max(b.height,part.height)*2 {
                segmented.append(b);pending=part
            } else {
                pending=pending?.joined(part) ?? part
            }
        }
        if let b=pending {segmented.append(b)}
        return segmented
    }
    private func formula(_ image:Gray, hint:String,assist:Bool=true) throws -> Reading {
        guard let m=equations else {return .empty}
        var best=try m.read(image)
        var score=Physics.rank(best,hint)+(assist ? library.bonus(Physics.tidy(best.value)):0)
        if score<1.005 || best.lowest<0.52 {
            for gap in [0.045,0.02,0.085] {
                try Task.checkCancellation()
                let next=try m.read(image,margin:max(1,Int((Double(image.height)*gap/1.2).rounded())))
                let q=Physics.rank(next,hint)+(assist ? library.bonus(Physics.tidy(next.value)):0)
                if q>score {score=q;best=next}
                if score>1.042 {break}
            }
        }
        // If the decoder produced an unbalanced fraction, try a wider crop.
        // Never fabricate the missing numerator or delimiter in a string.
        if best.value.contains("frac"),!Physics.valid(Physics.tidy(best.value)) {
            for gap in [0.15,0.19,0.23] {
                try Task.checkCancellation()
                let margin=max(1,Int((Double(image.height)*gap/1.2).rounded()))
                let next=try m.read(image,margin:margin)
                let value=Physics.tidy(next.value)
                guard next.score>0.85,value.contains("frac"),Physics.valid(value),!Physics.leakedStyle(value),
                      !hint.contains("=") || value.contains("=") else {continue}
                let q=Physics.rank(next,hint)+(assist ? library.bonus(value):0)
                if q>score {score=q;best=next}
                if score>=1 {break}
            }
        }
        let trig=["sin","cos","tan"].filter { hint.lowercased().contains($0) }
        if !trig.isEmpty && hint.contains("θ") {
            func missing(_ m:Reading)->Int {
                let v=Physics.tidy(m.value)
                return trig.filter{!v.contains("\\"+$0)}.count
            }
            if missing(best)>0 {
                let taller=try image.resized(image.width,Int(Double(image.height)*1.18))
                let extra=try m.read(taller,margin:max(1,Int((Double(image.height)*0.025/1.2).rounded())))
                if missing(extra)<missing(best) && Physics.rank(extra,hint)>score-0.12 {best=extra}
            }
        }
        if best.value.contains(#"\sum"#) || hint.contains("→"),
           let extra=try FreeOperators.reread(best,hint:hint,image:image,math:m) {
            return extra
        }
        return best
    }
    private func assistedEquation(_ value:String,hint:String,image:Gray,
                                  evidence:Bool=false) throws -> (tex:String,note:String) {
        let original=library.adjust(value,ocr:hint)
        if let kept=library.keepSpelling(value,adjusted:original.tex,hint:hint,confident:evidence),
           !PageLayout.smallerFinalLetter(image,original:kept,candidate:original.tex) {
            return (kept,"保留原式，请核对变量大小写")
        }
        if original.note.isEmpty,let unit=library.spacedUnit(value,ocr:hint),PageLayout.hasUnitGap(image) {
            return (unit,"请核对米开尔文 m K 与毫开尔文 mK")
        }
        // A v rendered with a curved tip may be read as Greek nu or w.
        // Only consider v if the word reader saw v or the entire relation is
        // familiar. Two distinct margins must preserve the complete RHS.
        if original.note.isEmpty,value.hasPrefix("w="),hint.tight.hasRx(#"^[νυv]="#),
           library.bonus(value)==0,let math=equations {
            let alternate="v"+value.dropFirst()
            if hint.tight.hasPrefix("v=") || library.bonus(alternate)>0.07 {
                var approvals=Set<Int>()
                for factor in [0.02,0.045,0.085] {
                    try Task.checkCancellation()
                    let margin=max(1,Int((Double(image.height)*factor/1.2).rounded()))
                    let candidate=try math.read(image,margin:margin)
                    if candidate.score>0.9 && Physics.tidy(candidate.value)==alternate {
                        approvals.insert(margin)
                    }
                    if approvals.count>=2 {return (alternate,"核对速度 v、频率 ν 和字母 w")}
                }
            }
            return (original.tex,"核对开头的 v、ν 或 w")
        }
        guard original.note.isEmpty,value.contains("frac"),library.bonus(value)==0 else {return original}
        if value.hasRx(#"^[A-Za-z]=\\(?:d|t)?frac\{[A-Za-z]\}\{[A-Za-z]\}$"#),
           let crop=PageLayout.numerator(image),let words=lines,let math=equations {
            try Task.checkCancellation()
            let letter=try words.read(crop)
            if letter.score>0.90,letter.value.tight.count==1,
               let result=try library.recoverNumerator(value,ocr:hint,word:letter,math:math.read(crop)) {
                return (result,"单独识别了分子，请核对分子和变量大小写")
            }
        }
        if let restored=try readRatio(value,hint:hint,image:image) {
            return (restored,"按独立笔迹核对分式的字母和大小写")
        }
        return original
    }
    /// The library cannot supply the spelling of a custom ratio. Preserve
    /// both expressions, replacing only single letters that two independent
    /// readers agree on at the actual location. Never infer a sign or index.
    private func readRatio(_ value:String,hint:String,image:Gray) throws -> String? {
        guard value.hasRx(#"^[A-Za-z]=\\(?:d|t)?frac\{[^{}]{1,20}\}\{[^{}]{1,20}\}$"#),
              hint.tight.hasRx(#"^[A-Za-z]="#),
              let boxes=PageLayout.separatedRatio(image),let words=lines,let math=equations else {return nil}
        let pieces=value.components(separatedBy:"{")
        let original=[String(value.prefix(1)),String(pieces[1].dropLast()),String(pieces[2].dropLast())]
        var result=original
        for (i,position) in [boxes.left,boxes.top,boxes.bottom].enumerated() {
            let token=original[i]
            guard let box=position,token.count==1,let letter=token.first,letter.isASCII,letter.isLetter,
                  box.height>=16,box.width*4<=box.height*7 else {continue}
            if i==0 && hint.tight.hasPrefix(token+"=") {continue}
            try Task.checkCancellation()
            let crop=cut(image,box)
            let text=try words.read(crop)
            let candidate=text.value.tight
            guard text.score>0.93,candidate.count==1,candidate != token,
                  let ch=candidate.first,ch.isASCII,ch.isLetter else {continue}
            if i==0 {
                guard hint.tight.hasPrefix(candidate+"=") else {return nil}
                if candidate.lowercased()==token.lowercased() {
                    let letters=hint.tight.dropFirst(2).filter{$0.isLetter && $0.isASCII}
                    let right=(original[1]+original[2]).lowercased()
                    guard letters.allSatisfy({right.contains($0.lowercased())}) else {continue}
                }
            } else if candidate.lowercased()==token.lowercased() {
                // Isolated samples lose the neighbouring x-height reference.
                continue
            }
            let equation=try math.read(crop)
            guard equation.score>0.82,GridReader.shortMath(equation.value)==candidate else {continue}
            result[i]=candidate
        }
        guard result != original else {return nil}
        let updated=result[0]+pieces[0].dropFirst()+"{"+result[1]+"}{"+result[2]+"}"
        guard library.bonus(updated)==0 else {return nil}
        return updated
    }
    /// Touching letters and rule can be read as a single Han glyph or
    /// duplicate a variable. Reconsider only a ruled stack. Both independent
    /// readers must agree on each isolated letter, including its case.
    private func singleLetterRatio(_ image:Gray,_ box:Box) throws -> String? {
        guard let pair=PageLayout.uprightRatio(image,box),let words=lines,let math=equations else {return nil}
        var letters=[String]()
        for part in [pair.top,pair.bottom] {
            try Task.checkCancellation()
            let crop=cut(image,part)
            let line=try words.read(crop),letter=line.value.tight
            guard line.score>0.96,letter.utf8.count==1,letter.first?.isLetter==true else {return nil}
            let result=try math.read(crop)
            let token=GridReader.shortMath(result.value).replacingRx(#"^\\mathsf\{([A-Za-z])\}$"#,"$1")
            guard result.score>0.82,token==letter else {return nil}
            letters.append(letter)
        }
        return "\\frac{"+letters[0]+"}{"+letters[1]+"}"
    }
    private func vertical(_ im:Gray,box:Box) throws -> Fragment? {
        guard box.height*10>=box.width*15,box.width>11 else {return nil}
        let possibleRule=PageLayout.fractionStroke(im,box)
        let measured=PageLayout.uprightLetterCount(im,box)
        var highest:Float = 0
        var chosen:Fragment?
        var uncertain=false
        for (count,strip) in try CharacterLayout.columnStrips(im,box,measuredCount:measured) {
            try Task.checkCancellation()
            guard var read=try lines?.read(strip) else {continue}
            if measured==count,!read.value.hasHan,read.value.contains(where:{$0.isASCII && $0.isLetter}),
               read.score<=0.93 || read.lowest<=0.78 || read.value.tight.count != count,
               let packed=CharacterLayout.compactColumn(strip,count:count),
               let retry=try lines?.read(packed),retry.value.tight.count==count,
               retry.value.tight.allSatisfy({$0.isASCII && $0.isLetter}),
               retry.score>read.score || read.value.tight.count != count {
                read=retry
            }
            let value=read.value.tight
            guard value.count==count else {continue}
            let pureHan=value.allSatisfy{String($0).hasHan}
            if !pureHan {
                let latin=value.contains{$0.isASCII && $0.isLetter}
                if latin {
                    guard measured==count,value.allSatisfy({$0.isASCII && ($0.isLetter || $0.isNumber) || String($0).hasHan}) else {continue}
                    if count>=3,read.score>=0.74,read.lowest>=0.38 {uncertain=true}
                } else if possibleRule {continue}
            }
            if pureHan,count>=3,read.score>=0.74,read.lowest>=0.38,
               abs(Double(box.height)/Double(box.width)-Double(count))<1 {
                uncertain=true
            }
            guard read.score>0.93, read.lowest>0.78, pureHan || value.allSatisfy({$0.isLetter || $0.isNumber}) else {continue}
            let confidence=0.7*read.score+0.3*read.lowest
            guard confidence>highest else {continue}
            highest=confidence
            chosen=Fragment(kind:.text,text:value,latex:"",note:read.score<0.98 ? "核对竖排文字":"",
                source:im.png() ?? Data(),vertical:true)
        }
        if let reader=lines,let word=try FreeText.column(im,box,reader:reader,prior:chosen?.text) {return word}
        if chosen==nil, uncertain {
            return Fragment(kind:.ink,text:"",latex:"",note:"竖排字未辨清，保留原笔迹",
                            source:im.png() ?? Data(),vertical:true)
        }
        return chosen
    }
    /// Latin and bilingual columns need both independent glyph geometry
    /// and column OCR. A stack of numbers alone is ambiguous with math.
    private func resolvedBands(_ page:Gray,rows:[Box],assist:Bool) throws -> [Box] {
        let ordinary=PageLayout.uprightCandidates(page,rows)
        let candidates=ordinary.isEmpty ? FreeText.staggered(page,rows):ordinary
        guard !candidates.isEmpty, candidates != rows else {return rows}
        var verified=[(Key,Fragment)]()
        for part in candidates {
            let image=cut(page,part)
            let key=Key(width:image.width,bytes:Data(image.pixels),assist:assist)
            guard let ink=image.inkBox(below:185),
                  let f=try results[key] ?? vertical(image,box:ink),f.vertical==true,
                  f.kind == .ink || f.text.allSatisfy({String($0).hasHan}) ||
                    f.text.contains(where:{$0.isASCII && $0.isLetter}) else {continue}
            verified.append((key,f))
        }
        guard !verified.isEmpty,!ordinary.isEmpty ||
                (verified.count==candidates.count && verified.allSatisfy({$0.1.kind == .text})) else {return rows}
        if results.count+verified.count>64 {results.removeAll(keepingCapacity:true)}
        for (k,f) in verified {results[k]=f}
        return candidates
    }
    private func recognize(_ im:Gray,assist:Bool) throws -> Fragment {
        let key=Key(width:im.width,bytes:Data(im.pixels),assist:assist)
        if let item=results[key] {var copy=item;copy.id=UUID();return copy}
        if let ink=im.inkBox(below:185),let column=try vertical(im,box:ink) {
            if results.count>=64 {results.removeAll(keepingCapacity:true)}
            results[key]=column
            return column
        }
        if let ink=im.inkBox(below:185),let math=equations,
           FreeStacks.radical(im,ink) {
            let reading=try math.read(im)
            let tex=Physics.tidy(reading.value)
            if reading.score>=0.91,tex.hasPrefix(#"\sqrt{"#),tex.hasSuffix("}"),
               !tex.contains("{}"),Physics.valid(tex),!Physics.leakedStyle(tex) {
                let root=Fragment(kind:.formula,text:"",latex:tex,note:"核对根号范围和角标",source:im.png() ?? Data())
                if results.count>=64 {results.removeAll(keepingCapacity:true)}
                results[key]=root
                return root
            }
        }
        guard let ink=im.inkBox(below:185), ink.width>=9, ink.height>=9,ink.height<=ink.width*3,
              !PageLayout.isDiagram(im,ink) else {
            return Fragment(kind:.ink,text:"",latex:"",note:"可能是图形，保留原笔迹",source:im.png() ?? Data())
        }
        let c=try text(im)
        let raw=c.value
        let isWord=Physics.isProse(raw)
        let shortScript=Physics.compactScript(text:raw,crop:im)
        let expression = raw.hasMath || shortScript != nil || raw.hasRx(#"[α-ωA-Za-z][₀-₉0-9]"#)
        var item=Fragment(kind:.text,text:raw,latex:"",note:"",source:im.png() ?? Data())
        if raw.tight.count<=2,(!raw.hasHan || c.score<0.94),let fraction=try singleLetterRatio(im,ink) {
            item.kind = .formula;item.latex=fraction;item.note="按分数线两侧的笔迹排版，请核对分子和分母"
        } else if isWord && (!raw.hasMath || (raw.hasHan && !raw.hasRx(#"[=≈+\^]"#))) && c.score>0.52 {
            if c.score<0.82 || c.lowest<0.36 {item.note="核对文字"}
        } else if im.height>130 && im.width>135 && !expression && c.score<0.65 && !PageLayout.fractionStroke(im,ink) {
            item.kind = .ink;item.note="可能是图形，保留原笔迹"
        } else {
            let f=try formula(im,hint:raw,assist:assist)
            var proposed=Physics.tidy(f.value), note=""
            if let script=shortScript, !Physics.valid(proposed) || f.score<0.90 || proposed.hasPrefix(#"\_"#) {
                proposed=script;note="根据高低位置排版，请核对角标"
            }
            // A one-letter formula has no sentence context. Prefer an independently
            // recognized letter when the two readers agree on the raised/lowered digit.
            if assist, let script=shortScript,script != proposed,
               proposed.hasRx(#"^[A-Za-z][_\^]\{[0-9a-zA-Z]\}$"#),
               script.dropFirst()==proposed.dropFirst(),
               let base=script.first,let other=proposed.first,
               (base.lowercased()==other.lowercased() || ("vV".contains(base) && PageLayout.openVWithScript(im))) {
                if "vV".contains(base),!"vV".contains(other),PageLayout.openVWithScript(im) {
                    proposed="v"+script.dropFirst()
                    note="按笔画排为 v，核对初速度 v 或电压 V"
                } else {
                    proposed=script
                    note="核对单个变量的大小写和角标"
                }
            }
            if assist,let alternate=Physics.openVCorrection(proposed,image:im) {
                proposed=alternate
                note="按笔画排为 v，核对大小写和角标"
            }
            var keepLetter=false
            if assist,proposed.contains("_{O}"),let equations {
                keepLetter=try FreeOperators.wideLetterIndex(proposed,reading:f,image:im,box:ink,math:equations)
            }
            let (base,adjusted)=Physics.refine(proposed,evidence:raw,assist:assist && !keepLetter)
            if !adjusted.isEmpty {note=adjusted}
            if keepLetter {note="按独立读数保留字母 O，请核对下标 O 和 0"}
            let clear=f.score>=0.98 && f.lowest>=0.8 && c.score>=0.9
            let match=assist && !keepLetter ? try assistedEquation(base,hint:raw,image:im,evidence:clear):(tex:base,note:"")
            let latex=match.tex
            if !match.note.isEmpty {note=match.note}
            item.latex=latex
            let signs=latex.hasRx(#"[=_\^]|\\(?:frac|sqrt|Delta|times|int|sum|omega|lambda)"#)
            let likelyMath=expression || (signs && f.score>=0.78 && !isWord)
            let malformed=(!Physics.valid(latex) || Physics.leakedStyle(latex) || (raw.contains("=") && !latex.contains("=")))
            if likelyMath && !malformed && (f.score>=0.71 || shortScript != nil) && !(raw.hasHan && c.score>0.84) {
                item.kind = .formula
                if f.score<0.90 || f.lowest<0.37 || latex.contains(#"\begin"#) {
                    if note.isEmpty {note="核对公式与角标"}
                }
                if raw.hasRx(#"[⁻−-][¹²³123]"#),!latex.contains("^{-"),!latex.contains("_{-") {
                    note="请核对负号和角标位置"
                }
                if latex.hasPrefix(#"\sum"#) {note="核对求和上下限和变量"}
                if latex.contains("{}_{"),latex.contains(#"\to"#) || latex.contains(#"\rightarrow"#) {
                    note="核对核素与角标"
                }
                if note.isEmpty && latex.hasRx(#"^[A-Za-z](?:[_\^]\{[A-Za-z0-9]{1,3}\}){1,2}$"#) {
                    note="核对变量的大小写和角标"
                }
                item.note=note
            } else if (!expression || isWord) && !raw.isEmpty && c.score>0.63 {
                item.kind = .text
                if c.score<0.83 || c.lowest<0.38 || (expression && isWord) {item.note="核对文字或行内公式"}
            } else {
                item.kind = .ink;item.note="识别不确定，已保留笔迹"
            }
        }
        if assist,item.kind == .formula,let words=lines,let math=equations {
            try FreeEquations.refine(&item,image:im,box:ink,line:c,words:words,math:math)
            try FreeStacks.refineNested(&item,image:im,box:ink,words:words,math:math)
        }
        if assist,let lines {
            try FreeNumbers.refine(&item,image:im,ink:ink,line:c,reader:lines)
        }
        if item.kind == .text && item.text.count>=2 && ink.height*10>ink.width*14 {
            if item.text.hasHan && !item.text.hasMath {item.vertical=true}
            else {item.kind = .ink;item.note="上下排列未辨清，保留原笔迹"}
        }
        if item.kind == .formula && ink.height*10>ink.width*14 &&
           !item.latex.hasRx(#"\\(?:[dt]?frac|begin|sum|int|binom|prod|sqrt)|[_\^]"#) {
            item.kind = .ink;item.note="保留竖向笔迹，避免误合并"
        }
        if results.count>=64 {results.removeAll(keepingCapacity:true)}
        results[key]=item
        return item
    }
    func reread(_ data:Data, kind:ContentKind) throws -> String {
        try load()
        let image=try Gray.decode(data)
        if kind == .formula {
            let words=try text(image)
            let read=try formula(image,hint:words.value)
            let clear=read.score>=0.98 && read.lowest>=0.8 && words.score>=0.9
            let answer=try assistedEquation(Physics.tidy(read.value),hint:words.value,image:image,evidence:clear).tex
            guard Physics.valid(answer),!Physics.leakedStyle(answer) else {
                throw InkError.problem("公式未辨清，已保留原内容。")
            }
            return answer
        }
        return try text(image).value
    }
    func parse(_ input:Gray,assist:Bool=true) throws -> InkPage {
        try Task.checkCancellation()
        let page=PageLayout.clean(input)
        let normal=PageLayout.bands(page)
        guard !normal.isEmpty else {return InkPage(rows:[])}
        func diagonalInk(_ box:Box)->Fragment {
            let frame=box.rect.applying(.init(scaleX:1/CGFloat(page.width),y:1/CGFloat(page.height)))
            return Fragment(kind:.ink,text:"",latex:"",note:"斜排只保留原笔迹",
                            source:cut(page,box).png() ?? Data(),frame:frame)
        }
        // A steep diagonal can split into separate bands. Test the whole
        // group before treating each character as a standalone line.
        if (2...20).contains(normal.count),let start=normal.first {
            let united=normal.dropFirst().reduce(start){$0.joined($1)}
            if PageLayout.diagonalLine(page,united) {return InkPage(rows:[[diagonalInk(united)]])}
        }
        try load()
        if assist,let lines,let equations,
           let column=try FreeEquations.upright(page,rows:normal,words:lines,math:equations) {
            return InkPage(rows:[column])
        }
        if assist,let lines,let digits=try FreeNumberColumn.read(page,rows:normal,reader:lines) {
            return InkPage(rows:[[digits]])
        }
        // Reconsider only adjacent cuts, before classifying upright text.
        // A failed reading leaves every original row available unchanged.
        var stacks=[Box:Fragment](),retained=[Box](),i=0
        if let math=equations,normal.count<=72 {
            while i<normal.count {
                try Task.checkCancellation()
                let row=normal[i]
                var last=i
                var area=row,accepted=row
                for j in i..<min(normal.count,i+3) {
                    let box=normal[j]
                    if j>i {
                        guard box.t-area.b<=max(area.height,box.height),
                              min(area.r,box.r)>max(area.l,box.l) else {break}
                        area=area.joined(box)
                    } else if row.height<=row.width*3 {continue}
                    guard let shape=FreeStacks.shape(page,area),
                          let result=try FreeStacks.read(cut(page,area),shape:shape,math:math) else {continue}
                    stacks[area]=result
                    accepted=area
                    last=j
                    break
                }
                retained.append(accepted)
                i=last+1
            }
        }
        let bands=stacks.isEmpty ? try resolvedBands(page,rows:normal,assist:assist):retained
        var rows=[[Fragment]](), count=0
        for box in bands {
            try Task.checkCancellation()
            guard count<84,rows.count<36 else {return InkPage(rows:rows,truncated:true)}
            if var stack=stacks[box] {
                stack.frame=box.rect.applying(.init(scaleX:1/CGFloat(page.width),y:1/CGFloat(page.height)))
                rows.append([stack]);count+=1;continue
            }
            if PageLayout.diagonalLine(page,box) {
                rows.append([diagonalInk(box)]);count+=1;continue
            }
            var current=[Fragment]()
            let columns=try FreeInline.join(page,columns:PageLayout.columns(page,box)){try text(cut(page,$0))}
            let parts=try columns.flatMap{try regions(page,$0)}
            for part in FreeScale.split(page,parts:parts) {
                try Task.checkCancellation()
                var f=try autoreleasepool {try recognize(cut(page,part),assist:assist)}
                if assist, f.kind == .formula, f.latex.hasPrefix("V_"),
                   (current.contains(where:{$0.text.localizedCaseInsensitiveContains("velocity") || $0.text.contains("速度")}) ||
                    f.latex.contains(#"\mathrm{m}\,\mathrm{s}^{-1}"#)) {
                    f.latex.replaceSubrange(f.latex.startIndex...f.latex.startIndex,with:"v")
                    f.note="按速度上下文排为 v，核对大小写和下标"
                }
                f.frame=CGRect(x:CGFloat(part.l)/CGFloat(page.width),y:CGFloat(part.t)/CGFloat(page.height),
                               width:CGFloat(part.width)/CGFloat(page.width),height:CGFloat(part.height)/CGFloat(page.height))
                let words=FreeText.words(f,on:page,in:part)
                current+=words;count+=words.count
            }
            if !current.isEmpty {rows.append(current)}
        }
        return InkPage(rows:rows)
    }
}

extension PageEngine {
    /// Grid mode deliberately bypasses line segmentation. Recognition context
    /// can improve a symbol, but only the address of the pen can place it.
    func parseCells(_ page:Gray,grid:CellGrid,mode:CellMode,fixed:Set<CellMark>=[],assist:Bool=true) throws -> InkPage {
        try Task.checkCancellation()
        try load()
        guard let lines, let equations else {throw InkError.problem("识别模型暂不可用。")}
        return try GridReader(words:lines,math:equations,library:library).parse(page,grid:grid,mode:mode,locked:fixed,assist:assist)
    }
}

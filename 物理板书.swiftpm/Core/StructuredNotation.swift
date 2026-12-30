import Foundation

/// A display operation over original, independently editable pieces of ink.
/// No synthetic fragment ever enters the lock table or the notebook.
struct NotationGroup: Sendable, Equatable {
    let items: [Fragment]
    let latex: String
    let frame: CGRect
}

enum StructuredNotation {
    /// Rows are in the same order as InkPage.gridded. An empty cell, a new
    /// template start, free text or an unreadable symbol breaks a run.
    static func groups(_ row:[Fragment])->[NotationGroup] {
        guard row.contains(where:{$0.role?.structure != nil}) else {return []}
        var output=[NotationGroup](),i=0
        while i<row.count {
            let first=i
            i+=1
            guard let at=row[first].cell?.at,let kind=row[first].role?.structure else {continue}
            var last=at
            while i<row.count {
                guard let position=row[i].cell?.at,position.row==at.row else {break}
                if position != last {
                    guard position.col>last.col, position.col-1==last.col,
                          let role=row[i].role,role != kind,role.structure==kind else {break}
                    last=position
                }
                i+=1
            }
            let pieces=Array(row[first..<i])
            guard let group=make(pieces,kind:kind),!output.contains(where:{$0.frame.intersects(group.frame)}) else {continue}
            // A correction, restoration or lasso edit may have left a
            // different glyph where this group would go. Never cover it.
            guard !row.indices.contains(where:{ n in
                (n<first || n>=i) && (row[n].frame.intersects(group.frame) ||
                    row[n].originalFrame.intersects(group.frame))
            }) else {continue}
            output.append(group)
        }
        return output
    }

    private static func make(_ items:[Fragment],kind:FormulaRole)->NotationGroup? {
        guard !items.isEmpty,items.count<=74 else {return nil}
        var marks=Set<CellMark>(),ids=Set<UUID>(),columns=[Int:FormulaRole]()
        var area=CGRect.null
        var firstCell:CGRect?
        for item in items {
            guard let role=item.role,role.structure==kind,let mark=item.cell,
                  (0..<37).contains(mark.at.col),(0..<37).contains(mark.at.row),
                  role.slots.contains(mark.slot),marks.insert(mark).inserted,ids.insert(item.id).inserted,
                  item.kind == .formula,Physics.valid(item.latex),!item.latex.tight.isEmpty,
                  !item.frame.isEmpty,!item.frame.isInfinite else {return nil}
            if let old=columns.updateValue(role,forKey:mark.at.col),old != role {return nil}
            // Reconstruct the exact normalized physical cell from the
            // template geometry. Geometry never depends on OCR ink bounds.
            let unit=role.unit(mark.slot)
            let w=item.frame.width/unit.width,h=item.frame.height/unit.height
            let cell=CGRect(x:item.frame.minX-w*unit.minX,y:item.frame.minY-h*unit.minY,width:w,height:h)
            guard w>0,h>0,w<=1,h<=1,cell.minX >= -0.00001,cell.minY >= -0.00001,
                  abs(cell.minX-CGFloat(mark.at.col)*w)<0.00001,
                  abs(cell.minY-CGFloat(mark.at.row)*h)<0.00001,
                  cell.maxX <= 1.00001,cell.maxY <= 1.00001 else {return nil}
            if let firstCell,let origin=items.first?.cell?.at {
                guard abs(w-firstCell.width)<0.00001,abs(h-firstCell.height)<0.00001,
                      abs(cell.minY-firstCell.minY)<0.00001,
                      abs(cell.minX-firstCell.minX-CGFloat(mark.at.col-origin.col)*w)<0.00001 else {return nil}
            } else {firstCell=cell}
            area=area.union(cell)
        }
        guard let firstCell,let latex=expression(items,kind:kind),Physics.valid(latex) else {return nil}
        let frame=area.insetBy(dx:firstCell.width*0.025,dy:firstCell.height*0.028)
        return NotationGroup(items:items,latex:latex,frame:frame)
    }

    private static func expression(_ pieces:[Fragment],kind:FormulaRole)->String? {
        func lane(_ slot:CellSlot)->String? {
            var value="",last:Int?
            for item in pieces where item.cell?.slot==slot {
                guard let c=item.cell?.at.col else {return nil}
                if let last,c != last+1 {return nil}
                // Adjacent TeX control words and letters need a separator.
                if value.hasRx(#"\\[A-Za-z]+$"#),item.latex.first?.isLetter==true {value+=" "}
                value+=item.latex
                last=c
            }
            return value.isEmpty ? nil:value
        }
        switch kind {
        case .fraction:
            guard let a=lane(.upper),let b=lane(.lower) else {return nil}
            return #"\frac{\#(a)}{\#(b)}"#
        case .derivative,.secondDerivative:
            guard let y=lane(.upper),let x=lane(.lower) else {return nil}
            if kind == .derivative {return #"\frac{\mathrm{d}\#(y)}{\mathrm{d}\#(x)}"#}
            return #"\frac{\mathrm{d}^{2}\#(y)}{\mathrm{d}\#(x)^{2}}"#
        case .summation:
            guard lane(.base) == #"\sum"#,let a=lane(.lower),let b=lane(.upper) else {return nil}
            return #"\sum_{\#(a)}^{\#(b)}"#
        case .limit:
            guard let x=lane(.base),let end=lane(.lower) else {return nil}
            return #"\lim_{\#(x)\to \#(end)}"#
        case .condition:
            guard lane(.base) == #"\to"#,let condition=lane(.upper) else {return nil}
            return #"\xrightarrow{\#(condition)}"#
        case .radical,.vector,.overline,.dot,.doubleDot:
            guard let body=lane(.base) else {return nil}
            let name:String
            switch kind {
            case .radical: name="sqrt"
            case .vector: name="vec"
            case .overline: name="overline"
            case .dot: name="dot"
            default: name="ddot"
            }
            return "\\"+name+"{"+body+"}"
        default: return nil
        }
    }
}

/// A full row keeps a base and both script boxes for every operand. These
/// display groups are rebuilt from live, independently locked fragments.
/// Only a complete pair earns a bar. A half-finished compound fraction can
/// show a completed inner pair, but it cannot produce the outer quotient.
struct FractionStack: Sendable {
    let items:[Fragment]
    let latex:String
    let frame:CGRect
    let rowCount:Int

    static func groups(_ page:InkPage, bands:[FormulaBand])->[Self] {
        let templates=bands.filter{$0.rows>1}
        guard !templates.isEmpty, FormulaBand.mapping(templates,cols:37,rows:37) != nil else {return []}
        let values=page.rows.flatMap{$0}
        var fields=[CellAddress:[Fragment]]()
        for v in values {if let a=v.cell?.at {fields[a,default:[]].append(v)}}
        var result=[Self]()
        for band in templates {
            var lanes=[[Fragment]]()
            for y in 0..<band.rows {
                var lane=[Fragment]()
                for x in 0..<band.count {
                    let a=CellAddress(row:band.start.row+y,col:band.start.col+x)
                    if let group=fields[a] {lane+=group.sorted{($0.cell?.order ?? 0)<($1.cell?.order ?? 0)}}
                }
                lanes.append(lane)
            }
            func make(_ range:Range<Int>)->Self? {
                let rows=range.map{lanes[$0]}
                guard let group=assemble(rows) else {return nil}
                let members=Set(group.items.map(\.id))
                guard !values.contains(where:{!members.contains($0.id) &&
                    ($0.frame.intersects(group.frame) || $0.originalFrame.intersects(group.frame))}) else {return nil}
                return group
            }
            if let full=make(0..<band.rows) {result.append(full)}
            else if band.rows==4 {
                if let top=make(0..<2) {result.append(top)}
                if let bottom=make(2..<4) {result.append(bottom)}
            }
        }
        return result
    }

    private static func assemble(_ lanes:[[Fragment]])->Self? {
        guard lanes.allSatisfy({!$0.isEmpty}) else {return nil}
        var w=CGFloat.zero,h=CGFloat.zero,seen=Set<CellMark>(),ids=Set<UUID>()
        var bounds=[CGRect](),terms=[String]()
        for lane in lanes {
            var row=CGRect.null,last:Int?
            for v in lane {
                guard v.kind == .formula,v.role == .math,v.vertical != true,
                      let mark=v.cell,mark.slot != .whole,seen.insert(mark).inserted,
                      ids.insert(v.id).inserted,Physics.valid(v.latex),!v.latex.tight.isEmpty else {return nil}
                let col=mark.at.col
                if mark.slot == .base {
                    if let last,col != last+1 {return nil}
                    last=col
                } else if last != col { return nil }
                let unit=FormulaRole.math.unit(mark.slot)
                if w==0 { w=v.frame.width/unit.width;h=v.frame.height/unit.height }
                let cell=CGRect(x:CGFloat(col)*w,y:CGFloat(mark.at.row)*h,width:w,height:h)
                let expected=unit.applying(.init(scaleX:w,y:h)).offsetBy(dx:cell.minX,dy:cell.minY)
                guard w>0,h>0,cell.maxX<=1.00001,cell.maxY<=1.00001,
                      abs(v.frame.minX-expected.minX)<0.00001,abs(v.frame.minY-expected.minY)<0.00001,
                      abs(v.frame.width-expected.width)<0.00001,abs(v.frame.height-expected.height)<0.00001
                else {return nil}
                row=row.union(cell)
            }
            let text=InkPage.transcription(lane)
            guard text.count>2,text.first=="$",text.last=="$" else {return nil}
            let value=String(text.dropFirst().dropLast())
            guard !value.contains("$"),Physics.valid(value) else {return nil}
            terms.append(value);bounds.append(row)
        }
        let whole=bounds.reduce(CGRect.null){$0.union($1)}
        func pair(_ i:Int)->String {#"\frac{\#(terms[i])}{\#(terms[i+1])}"#}
        let latex=lanes.count==4 ? #"\frac{\#(pair(0))}{\#(pair(2))}"#:pair(0)
        guard Physics.valid(latex) else {return nil}
        return Self(items:lanes.flatMap{$0},latex:latex,frame:whole.insetBy(dx:w*0.015,dy:h*0.016),rowCount:lanes.count)
    }
}

/// A complete fraction may borrow the adjacent handwritten variable and
/// equals sign for printing. Never infer either symbol from a guide, a PDF
/// background or an entry in the insert catalogue.
struct FractionExpression {
    let body:FractionStack
    var left=[Fragment]()
    var frame:CGRect
    var latex:String
    var items:[Fragment] {body.items+left}

    static func groups(_ page:InkPage,bands:[FormulaBand],excluding:Set<UUID>=[])->[Self] {
        var bodies=FractionStack.groups(page,bands:bands)
        for row in page.rows where row.contains(where:{$0.role == .fraction}) {
            for g in StructuredNotation.groups(row) where g.items.first?.role == .fraction {
                bodies.append(FractionStack(items:g.items,latex:g.latex,frame:g.frame,rowCount:1))
            }
        }
        guard !bodies.isEmpty else {return []}
        let all=Array(page.rows.joined())
        var used=excluding
        var result=[Self]()
        for body in bodies where body.items.allSatisfy({!used.contains($0.id)}) {
            var group=Self(body:body,frame:body.frame,latex:body.latex)
            if let first=body.items.first?.cell?.at,
               let band=bands.first(where:{$0.contains(first)}),band.rows==body.rowCount {
                group.join(at:band,among:all,excluding:used,bands:bands)
            }
            used.formUnion(group.items.map(\.id))
            result.append(group)
        }
        return result
    }

    static func variable(_ s:String)->Bool {
        (s.utf8.count==1 && s.first?.isLetter==true) ||
        GreekSymbols.palette.contains{$0.symbol==s || $0.tex==s}
    }

    private mutating func join(at band:FormulaBand,among all:[Fragment],excluding:Set<UUID>,bands:[FormulaBand]) {
        guard let v=body.items.first,let mark=v.cell,let unit=v.role?.unit(mark.slot) else {return}
        let w=v.frame.width/unit.width,h=v.frame.height/unit.height
        let c=band.start.col,edge=CGFloat(c)*w,axis=body.frame.midY
        // A partially filled four-row guide can produce two independent
        // inner fractions. Neither gets the label for the outer quotient.
        guard c>0,w>0,h>0,abs(body.frame.minX-edge)<w*0.04 else {return}
        let adjacent=all.filter { f in
            guard f.kind != .ink,f.vertical != true,f.role==nil || f.role == .math,
                  !excluding.contains(f.id),!f.frame.isEmpty else {return false}
            if let m=f.cell {
                return (c-2..<c).contains(m.at.col) &&
                    abs((CGFloat(m.at.row)+0.5)*h-axis)<0.51*h &&
                    !bands.contains{$0.contains(m.at) && $0.kind != .math}
            }
            let r=f.originalFrame
            return r.maxX<=edge && edge-r.maxX<2*w && abs(r.midY-axis)<0.60*h && r.height<h*1.15
        }
        let signs=adjacent.filter { f in
            if let m=f.cell {return !m.slot.isScript && m.at.col==c-1 && f.value=="="}
            let s=f.value.tight
            return edge-f.originalFrame.maxX<0.83*w && s.hasSuffix("=") &&
                (s=="=" || Self.variable(String(s.dropLast())))
        }
        guard signs.count==1,let sign=signs.first else {return}
        var prefix=[Fragment](),x:CGFloat
        if let m=sign.cell,adjacent.contains(where:{ $0.cell?.at == CellAddress(row:m.at.row,col:c-2) }) {
            let at=CellAddress(row:m.at.row,col:c-2)
            let parts=adjacent.filter{$0.cell?.at==at}.sorted{($0.cell?.order ?? 0)<($1.cell?.order ?? 0)}
            guard c>=2,let base=parts.first,base.cell?.slot.isScript==false,Self.variable(base.value),
                  Set(parts.compactMap(\.cell)).count==parts.count,
                  parts.dropFirst().allSatisfy({$0.cell?.slot.isScript==true && $0.kind == .formula && Physics.valid($0.latex)}),
                  !all.contains(where:{$0.cell?.at==CellAddress(row:at.row,col:at.col-1) &&
                      $0.role==nil && Self.variable($0.value)}) else {return}
            prefix=parts+[sign]
            x=CGFloat(c-2)*w
        } else {
            // Some older free-paper notes have one OCR fragment for 'E=',
            // others have two. Retain exactly the original correction targets.
            if sign.value.tight=="=" {
                let vars=adjacent.filter { f in
                    let gap=sign.originalFrame.minX-f.originalFrame.maxX
                    return f.cell==nil && gap>=0 && gap<0.8*w &&
                        abs(f.originalFrame.midY-sign.originalFrame.midY)<0.32*h && Self.variable(f.value)
                }
                guard vars.count==1,let candidate=vars.first,
                      !all.contains(where:{item in
                          guard item.cell==nil,item.id != candidate.id,let last=item.value.last,
                                last.isASCII && last.isLetter else {return false}
                          let gap=candidate.originalFrame.minX-item.originalFrame.maxX
                          return gap>=0 && gap<w*0.33 && abs(item.originalFrame.midY-candidate.originalFrame.midY)<h*0.32
                      }) else {return}
                prefix=vars
            }
            prefix.append(sign)
            x=max(0,prefix[0].originalFrame.minX-0.12*w)
        }
        let members=Set((prefix+body.items).map(\.id))
        let strip=CGRect(x:x,y:axis-h*0.5,width:edge-x,height:h)
        guard members.count==prefix.count+body.items.count,strip.width>0,strip.width<=2.6*w,
              !all.contains(where:{ other in !members.contains(other.id) &&
                  (other.frame.intersects(strip) || other.originalFrame.intersects(strip) ||
                   (other.cell != nil && prefix.contains(where:{$0.cell?.at==other.cell?.at}))) }) else {return}
        var code=""
        for item in prefix {
            if let slot=item.cell?.slot,slot.isScript {
                code+=(slot == .lower ? "_{":"^{")+item.latex+"}"
            } else {code+=item.value.tight}
        }
        guard Physics.valid(code+body.latex) else {return}
        left=prefix
        latex=code+body.latex
        frame=body.frame.union(strip.insetBy(dx:w*0.015,dy:h*0.03))
    }
}

extension InkPage {
    // Copy an assembled fraction once, next to its equality if present.
    // The original handwriting and the review list remain cell-by-cell.
    func plain(bands:[FormulaBand])->String {
        let stacks=FractionExpression.groups(self,bands:bands)
        guard !stacks.isEmpty else {return plain}
        var replace=[UUID:Fragment](),used=Set<UUID>()
        for group in stacks {
            if let first=group.left.first {
                var copy=first
                copy.kind = .formula;copy.text="";copy.role=nil;copy.latex=group.latex
                replace[first.id]=copy
                used.formUnion(group.items.map(\.id))
                continue
            }
            let stack=group.body
            if stack.rowCount==1 {continue}
            let members=Set(stack.items.map(\.id))
            let left=stack.items.compactMap{$0.cell?.at.col}.min() ?? 0
            let anchor=stack.items.first { part in
                guard let mark=part.cell,mark.slot == .base else {return false}
                return rows.contains { row in
                    row.contains { value in
                        guard let m=value.cell,!members.contains(value.id) else {return false}
                        return m.at.row==mark.at.row && m.at.col==left-1 && value.latex=="="
                    }
                }
            } ?? stack.items[0]
            var copy=anchor
            copy.latex=stack.latex
            if let m=anchor.cell {copy.cell=CellMark(at:.init(row:m.at.row,col:left),slot:.base)}
            replace[anchor.id]=copy
            used.formUnion(members)
        }
        return rows.compactMap { row in
            let parts=row.compactMap{used.contains($0.id) ? replace[$0.id]:$0}
            return parts.isEmpty ? nil:Self.transcription(parts)
        }.joined(separator:"\n")
    }
}

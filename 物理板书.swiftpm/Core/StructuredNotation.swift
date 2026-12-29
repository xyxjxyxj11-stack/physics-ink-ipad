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
    let lines:[CGRect] // midY = rule position, height = local weight reference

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
                guard let group=assemble(rows,band:band) else {return nil}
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

    private static func assemble(_ lanes:[[Fragment]],band:FormulaBand)->Self? {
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
        // A lone F occupies the left base box, not a complete square.
        // Span the written slots, including scripts, with just enough
        // overhang to clear their edges. Never move a locked symbol.
        func rule(_ area:CGRect,_ range:Range<Int>,_ weight:CGFloat)->CGRect {
            let ink=range.reduce(CGRect.null){all,i in lanes[i].reduce(all){$0.union($1.frame)}}
            let pad:CGFloat=weight>1 ? 0.31:weight==1 ? 0.105:0.045
            let x=max(area.minX+0.017*w,ink.minX-pad*w)
            let end=min(area.maxX-0.017*w,ink.maxX+pad*w)
            return CGRect(x:x,y:area.midY-h*weight/2,width:end-x,height:h*weight)
        }
        func pair(_ i:Int)->String {#"\frac{\#(terms[i])}{\#(terms[i+1])}"#}
        var lines=[CGRect](),latex=pair(0)
        if lanes.count==4 {
            latex=#"\frac{\#(pair(0))}{\#(pair(2))}"#
            lines=[rule(bounds[0].union(bounds[1]),0..<2,0.84),
                   rule(whole,0..<4,1.55),
                   rule(bounds[2].union(bounds[3]),2..<4,0.84)]
        } else {
            lines=[rule(whole,0..<2,band.rows==4 ? 0.84:1)]
        }
        guard Physics.valid(latex) else {return nil}
        return Self(items:lanes.flatMap{$0},latex:latex,frame:whole.insetBy(dx:w*0.015,dy:h*0.016),lines:lines)
    }
}

extension InkPage {
    // Copy an assembled fraction once, next to its equality if present.
    // The original handwriting and the review list remain cell-by-cell.
    func plain(bands:[FormulaBand])->String {
        let stacks=FractionStack.groups(self,bands:bands)
        guard !stacks.isEmpty else {return plain}
        var replace=[UUID:Fragment](),used=Set<UUID>()
        for stack in stacks {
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

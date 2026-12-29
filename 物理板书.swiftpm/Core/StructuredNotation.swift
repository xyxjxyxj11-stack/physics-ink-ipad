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

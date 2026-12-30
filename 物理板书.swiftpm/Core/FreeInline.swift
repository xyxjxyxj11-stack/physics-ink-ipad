import Foundation

/// A large letter with long horizontal and vertical strokes can be
/// classified as a drawing. Only undo that particular column break
/// when the same pixels also support a complete, aligned relation.
enum FreeInline {
    static func join(_ g:Gray,columns:[Box],read:(Box)throws->Reading) throws -> [Box] {
        guard columns.count>=2 else {return columns}
        var result=[Box]()
        for right in columns {
            guard let left=result.last,left.r<right.l else {result.append(right);continue}
            let h=left.height,both=left.joined(right)
            guard left.width*3>=h,left.width*4<=5*h,
                  right.l-left.r<=h*2/3,right.height*2>=h,right.height*2<=3*h,
                  abs(left.cy-right.cy)*3<=h,PageLayout.isDiagram(g,left),
                  !PageLayout.isDiagram(g,both),
                  // An outline or two perpendicular axes may also read as a letter.
                  g.inkBox(left.expanded(-left.width/4,-h/4),below:185) != nil,
                  g.inkBox(Box(left.r,both.t,right.l,both.b),below:185)==nil,
                  g.inkBox(Box(right.l,both.t,right.r,both.b),below:185)==right
            else {result.append(right);continue}
            let pieces=PageLayout.parts(g,both,gap:0.01)
            guard (3...14).contains(pieces.count),pieces[0]==left,
                  pieces[1].l==right.l,abs(pieces[1].cy-left.cy)*4<=h,
                  pieces[2].l-pieces[1].r<=h*2/3,
                  GridReader.operatorSign(g,pieces[1])=="=",
                  PageLayout.hasEqualities(g,both,count:1,requireLabel:false)
            else {result.append(right);continue}
            let symbol=try read(left)
            guard symbol.value.count==1,symbol.value.hasRx(#"^[a-zA-Zα-ωΑ-Ω]$"#),
                  symbol.score>=0.90 else {result.append(right);continue}
            let line=try read(both),value=line.value.tight.replacingOccurrences(of:"＝",with:"=")
            guard line.score>=0.87,line.lowest>=0.60,!value.hasHan,value.count>2,
                  value.hasPrefix(symbol.value+"="),value.filter({$0=="="}).count==1
            else {result.append(right);continue}
            result[result.count-1]=both
        }
        return result
    }
}

import Foundation

/// A paragraph separator can cut a small numerator away from its rule.
/// Recover only stacks whose horizontal projection, equals sign (when
/// present) and independent equation reading agree on the same structure.
enum FreeStacks {
    struct Shape {
        let labelled:Bool
        let depth:Int
    }

    static func shape(_ image:Gray,_ q:Box)->Shape? {
        guard q.height>=30,q.width>=14,q.width<q.height*6,q.height<=q.width*5 else {return nil}
        let parts=PageLayout.parts(image,q,gap:0.01)
        guard let last=parts.last else {return nil}
        let labelled=parts.count>1
        if labelled {
            guard parts.count==3,last.height==q.height,parts[0].height*2<q.height,
                  abs(parts[0].cy-parts[1].cy)*6<q.height,
                  abs(parts[1].cy-q.cy)*5<q.height,
                  PageLayout.hasEqualities(image,q,count:1,requireLabel:false) else {return nil}
        }
        // There must be a complete, isolated rule between both operands.
        // Restrict the scan to the ratio, so the equals sign does not link
        // its rows together or become a second rule.
        var rows=[Box](),top:Int?
        for y in last.t...last.b {
            if y<last.b,image.inkBox(Box(last.l,y,last.r,y+1),below:185) != nil {
                if top==nil {top=y}
            } else if let t=top {
                guard rows.count<9,let b=image.inkBox(Box(last.l,t,last.r,y),below:185) else {return nil}
                rows.append(b)
                top=nil
            }
        }
        guard rows.count==3 || rows.count==7 else {return nil}
        func stack(_ a:Box,_ rule:Box,_ b:Box)->Bool {
            let h=max(a.height,b.height)
            let bounds=a.joined(b)
            guard min(a.height,b.height)>=8,rule.width>=12,rule.height*5<=rule.width,
                  rule.height*3<=min(a.height,b.height),rule.width*10>=bounds.width*9,
                  abs(rule.cx-a.cx)*5<=rule.width,abs(rule.cx-b.cx)*5<=rule.width,
                  (rule.t-a.b)*4<=3*h,(b.t-rule.b)*4<=3*h,
                  min(a.height,b.height)*3>=h else {return false}
            // Neither a pair of strokes nor a dotted leader is a solid bar.
            return (rule.t..<rule.b).contains { y in
                var run=0
                for x in rule.l..<rule.r {
                    run=image.pixels[y*image.width+x]<185 ? run+1:0
                    if run*10>=rule.width*9 {return true}
                }
                return false
            }
        }
        let center=rows[rows.count/2]
        guard abs(center.cy-last.cy)*5<=last.height,
              !labelled || abs(center.cy-parts[1].cy)*9<=last.height else {return nil}
        if rows.count==3 {
            guard stack(rows[0],center,rows[2]) else {return nil}
        } else {
            guard stack(rows[0],rows[1],rows[2]),stack(rows[4],rows[5],rows[6]),
                  stack(rows[0].joined(rows[2]),center,rows[4].joined(rows[6])) else {return nil}
        }
        return Shape(labelled:labelled,depth:rows.count/2)
    }

    static func read(_ image:Gray,shape:Shape,math:FormulaReader)throws->Fragment? {
        try Task.checkCancellation()
        let reading=try math.read(image)
        let tex=Physics.tidy(reading.value)
        guard reading.score>=0.89,Physics.valid(tex),!Physics.leakedStyle(tex),
              !tex.contains("{}"),!tex.contains(#"\begin"#),
              tex.filter({$0=="="}).count==(shape.labelled ? 1:0),
              tex.components(separatedBy:#"\frac{"#).count==shape.depth+1,
              tex.hasSuffix("}"),tex.hasRx(#"^(?:[a-zA-Z]|\\[a-zA-Z]+)?=?\\frac\{"#)
              else {return nil}
        return Fragment(kind:.formula,text:"",latex:tex,note:"按分数线合并排版，请核对分子和分母",
                        source:image.png() ?? Data())
    }

    // A square-root roof and a tall digit below it may look like two chart
    // axes. A real radical also has a notch followed by a rising diagonal.
    static func radical(_ g:Gray,_ q:Box)->Bool {
        guard q.height>=20,q.width>q.height,q.width<=q.height*10 else {return false}
        let roof=Box(q.l,q.t,q.r,q.t+max(2,q.height/12))
        guard let bar=g.inkBox(roof,below:185),bar.width*5>=q.width*3,
              bar.l-q.l>=q.height/4,bar.l-q.l<=q.height,
              q.r-bar.r<max(3,q.width/18) else {return false}
        // Check both arms, not just the long upper stroke.
        let foot=Box(q.l,q.b-max(2,q.height/9),bar.l,q.b)
        guard let low=g.inkBox(foot,below:185),low.width*2<bar.l-q.l,
              low.cx>q.l,low.cx<bar.l else {return false}
        let half=Box(q.l,q.cy-q.height/8,low.cx,q.cy+q.height/8)
        guard g.inkBox(half,below:185) != nil else {return false}
        for k in 1...3 {
            let x=low.cx+(bar.l-low.cx)*k/4,y=q.b-q.height*k/4
            let delta=max(3,q.height/10)
            if g.inkBox(Box(x-delta,y-delta,x+delta,y+delta),below:185)==nil {return false}
        }
        return true
    }
}

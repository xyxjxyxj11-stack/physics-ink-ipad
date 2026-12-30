import Foundation

/// A transient drawing instruction. It never replaces a Fragment in the
/// notebook, the lock file, a correction or an undo snapshot.
struct PrintSpan:Sendable {
    let items:[Fragment]
    let value:String
    let frame:CGRect
    let math:Bool
    let word:Bool
    var leader:Fragment {items[0]}
    // 1 = two half-height lanes. 2 and 4 = rows with their own scripts.
    // The PDF and hit targets come from one measured KaTeX expression.
    var fractionRows=0
    var fraction:Bool {fractionRows>0}
    var rules=[CGRect]()
    var leftCount=0
    var bodyFrame:CGRect?
    var bodyItems:ArraySlice<Fragment> {items.dropLast(leftCount)}
    var leftItems:ArraySlice<Fragment> {items.suffix(leftCount)}
    // If a joined equation fails, detach the label first so that a
    // separately printable fraction is not downgraded to individual cells.
    var retryItems:ArraySlice<Fragment> {leftCount>0 ? leftItems:items[...]}
    var id:String {leader.id.uuidString}

    init(single:Fragment) {
        items=[single];value=single.value;frame=single.frame
        math=single.kind == .formula;word=false
    }
    init(_ items:[Fragment],value:String,rect:CGRect,word:Bool=false) {
        self.items=items;self.value=value;frame=rect;math = !word;self.word=word
        if items.count>1,items.first?.role?.structure == .fraction {fractionRows=1}
    }
    var requiresLayout:Bool {word || items.count>1 || value != leader.value || frame != leader.frame || math != (leader.kind == .formula)}
    func payload(height:CGFloat)->[String:Any] {
        let v=leader
        let role=word ? "naturalWord":requiresLayout ? (v.role?.structure?.rawValue ?? "structure"):(v.role?.rawValue ?? "")
        let slot=word ? "word":requiresLayout && v.cell != nil ? "group":(v.cell?.slot.rawValue ?? "")
        var data:[String:Any]=["id":id,"value":value,"math":math,"vertical":v.vertical ?? false,"slot":slot,
                "color":v.inkColor ?? "","x":frame.minX,"y":frame.minY,"w":frame.width,"h":frame.height,
                "role":role,"project":requiresLayout]
        if fraction,let first=v.cell,let unit=v.role?.unit(first.slot),unit.height>0 {
            let step=height*v.frame.height/unit.height
            data["em"]=FormulaSizing.plateEm*FormulaSizing.scale(for:step)
            data["role"]="fraction"
            data["lanes"]=fractionRows==1 ? 2:fractionRows
            if let bodyFrame {data["axis"]=(bodyFrame.midX-frame.minX)/frame.width}
            data["parts"]=bodyItems.compactMap { item -> [String:Any]? in
                guard let mark=item.cell else {return nil}
                let row=fractionRows==1 ? (mark.slot == .upper ? 0:1):mark.at.row-first.at.row
                return ["row":row,"value":item.latex,
                        "slot":fractionRows==1 ? "base":mark.slot.rawValue,"color":item.inkColor ?? ""]
            } + leftItems.map { item -> [String:Any] in
                let slot=item.cell?.slot ?? .base
                return ["row":-1,"value":item.value.tight,
                        "slot":slot.isScript ? slot.rawValue:"base","color":item.inkColor ?? ""]
            }
        }
        return data
    }

    // A word can occupy less than its writing grid. WebKit measures each
    // character in the final shaped text run. This preserves kerning, ligatures
    // and a separate correction target for every physical letter.
    mutating func project(_ points:[Double]?,into output:inout [UUID:CGRect])->Bool {
        guard requiresLayout else {return true}
        guard let p=points,p.count>=4,p.allSatisfy(\.isFinite) else {return false}
        let area=CGRect(x:p[0],y:p[1],width:p[2],height:p[3]).intersection(frame)
        guard !area.isNull,!area.isEmpty else {return false}
        if fraction {
            let count=fractionRows==4 ? 3:1
            guard p.count==4*(1+items.count+count) else {return false}
            for i in 0..<(items.count+count) {
                let j=(i+1)*4
                let b=CGRect(x:p[j],y:p[j+1],width:p[j+2],height:p[j+3]).intersection(frame)
                guard !b.isNull,!b.isEmpty else {return false}
                if i<items.count {output[items[i].id]=b}
                else {rules.append(b)}
            }
        } else if word {
            guard p.count==4+items.count*2 else {return false}
            for (i,v) in items.enumerated() {
                let minX=max(frame.minX,p[4+i*2]),maxX=min(frame.maxX,p[5+i*2])
                guard maxX>minX else {return false}
                output[v.id]=CGRect(x:minX,y:frame.minY,width:maxX-minX,height:frame.height)
            }
        } else {
            let logical=items.reduce(CGRect.null){$0.union($1.frame)}
            guard !logical.isEmpty else {return false}
            for item in items {
                let local=item.frame.offsetBy(dx:-logical.minX,dy:-logical.minY)
                let scaled=local.applying(.init(scaleX:area.width/logical.width,y:area.height/logical.height))
                output[item.id]=scaled.offsetBy(dx:area.minX,dy:area.minY)
            }
        }
        return true
    }
}

struct PrintLayout {
    let spans:[PrintSpan]
    let items:[Fragment]
    let composites:[PrintSpan]
    private static func letter(_ v:Fragment)->Bool {
        v.kind == .text && v.cell?.slot == .whole && v.role==nil && !v.inColumn &&
            v.text.utf8.count==1 && v.text.first?.isLetter==true
    }
    private static func connected(_ a:Fragment,_ b:Fragment,bands:[FormulaBand])->Bool {
        guard let left=a.cell?.at,let right=b.cell?.at,
              left.pitch==right.pitch,left.row==right.row,(1...2).contains(right.col-left.col),
              a.inkColor==b.inkColor else {return false}
        let gap=right.col>left.col+1
        if gap && bands.contains(where:{$0.contains(left.offset(col:1))}) {return false}
        let height=min(a.frame.height,b.frame.height)
        return height>0 && abs(a.frame.midY-b.frame.midY)<height*0.15 &&
            b.frame.minX>a.frame.minX && b.frame.minX-a.frame.maxX<max(a.frame.width,b.frame.width)*(gap ? 1.9:0.6)
    }
    init(_ page:InkPage,natural:Bool,individual:Bool=false,bands:[FormulaBand]=[],separate:Set<UUID>=[]) {
        let all=page.rows.flatMap{$0}.filter{$0.kind != .ink && $0.frame.width>0 && $0.frame.height>0}
        items=all
        var taken=Set<UUID>(),groups=[PrintSpan]()
        func collect(_ items:[Fragment],_ latex:String,_ frame:CGRect) {
            guard let first=items.first,!frame.isEmpty,!latex.isEmpty,latex.count<2049,
                  items.allSatisfy({$0.kind != .ink && !$0.inColumn && !taken.contains($0.id) && !separate.contains($0.id) &&
                      (first.role?.structure == .fraction || $0.inkColor==first.inkColor)}) else {return}
            let group=PrintSpan(items,value:latex,rect:frame)
            guard group.requiresLayout else {return}
            taken.formUnion(items.map(\.id));groups.append(group)
        }
        if !individual {
            for stack in FractionExpression.groups(page,bands:bands,excluding:separate) {
                var group=PrintSpan(stack.items,value:stack.latex,rect:stack.frame)
                group.fractionRows=stack.body.rowCount
                group.leftCount=stack.left.count
                if !stack.left.isEmpty {group.bodyFrame=stack.body.frame}
                taken.formUnion(stack.items.map(\.id));groups.append(group)
            }
            for row in page.rows {
                // Dedicated templates have priority over SI formatting.
                for group in StructuredNotation.groups(row) where group.items.first?.role != .fraction {
                    collect(group.items,group.latex,group.frame)
                }
                for group in ScienceStyle.groups(row) {
                    collect(group.items,group.latex,group.frame)
                }
                if !natural {continue}
                var run=[Fragment]()
                func close() {
                    defer {run.removeAll(keepingCapacity:true)}
                    guard run.count>1 else {return}
                    var text="",last:Int?,hasWord=false
                    for part in run {
                        guard let col=part.cell?.at.col else {return}
                        if let last {
                            if col==last+2 {text+=" "} else {hasWord=true}
                        }
                        text+=part.text;last=col
                    }
                    // Preserve lists like "A  B  C" in separate physical cells.
                    guard hasWord else {return}
                    let box=run.reduce(CGRect.null){$0.union($1.frame)}
                    groups.append(PrintSpan(run,value:text,rect:box,word:true))
                    taken.formUnion(run.map(\.id))
                }
                for v in row {
                    guard Self.letter(v),!taken.contains(v.id),!separate.contains(v.id) else {close();continue}
                    if let prev=run.last,!Self.connected(prev,v,bands:bands) {close()}
                    run.append(v)
                }
                close()
            }
        }
        composites=groups
        if groups.isEmpty {spans=all.map{PrintSpan(single:$0)}}
        else {
            let leaders=Dictionary(uniqueKeysWithValues:groups.map{($0.leader.id,$0)})
            spans=all.compactMap {taken.contains($0.id) ? leaders[$0.id]:PrintSpan(single:$0)}
        }
    }
}

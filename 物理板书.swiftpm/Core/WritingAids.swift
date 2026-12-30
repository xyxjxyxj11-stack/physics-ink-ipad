import Foundation

/// The timing comes only from pen lifts. Ignore long pauses and duplicate
/// callbacks from PencilKit's final force sample. Nothing is recorded on disk.
struct WritingRhythm:Sendable {
    private(set) var gap:TimeInterval?
    private var ended:TimeInterval?
    mutating func began(at now:TimeInterval) {
        guard let end=ended else {return}
        let d=now-end
        if d>1.7 {gap=nil}
        else if (0.025...0.55).contains(d) {gap=gap.map{$0*0.55+d*0.45} ?? d}
        ended=nil
    }
    mutating func lifted(at now:TimeInterval) {
        if ended==nil {ended=now}
    }
    func wait(mode:CellMode,onGrid:Bool,mixed:Bool)->TimeInterval {
        // A short inter-stroke gap must not commit the first half of a
        // multi-stroke character. Leave a little extra time for unruled words.
        let floor:TimeInterval
        switch mode {
        case .chinese:floor=0.36
        case .auto:floor=mixed ? 0.32:0.34
        case .english:floor=0.25
        case .physics,.greek:floor=0.22
        }
        let base=onGrid ? floor:max(0.34,floor)
        return min(0.40,max(base,(gap ?? 0.12)*1.22+0.08))
    }
}

/// A tap chooses among visually related symbols only. No inferred value is
/// automatically substituted. Corrections carry the original stroke binding.
struct QuickChoice:Identifiable,Sendable {
    let label:String
    let spoken:String
    let fragment:Fragment
    var id:String {spoken}
    static let groups=["vVνυ","pPρ","uUμ","wWωΩ","oO0Ω","1Il|","xX×χ","Eeε∈",
        "aAα","bBβ","dDδΔ","gGγΓ","hHη","kKκΚ","nNηΠ","rRρ","sS5σΣ","tTτ",
        "yYγ","zZ2ζ","πΠn","λΛ∧","θϑΘ0","φϕΦ","mMμ","cC","fFφ","qQ9",
        "6bG","8Bβ","−+±=","∫Sf","°0o"]
    static let substitutions=["×":#"\times"#,"−":"-","±":#"\pm"#,"∈":#"\in"#,"∧":#"\wedge"#,
                              "∫":#"\int"#,"°":#"{}^\circ"#]
    static func display(_ value:String)->String {
        GreekSymbols.palette.first{$0.tex==value}?.symbol ??
            substitutions.first{$0.value==value}?.key ?? value
    }
    static func code(_ s:String)->String {
        GreekSymbols.palette.first{$0.symbol==s}?.tex ?? substitutions[s] ?? s
    }
    static func suggestions(for chosen:Fragment,among parts:[Fragment],grid:CellGrid)->[Self] {
        guard chosen.kind != .ink else {return []}
        let mark=chosen.cell, role=chosen.role
        let single=display(chosen.value)
        var list=[Self]()
        if single.count==1,!single.hasHan && (role==nil || role == .math || role == .variable || mark?.slot.isScript==true) {
            // Some symbols occur in several groups. Show all direct choices
            // without inferring relationships through a shared neighbour.
            let matching=groups.filter{$0.contains(single)}.joined()
            let basic=matching.isEmpty && single.first?.isASCII==true && single.first?.isLetter==true ?
                single.lowercased()+single.uppercased():matching
            var seen=Set<String>()
            for ch in basic {
                let label=String(ch),value=code(label)
                guard seen.insert(value).inserted else {continue}
                var item=chosen
                item.note=""
                let text=chosen.kind == .text && ch.isASCII && ch.isLetter
                item.kind=text ? .text:.formula
                item.text=text ? value:""
                item.latex=text ? "":value
                list.append(Self(label:label,spoken:label,fragment:item))
            }
        }
        if let mark,chosen.kind == .formula,chosen.value.count<=4,
           role==nil || role == .math || role == .chemical || role == .numbers ||
           (role == .integral && mark.slot.isScript) {
            let slots=role?.slots ?? [.base,.upper,.lower]
            let others=parts.filter{$0.id != chosen.id && $0.cell?.at==mark.at}
            var position=0
            for alternative in slots where alternative != mark.slot {
                guard !others.contains(where:{$0.cell?.slot==alternative || $0.cell?.slot == .whole}) else {continue}
                // A main letter must stay in place when it already owns
                // indices. Moving a lone digit never displaces its neighbour.
                if !mark.slot.isScript && (!others.isEmpty || !chosen.value.allSatisfy(\.isNumber)) {continue}
                if alternative == .base && role == .integral {continue}
                var v=chosen
                v.cell=CellMark(at:mark.at,slot:alternative)
                v.inkFrame=chosen.originalFrame
                v.frame=grid.frame(mark.at,slot:alternative)
                v.note=""
                let label=alternative == .upper ? "上标":alternative == .lower ? "下标":"主格"
                list.insert(Self(label:label,spoken:label,fragment:v),at:position)
                position+=1
            }
        }
        return list
    }
}

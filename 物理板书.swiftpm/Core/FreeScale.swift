import Foundation

/// The line reader may join unlike sizes into one crop. Only split across
/// untouched paper between two complete bodies sharing a baseline. Keep
/// the original pixel bounds and leave recognition to the normal pipeline.
enum FreeScale {
    static func split(_ page:Gray,parts:[Box])->[Box] {
        let result=parts.flatMap { part -> [Box] in
            guard part.height>=18,part.width>=part.height,
                  page.bounds.shared(part)==part else {return [part]}
            let groups=PageLayout.parts(page,part,gap:0.36)
            guard (2...10).contains(groups.count),let first=groups.first,
                  first.l==part.l,groups.last?.r==part.r else {return [part]}
            var current=first,output=[Box]()
            for (left,right) in zip(groups,groups.dropFirst()) {
                let small=left.height<right.height ? left:right
                let big=left.height<right.height ? right:left
                let gap=right.l-left.r
                // A lower index can finish near the baseline. Require
                // extra room to the right of a large potential base.
                let clearance=big==left ? 55:40
                if small.height*2<=big.height,small.height*6>=big.height,
                   gap*100>=big.height*clearance,gap*5>=small.height*4,
                   abs(left.b-right.b)<=max(2,min(small.height/4,big.height/10)),
                   page.inkBox(Box(left.r,part.t,right.l,part.b),below:185)==nil {
                    output.append(current)
                    current=right
                } else {
                    current=current.joined(right)
                }
            }
            guard !output.isEmpty else {return [part]}
            output.append(current)
            // Retain fractions, scripts, punctuation and equation rows
            // intact. A point or a dash cannot establish a writing size.
            guard !PageLayout.isDiagram(page,part),
                  !PageLayout.hasEqualities(page,part,count:1,requireLabel:false),
                  groups.allSatisfy({body(page,$0)}),
                  output.allSatisfy({page.inkBox(Box($0.l,part.t,$0.r,part.b),below:185)==$0}) else {return [part]}
            return output
        }
        return result.count<=84 ? result:parts
    }

    private static func body(_ page:Gray,_ b:Box)->Bool {
        guard b.height>=9,b.width>=5,b.width*4>=b.height,b.width<=b.height*8,
              GridReader.operatorSign(page,b)==nil,!PageLayout.isDiagram(page,b) else {return false}
        // The waist of an 8 can fill a broad projection strip. A fraction
        // additionally has separate tiers or a genuine continuous rule.
        let rule=PageLayout.fractionStroke(page,b)
        var dark=0,openRows=0
        for y in b.t..<b.b {
            var run=0,longest=0,strokes=0
            for x in b.l..<b.r {
                if page.pixels[y*page.width+x]<185 {
                    if run==0 {strokes+=1}
                    dark+=1;run+=1;longest=max(longest,run)
                } else {run=0}
            }
            if strokes>=2 {openRows+=1}
            if rule,abs(y-b.cy)*4<=b.height,longest==0 || longest*20>=19*b.width {return false}
        }
        // Antialiasing can almost fill the counters of a small numeral.
        // A solid decimal point has no repeated gaps between strokes.
        return dark*10<7*b.area || openRows*4>=b.height
    }
}

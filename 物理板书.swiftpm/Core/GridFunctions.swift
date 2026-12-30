import Foundation

/// Isolated OCR crops lose relative case. Only restore x-height letters
/// inside a complete mathematical function and its short argument.
enum GridFunctions {
    static func resolve(_ result:inout InkPage,mode:CellMode) {
        guard mode == .physics || mode == .auto else {return}
        for r in result.rows.indices {
            let row=result.rows[r]
            guard row.count>=4 else {continue}
            var start=0
            for j in 0...row.count {
                if j<row.count,!["=","+","-"].contains(row[j].latex) {continue}
                defer {start=j+1}
                guard (4...5).contains(j-start) else {continue}
                let run=row[start..<j]
                guard run.allSatisfy({ f in
                    f.kind == .formula && f.role==nil && f.cell?.slot == .base &&
                    f.latex.count==1 && f.latex.first?.isASCII == true
                }) else {continue}
                let cells=run.compactMap{$0.cell?.at}
                guard cells.indices.dropFirst().allSatisfy({ p in
                    let gap=cells[p].col-cells[p-1].col
                    return cells[p].pitch==cells[0].pitch && cells[p].row==cells[0].row && (gap==1 || p==3 && gap==2)
                }) else {continue}
                let letters=run.map(\.latex)
                let name=letters.prefix(3).joined().lowercased()
                guard ["sin","cos","tan","exp","log"].contains(name),
                      let arg=letters.last,["x","y","z","t"].contains(arg.lowercased()),
                      letters.count==4 || letters[3].first?.isNumber==true else {continue}
                // As in GridWords, keep ambiguous compact English spellings.
                if name=="cos" && letters.count==4 && ["t","y"].contains(arg.lowercased()),
                   cells[3].col==cells[2].col+1 {continue}
                // A dotted i, a t or a full-size digit provides the cap
                // height. Require a lowercase member of the function and a
                // second, short letter at the same height as the candidate.
                let height=run.map{$0.originalFrame.height}
                let anchors=letters.indices.filter { ["i","t","l"].contains(letters[$0]) || letters[$0].first?.isNumber==true }
                guard let cap=anchors.map({height[$0]}).max(),cap>0 else {continue}
                let short=Set(["s","n","c","o","a","x","e","z"])
                let low=letters.indices.filter{ short.contains(letters[$0]) && height[$0]<cap*0.9 }
                guard !low.isEmpty else {continue}
                for k in letters.indices where letters[k].first?.isUppercase==true {
                    // A wide italic capital can also appear short after fitting
                    // the crop. Require matching x-height, not just a short box.
                    guard short.contains(letters[k].lowercased()),height[k]<cap*0.84,
                          low.contains(where:{abs(height[$0]-height[k])<=height[$0]*0.08}) else {continue}
                    if let crop=try? Gray.decode(row[start+k].source),let b=crop.inkBox(below:185),
                       GreekSymbols.supportsCapital(crop,b,letters[k]) {continue}
                    result.rows[r][start+k].latex=letters[k].lowercased()
                    result.rows[r][start+k].note="按函数内的字高核对大小写"
                }
            }
        }
    }
}

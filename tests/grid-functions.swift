// Case control for synthetic, already segmented formula letters.
// No assets, handwriting, or per-user profiles enter this check.
import Foundation

@main struct FunctionCaseChecks {
    static func main() {
        var count=0
        func check(_ raw:String,_ heights:[Int],_ expected:String,mode:CellMode = .physics,
                   text:Bool=false,slot:CellSlot = .base,role:FormulaRole?=nil) {
            let letters=raw.enumerated().filter{!$0.element.isWhitespace}
            precondition(letters.count==heights.count)
            let fragments=zip(letters,heights).map{ pair,height -> Fragment in
                let mark=CellMark(at:CellAddress(row:1,col:pair.offset+1),slot:slot)
                let box=CGRect(x:Double(pair.offset),y:1,width:0.8,height:Double(height)/100)
                return Fragment(kind:text ? .text:.formula,text:text ? String(pair.element):"",
                                latex:text ? "":String(pair.element),note:"",source:Data([1,2,3]),frame:box,
                                cell:mark,inkFrame:box,role:role)
            }
            var result=InkPage(rows:[fragments])
            GridFunctions.resolve(&result,mode:mode)
            let row=result.rows[0]
            precondition(row.map(\.value).joined()==expected,"Failure for "+raw+" → "+result.plain)
            for (i,old) in fragments.enumerated() {
                var reference=old
                if old.value != row[i].value {
                    precondition(!row[i].note.isEmpty && row[i].latex==old.latex.lowercased())
                    reference.latex=row[i].latex
                    reference.note=row[i].note
                }
                precondition(reference==row[i],"Changed a region, slot, source, role or identifier")
            }
            count+=1
        }
        check("sin X",[47,65,47,46],"sinx")
        check("Cos t",[45,46,45,61],"cost")
        check("SInX",[65,65,47,65],"SInX")
        check("Sin2t",[45,63,46,65,61],"sin2t")
        check("Cos7t",[44,46,46,65,61],"cos7t")
        check("a=tan3Z",[46,16,61,45,45,65,45],"a=tan3z")
        check("sinX",[46,64,47,63],"sinX")
        // An italic X can be wider than the available box before fitting.
        check("sinX",[47,65,47,53],"sinX")
        check("SinX",[47,47,34,38],"SinX")
        check("sinX",[48,48,48,48],"sinX")
        check("SINX",[63,63,63,63],"SINX")
        check("COS2T",[62,63,61,63,61],"COS2T")
        check("C0s2t",[45,47,45,65,61],"C0s2t")
        check("F=ma",[63,15,45,46],"F=ma")
        check("Cost",[43,44,45,62],"Cost",mode:.auto)
        check("Sine",[45,65,45,45],"Sine",mode:.auto)
        check("Since",[45,65,45,45,45],"Since",mode:.auto)
        check("sinX",[46,64,47,45],"sinX",mode:.auto,text:true)
        check("si nX",[46,64,47,45],"sinX")
        check("sin  X",[46,64,47,45],"sinX")
        check("sinX",[46,64,47,45],"sinX",slot:.upper)
        check("sinX",[46,64,47,45],"sinX",role:.math)
        for mode:CellMode in [.english,.greek,.chinese] {
            check("sinX",[46,64,47,45],"sinX",mode:mode)
        }
        print("PASS",count,"function and control cases")
    }
}

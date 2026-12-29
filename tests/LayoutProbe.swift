import Foundation
@main struct Probe {
    static func main() throws {
        let base=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("物理板书.swiftpm/Assets")
        let line=try LineReader(base),math=try FormulaReader(base)
        for path in CommandLine.arguments.dropFirst() {
            let g=PageLayout.clean(try Gray.decode(Data(contentsOf:URL(fileURLWithPath:path))))
            for row in PageLayout.bands(g) {
                let raw=g.crop(row,margin:max(2,row.height/10))
                print(row,try line.read(raw).value)
                for q in PageLayout.parts(g,row) {
                    let i=g.crop(q,margin:max(2,q.height/10))
                    let t=try line.read(i)
                    print("  ",q,t.value,String(format:"%.2f",t.score),PageLayout.script(i) as Any)
                    if !t.value.contains(where: { $0.isLetter && $0.isASCII == false }) {
                        let r=try math.read(i)
                        print("    ",r.value,String(format:"%.2f %.2f",r.score,r.lowest))
                    }
                }
            }
        }
    }
}

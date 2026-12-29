import Foundation
@main struct Probe {
    static func main() throws {
        let base=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("物理板书.swiftpm/Assets")
        let math=try FormulaReader(base)
        for path in CommandLine.arguments.dropFirst() {
            try autoreleasepool {
                let g=try Gray.decode(Data(contentsOf:URL(fileURLWithPath:path))).normalized()
                guard let q=g.inkBox() else {return}
                let i=g.crop(q,margin:max(2,q.height/12))
                print(path)
                for k in [0.0,0.02,0.045,0.085,0.13,0.175,0.24,0.31,0.4,0.5] {
                    let r=try math.read(i,margin:Int((k*Double(q.height)).rounded()))
                    print(k,String(format:"%.3f %.2f",r.score,r.lowest),r.value.replacingOccurrences(of:" ",with:""))
                }
            }
        }
    }
}

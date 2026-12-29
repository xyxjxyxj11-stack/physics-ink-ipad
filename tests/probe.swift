import Foundation
@main struct Probe {
    static func main() throws {
        let base=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("物理板书.swiftpm/Assets")
        let t=Date()
        let math=try FormulaReader(base), line=try LineReader(base)
        print("Core ML ready",Date().timeIntervalSince(t))
        for path in CommandLine.arguments.dropFirst() {
            try autoreleasepool {
                let g=try Gray.decode(Data(contentsOf:URL(fileURLWithPath:path))).normalized()
                guard let q=g.inkBox() else {return}
                let i=g.crop(q,margin:max(2,q.height/12))
                let t=Date()
                print(path,i.width,i.height,try line.read(i),try math.read(i),String(format:"%.1f ms",1000*Date().timeIntervalSince(t)))
            }
        }
    }
}

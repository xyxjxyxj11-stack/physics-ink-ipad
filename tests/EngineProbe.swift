import Foundation

@main struct EngineProbe {
    static func main() async throws {
        let base=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("物理板书.swiftpm/Assets")
        let engine=PageEngine(assets:base)
        for path in CommandLine.arguments.dropFirst() {
            let g=try Gray.decode(Data(contentsOf:URL(fileURLWithPath:path)))
            let t=Date()
            let p=try await engine.parse(g)
            let t1=Date()
            let p2=try await engine.parse(g)
            let t2=Date()
            precondition(p.plain==p2.plain)
            print(path,String(format:"%.1f / %.1f ms",t1.timeIntervalSince(t)*1000,t2.timeIntervalSince(t1)*1000),p.rows.count,p.reviewCount)
            for row in p.rows {
                print(row.map{ $0.kind.rawValue + " «" + $0.value + "» " + $0.note }.joined(separator:"  "))
            }
            let url=URL(fileURLWithPath:"tmp/work/"+URL(fileURLWithPath:path).deletingPathExtension().lastPathComponent+".json")
            try JSONEncoder().encode(p).write(to:url)
        }
    }
}

// Printed regression only. Keep independent formula changes and synthetic
// handwriting separate from the standard formula table in all reports.
import Foundation

private struct Fixture: Decodable { let id: String, tex: String }
private struct Run: Decodable { let fixtures: [Fixture], sizes: [Int] }

@main struct PrintBench {
    static func main() async throws {
        let assets = URL(fileURLWithPath:"物理板书.swiftpm/Assets")
        let folder = URL(fileURLWithPath:"tmp/ial-print", isDirectory:true)
        let run = try JSONDecoder().decode(Run.self,from:Data(contentsOf:folder.appendingPathComponent("manifest.json")))
        guard run.fixtures.count == 130, Set(run.fixtures.map(\.id)).count == 130,
              run.sizes == [40,26,31] || run.sizes == [40,26,31,33] else {
            throw InkError.problem("Unexpected sample set")
        }
        let engine = PageEngine(assets:assets)
        print("id\tsize\tassist\tmatch\tflag\tkind\ttruth\tvalue\thint\tnote")
        for size in run.sizes {
            for sample in run.fixtures {
                guard sample.id.hasRx(#"^(U[1245]-|X)\d{2}$"#) else {throw InkError.problem("Unknown sample ID")}
                let file = folder.appendingPathComponent("\(sample.id)-\(size).png")
                let image = try Gray.decode(Data(contentsOf:file))
                for assist in [true,false] {
                    let result = try await engine.parse(image,assist:assist)
                    let fs = Array(result.rows.joined())
                    let value = fs.map(\.value).joined(separator:"|")
                    let hint = fs.map(\.text).joined(separator:"|")
                    let flag = fs.map(\.note).joined(separator:"|")
                    let kinds = fs.map{$0.kind.rawValue}.joined(separator:"+")
                    let matches = kinds == "formula" && EquationSpelling.key(value) == EquationSpelling.key(sample.tex)
                    let record = [sample.id,String(size),assist ? "yes":"no", matches ? "1":"0",
                                  String(result.reviewCount),kinds,sample.tex,value,hint,flag]
                    print(record.map{$0.replacingOccurrences(of:"\n",with:" ").replacingOccurrences(of:"\t",with:" ")}.joined(separator:"\t"))
                    fflush(stdout)
                }
            }
        }
    }
}

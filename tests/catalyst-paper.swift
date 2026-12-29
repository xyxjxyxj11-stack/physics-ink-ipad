// Run with zsh tools/catalyst-probe.zsh. Synthetic strokes are deterministic.
// A standalone open V does not establish its intended upper/lower case.
// --strict requires every symbol, including this case, to match exactly.
import Foundation
import UIKit
import PencilKit

@main struct CatalystPaperProbe {
  @MainActor static func main() async {
    let strict = CommandLine.arguments.contains("--strict")
    do {
      let checks = try Paper.selfCheck()
      for (key, passed) in checks.sorted(by: { $0.key < $1.key }) {
        print(passed ? "PASS" : "FAIL", key)
      }
      let drawing = PenFixture.sample()
      let rect = CGRect(x: 0, y: 0, width: 1194, height: 834)
      guard let raster = drawing.image(from: rect, scale: 2304 / rect.width).cgImage else {
        throw InkError.problem("无法生成测试笔迹。")
      }
      let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent("物理板书.swiftpm/Assets")
      let engine = PageEngine(assets: root)
      let page = try await engine.parse(Gray(image: raster))
      let expected = ["v_{0}", "x^{2}", "F=ma", "v^{2}=v_{0}^{2}", "x_{0}=x^{2}"]
      var exact = 0, flagged = 0
      for (i, target) in expected.enumerated() {
        guard page.rows.indices.contains(i), page.rows[i].count == 1,
              let f = page.rows[i].first, f.kind == .formula else {
          print("FAIL", target, "应有一条独立公式")
          continue
        }
        let isExact = target == f.value
        let uncertainV = i == 0 && f.value == "V_{0}" && !f.note.isEmpty
        if isExact { exact += 1 } else if uncertainV { flagged += 1 }
        let state = isExact ? "PASS" : (uncertainV && !strict ? "REVIEW" : "FAIL")
        let hint = Physics.compactScript(text: f.text, crop: try Gray.decode(f.source)) ?? "—"
        print("\(state) 目标 \(target)  结果 \(f.value)  文字 \(f.text)  几何 \(hint)  \(f.note)")
      }
      print("笔迹共 \(page.rows.count) 行，逐字符相符 \(exact)/\(expected.count)，孤立 V 已提示核对 \(flagged) 行")
      let accepted = strict ? exact : exact + flagged
      guard !checks.isEmpty, !checks.values.contains(false), page.rows.count == expected.count,
            accepted == expected.count else { exit(1) }
      exit(0)
    } catch {
      print("FAIL", error.localizedDescription)
      exit(2)
    }
  }
}

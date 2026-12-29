import Foundation
import AppKit
import WebKit
@main struct TestPDF {
    @MainActor static func main() {
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                let root=URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
                let r=InkRenderer(assets:root.appendingPathComponent("物理板书.swiftpm/Assets"))
                let p=try JSONDecoder().decode(InkPage.self,from:Data(contentsOf:root.appendingPathComponent("tmp/work/worksheet.json")))
                let out=try await r.render(p,size:CGSize(width:1260,height:1580))
                print("Rendered",out.items.count,"missing",out.failed.count)
                let fonts=try await r.web.evaluateJavaScript("Array.from(document.fonts).filter(f=>f.status==='loaded').map(f=>f.family)")
                print(fonts as Any)
                try out.pdf.write(to:root.appendingPathComponent("tmp/pdfs/preview.pdf"))
                exit(out.failed.isEmpty ? 0:1)
            } catch {print("Failed",error);exit(1)}
        }
        app.run()
    }
}

import Foundation

/// A small original, entirely local classroom handout. Typed objects keep
/// destinations and the text layer reproducible across PDFKit versions.
enum UIDocumentSample {
    static func handout() -> Data {
        let titles = ["Reading a motion graph","Finding acceleration","Distance and displacement","Testing a prediction"]
        let explanations = [
            "The area under a velocity-time graph gives the displacement.",
            "Use the change in velocity over a measured time interval.",
            "Add signed areas for displacement. Add their sizes for distance.",
            "Compare the prediction with a second set of readings."
        ]
        let plots = ["94 367 m 214 452 l 323 452 l 448 393 l", "94 343 m 448 460 l",
                     "94 374 m 239 406 l 448 442 l", "94 345 m 210 426 302 448 448 455 c"]
        var objects = [
            "<< /Type /Catalog /Pages 2 0 R /Outlines 14 0 R >>",
            "<< /Type /Pages /Count 4 /Kids [6 0 R 8 0 R 10 0 R 12 0 R] >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Times-Roman >>"
        ]
        for i in titles.indices {
            let heading = i == 0 ? "Practice notation" : "Check your reasoning"
            let task = i == 0 ? "Write the integral of x squared from zero to one in the guide." :
                "Describe how the motion changes during the experiment."
            let hint = i == 0 ? "Write x squared again on the right, outside the guide." :
                "Mark the interval you used and explain your choice."
            let page = """
            0.06 0.33 0.30 rg 48 698 444 2 re f
            BT /B 10 Tf 48 714 Td (PHYSICS     /     MECHANICS) Tj ET
            BT /B 10 Tf 471 714 Td (0\(i+1)) Tj ET
            0.09 0.16 0.21 rg
            BT /T 31 Tf 48 641 Td (\(titles[i])) Tj ET
            BT /S 13 Tf 48 604 Td (\(explanations[i])) Tj ET
            BT /S 13 Tf 48 583 Td (Read the scale on each axis before using any of the values.) Tj ET
            0.942 0.969 0.966 rg 48 264 444 270 re f
            0.78 0.86 0.84 RG 0.5 w
            94 353 m 452 353 l 94 387 m 452 387 l 94 421 m 452 421 l 94 455 m 452 455 l S
            166 319 m 166 463 l 238 319 m 238 463 l 310 319 m 310 463 l 382 319 m 382 463 l S
            0.09 0.16 0.21 RG 1.2 w 94 470 m 94 319 l 456 319 l S
            0.06 0.38 0.33 RG 3 w \(plots[i]) S
            0.06 0.33 0.30 rg
            BT /B 11 Tf 72 500 Td (Velocity  /  m per second) Tj ET
            BT /S 11 Tf 390 293 Td (Time  /  s) Tj ET
            0.09 0.16 0.21 rg
            BT /B 15 Tf 48 216 Td (\(heading)) Tj ET
            BT /S 13 Tf 48 183 Td (\(task)) Tj ET
            BT /S 13 Tf 48 162 Td (\(hint)) Tj ET
            0.78 0.84 0.85 RG 0.8 w 48 113 m 492 113 l 48 78 m 492 78 l S

            """
            objects.append("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 540 760] /Resources << /Font << /S 3 0 R /B 4 0 R /T 5 0 R >> >> /Contents \(7+2*i) 0 R >>")
            objects.append("<< /Length \(page.utf8.count) >>\nstream\n"+page+"endstream")
        }
        objects.append("<< /Type /Outlines /First 15 0 R /Last 18 0 R /Count 4 >>")
        for i in titles.indices {
            let prev = i == 0 ? "" : "/Prev \(14+i) 0 R"
            let next = i == 3 ? "" : "/Next \(16+i) 0 R"
            objects.append("<< /Title (\(titles[i])) /Parent 14 0 R \(prev) \(next) /Dest [\(6+i*2) 0 R /Fit] >>")
        }
        var pdf = "%PDF-1.4\n", offsets=[Int]()
        for (i,object) in objects.enumerated() {
            offsets.append(pdf.utf8.count)
            pdf += "\(i+1) 0 obj\n\(object)\nendobj\n"
        }
        let xref = pdf.utf8.count
        pdf += "xref\n0 \(objects.count+1)\n0000000000 65535 f \n"
        for offset in offsets {pdf += String(format:"%010d 00000 n \n",offset)}
        pdf += "trailer\n<< /Size \(objects.count+1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return Data(pdf.utf8)
    }
}

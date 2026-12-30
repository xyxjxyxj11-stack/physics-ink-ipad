import AppKit

// An original lowercase gamma, drawn in a 1024-point, top-left coordinate space.
// Usage: swift tools/AppIcon.swift AppIcon.png [Preview-60.png [GammaMark.png]]
private func makeIcon(_ n: Int, at output: String) {
    let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8,
        bytesPerRow: n * 4, space: rgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.translateBy(x: 0, y: CGFloat(n))
    context.scaleBy(x: CGFloat(n) / 1024, y: -CGFloat(n) / 1024)
    let green = [CGColor(srgbRed: 0.048, green: 0.421, blue: 0.351, alpha: 1),
                 CGColor(srgbRed: 0.022, green: 0.295, blue: 0.272, alpha: 1),
                 CGColor(srgbRed: 0.014, green: 0.164, blue: 0.197, alpha: 1)]
    let wash = CGGradient(colorsSpace: rgb, colors: green as CFArray, locations: [0, 0.49, 1])!
    context.drawLinearGradient(wash, start: .init(x: 112, y: 0), end: .init(x: 835, y: 1024),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

    let ivory = CGColor(srgbRed: 1, green: 0.984, blue: 0.925, alpha: 1)
    let gold = CGColor(srgbRed: 1, green: 0.814, blue: 0.493, alpha: 1)
    func move(_ x: CGFloat, _ y: CGFloat) { context.move(to: CGPoint(x:x,y:y)) }
    func curve(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ x: CGFloat, _ y: CGFloat) {
        context.addCurve(to: .init(x:x,y:y), control1: .init(x:a,y:b), control2: .init(x:c,y:d))
    }

    // A single broad downstroke closes into a narrow, open counter.
    context.setFillColor(ivory)
    move(166, 384)
    curve(180, 294, 275, 193, 385, 193)
    curve(527, 193, 581, 330, 568, 535)
    curve(572, 550, 573, 579, 561, 628)
    curve(548, 740, 530, 847, 452, 847)
    curve(409, 847, 388, 808, 409, 748)
    curve(426, 701, 469, 642, 500, 591)
    curve(499, 436, 459, 312, 343, 312)
    curve(274, 312, 223, 355, 207, 397)
    curve(198, 423, 161, 416, 166, 384)
    move(499, 679)
    curve(471, 720, 450, 757, 450, 783)
    curve(450, 804, 466, 807, 476, 787)
    curve(490, 759, 496, 719, 499, 679)
    context.fillPath()

    // The thin upstroke ends in warm gold.
    context.setFillColor(gold)
    move(568, 535)
    curve(632, 395, 736, 229, 786, 207)
    curve(826, 188, 863, 228, 837, 265)
    curve(777, 347, 631, 490, 561, 628)
    curve(551, 611, 562, 550, 568, 535)
    context.fillPath()

    let url = URL(fileURLWithPath: output)
    let png = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(png, context.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(png))
}

makeIcon(1024, at: CommandLine.arguments[1])
if CommandLine.arguments.count > 2 { makeIcon(60, at: CommandLine.arguments[2]) }
if CommandLine.arguments.count > 3 { makeIcon(192, at: CommandLine.arguments[3]) }

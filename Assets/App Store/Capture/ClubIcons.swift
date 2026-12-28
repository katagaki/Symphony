import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
guard directory.lastPathComponent == "Assets.xcassets",
      directory.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent.hasPrefix("ClubProject.") else {
    throw CocoaError(.fileWriteNoPermission)
}

let colors: [(String, UInt32, UInt32)] = [
    ("Rail", 0xED895F, 0xC44645),
    ("Tea", 0xA092E5, 0x694597),
    ("Cafe", 0xF58E8A, 0xC84574),
    ("Astronomy", 0x5366E2, 0x242866),
    ("Radio", 0x5DC4A4, 0x087576),
    ("Games", 0x5AAFF1, 0x3456BD),
    ("Harbor", 0x36B9CB, 0x3257AB)
]

func color(_ value: UInt32) -> CGColor {
    CGColor(red: CGFloat(value >> 16) / 255, green: CGFloat(value >> 8 & 255) / 255,
            blue: CGFloat(value & 255) / 255, alpha: 1)
}

for (name, top, bottom) in colors {
    let size = 320
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.scaleBy(x: 3.2, y: 3.2)
    let start = color(top)
    let end = color(bottom)
    let gradient = CGGradient(colorsSpace: context.colorSpace!, colors: [start, end] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 96), end: CGPoint(x: 65, y: 0), options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
    context.setStrokeColor(CGColor.white)
    context.setFillColor(CGColor.white)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setLineWidth(5.5)
    func line(_ points: [CGPoint]) {
        context.addLines(between: points)
        context.strokePath()
    }
    func round(_ rect: CGRect, _ radius: CGFloat, _ fill: CGColor = .white) {
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.setFillColor(fill)
        context.fillPath()
    }
    func dot(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ fill: CGColor = .white) {
        context.setFillColor(fill)
        context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
    }
    switch name {
    case "Rail":
        round(CGRect(x: 25, y: 29, width: 50, height: 52), 12)
        round(CGRect(x: 31, y: 51, width: 38, height: 19), 5, end)
        for x: CGFloat in [37, 63] { dot(x, 40, 4, end) }
        line([CGPoint(x: 27, y: 18), CGPoint(x: 37, y: 30)])
        line([CGPoint(x: 73, y: 18), CGPoint(x: 63, y: 30)])
    case "Tea":
        context.strokeEllipse(in: CGRect(x: 57, y: 38, width: 23, height: 19))
        round(CGRect(x: 22, y: 30, width: 44, height: 31), 13)
        context.fill(CGRect(x: 22, y: 48, width: 44, height: 13))
        line([CGPoint(x: 24, y: 22), CGPoint(x: 70, y: 22)])
        for x: CGFloat in [38, 50] { line([CGPoint(x: x, y: 70), CGPoint(x: x + 3, y: 80)]) }
    case "Cafe":
        round(CGRect(x: 25, y: 22, width: 50, height: 45), 9)
        round(CGRect(x: 17, y: 55, width: 66, height: 24), 11)
        round(CGRect(x: 32, y: 32, width: 36, height: 28), 5, end)
        context.setLineWidth(4)
        for x: CGFloat in [40, 52] { line([CGPoint(x: x, y: 41), CGPoint(x: x + 5, y: 50)]) }
    case "Astronomy":
        context.saveGState()
        context.translateBy(x: 50, y: 50)
        context.rotate(by: 0.55)
        context.setLineWidth(3.5)
        context.strokeEllipse(in: CGRect(x: -39, y: -11, width: 78, height: 22))
        dot(0, 0, 20)
        context.restoreGState()
        dot(28, 75, 4)
        dot(71, 23, 3)
    case "Radio":
        round(CGRect(x: 39, y: 40, width: 22, height: 42), 11)
        context.move(to: CGPoint(x: 28, y: 52))
        context.addArc(center: CGPoint(x: 50, y: 52), radius: 22, startAngle: .pi, endAngle: 0, clockwise: false)
        context.strokePath()
        line([CGPoint(x: 50, y: 30), CGPoint(x: 50, y: 18)])
        line([CGPoint(x: 39, y: 18), CGPoint(x: 61, y: 18)])
    case "Games":
        round(CGRect(x: 16, y: 30, width: 68, height: 41), 17)
        dot(31, 34, 14)
        dot(69, 34, 14)
        round(CGRect(x: 24, y: 49, width: 21, height: 6), 2, end)
        round(CGRect(x: 31.5, y: 41.5, width: 6, height: 21), 2, end)
        dot(62, 48, 4, end)
        dot(70, 56, 4, end)
    default:
        context.addLines(between: [CGPoint(x: 24, y: 40), CGPoint(x: 50, y: 81), CGPoint(x: 50, y: 40)])
        context.fillPath()
        context.addLines(between: [CGPoint(x: 57, y: 40), CGPoint(x: 57, y: 67), CGPoint(x: 74, y: 40)])
        context.fillPath()
        line([CGPoint(x: 21, y: 31), CGPoint(x: 32, y: 21), CGPoint(x: 68, y: 21), CGPoint(x: 79, y: 31)])
    }
    let image = context.makeImage()!
    let images = directory.appendingPathComponent("Club" + name + ".imageset")
    try FileManager.default.createDirectory(at: images, withIntermediateDirectories: false)
    let output = images.appendingPathComponent("Emblem.png")
    let metadata: [String: Any] = [
        "images": [["idiom": "universal", "filename": output.lastPathComponent]],
        "info": ["author": "xcode", "version": 1]
    ]
    let json = try JSONSerialization.data(withJSONObject: metadata, options: [.sortedKeys])
    try json.write(to: images.appendingPathComponent("Contents.json"))
    let target = CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(target, image, nil)
    guard CGImageDestinationFinalize(target) else { throw CocoaError(.fileWriteUnknown) }
}

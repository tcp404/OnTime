// Reproducible vector icon artwork. Run `just icon` to rebuild AppIcon.png and AppIcon.icns.
// This asset generator is intentionally excluded from the application's Swift source list.
import AppKit

func paintIcon(in context: CGContext, size: Int) {
    context.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 184, cornerHeight: 184, transform: nil)

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -13), blur: 28, color: CGColor(gray: 0, alpha: 0.16))
    context.addPath(tile)
    context.setFillColor(CGColor(red: 0.04, green: 0.40, blue: 0.93, alpha: 1))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(tile)
    context.clip()
    let blue = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [
        CGColor(red: 0.02, green: 0.34, blue: 0.92, alpha: 1),
        CGColor(red: 0.03, green: 0.49, blue: 1, alpha: 1),
        CGColor(red: 0.20, green: 0.66, blue: 1, alpha: 1)
    ] as CFArray, locations: [0, 0.48, 1])!
    context.drawLinearGradient(blue, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
    context.restoreGState()
    context.addPath(tile)
    context.setLineWidth(2)
    context.setStrokeColor(CGColor(gray: 1, alpha: 0.25))
    context.strokePath()

    // Stopwatch crown and its stem distinguish this mark from an ordinary clock.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -5), blur: 12, color: CGColor(red: 0.0, green: 0.18, blue: 0.54, alpha: 0.18))
    context.setFillColor(CGColor(gray: 1, alpha: 0.98))
    context.addPath(CGPath(roundedRect: CGRect(x: 489, y: 706, width: 46, height: 36), cornerWidth: 12, cornerHeight: 12, transform: nil))
    context.fillPath()
    context.addPath(CGPath(roundedRect: CGRect(x: 446, y: 737, width: 132, height: 43), cornerWidth: 21, cornerHeight: 21, transform: nil))
    context.fillPath()

    // A quiet complete track + a bold remaining-time arc, legible even at 16px.
    let center = CGPoint(x: 512, y: 470)
    let radius: CGFloat = 223
    context.setLineWidth(44)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setStrokeColor(CGColor(gray: 1, alpha: 0.25))
    context.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    context.setStrokeColor(CGColor(gray: 1, alpha: 0.98))
    context.addArc(center: center, radius: radius, startAngle: .pi / 2, endAngle: -.pi * 0.94, clockwise: true)
    context.strokePath()

    // One hand, no small numerals or decorative ticks that disappear in notification banners.
    context.setLineWidth(40)
    context.move(to: CGPoint(x: 512, y: 620))
    context.addLine(to: center)
    context.addLine(to: CGPoint(x: 611, y: 411))
    context.strokePath()
    context.restoreGState()
}

func png(size: Int) throws -> Data {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)
    paintIcon(in: context, size: size)
    let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
    return bitmap.representation(using: .png, properties: [:])!
}

let arguments = CommandLine.arguments
precondition(arguments.count == 3, "Usage: GenerateAppIcon.swift <resource-directory> <build-directory>")
let resources = URL(fileURLWithPath: arguments[1], isDirectory: true)
let build = URL(fileURLWithPath: arguments[2], isDirectory: true)
let iconset = build.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
let variants: [(String, Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024)
]
for (name, size) in variants {
    try png(size: size).write(to: iconset.appendingPathComponent(name))
}
try png(size: 1024).write(to: resources.appendingPathComponent("AppIcon.png"))
print("Generated 16–1024px app icon representations and AppIcon.png")

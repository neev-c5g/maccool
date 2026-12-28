// Draws Resources/AppIcon.icns. Run only when the icon's design changes: swift scripts/make-icon.swift
import AppKit

func draw(size: Int) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let context = NSGraphicsContext.current!.cgContext
    context.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)

    // macOS icon grid: an 824-point rounded square centred in 1024.
    let plate = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
    context.addPath(plate)
    context.clip()
    let colors = [CGColor(srgbRed: 0.10, green: 0.72, blue: 0.78, alpha: 1), CGColor(srgbRed: 0.07, green: 0.30, blue: 0.68, alpha: 1)]
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    context.translateBy(x: 512, y: 512)
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    for blade in 0..<5 {
        context.saveGState()
        context.rotate(by: CGFloat(blade) * 2 * .pi / 5)
        context.move(to: CGPoint(x: -34, y: 70))
        context.addCurve(to: CGPoint(x: -28, y: 312), control1: CGPoint(x: -135, y: 150), control2: CGPoint(x: -140, y: 270))
        context.addCurve(to: CGPoint(x: 150, y: 262), control1: CGPoint(x: 40, y: 335), control2: CGPoint(x: 120, y: 310))
        context.addCurve(to: CGPoint(x: 46, y: 66), control1: CGPoint(x: 168, y: 215), control2: CGPoint(x: 50, y: 190))
        context.closePath()
        context.fillPath()
        context.restoreGState()
    }
    context.fillEllipse(in: CGRect(x: -56, y: -56, width: 112, height: 112))
    NSGraphicsContext.current!.flushGraphics()
    return bitmap.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("MacCool-\(getpid()).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    try draw(size: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try draw(size: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
let iconutil = try Process.run(
    URL(fileURLWithPath: "/usr/bin/iconutil"),
    arguments: ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path])
iconutil.waitUntilExit()
try FileManager.default.removeItem(at: iconset)
exit(iconutil.terminationStatus)

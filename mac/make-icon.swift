// Draws the app icon: a picture frame with lines of words under it.
// Run: swift make-icon.swift <folder.iconset>
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func draw(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let unit = CGFloat(pixels) / 1024
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat, _ colour: NSColor) {
        colour.setFill()
        NSBezierPath(roundedRect: NSRect(x: x * unit, y: y * unit, width: w * unit, height: h * unit),
                     xRadius: radius * unit, yRadius: radius * unit).fill()
    }
    let blue = NSColor(srgbRed: 0.10, green: 0.19, blue: 0.40, alpha: 1)
    let gold = NSColor(srgbRed: 0.98, green: 0.77, blue: 0.29, alpha: 1)
    box(100, 100, 824, 824, 185, blue)
    box(230, 430, 564, 360, 40, .white)
    gold.setFill()
    NSBezierPath(ovalIn: NSRect(x: 620 * unit, y: 650 * unit, width: 90 * unit, height: 90 * unit)).fill()
    let hills = NSBezierPath()
    hills.move(to: NSPoint(x: 270 * unit, y: 470 * unit))
    hills.line(to: NSPoint(x: 430 * unit, y: 670 * unit))
    hills.line(to: NSPoint(x: 540 * unit, y: 540 * unit))
    hills.line(to: NSPoint(x: 620 * unit, y: 610 * unit))
    hills.line(to: NSPoint(x: 754 * unit, y: 470 * unit))
    hills.close()
    blue.setFill()
    hills.fill()
    box(230, 320, 564, 54, 27, gold)
    box(230, 220, 380, 54, 27, gold)
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: folder.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: folder.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}

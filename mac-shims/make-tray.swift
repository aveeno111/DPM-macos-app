// Makes a macOS menu bar "template" icon from DPM's app logo: takes the white
// logo mark, crops it, and writes it black-on-transparent so macOS can tint it
// for light and dark menu bars. Electron treats files named *Template.png as
// template images and picks up the @2x file automatically.
//
// Usage: make-tray <logo.png> <out-dir>   → trayTemplate.png, trayTemplate@2x.png
import AppKit

let a = CommandLine.arguments
guard a.count == 3,
      let src = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: a[1]))) else {
    fatalError("usage: make-tray <logo.png> <out-dir>")
}
let w = src.pixelsWide, h = src.pixelsHigh

// Whiteness of each pixel = how much of the logo mark it is.
func mark(_ x: Int, _ y: Int) -> CGFloat {
    guard let c = src.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return 0 }
    let m = min(c.redComponent, c.greenComponent, c.blueComponent)
    return max(0, min(1, (m - 0.75) / 0.2)) * c.alphaComponent
}

// Bounding box of the mark.
var minX = w, minY = h, maxX = 0, maxY = 0
for y in 0..<h { for x in 0..<w where mark(x, y) > 0.5 {
    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
} }
let side = max(maxX - minX, maxY - minY) + 1
let cx = (minX + maxX) / 2, cy = (minY + maxY) / 2

// Mark as a black image with alpha, square around its centre.
let maskRep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
for y in 0..<side { for x in 0..<side {
    let sx = cx - side / 2 + x, sy = cy - side / 2 + y
    let v = (sx >= 0 && sy >= 0 && sx < w && sy < h) ? mark(sx, sy) : 0
    maskRep.setColor(NSColor(deviceRed: 0, green: 0, blue: 0, alpha: v), atX: x, y: y)
} }
let maskImg = NSImage(size: NSSize(width: side, height: side))
maskImg.addRepresentation(maskRep)

// 18pt menu bar icon with the mark at 16pt, at 1x and 2x.
for (scale, name) in [(1, "trayTemplate.png"), (2, "trayTemplate@2x.png")] {
    let px = 18 * scale, inner = CGFloat(16 * scale), off = (CGFloat(px) - inner) / 2
    let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: out)!   // pixel coordinates
    ctx.imageInterpolation = .high
    NSGraphicsContext.current = ctx
    maskImg.draw(in: NSRect(x: off, y: off, width: inner, height: inner))
    NSGraphicsContext.restoreGraphicsState()
    try! out.representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: a[2]).appendingPathComponent(name))
}

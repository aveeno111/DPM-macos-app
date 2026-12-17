// Renders a full-bleed macOS app icon (1024x1024 PNG) from a square logo:
// fills Apple's rounded-square template with the logo's background colour,
// then draws the logo on top, clipped to that shape. macOS Tahoe shows icons
// in this shape as-is instead of putting them in a grey frame.
//
// Usage: make-icon <source.png> <out.png> <sampleX> <sampleY> [logoScale]
//   sampleX/Y: a pixel of the source's background colour (in source pixels)
//   logoScale: size of the source relative to the template body (default 1)
import AppKit

let a = CommandLine.arguments
guard a.count >= 5, let src = NSImage(contentsOfFile: a[1]),
      let rep = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: a[1]))) else {
    fatalError("usage: make-icon <source.png> <out.png> <sampleX> <sampleY> [logoScale]")
}
let bg = rep.colorAt(x: Int(a[3])!, y: Int(a[4])!)!
let logoScale = a.count > 5 ? CGFloat(Double(a[5])!) : 1

let size: CGFloat = 1024, body: CGFloat = 824, inset = (1024 - 824) / 2.0, radius: CGFloat = 185.4
let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
NSGraphicsContext.current!.imageInterpolation = .high

let d = body * logoScale
let logoRect = NSRect(x: (size - d) / 2, y: (size - d) / 2, width: d, height: d)

// Pass 1: draw the logo and read the background colour back from our own
// canvas, so the fill matches the logo exactly (same colour space).
src.draw(in: logoRect, from: .zero, operation: .copy, fraction: 1)
let sx = Int((size - d) / 2 + CGFloat(Int(a[3])!) * d / CGFloat(rep.pixelsWide))
let sy = Int((size - d) / 2 + CGFloat(Int(a[4])!) * d / CGFloat(rep.pixelsHigh))
let fill = out.colorAt(x: sx, y: sy) ?? bg
NSColor.clear.setFill()
NSRect(x: 0, y: 0, width: size, height: size).fill(using: .copy)

// Pass 2: rounded-square template filled with that colour, logo on top.
let shape = NSBezierPath(roundedRect: NSRect(x: inset, y: inset, width: body, height: body),
                         xRadius: radius, yRadius: radius)
shape.addClip()
fill.setFill()
shape.fill()
src.draw(in: logoRect, from: .zero, operation: .sourceOver, fraction: 1)

NSGraphicsContext.restoreGraphicsState()
try! out.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))

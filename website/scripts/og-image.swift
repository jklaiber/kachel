// Draws website/public/og.png, the picture a shared link shows (1200×630),
// from the icon and the desktop screenshot. Run again when either changes:
//   swift website/scripts/og-image.swift
import AppKit

let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
func image(_ path: String) -> NSImage {
    guard let i = NSImage(contentsOf: root.appendingPathComponent(path)) else { fatalError("can't read \(path)") }
    return i
}
let size = NSSize(width: 1200, height: 630)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1200, pixelsHigh: 630, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current!.imageInterpolation = .high

func rgb(_ hex: Int) -> NSColor {
    NSColor(deviceRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
NSGradient(starting: rgb(0x0c1512), ending: rgb(0x14362b))!.draw(in: NSRect(origin: .zero, size: size), angle: 20)

/// `top` counts from the upper edge, like in a design tool.
func text(_ s: String, x: CGFloat, top: CGFloat, size pt: CGFloat, weight: NSFont.Weight, color: NSColor, kern: CGFloat = 0) {
    let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: pt, weight: weight),
                                                      .foregroundColor: color, .kern: kern])
    a.draw(at: NSPoint(x: x, y: size.height - top - a.size().height))
}
let left: CGFloat = 64
image("docs/images/icon.svg").draw(in: NSRect(x: left - 8, y: size.height - 72 - 84, width: 84, height: 84))
text("Kachel", x: left + 94, top: 86, size: 44, weight: .semibold, color: .white, kern: -0.8)
text("Every window", x: left, top: 206, size: 70, weight: .bold, color: .white, kern: -2.4)
text("in its place.", x: left, top: 284, size: 70, weight: .bold, color: rgb(0x52c9a0), kern: -2.4)
text("A tiling window manager", x: left, top: 398, size: 32, weight: .medium, color: rgb(0xc9d6d1))
text("for macOS", x: left, top: 438, size: 32, weight: .medium, color: rgb(0xc9d6d1))
text("kachel.app", x: left, top: 526, size: 27, weight: .semibold, color: rgb(0x52c9a0))

// The desktop, running off the right edge.
let shot = NSRect(x: 560, y: 75, width: 768, height: 480)
let frame = NSBezierPath(roundedRect: shot, xRadius: 18, yRadius: 18)
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.55); shadow.shadowBlurRadius = 40; shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.set(); NSColor.black.setFill(); frame.fill()
NSGraphicsContext.restoreGraphicsState()
NSGraphicsContext.saveGraphicsState()
frame.addClip()
image("docs/images/screenshots/desktop.png").draw(in: shot)
NSGraphicsContext.restoreGraphicsState()
NSColor.white.withAlphaComponent(0.16).setStroke(); frame.lineWidth = 1; frame.stroke()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent("website/public/og.png"))

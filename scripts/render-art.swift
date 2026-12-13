// Renders the app icon set and the disk image background.
// Usage: swift scripts/render-art.swift <output-dir>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func png(width: Int, height: Int, draw: (CGSize) -> Void) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw(CGSize(width: width, height: height))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

func drawText(_ text: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, in rect: CGRect) {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    (text as NSString).draw(in: rect, withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: color,
        .paragraphStyle: style,
    ])
}

// App icon: a globe key cap with a green check badge ("fn, fixed").
let iconset = out.appendingPathComponent("FnFix.iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let data = png(width: px, height: px) { size in
            let s = size.width
            // Full-bleed background: macOS applies its own rounded mask, and an
            // icon with transparent margins gets placed on a gray plate instead.
            let cap = NSBezierPath(rect: CGRect(x: 0, y: 0, width: s, height: s))
            NSGradient(starting: NSColor(red: 0.22, green: 0.52, blue: 1.0, alpha: 1),
                       ending: NSColor(red: 0.12, green: 0.30, blue: 0.82, alpha: 1))!.draw(in: cap, angle: -90)
            // Globe.
            let config = NSImage.SymbolConfiguration(pointSize: s * 0.52, weight: .medium)
                .applying(.init(paletteColors: [.white]))
            if let globe = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)?
                .withSymbolConfiguration(config) {
                let g = globe.size
                globe.draw(in: CGRect(x: (s - g.width) / 2, y: (s - g.height) / 2,
                                      width: g.width, height: g.height))
            }
            // Check badge, bottom right.
            let d = s * 0.32
            let badgeRect = CGRect(x: s * 0.74 - d / 2, y: s * 0.26 - d / 2, width: d, height: d)
            let badge = NSBezierPath(ovalIn: badgeRect)
            NSColor(red: 0.20, green: 0.78, blue: 0.35, alpha: 1).setFill()
            badge.fill()
            NSColor.white.setStroke()
            badge.lineWidth = s * 0.025
            badge.stroke()
            let check = NSBezierPath()
            check.move(to: CGPoint(x: badgeRect.minX + d * 0.27, y: badgeRect.minY + d * 0.52))
            check.line(to: CGPoint(x: badgeRect.minX + d * 0.44, y: badgeRect.minY + d * 0.33))
            check.line(to: CGPoint(x: badgeRect.minX + d * 0.74, y: badgeRect.minY + d * 0.68))
            check.lineWidth = d * 0.12
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            check.stroke()
        }
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try data.write(to: iconset.appendingPathComponent(name))
    }
}

// Disk image background, 600 x 400 points. Drawn in 2x coordinates and
// written at 1x and 2x; make-dmg.sh joins them into one HiDPI TIFF.
func drawBackground(_ size: CGSize) {
    NSGraphicsContext.current!.cgContext.scaleBy(x: size.width / 1200, y: size.height / 800)
    let size = CGSize(width: 1200, height: 800)
    NSColor(white: 0.97, alpha: 1).setFill()
    CGRect(origin: .zero, size: size).fill()
    let ink = NSColor(white: 0.25, alpha: 1)
    drawText("Drag FnFix to Applications", size: 44, weight: .semibold, color: ink,
             in: CGRect(x: 0, y: 670, width: 1200, height: 70))
    // Arrow between the two icons (icons sit at x 300 and 900, y 130 from the top).
    let arrow = NSBezierPath()
    arrow.move(to: CGPoint(x: 480, y: 540))
    arrow.line(to: CGPoint(x: 700, y: 540))
    arrow.move(to: CGPoint(x: 670, y: 570))
    arrow.line(to: CGPoint(x: 710, y: 540))
    arrow.line(to: CGPoint(x: 670, y: 510))
    arrow.lineWidth = 10
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    ink.withAlphaComponent(0.6).setStroke()
    arrow.stroke()
    // Divider, then the first-launch helper (its icon sits at y 290 from the top).
    NSColor(white: 0.85, alpha: 1).setFill()
    CGRect(x: 100, y: 370, width: 1000, height: 2).fill()
    drawText("macOS blocked FnFix on first launch? Open this:",
             size: 26, weight: .regular, color: NSColor(white: 0.4, alpha: 1),
             in: CGRect(x: 0, y: 300, width: 1200, height: 45))
}
try png(width: 600, height: 400, draw: drawBackground).write(to: out.appendingPathComponent("background.png"))
try png(width: 1200, height: 800, draw: drawBackground).write(to: out.appendingPathComponent("background@2x.png"))
print("Rendered art to \(out.path)")

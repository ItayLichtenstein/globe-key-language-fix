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

func drawText(_ text: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, in rect: CGRect,
              rightToLeft: Bool = false) {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    style.baseWritingDirection = rightToLeft ? .rightToLeft : .leftToRight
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

// Rounded icon for the "Open FnFix" alias: Finder shows custom icons as-is,
// without the system's rounded mask, so draw the mask and margin here.
let rounded = png(width: 1024, height: 1024) { size in
    let rect = CGRect(x: 100, y: 100, width: 824, height: 824)
    NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185).addClip()
    NSImage(contentsOf: iconset.appendingPathComponent("icon_512x512@2x.png"))!.draw(in: rect)
}
try rounded.write(to: out.appendingPathComponent("FnFix-rounded.png"))

// Disk image background, 640 x 500 points, with numbered steps in English
// and Hebrew. Drawn in 2x coordinates and written at 1x and 2x;
// make-dmg.sh joins them into one HiDPI TIFF. Item positions (in points,
// from the top left) must match make-dmg.sh:
//   FnFix (170, 125)        Applications (470, 125)
//   Open FnFix (170, 400)   Privacy & Security (470, 400)
let W = 1280.0, H = 1000.0

/// A text line centered on `center` (points from the left; nil = window
/// center) whose top edge is `top` points from the top of the window.
func line(_ text: String, top: Double, size: CGFloat, weight: NSFont.Weight, color: NSColor,
          center: Double? = nil) {
    let hebrew = text.unicodeScalars.contains { (0x0590...0x05FF).contains($0.value) }
    let width = center == nil ? W : 600
    let x = center.map { 2 * $0 - width / 2 } ?? 0
    drawText(text, size: size, weight: weight, color: color,
             in: CGRect(x: x, y: H - 2 * top - Double(size) * 1.6, width: width, height: Double(size) * 1.6),
             rightToLeft: hebrew)
}

func drawBackground(_ size: CGSize) {
    NSGraphicsContext.current!.cgContext.scaleBy(x: size.width / W, y: size.height / H)
    NSColor(white: 0.97, alpha: 1).setFill()
    CGRect(x: 0, y: 0, width: W, height: H).fill()
    let ink = NSColor(white: 0.2, alpha: 1)
    let soft = NSColor(white: 0.45, alpha: 1)

    line("1   Drag FnFix to Applications", top: 16, size: 32, weight: .semibold, color: ink)
    line("גררו את FnFix אל Applications", top: 40, size: 24, weight: .regular, color: soft)

    let arrow = NSBezierPath()
    let y = H - 250
    arrow.move(to: CGPoint(x: 470, y: y))
    arrow.line(to: CGPoint(x: 800, y: y))
    arrow.move(to: CGPoint(x: 770, y: y + 30))
    arrow.line(to: CGPoint(x: 810, y: y))
    arrow.line(to: CGPoint(x: 770, y: y - 30))
    arrow.lineWidth = 10
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    ink.withAlphaComponent(0.5).setStroke()
    arrow.stroke()

    NSColor(white: 0.85, alpha: 1).setFill()
    CGRect(x: 120, y: H - 2 * 222, width: W - 240, height: 2).fill()

    line("2   Open FnFix", top: 230, size: 28, weight: .semibold, color: ink, center: 170)
    line("Double-click below.", top: 254, size: 22, weight: .regular, color: soft, center: 170)
    line("A warning appears: click Done.", top: 274, size: 22, weight: .semibold, color: soft, center: 170)
    line("לחצו פעמיים למטה.", top: 298, size: 22, weight: .regular, color: soft, center: 170)
    line("תופיע אזהרה: לחצו ״סיום״.", top: 318, size: 22, weight: .semibold, color: soft, center: 170)

    line("3   Allow FnFix", top: 230, size: 28, weight: .semibold, color: ink, center: 470)
    line("Double-click below, find Security", top: 254, size: 22, weight: .regular, color: soft, center: 470)
    line("near the end, click Open Anyway.", top: 274, size: 22, weight: .semibold, color: soft, center: 470)
    line("לחצו פעמיים למטה. ב״אבטחה״,", top: 298, size: 22, weight: .regular, color: soft, center: 470)
    line("כמעט בסוף: ״פתיחה בכל זאת״.", top: 318, size: 22, weight: .semibold, color: soft, center: 470)
}
try png(width: Int(W / 2), height: Int(H / 2), draw: drawBackground)
    .write(to: out.appendingPathComponent("background.png"))
try png(width: Int(W), height: Int(H), draw: drawBackground)
    .write(to: out.appendingPathComponent("background@2x.png"))
print("Rendered art to \(out.path)")

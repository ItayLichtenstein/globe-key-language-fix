// Renders the picture shown when the FnFix page is shared (1200x630).
// Usage: swift scripts/render-share-image.swift build/art/FnFix-rounded.png docs/site/share.png
import AppKit

let icon = NSImage(contentsOfFile: CommandLine.arguments[1])!
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1200, pixelsHigh: 630, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current!.imageInterpolation = .high

func color(_ hex: Int) -> NSColor {
    NSColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}
/// Draws one line centered on (x, y), measured from the top left.
func text(_ s: String, x: CGFloat, y: CGFloat, size: CGFloat, weight: NSFont.Weight, _ c: NSColor) {
    let style = NSMutableParagraphStyle()
    style.baseWritingDirection = .rightToLeft
    let line = NSAttributedString(string: s, attributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: c, .paragraphStyle: style])
    let b = line.size()
    line.draw(at: NSPoint(x: x - b.width / 2, y: 630 - y - b.height / 2))
}
func card(x: CGFloat, label: String, word: String, ink: NSColor, fill: NSColor, edge: NSColor) {
    let path = NSBezierPath(roundedRect: NSRect(x: x, y: 60, width: 440, height: 230), xRadius: 28, yRadius: 28)
    fill.setFill(); path.fill()
    edge.setStroke(); path.lineWidth = 3; path.stroke()
    text(label, x: x + 220, y: 388, size: 34, weight: .semibold, ink)
    text(word, x: x + 220, y: 490, size: 92, weight: .semibold, color(0x1B1F27))
}

color(0xF6F8FC).setFill()
NSRect(x: 0, y: 0, width: 1200, height: 630).fill()
icon.draw(in: NSRect(x: 945, y: 630 - 60 - 170, width: 170, height: 170))
text("לוחצים fn/🌐 והשפה לא מתחלפת?", x: 500, y: 112, size: 53, weight: .bold, color(0x1B1F27))
text("אפליקציה חינמית למק שפותרת את זה", x: 500, y: 196, size: 42, weight: .regular, color(0x4A5365))
// Read right to left: the problem first, then the fix.
card(x: 675, label: "בלי FnFix", word: "akuo", ink: color(0xA32D24), fill: color(0xFFF0EE), edge: color(0xF0B4AD))
card(x: 85, label: "עם FnFix", word: "שלום", ink: color(0x1D6B35), fill: color(0xECF9EF), edge: color(0x9BD3A8))
text("←", x: 600, y: 455, size: 64, weight: .semibold, color(0x8A93A5))

try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))

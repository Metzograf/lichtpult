// Draws the background of the disk image: background.png and background@2x.png.
// With "plain" as the second argument, the instructions for the first start are left out.
// With "guide", only these instructions are drawn, for the README.
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1]), mode = CommandLine.arguments.dropFirst(2).first
let plain = mode == "plain", guide = mode == "guide"
let width = 660.0, height = plain ? 300.0 : guide ? 230.0 : 500.0
func color(_ h: Int) -> NSColor { NSColor(srgbRed: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255, alpha: 1) }
let ink = color(0x15202F), muted = color(0x566477), line = color(0xDBE2EA), accent = color(0x2F55D4), pane = color(0xFFFFFF), table = color(0xF5F8FB), sunken = color(0xE9EEF4)

func text(_ s: String, _ r: NSRect, _ size: Double, _ weight: NSFont.Weight = .regular, _ c: NSColor = ink, center: Bool = false) {
    let p = NSMutableParagraphStyle(); p.alignment = center ? .center : .left; p.lineSpacing = 1.5
    (s as NSString).draw(with: r, options: .usesLineFragmentOrigin, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: c, .paragraphStyle: p])
}
func box(_ r: NSRect, _ c: NSColor, _ radius: Double, border: Bool = false) {
    let p = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius); c.setFill(); p.fill()
    if border { line.setStroke(); p.lineWidth = 1; p.stroke() }
}
func button(_ s: String, _ r: NSRect, primary: Bool) { box(r, primary ? accent : sunken, 5); text(s, NSRect(x: r.minX, y: r.minY + 3.5, width: r.width, height: 14), 9.5, .medium, primary ? pane : ink, center: true) }
func bar(_ x: Double, _ y: Double, _ w: Double, _ c: NSColor = line) { box(NSRect(x: x, y: y, width: w, height: 5), c, 2.5) }

/// The three steps past the block that macOS shows for apps without notarization.
func steps(top: Double) {
    let w = 188.0, gap = 18.0, left = 30.0
    for (i, t) in ["Open Lichtpult.\nClick “Done”.", "Open System Settings,\n“Privacy & Security”.", "Scroll down and click\n“Open Anyway”."].enumerated() {
        let x = left + Double(i) * (w + gap); box(NSRect(x: x, y: top, width: w, height: 108), pane, 8, border: true)
        switch i {
        case 0:
            box(NSRect(x: x + 80, y: top + 14, width: 28, height: 28), sunken, 7); text("!", NSRect(x: x + 80, y: top + 18, width: 28, height: 20), 16, .bold, accent, center: true)
            bar(x + 44, top + 51, 100); bar(x + 59, top + 61, 70)
            button("Move to Trash", NSRect(x: x + 14, y: top + 77, width: 88, height: 20), primary: false); button("Done", NSRect(x: x + 110, y: top + 77, width: 64, height: 20), primary: true)
        case 1:
            box(NSRect(x: x + 10, y: top + 10, width: 90, height: 88), sunken, 5)
            for k in 0..<4 { let y = top + 17 + Double(k) * 20; if k == 2 { box(NSRect(x: x + 14, y: y - 2, width: 82, height: 18), accent, 4); text("Privacy & Security", NSRect(x: x + 18, y: y + 2, width: 78, height: 12), 8, .medium, pane) } else { bar(x + 20, y + 5, [46, 58, 0, 40][k], color(0xC6D0DC)) } }
            for k in 0..<4 { bar(x + 112, top + 21 + Double(k) * 20, [60, 48, 56, 40][k]) }
        default:
            bar(x + 14, top + 18, 70, color(0xC6D0DC)); bar(x + 14, top + 34, 158); bar(x + 14, top + 44, 120)
            button("Open Anyway", NSRect(x: x + 86, y: top + 66, width: 88, height: 22), primary: true)
        }
        text("\(i + 1)", NSRect(x: x, y: top + 118, width: 14, height: 18), 13, .semibold, accent); text(t, NSRect(x: x + 16, y: top + 118, width: w - 16, height: 40), 12.5)
    }
}

for scale in [1.0, 2.0] {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: width, height: height)
    let flipped = NSGraphicsContext(cgContext: NSGraphicsContext(bitmapImageRep: rep)!.cgContext, flipped: true); NSGraphicsContext.current = flipped
    flipped.cgContext.translateBy(x: 0, y: height); flipped.cgContext.scaleBy(x: 1, y: -1)
    table.setFill(); NSRect(x: 0, y: 0, width: width, height: height).fill()
    if guide { steps(top: 30) } else {
        let a = NSBezierPath(); a.move(to: .init(x: 288, y: 140)); a.line(to: .init(x: 368, y: 140)); a.move(to: .init(x: 354, y: 126)); a.line(to: .init(x: 368, y: 140)); a.line(to: .init(x: 354, y: 154))
        a.lineWidth = 3; a.lineCapStyle = .round; a.lineJoinStyle = .round; accent.setStroke(); a.stroke()
        if !plain { line.setFill(); NSRect(x: 30, y: 248, width: width - 60, height: 1).fill(); text("The first start", NSRect(x: 30, y: 264, width: 400, height: 20), 14, .semibold); steps(top: 294) }
    }
    try rep.representation(using: .png, properties: [:])!.write(to: out.appending(path: scale == 1 ? "background.png" : "background@2x.png"))
}

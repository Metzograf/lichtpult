import AppKit
// Kontaktbogen auf dem Leuchtpult, ein Bild gelb umkringelt, eines rot durchgestrichen.
let out = URL(fileURLWithPath: CommandLine.arguments[1])
func c(_ h: Int) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }
for px in [16, 32, 64, 128, 256, 512, 1024] {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    let k = CGFloat(px) / 1024; let t = NSAffineTransform(); t.scale(by: k); t.concat()
    let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: c(0xFFFFFF), ending: c(0xDCE6F2))!.draw(in: body, angle: -90)
    let tones = [0x2F55D4, 0x15202F, 0x7D9BEA, 0x15202F, 0x5877DD, 0x2A3A55, 0xA9BDF3, 0x2A3A55, 0x15202F]
    for i in 0..<9 { c(tones[i]).setFill(); NSBezierPath(roundedRect: NSRect(x: 204 + (i % 3) * 212, y: 628 - (i / 3) * 212, width: 192, height: 192), xRadius: 14, yRadius: 14).fill() }
    let ring = NSBezierPath(); ring.lineWidth = 34; ring.lineCapStyle = .round
    ring.appendArc(withCenter: NSPoint(x: 512, y: 512), radius: 146, startAngle: 130, endAngle: 482); c(0xFFC21F).setStroke(); ring.stroke()
    let x = NSBezierPath(); x.lineWidth = 34; x.lineCapStyle = .round
    x.move(to: NSPoint(x: 650, y: 374)); x.line(to: NSPoint(x: 802, y: 230)); x.move(to: NSPoint(x: 796, y: 380)); x.line(to: NSPoint(x: 654, y: 226)); c(0xE5382C).setStroke(); x.stroke()
    NSGraphicsContext.restoreGraphicsState()
    let d = r.representation(using: .png, properties: [:])!
    let names = [16: ["16x16"], 32: ["16x16@2x", "32x32"], 64: ["32x32@2x"], 128: ["128x128"], 256: ["128x128@2x", "256x256"], 512: ["256x256@2x", "512x512"], 1024: ["512x512@2x"]][px]!
    for n in names { try! d.write(to: out.appendingPathComponent("icon_\(n).png")) }
}

import AppKit
import LichtpultKit

/// Drawn reminder photos for the test folder, so that no real photos are necessary.
func drawPurposeImages() {
    func pic(_ name: String, _ date: String, back: NSColor = NSColor(white: 0.55, alpha: 1), _ draw: (NSRect) -> Void) {
        let im = NSImage(size: .init(width: 1200, height: 900)), r = NSRect(x: 0, y: 0, width: 1200, height: 900)
        im.lockFocus(); back.setFill(); r.fill(); draw(r); im.unlockFocus()
        guard let t = im.tiffRepresentation, let ci = CIImage(data: t) else { return }
        write(ci, name, FolderLibrary.exif.date(from: date)!)
    }
    func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ font: String = "Helvetica", _ c: NSColor = .black) {
        (s as NSString).draw(at: .init(x: x, y: y), withAttributes: [.font: NSFont(name: font, size: size) ?? .systemFont(ofSize: size), .foregroundColor: c])
    }
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor, _ r: CGFloat = 0) { c.setFill(); NSBezierPath(roundedRect: .init(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r).fill() }
    func plate(_ s: String) { box(0, 300, 1200, 600, .init(red: 0.6, green: 0.08, blue: 0.1, alpha: 1)); box(0, 0, 1200, 300, .init(white: 0.15, alpha: 1)); box(180, 330, 840, 190, .white, 16); box(180, 330, 80, 190, .blue, 16); text(s, 290, 345, 130, "Helvetica-Bold") }
    func bars(_ x: CGFloat, _ y: CGFloat, _ h: CGFloat) { for i in 0..<60 where (i * 7 + i / 3) % 5 < 3 { box(x + CGFloat(i) * 8, y, CGFloat(3 + i % 3 * 2), h, .black) } }
    func receipt(_ shop: String) { box(380, 20, 440, 860, .white); text(shop, 450, 810, 46, "Courier-Bold"); for (i, l) in ["Milk         1.19", "Bread        2.49", "Butter       2.29", "Coffee       6.99", "Apples       3.12", "", "TOTAL EUR   16.08", "Cash        20.00", "Change       3.92"].enumerated() { text(l, 410, 730 - CGFloat(i) * 52, 32, "Courier") }; bars(410, 60, 110) }
    func board(_ t: [String]) { box(60, 60, 1080, 780, .white, 8); for (i, l) in t.enumerated() { text(l, 130, 700 - CGFloat(i) * 120, 64, "Bradley Hand", i % 2 == 0 ? .blue : .red) }; NSColor.black.setStroke(); let p = NSBezierPath(ovalIn: .init(x: 780, y: 200, width: 240, height: 160)); p.lineWidth = 6; p.stroke() }
    for i in 1...4 { pic("reminder_plate_\(i)", "2024:05:02 09:0\(i):00") { _ in plate("M LP \(100 + i)") } }
    pic("reminder_plate_new", "2026:12:20 09:00:00") { _ in plate("B XY 77") }
    pic("reminder_receipt_1", "2022:03:01 12:00:00", back: .brown) { _ in receipt("SUPERMARKET") }
    pic("reminder_receipt_new", "2026:10:01 12:00:00", back: .brown) { _ in receipt("HARDWARE") }
    pic("reminder_board_1", "2023:09:01 15:00:00") { _ in board(["Project plan Q3", "- Goals", "- Budget 40k", "- Due 12 Sept", "open: design"]) }
    pic("reminder_board_2", "2023:09:01 15:02:00") { _ in board(["Ideas", "1. New website", "2. Newsletter", "3. Trade fair", "Who? By when?"]) }
    pic("reminder_parcel_1", "2023:01:10 10:00:00", back: .init(red: 0.72, green: 0.55, blue: 0.36, alpha: 1)) { _ in box(250, 200, 700, 520, .white); text("PARCEL 5 kg", 290, 620, 60, "Helvetica-Bold"); text("To: 1 Example St, 12345 Sampletown", 290, 540, 34); bars(320, 260, 200) }
    pic("reminder_price_1", "2023:02:10 10:00:00") { _ in box(150, 250, 900, 400, .yellow, 12); text("SPECIAL OFFER", 200, 540, 70, "Helvetica-Bold", .red); text("19,99 €", 330, 320, 170, "Helvetica-Bold"); bars(200, 265, 50) }
}

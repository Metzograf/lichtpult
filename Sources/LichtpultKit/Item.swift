import Foundation

/// Messwerte eines Bildes. Alle Helligkeiten liegen zwischen 0 und 1.
public struct Metrics: Codable, Hashable, Sendable {
    public var blur: Float = 0          // 0 gestochen scharf … 1 völlig verwischt
    public var motion: Float = 0        // Unterschied zwischen schärfster und unschärfster Richtung
    public var mean: Float = 0
    public var std: Float = 0
    public var p01: Float = 0
    public var p99: Float = 0
    public var aesthetic: Float = 0     // -1 … 1 (Apple Vision)
    public var utility: Bool = false    // Beleg, Dokument, Notizfoto
    public var smudge: Float = 0        // Wahrscheinlichkeit für verschmierte Linse
    public var faces: Int = 0
    public var faceQuality: Float = 0
    public var analyzedPixels: Int = 0  // lange Kante der ausgewerteten Vorschau
    public init() {}
}

public struct Item: Codable, Identifiable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case photo, video }
    public enum State: String, Codable, Sendable { case pending, analyzed, cloudOnly, failed }

    public var id: String
    public var name: String
    public var created: Date?
    public var modified: Date?
    public var width: Int
    public var height: Int
    public var bytes: Int64
    public var kind: Kind
    public var duration: Double
    public var favorite: Bool
    public var screenshot: Bool
    public var burst: String?
    public var state: State = .pending
    public var metrics: Metrics?

    /// Lokal liegt keine oder nur eine winzige Vorschau, Schärfe ist so nicht zu beurteilen.
    public var needsBetterPreview: Bool {
        state == .cloudOnly || (state == .analyzed && (metrics?.analyzedPixels ?? 0) < 300 && max(width, height) >= 300)
    }

    /// Im Ordner ist der Pfad die Kennung. Ob dort noch dieselbe Datei liegt, zeigen erst Datum und Größe zusammen:
    /// Umbenennen und Entpacken lassen das Datum oft stehen.
    public func isSameFile(as o: Item) -> Bool { modified == o.modified && bytes == o.bytes }

    public init(id: String, name: String, created: Date?, modified: Date?, width: Int, height: Int,
                bytes: Int64 = 0, kind: Kind = .photo, duration: Double = 0, favorite: Bool = false,
                screenshot: Bool = false, burst: String? = nil) {
        self.id = id; self.name = name; self.created = created; self.modified = modified
        self.width = width; self.height = height; self.bytes = bytes; self.kind = kind
        self.duration = duration; self.favorite = favorite; self.screenshot = screenshot; self.burst = burst
    }
}

public enum Finding: String, CaseIterable, Codable, Sendable, Identifiable {
    case blurred, black, white, blank, smudged, screenshot, document, bigVideo
    public var id: String { rawValue }
    /// Misslungene Aufnahmen; alles andere ist nur ein Platzfresser.
    public var isDefect: Bool { [.blurred, .black, .white, .blank, .smudged].contains(self) }
}

/// Wendet Schwellwerte auf Messwerte an. Läuft ohne neuen Scan, deshalb ist die Strenge live verstellbar.
public struct Judge: Sendable {
    /// 0 = nur eindeutige Fälle, 1 = auch Grenzfälle
    public var strictness: Double
    public var bigVideoBytes: Int64 = 100_000_000
    public init(strictness: Double = 0.5, bigVideoBytes: Int64 = 100_000_000) { self.strictness = strictness; self.bigVideoBytes = bigVideoBytes }

    /// Aufschlag je Bild aus dem Bildmodell, siehe `BlurHint`
    public var hints: [String: Float] = [:]
    public var blurLimit: Float { Float(0.72 - 0.20 * strictness) }

    public func finding(for item: Item) -> Finding? {
        if item.kind == .video { return item.bytes >= bigVideoBytes ? .bigVideo : nil }
        if item.screenshot { return .screenshot }
        guard item.state == .analyzed, let m = item.metrics else { return nil }
        if m.p99 < 0.15 { return .black }
        if m.p01 > 0.90 { return .white }
        if m.std < 0.03 { return .blank }
        // Aus einer Minivorschau lässt sich Schärfe nicht seriös beurteilen.
        if m.analyzedPixels >= 300, score(item) > blurLimit { return .blurred }
        if m.utility { return .document }
        if m.smudge > 0.9, m.blur > 0.3, m.aesthetic < 0.3 { return .smudged }
        return nil
    }

    /// Wie unscharf das Bild insgesamt gilt: Messung, Indizien und Bildmodell.
    public func score(_ i: Item) -> Float { i.metrics.map { Self.blurScore($0) + (hints[i.id] ?? 0) } ?? 0 }

    /// Messung plus zwei Indizien: Apples Ästhetikmodell straft Verwackeltes stark ab, und Bewegung
    /// verwischt nur in eine Richtung. Allein reicht keines davon.
    public static func blurScore(_ m: Metrics) -> Float {
        m.blur + 0.25 * max(0, -m.aesthetic) + 0.25 * max(0, m.motion - 0.15)
    }

    /// Je höher, desto eher ist es das Bild, das man behält.
    public static func quality(_ i: Item) -> Double {
        guard let m = i.metrics else { return i.favorite ? 10 : -1 }
        var q = Double(1 - m.blur) * 2 + Double(m.aesthetic) * 0.6
        if m.faces > 0 { q += Double(m.faceQuality) * 0.8 }
        if m.p99 < 0.15 || m.p01 > 0.9 { q -= 3 }
        q += log2(Double(max(1, i.width * i.height))) * 0.08
        if i.favorite { q += 10 }
        return q
    }
}

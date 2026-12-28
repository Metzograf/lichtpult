import Foundation

/// Zweiter Hinweis auf Unschärfe: Wie sehr ähnelt das Bild der Beschreibung „unscharfes Foto“?
///
/// Körnung und Rauschen täuschen der Messung Kanten vor, ein verwischtes Bild gilt dann als scharf. Das Bildmodell
/// sieht darüber hinweg. Es nutzt die gespeicherten Vektoren, ein neuer Scan ist nicht nötig.
/// Die Grenzwerte gelten nur für SigLIP 2 Base.
public struct BlurHint: Sendable {
    static let blurred = ["a blurry photo", "a blurry photo with motion blur", "an out of focus photo"]
    static let start: Float = 0.025, slope: Float = 14, most: Float = 0.45
    let matrix: [Float], dim: Int

    public init?(model: EmbeddingModel, embed: (String) throws -> [Float]) rethrows {
        guard model == .base else { return nil }
        dim = model.dimensions
        matrix = VectorMath.transposed(try (Self.blurred + ["a photo"]).map(embed), dim: model.dimensions)
    }

    /// Aufschlag auf den Unschärfewert, nur für auffällige Bilder.
    public func extra(_ index: VectorIndex) -> [String: Float] {
        guard index.dim == dim else { return [:] }
        let k = Self.blurred.count + 1, p = index.products(rows: Array(0..<index.count), transposed: matrix, count: k)
        var out: [String: Float] = [:]
        for (r, id) in index.ids.enumerated() {
            let e = Self.extra(p[(r * k)..<(r * k + k - 1)].max()! - p[r * k + k - 1])
            if e > 0 { out[id] = e }
        }
        return out
    }
    static func extra(_ margin: Float) -> Float { min(most, slope * max(0, margin - start)) }
}

import Foundation

/// Second signal for blur: how similar is the photo to the description "blurry photo"?
///
/// Grain and noise look like edges to the measurement, so it takes a blurred photo for a sharp one. The image model
/// sees past them. This uses the stored vectors, a new scan is not necessary.
/// The limits apply only to SigLIP 2 Base.
public struct BlurHint: Sendable {
    static let blurred = ["a blurry photo", "a blurry photo with motion blur", "an out of focus photo"]
    static let start: Float = 0.025, slope: Float = 14, most: Float = 0.45
    let matrix: [Float], dim: Int

    public init?(model: EmbeddingModel, embed: (String) throws -> [Float]) rethrows {
        guard model == .base else { return nil }
        dim = model.dimensions
        matrix = VectorMath.transposed(try (Self.blurred + ["a photo"]).map(embed), dim: model.dimensions)
    }

    /// Addition to the blur value, only for conspicuous photos.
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

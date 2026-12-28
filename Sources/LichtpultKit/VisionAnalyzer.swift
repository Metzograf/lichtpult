import CoreGraphics
import Foundation
import Vision

/// Apples eingebaute Modelle: Bildvektor, Ästhetik, Gesichter, verschmierte Linse. Alles lokal.
public enum VisionAnalyzer {
    public struct Output: Sendable { public var metrics: Metrics; public var featurePrint: [Float]? }

    public static func analyze(_ image: CGImage, isVideo: Bool) async -> Output? {
        guard var m = Quality.measure(image) else { return nil }
        let handler = ImageRequestHandler(image)
        async let print = try? handler.perform(GenerateImageFeaturePrintRequest())
        async let score = try? handler.perform(CalculateImageAestheticsScoresRequest())
        async let faces = try? handler.perform(DetectFaceCaptureQualityRequest())
        async let smudge = try? handler.perform(DetectLensSmudgeRequest())
        if let s = await score { m.aesthetic = s.overallScore; m.utility = s.isUtility }
        if let f = await faces {
            m.faces = f.count
            // Das schlechteste größere Gesicht entscheidet: ein Gruppenbild ist nur so gut wie sein Blinzler.
            m.faceQuality = f.compactMap { $0.captureQuality?.score }.min() ?? 0
        }
        if let s = await smudge { m.smudge = s.confidence }
        return Output(metrics: m, featurePrint: (await print).flatMap(vector))
    }

    static func vector(_ o: FeaturePrintObservation) -> [Float]? {
        guard o.elementType == .float else { return nil }
        let v = o.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        return VectorMath.normalized(v)
    }
}

import Foundation

/// Ein Bild-Text-Modell, das Lichtpult laden kann. Jede Datei ist auf Version und Prüfsumme festgenagelt.
public struct EmbeddingModel: Sendable, Identifiable, Equatable {
    public struct File: Sendable, Equatable {
        let repo: String, revision: String, path: String
        public let bytes: Int64
        let sha256: String
        var url: URL { URL(string: "https://huggingface.co/\(repo)/resolve/\(revision)/\(path)")! }
    }
    public let id: String
    public let title: String
    public let summary: String
    public let repo: String
    public let dimensions: Int
    public let imageEdge: Int
    /// Unter diesem Namen liegen die Vektoren in der Datenbank. Jedes Modell hat eigene, ein Wechsel überschreibt nichts.
    public let kind: Store.VectorKind
    public let folder: String
    let imagePackage: String, textPackage: String
    public let files: [File]
    public var bytes: Int64 { files.reduce(0) { $0 + $1.bytes } }

    private static let baseRepo = "palmier-io/siglip2-base-coreml", baseRevision = "753b68cedb8061dde4ca3d5fb90dff1e382642a0"
    private static let bigRepo = "raphtlw/siglip2-so400m-patch16-384-coreml", bigRevision = "a71ea6a291d6d6410ab7c44bd67e665998a0b5da"
    /// SigLIP 2 benutzt in allen Größen denselben Gemma-Tokenizer.
    private static let tokenizer = File(repo: baseRepo, revision: baseRevision, path: "tokenizer.zip", bytes: 5_460_173, sha256: "c37f2a8e8555d8561109564c4f60ee962b0072abddcfcfd599d321469d6d1ef5")

    public static let base = EmbeddingModel(
        id: "siglip2-base", title: "SigLIP 2 Base", summary: "Klein und schnell. Reicht für die meisten Suchen.",
        repo: baseRepo, dimensions: 768, imageEdge: 256, kind: .siglip, folder: "siglip2",
        imagePackage: "ImageEncoder.mlpackage", textPackage: "TextEncoder.mlpackage",
        files: [
            File(repo: baseRepo, revision: baseRevision, path: "ImageEncoder.mlpackage.zip", bytes: 91_700_398, sha256: "426115f240ead5faf69b073e08dd1b959d850ca5c592537cd81886992283b2fb"),
            File(repo: baseRepo, revision: baseRevision, path: "TextEncoder.mlpackage.zip", bytes: 258_593_083, sha256: "48f80e35ce40a9dcdc55bef986a104d3153e1cfa78229bb45c4724f3f3427368"),
            tokenizer,
        ])

    public static let large: EmbeddingModel = {
        func f(_ path: String, _ bytes: Int64, _ sha: String) -> File { File(repo: bigRepo, revision: bigRevision, path: path, bytes: bytes, sha256: sha) }
        let weights = "Data/com.apple.CoreML/weights/weight.bin", spec = "Data/com.apple.CoreML/model.mlmodel"
        return EmbeddingModel(
            id: "siglip2-so400m", title: "SigLIP 2 So400m", summary: "Erkennt feinere Details, rechnet aber deutlich länger pro Bild.",
            repo: bigRepo, dimensions: 1152, imageEdge: 384, kind: .so400m, folder: "siglip2-so400m",
            imagePackage: "siglip2_image.mlpackage", textPackage: "siglip2_text.mlpackage",
            files: [
                f("siglip2_image.mlpackage/Manifest.json", 617, "d6781a257bc1844beb470d9da73c282b45dee281aca7c31a691ed02d07769f98"),
                f("siglip2_image.mlpackage/\(spec)", 310_609, "e9c13bac1439828e44e3477b0d378c2cf3d249313de579c3050b932765f28829"),
                f("siglip2_image.mlpackage/\(weights)", 853_886_656, "e781a3da967ea414d5a0fdd9c1e2d300d800de4052ccd05f0bd5a2dbe46bfdc7"),
                f("siglip2_text.mlpackage/Manifest.json", 617, "9691820bf451ac8cee48606f221449be68520d493f4906ccced967fc028c2315"),
                f("siglip2_text.mlpackage/\(spec)", 322_740, "655dfd4b4d1ccf3b67d03c61ebd169c700a9d7419b77f4cf92d7ee92de5d9c33"),
                f("siglip2_text.mlpackage/\(weights)", 709_280_576, "3cef0727648eb0b743816ce025fb968f0081fcef4a124c9da0f360402fa3911a"),
                tokenizer,
            ])
    }()
    public static let all = [base, large]
}

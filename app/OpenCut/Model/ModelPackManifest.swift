import Foundation

/// What a model pack does. The list grows with new packs (super resolution, style transfer), each with its own
/// I/O contract.
enum ModelKind: String, Codable, Sendable, CaseIterable {
    case frameInterpolation
    /// Demucs-style music source separation (`specs/055-separation-packs`).
    case sourceSeparation

    /// The name shown in the "Modelos de IA" list.
    var title: String {
        switch self {
        case .frameInterpolation: String(localized: "Interpolação de quadros")
        case .sourceSeparation: String(localized: "Separação de áudio")
        }
    }
}

/// The `separation` block of a `sourceSeparation` manifest: how the host prepares the model's chunks
/// (`specs/055-separation-packs/spec.md`, charter of cycle 2026-12-09).
struct SeparationParameters: Codable, Sendable, Equatable {
    /// Samples per second the model was trained on (44100 for Demucs).
    let sampleRate: Int
    /// STFT size (a power of two, at least 64).
    let nfft: Int
    /// STFT hop; divides `nfft`.
    let hop: Int
    /// Samples per model chunk.
    let segment: Int
    /// Fraction of a chunk shared with the next one, in `0 ..< 1`.
    let overlap: Double
    /// The model's stems, in output order; contains `"vocals"`.
    let stems: [String]
    /// How the spectrogram is fed: only `"cac"` (complex as channels) for now.
    let spectral: String

    /// The only `spectral` value this app understands.
    static let complexAsChannels = "cac"

    /// Frequency bins the model sees (the Nyquist bin is dropped, as in demucs `_spec`).
    var bins: Int { nfft / 2 }
    /// Spectrogram frames per chunk: `ceil(segment / hop)`.
    var frames: Int { (segment + hop - 1) / hop }
    /// Index of the vocals stem (validated to exist by `ModelPackManifest.decode`).
    var vocalsIndex: Int { stems.firstIndex(of: "vocals")! }

    /// Checks the rules of the charter; throws `missingField("separation.<name>")` for a bad value and
    /// `unsupportedModel` for a spectral layout this app does not know.
    func validate() throws {
        guard sampleRate > 0 else { throw ModelPackError.missingField("separation.sampleRate") }
        guard nfft >= 64, nfft & (nfft - 1) == 0 else { throw ModelPackError.missingField("separation.nfft") }
        guard hop > 0, nfft % hop == 0 else { throw ModelPackError.missingField("separation.hop") }
        guard segment > 0 else { throw ModelPackError.missingField("separation.segment") }
        guard overlap >= 0, overlap < 1 else { throw ModelPackError.missingField("separation.overlap") }
        guard !stems.isEmpty, Set(stems).count == stems.count, stems.contains("vocals") else {
            throw ModelPackError.missingField("separation.stems")
        }
        guard spectral == Self.complexAsChannels else { throw ModelPackError.unsupportedModel(spectral) }
    }
}

/// `manifest.json` of a model pack (`<Name>.opencutmodel` folder). See `specs/052-model-packs/spec.md`.
struct ModelPackManifest: Codable, Sendable, Equatable {
    let format: Int
    let id: String
    let kind: ModelKind
    let name: String
    let version: String
    let licence: String
    let licenceFile: String
    let source: String
    let model: String
    let sizeBytes: Int?
    /// Required for `sourceSeparation` packs, nil for every other kind.
    let separation: SeparationParameters?

    /// The newest manifest format this app reads.
    static let currentFormat = 1
    /// The manifest's file name inside a pack.
    static let fileName = "manifest.json"
    /// Model file extensions a pack may carry (Core ML compiles both).
    static let modelExtensions: Set<String> = ["mlpackage", "mlmodel"]

    /// Reads and checks a pack's manifest, with a clear error for each problem: not a manifest, a newer
    /// format, an unknown kind, a missing field or a file name that could leave the pack folder.
    static func decode(_ data: Data) throws -> ModelPackManifest {
        let raw: RawManifest
        do {
            raw = try JSONDecoder().decode(RawManifest.self, from: data)
        } catch {
            throw ModelPackError.notAPack
        }
        guard let format = raw.format else { throw ModelPackError.missingField("format") }
        guard format >= 1 else { throw ModelPackError.missingField("format") }
        guard format <= currentFormat else { throw ModelPackError.unsupportedFormat(format) }
        func required(_ value: String?, _ name: String) throws -> String {
            guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ModelPackError.missingField(name)
            }
            return value
        }
        let id = try required(raw.id, "id")
        guard isSafeID(id) else { throw ModelPackError.unsafeName(id) }
        let kindName = try required(raw.kind, "kind")
        guard let kind = ModelKind(rawValue: kindName) else { throw ModelPackError.unknownKind(kindName) }
        let licenceFile = try required(raw.licenceFile, "licenceFile")
        guard isSafeFileName(licenceFile) else { throw ModelPackError.unsafeName(licenceFile) }
        let model = try required(raw.model, "model")
        guard isSafeFileName(model) else { throw ModelPackError.unsafeName(model) }
        guard modelExtensions.contains((model as NSString).pathExtension.lowercased()) else {
            throw ModelPackError.unsupportedModel(model)
        }
        if let size = raw.sizeBytes, size < 0 { throw ModelPackError.missingField("sizeBytes") }
        let name = try required(raw.name, "name")
        let version = try required(raw.version, "version")
        let licence = try required(raw.licence, "licence")
        let source = try required(raw.source, "source")
        let separation: SeparationParameters?
        switch kind {
        case .frameInterpolation:
            separation = nil
        case .sourceSeparation:
            guard let block = raw.separation, block.isObject else { throw ModelPackError.missingField("separation") }
            separation = try block.parameters()
        }
        return ModelPackManifest(format: format, id: id, kind: kind, name: name, version: version, licence: licence,
                                 licenceFile: licenceFile, source: source, model: model, sizeBytes: raw.sizeBytes,
                                 separation: separation)
    }

    /// Checks that the files the manifest names are in the pack (`exists` answers for a name inside the folder).
    func checkContents(exists: (String) -> Bool) throws {
        guard exists(licenceFile) else { throw ModelPackError.missingFile(licenceFile) }
        guard exists(model) else { throw ModelPackError.missingFile(model) }
    }

    /// A pack id names its folder: letters, digits, `.`, `-` and `_`, at most 64 characters, not `.` or `..`.
    static func isSafeID(_ id: String) -> Bool {
        guard id.count <= 64, isSafeFileName(id) else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_")
        return id.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    /// A plain file name inside the pack folder: no folders, no `..`, not hidden, no control characters.
    static func isSafeFileName(_ name: String) -> Bool {
        guard !name.isEmpty, name != ".", name != "..", !name.hasPrefix(".") else { return false }
        if name.contains("/") || name.contains("\\") || name.contains(":") { return false }
        return !name.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
}

/// Every field optional, so a missing one gets its own message instead of a generic decoding error.
private struct RawManifest: Decodable {
    let format: Int?
    let id: String?
    let kind: String?
    let name: String?
    let version: String?
    let licence: String?
    let licenceFile: String?
    let source: String?
    let model: String?
    let sizeBytes: Int?
    let separation: RawSeparation?
}

/// The `separation` block with every field optional and never failing the whole manifest: a missing or mistyped
/// field gets its own `missingField("separation.<name>")`, a block that is not an object `missingField("separation")`.
private struct RawSeparation: Decodable {
    enum CodingKeys: String, CodingKey {
        case sampleRate, nfft, hop, segment, overlap, stems, spectral
    }

    let isObject: Bool
    let sampleRate: Int?
    let nfft: Int?
    let hop: Int?
    let segment: Int?
    let overlap: Double?
    let stems: [String]?
    let spectral: String?

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else {
            isObject = false
            sampleRate = nil
            nfft = nil
            hop = nil
            segment = nil
            overlap = nil
            stems = nil
            spectral = nil
            return
        }
        isObject = true
        sampleRate = try? container.decodeIfPresent(Int.self, forKey: .sampleRate)
        nfft = try? container.decodeIfPresent(Int.self, forKey: .nfft)
        hop = try? container.decodeIfPresent(Int.self, forKey: .hop)
        segment = try? container.decodeIfPresent(Int.self, forKey: .segment)
        overlap = try? container.decodeIfPresent(Double.self, forKey: .overlap)
        stems = try? container.decodeIfPresent([String].self, forKey: .stems)
        spectral = try? container.decodeIfPresent(String.self, forKey: .spectral)
    }

    /// The checked parameters.
    func parameters() throws -> SeparationParameters {
        guard let sampleRate else { throw ModelPackError.missingField("separation.sampleRate") }
        guard let nfft else { throw ModelPackError.missingField("separation.nfft") }
        guard let hop else { throw ModelPackError.missingField("separation.hop") }
        guard let segment else { throw ModelPackError.missingField("separation.segment") }
        guard let overlap else { throw ModelPackError.missingField("separation.overlap") }
        guard let stems else { throw ModelPackError.missingField("separation.stems") }
        guard let spectral else { throw ModelPackError.missingField("separation.spectral") }
        let parameters = SeparationParameters(sampleRate: sampleRate, nfft: nfft, hop: hop, segment: segment,
                                              overlap: overlap, stems: stems, spectral: spectral)
        try parameters.validate()
        return parameters
    }
}

/// Why a pack could not be installed. The messages are shown as they are.
enum ModelPackError: LocalizedError, Equatable {
    case notAPack
    case unsupportedFormat(Int)
    case unknownKind(String)
    case missingField(String)
    case unsafeName(String)
    case unsupportedModel(String)
    case missingFile(String)
    case wrongModel(String)
    case compileFailed(String)

    var errorDescription: String? {
        switch self {
        case .notAPack:
            String(localized: "Esta pasta não é um pacote de modelo do OpenCut (falta o manifest.json ou ele está danificado).")
        case .unsupportedFormat(let format):
            String(localized: "Este pacote usa o formato \(format), mais novo do que este app entende. Atualize o OpenCut.")
        case .unknownKind(let kind):
            String(localized: "Este pacote é de um tipo que este app não conhece (\(kind)). Atualize o OpenCut.")
        case .missingField(let field):
            String(localized: "O manifest.json do pacote está incompleto ou inválido (campo \(field)).")
        case .unsafeName(let name):
            String(localized: "O pacote tem um nome de arquivo não permitido: \(name).")
        case .unsupportedModel(let name):
            String(localized: "O modelo do pacote não está num formato do Core ML (\(name)).")
        case .missingFile(let name):
            String(localized: "Falta o arquivo \(name) no pacote.")
        case .wrongModel(let detail):
            String(localized: "O modelo do pacote não tem as entradas e saídas esperadas: \(detail)")
        case .compileFailed(let detail):
            String(localized: "Não foi possível preparar o modelo neste aparelho: \(detail)")
        }
    }
}

// MARK: I/O contract

/// The element type of a Core ML multi-array feature.
enum TensorDataType: Sendable, Equatable {
    case float32, float16, double, int32, other
}

/// The sizes a feature accepts, as Core ML describes them.
enum TensorShapeConstraint: Sendable, Equatable {
    /// Only the default shape.
    case fixed
    /// One of these shapes.
    case enumerated([[Int]])
    /// Any size in each dimension's range (`upperBound` is `Int.max` when unbounded).
    case ranges([ClosedRange<Int>])
}

/// A model input or output, reduced to what the contract checks. Built from `MLFeatureDescription`
/// in `Engine/ModelPacks.swift`, so the rules here are tested without a model.
enum ModelFeature: Sendable, Equatable {
    case multiArray(dataType: TensorDataType, shape: [Int], constraint: TensorShapeConstraint)
    /// Images, numbers, strings, dictionaries, sequences: never part of a pack contract.
    case other

    /// Every shape this feature allows, for dimension checks: the default shape plus the enumerated ones;
    /// nil for a range constraint (see `ranges`).
    var shapes: [[Int]]? {
        guard case .multiArray(_, let shape, let constraint) = self else { return nil }
        switch constraint {
        case .fixed: return [shape]
        case .enumerated(let shapes): return shapes.isEmpty ? [shape] : shapes
        case .ranges: return nil
        }
    }
}

/// The inputs and outputs of a compiled model.
struct ModelIODescription: Sendable, Equatable {
    var inputs: [String: ModelFeature]
    var outputs: [String: ModelFeature]
}

/// The rules each kind's model must follow (see the charter of cycle 2026-12-08).
enum ModelContract {
    /// Height and width must be multiples of this.
    static let sizeStep = 64

    /// Checks a model against its pack's manifest (the kind and, for source separation, the shapes derived from the
    /// `separation` block). Throws `ModelPackError.wrongModel` with the first problem found.
    static func validate(_ io: ModelIODescription, manifest: ModelPackManifest) throws {
        switch manifest.kind {
        case .frameInterpolation:
            try validateFrameInterpolation(io)
        case .sourceSeparation:
            guard let parameters = manifest.separation else { throw ModelPackError.missingField("separation") }
            try validateSourceSeparation(io, parameters: parameters)
        }
    }

    /// Throws `ModelPackError.wrongModel` with the first problem found. Kinds whose shapes come from the manifest
    /// (source separation) need `validate(_:manifest:)`.
    static func validate(_ io: ModelIODescription, for kind: ModelKind) throws {
        switch kind {
        case .frameInterpolation: try validateFrameInterpolation(io)
        case .sourceSeparation: throw ModelPackError.missingField("separation")
        }
    }

    /// Charter of cycle 2026-12-09: inputs `spec` float [1, 4, bins, frames] and `wave` float [1, 2, segment], no other
    /// input; outputs `spec_out` float [1, 4·S, bins, frames] and `wave_out` float [1, 2·S, segment], whose shapes the
    /// model may leave undeclared (empty). Float32 or Float16 everywhere.
    private static func validateSourceSeparation(_ io: ModelIODescription, parameters: SeparationParameters) throws {
        let stems = parameters.stems.count
        let inputs: [(String, [Int])] = [
            ("spec", [1, 4, parameters.bins, parameters.frames]),
            ("wave", [1, 2, parameters.segment]),
        ]
        for (name, shape) in inputs {
            guard let feature = io.inputs[name] else { throw ModelPackError.wrongModel(String(localized: "falta a entrada \(name).")) }
            try checkTensor(feature, name: name, shape: shape, allowsUndeclared: false)
        }
        let extra = Set(io.inputs.keys).subtracting(inputs.map { $0.0 })
        if let name = extra.sorted().first {
            throw ModelPackError.wrongModel(String(localized: "entrada desconhecida \(name)."))
        }
        let outputs: [(String, [Int])] = [
            ("spec_out", [1, 4 * stems, parameters.bins, parameters.frames]),
            ("wave_out", [1, 2 * stems, parameters.segment]),
        ]
        for (name, shape) in outputs {
            guard let feature = io.outputs[name] else { throw ModelPackError.wrongModel(String(localized: "falta a saída \(name).")) }
            try checkTensor(feature, name: name, shape: shape, allowsUndeclared: true)
        }
    }

    /// A float tensor that accepts exactly `shape`: as its fixed shape, one of its enumerated shapes, or within its
    /// ranges. With `allowsUndeclared`, an empty declared shape is accepted (the consumer checks each prediction).
    private static func checkTensor(_ feature: ModelFeature, name: String, shape expected: [Int], allowsUndeclared: Bool) throws {
        let text = "[" + expected.map(String.init).joined(separator: ", ") + "]"
        let wrong = ModelPackError.wrongModel(String(localized: "\(name) deve ser uma matriz decimal \(text)."))
        guard case .multiArray(let type, let shape, let constraint) = feature, isFloat(type) else { throw wrong }
        if allowsUndeclared && shape.isEmpty { return }
        if case .ranges(let ranges) = constraint {
            guard ranges.count == expected.count,
                  zip(ranges, expected).allSatisfy({ $0.0.contains($0.1) }) else { throw wrong }
            return
        }
        let shapes = feature.shapes ?? [shape]
        guard shapes.contains(expected) else { throw wrong }
    }

    /// `img0`, `img1`: float [1, 3, H, W]; `timestep`: float, one value; `output`: float [1, 3, H, W];
    /// H and W can be multiples of 64; no other input.
    private static func validateFrameInterpolation(_ io: ModelIODescription) throws {
        for name in ["img0", "img1"] {
            guard let feature = io.inputs[name] else { throw ModelPackError.wrongModel(String(localized: "falta a entrada \(name).")) }
            try checkImageTensor(feature, name: name)
        }
        guard let timestep = io.inputs["timestep"] else {
            throw ModelPackError.wrongModel(String(localized: "falta a entrada timestep."))
        }
        guard case .multiArray(let type, let shape, _) = timestep, isFloat(type), shape.reduce(1, *) == 1 else {
            throw ModelPackError.wrongModel(String(localized: "a entrada timestep deve ser um número decimal só."))
        }
        let extra = Set(io.inputs.keys).subtracting(["img0", "img1", "timestep"])
        if let name = extra.sorted().first {
            throw ModelPackError.wrongModel(String(localized: "entrada desconhecida \(name)."))
        }
        guard let output = io.outputs["output"] else {
            throw ModelPackError.wrongModel(String(localized: "falta a saída output."))
        }
        // A flexible-size model may declare no output shape at all (coremltools leaves it empty); the
        // consumer checks the shape of each prediction instead.
        if case .multiArray(let type, let shape, _) = output, isFloat(type), shape.isEmpty { return }
        try checkImageTensor(output, name: "output")
    }

    private static func isFloat(_ type: TensorDataType) -> Bool {
        type == .float32 || type == .float16
    }

    /// A float [1, 3, H, W] tensor whose allowed H and W include a multiple of 64.
    private static func checkImageTensor(_ feature: ModelFeature, name: String) throws {
        let wrong = ModelPackError.wrongModel(String(localized: "\(name) deve ser uma matriz decimal [1, 3, A, L], com A e L múltiplos de 64."))
        guard case .multiArray(let type, let shape, let constraint) = feature, isFloat(type), shape.count == 4 else { throw wrong }
        if case .ranges(let ranges) = constraint {
            guard ranges.count == 4, ranges[0].contains(1), ranges[1].contains(3),
                  containsMultiple(ranges[2]), containsMultiple(ranges[3]) else { throw wrong }
            return
        }
        let shapes = feature.shapes ?? [shape]
        let valid = shapes.contains { candidate in
            candidate.count == 4 && candidate[0] == 1 && candidate[1] == 3
                && candidate[2] > 0 && candidate[2] % sizeStep == 0 && candidate[3] > 0 && candidate[3] % sizeStep == 0
        }
        guard valid else { throw wrong }
    }

    /// Whether `range` holds a positive multiple of 64.
    static func containsMultiple(_ range: ClosedRange<Int>) -> Bool {
        let lower = max(range.lowerBound, sizeStep)
        let first = (lower + sizeStep - 1) / sizeStep * sizeStep
        return first <= range.upperBound
    }
}

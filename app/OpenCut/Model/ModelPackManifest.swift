import Foundation

/// What a model pack does. Only frame interpolation exists for now; the list grows with new packs
/// (super resolution, style transfer, source separation), each with its own I/O contract.
enum ModelKind: String, Codable, Sendable, CaseIterable {
    case frameInterpolation

    /// The name shown in the "Modelos de IA" list.
    var title: String {
        switch self {
        case .frameInterpolation: String(localized: "Interpolação de quadros")
        }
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
        return ModelPackManifest(format: format, id: id, kind: kind, name: name, version: version, licence: licence,
                                 licenceFile: licenceFile, source: source, model: model, sizeBytes: raw.sizeBytes)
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

    /// Throws `ModelPackError.wrongModel` with the first problem found.
    static func validate(_ io: ModelIODescription, for kind: ModelKind) throws {
        switch kind {
        case .frameInterpolation: try validateFrameInterpolation(io)
        }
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

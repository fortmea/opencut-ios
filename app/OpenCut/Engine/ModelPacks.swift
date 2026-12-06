import CoreML
import Foundation

/// A model pack installed on the device: its manifest, the compiled model and the licence text.
struct InstalledModel: Sendable, Equatable {
    let manifest: ModelPackManifest
    let compiledURL: URL
    let licenceText: String

    /// The pack's folder in the store (`<root>/<id>/`).
    var folder: URL { compiledURL.deletingLastPathComponent() }
}

/// Installs, lists and removes model packs (`specs/052-model-packs`). The user imports a
/// `<Name>.opencutmodel` folder from Files; the app never downloads one.
///
/// Storage: `<root>/<id>/manifest.json`, the licence file and `Model.mlmodelc` (compiled on the device).
/// Installing an id that is already there replaces it; a failed install changes nothing.
final class ModelPackStore: @unchecked Sendable {
    static let shared = ModelPackStore(root: ModelPackStore.defaultRoot)

    /// `Application Support/ModelPacks`.
    static var defaultRoot: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("ModelPacks", isDirectory: true)
    }

    /// The compiled model's name inside a pack folder.
    static let compiledName = "Model.mlmodelc"

    let root: URL
    /// Guards the folder moves of `commit`, `remove` and the reads of `installed`.
    private let lock = NSLock()

    init(root: URL) {
        self.root = root
    }

    /// Every installed pack, by name.
    func installed() -> [InstalledModel] {
        lock.lock()
        defer { lock.unlock() }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return names.filter { !$0.hasPrefix(".") }
            .compactMap { read(folder: root.appendingPathComponent($0, isDirectory: true)) }
            .sorted { $0.manifest.name.localizedStandardCompare($1.manifest.name) == .orderedAscending }
    }

    /// The installed pack for `kind` (the first by name when there are several).
    func installed(kind: ModelKind) -> InstalledModel? {
        installed().first { $0.manifest.kind == kind }
    }

    /// Installs what the user picked in Files: a `.opencutmodel` folder, or a `.zip` holding one (as downloaded from the
    /// Releases page; Files does not need to unpack it first).
    func install(importing url: URL) async throws -> InstalledModel {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else { throw ModelPackError.notAPack }
        if isFolder.boolValue { return try await install(packFolder: url) }
        let unpacked = FileManager.default.temporaryDirectory.appendingPathComponent("opencutzip-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: unpacked) }
        try ZipExtractor.extract(url, to: unpacked)
        return try await install(packFolder: Self.packFolder(in: unpacked))
    }

    /// The pack inside an unpacked archive: the folder itself when the manifest is at its top, else the one folder below
    /// it that holds a manifest (`RIFE.opencutmodel/manifest.json`).
    static func packFolder(in unpacked: URL) throws -> URL {
        let manager = FileManager.default
        if manager.fileExists(atPath: unpacked.appendingPathComponent(ModelPackManifest.fileName).path) { return unpacked }
        let children = (try? manager.contentsOfDirectory(at: unpacked, includingPropertiesForKeys: nil)) ?? []
        let packs = children.filter {
            !$0.lastPathComponent.hasPrefix(".") && manager.fileExists(atPath: $0.appendingPathComponent(ModelPackManifest.fileName).path)
        }
        guard packs.count == 1, let pack = packs.first else { throw ModelPackError.notAPack }
        return pack
    }

    /// Validates the pack (manifest, files, licence), compiles its model on the device, checks the model's
    /// inputs and outputs against its kind's contract, then moves it into the store in one step.
    /// Throws `ModelPackError` with a message for the user.
    func install(packFolder: URL) async throws -> InstalledModel {
        // Folders picked in Files are outside the sandbox until access is granted.
        let scoped = packFolder.startAccessingSecurityScopedResource()
        defer { if scoped { packFolder.stopAccessingSecurityScopedResource() } }
        let manager = FileManager.default
        let work = manager.temporaryDirectory.appendingPathComponent("opencutmodel-\(UUID().uuidString)", isDirectory: true)
        defer { try? manager.removeItem(at: work) }
        let pack = try Self.copyPack(packFolder, to: work)
        let compiled: URL
        do {
            compiled = try await MLModel.compileModel(at: pack.model)
        } catch {
            throw ModelPackError.compileFailed(error.localizedDescription)
        }
        defer { try? manager.removeItem(at: compiled) }
        let io: ModelIODescription
        do {
            io = try Self.describe(compiledAt: compiled)
        } catch {
            throw ModelPackError.compileFailed(error.localizedDescription)
        }
        try ModelContract.validate(io, for: pack.manifest.kind)
        return try commit(manifest: pack.manifest, licenceText: pack.licenceText, compiled: compiled)
    }

    /// Deletes an installed pack; an id that is not installed is ignored.
    func remove(id: String) throws {
        guard ModelPackManifest.isSafeID(id) else { throw ModelPackError.unsafeName(id) }
        lock.lock()
        defer { lock.unlock() }
        let target = root.appendingPathComponent(id, isDirectory: true)
        guard FileManager.default.fileExists(atPath: target.path) else { return }
        try FileManager.default.removeItem(at: target)
    }

    // MARK: Steps

    /// What `copyPack` read and copied.
    struct CopiedPack: Sendable {
        let manifest: ModelPackManifest
        let licenceText: String
        /// The model's copy in the work folder.
        let model: URL
    }

    /// Reads the manifest and licence of `folder` and copies its model into `work`.
    static func copyPack(_ folder: URL, to work: URL) throws -> CopiedPack {
        let manager = FileManager.default
        var isFolder: ObjCBool = false
        guard manager.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue,
              let data = try? Data(contentsOf: folder.appendingPathComponent(ModelPackManifest.fileName)) else {
            throw ModelPackError.notAPack
        }
        let manifest = try ModelPackManifest.decode(data)
        try manifest.checkContents { manager.fileExists(atPath: folder.appendingPathComponent($0).path) }
        guard let licence = try? String(contentsOf: folder.appendingPathComponent(manifest.licenceFile), encoding: .utf8),
              !licence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ModelPackError.missingFile(manifest.licenceFile)
        }
        try manager.createDirectory(at: work, withIntermediateDirectories: true)
        let model = work.appendingPathComponent(manifest.model)
        try manager.copyItem(at: folder.appendingPathComponent(manifest.model), to: model)
        return CopiedPack(manifest: manifest, licenceText: licence, model: model)
    }

    /// Loads a compiled model and reduces its description to the contract's terms.
    static func describe(compiledAt url: URL) throws -> ModelIODescription {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuOnly
        let model = try MLModel(contentsOf: url, configuration: configuration)
        return describe(model.modelDescription)
    }

    static func describe(_ description: MLModelDescription) -> ModelIODescription {
        ModelIODescription(inputs: description.inputDescriptionsByName.mapValues { feature($0) },
                           outputs: description.outputDescriptionsByName.mapValues { feature($0) })
    }

    /// One input or output in the contract's terms. Also used by consumers to read the allowed sizes.
    static func feature(_ description: MLFeatureDescription) -> ModelFeature {
        guard description.type == .multiArray, let constraint = description.multiArrayConstraint else { return .other }
        let dataType: TensorDataType
        switch constraint.dataType {
        case .float32: dataType = .float32
        case .float16: dataType = .float16
        case .double: dataType = .double
        case .int32: dataType = .int32
        default: dataType = .other
        }
        let shape = constraint.shape.map { $0.intValue }
        let shapeConstraint = constraint.shapeConstraint
        let flexibility: TensorShapeConstraint
        switch shapeConstraint.type {
        case .enumerated:
            flexibility = .enumerated(shapeConstraint.enumeratedShapes.map { dims in dims.map { $0.intValue } })
        case .range:
            flexibility = .ranges(shapeConstraint.sizeRangeForDimension.map { value in
                let range = value.rangeValue
                let upper = range.length >= Int.max - range.location ? Int.max : range.location + range.length
                return range.location...max(range.location, upper)
            })
        default:
            flexibility = .fixed
        }
        return .multiArray(dataType: dataType, shape: shape, constraint: flexibility)
    }

    /// Moves the checked pack into `<root>/<id>/`, replacing an older install of the same id.
    private func commit(manifest: ModelPackManifest, licenceText: String, compiled: URL) throws -> InstalledModel {
        lock.lock()
        defer { lock.unlock() }
        let manager = FileManager.default
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        // Leftovers of an install that was interrupted.
        for name in (try? manager.contentsOfDirectory(atPath: root.path)) ?? [] where name.hasPrefix(".staging-") || name.hasPrefix(".old-") {
            try? manager.removeItem(at: root.appendingPathComponent(name))
        }
        let staging = root.appendingPathComponent(".staging-\(UUID().uuidString)", isDirectory: true)
        let old = root.appendingPathComponent(".old-\(UUID().uuidString)", isDirectory: true)
        let target = root.appendingPathComponent(manifest.id, isDirectory: true)
        do {
            try manager.createDirectory(at: staging, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(manifest).write(to: staging.appendingPathComponent(ModelPackManifest.fileName))
            try Data(licenceText.utf8).write(to: staging.appendingPathComponent(manifest.licenceFile))
            try manager.moveItem(at: compiled, to: staging.appendingPathComponent(Self.compiledName, isDirectory: true))
            let replacing = manager.fileExists(atPath: target.path)
            if replacing { try manager.moveItem(at: target, to: old) }
            do {
                try manager.moveItem(at: staging, to: target)
            } catch {
                if replacing { try? manager.moveItem(at: old, to: target) }
                throw error
            }
            if replacing { try? manager.removeItem(at: old) }
        } catch {
            try? manager.removeItem(at: staging)
            throw error
        }
        guard let model = read(folder: target) else { throw ModelPackError.missingFile(Self.compiledName) }
        return model
    }

    /// An installed pack folder, or nil when it is incomplete or from a newer app.
    private func read(folder: URL) -> InstalledModel? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(ModelPackManifest.fileName)),
              let manifest = try? JSONDecoder().decode(ModelPackManifest.self, from: data),
              manifest.id == folder.lastPathComponent,
              ModelPackManifest.isSafeFileName(manifest.licenceFile) else { return nil }
        let compiled = folder.appendingPathComponent(Self.compiledName, isDirectory: true)
        guard FileManager.default.fileExists(atPath: compiled.path) else { return nil }
        let licence = (try? String(contentsOf: folder.appendingPathComponent(manifest.licenceFile), encoding: .utf8)) ?? ""
        return InstalledModel(manifest: manifest, compiledURL: compiled, licenceText: licence)
    }

    /// Bytes used by the files under `folder`.
    static func size(of folder: URL) -> Int64 {
        let keys: [URLResourceKey] = [.fileSizeKey, .isRegularFileKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in files {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }
}

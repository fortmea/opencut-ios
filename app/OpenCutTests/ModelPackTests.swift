import Foundation
import Testing
@testable import OpenCut

private final class ModelPackBundleAnchor {}

/// A manifest as JSON, with fields replaced or removed (nil value removes the key).
private func manifestJSON(_ changes: [String: Any?] = [:]) throws -> Data {
    var fields: [String: Any] = [
        "format": 1, "id": "rife-4.6", "kind": "frameInterpolation", "name": "RIFE 4.6", "version": "4.6.0",
        "licence": "MIT", "licenceFile": "LICENSE.txt", "source": "https://github.com/hzwer/Practical-RIFE",
        "model": "Model.mlpackage", "sizeBytes": 12_345_678,
    ]
    for (key, value) in changes {
        if let value { fields[key] = value } else { fields.removeValue(forKey: key) }
    }
    return try JSONSerialization.data(withJSONObject: fields)
}

private func tensor(_ type: TensorDataType = .float32, _ shape: [Int], _ constraint: TensorShapeConstraint = .fixed) -> ModelFeature {
    .multiArray(dataType: type, shape: shape, constraint: constraint)
}

/// A description that honours the frame interpolation contract with flexible sizes.
private func goodIO() -> ModelIODescription {
    let flexible = TensorShapeConstraint.ranges([1...1, 3...3, 64...2048, 64...2048])
    return ModelIODescription(
        inputs: ["img0": tensor(.float32, [1, 3, 256, 256], flexible),
                 "img1": tensor(.float32, [1, 3, 256, 256], flexible),
                 "timestep": tensor(.float32, [1])],
        outputs: ["output": tensor(.float32, [1, 3, 256, 256], flexible)]
    )
}

struct ModelPackManifestTests {
    @Test func validManifestDecodes() throws {
        let manifest = try ModelPackManifest.decode(manifestJSON())
        #expect(manifest.format == 1)
        #expect(manifest.id == "rife-4.6")
        #expect(manifest.kind == .frameInterpolation)
        #expect(manifest.name == "RIFE 4.6")
        #expect(manifest.version == "4.6.0")
        #expect(manifest.licence == "MIT")
        #expect(manifest.licenceFile == "LICENSE.txt")
        #expect(manifest.model == "Model.mlpackage")
        #expect(manifest.sizeBytes == 12_345_678)
    }

    @Test func sizeIsOptionalAndRoundTrips() throws {
        let manifest = try ModelPackManifest.decode(manifestJSON(["sizeBytes": nil]))
        #expect(manifest.sizeBytes == nil)
        let again = try JSONDecoder().decode(ModelPackManifest.self, from: JSONEncoder().encode(manifest))
        #expect(again == manifest)
    }

    @Test func newerFormatIsRefused() throws {
        let data = try manifestJSON(["format": 2])
        #expect(throws: ModelPackError.unsupportedFormat(2)) { try ModelPackManifest.decode(data) }
    }

    @Test func missingOrBadFormatIsRefused() throws {
        let missing = try manifestJSON(["format": nil])
        #expect(throws: ModelPackError.missingField("format")) { try ModelPackManifest.decode(missing) }
        let zero = try manifestJSON(["format": 0])
        #expect(throws: ModelPackError.missingField("format")) { try ModelPackManifest.decode(zero) }
    }

    @Test func unknownKindIsRefused() throws {
        let data = try manifestJSON(["kind": "superResolution"])
        #expect(throws: ModelPackError.unknownKind("superResolution")) { try ModelPackManifest.decode(data) }
    }

    @Test func requiredFieldsAreChecked() throws {
        for field in ["id", "kind", "name", "version", "licence", "licenceFile", "source", "model"] {
            let missing = try manifestJSON([field: nil])
            #expect(throws: ModelPackError.missingField(field)) { try ModelPackManifest.decode(missing) }
            let blank = try manifestJSON([field: "  "])
            #expect(throws: ModelPackError.missingField(field)) { try ModelPackManifest.decode(blank) }
        }
    }

    @Test func notJSONIsNotAPack() {
        #expect(throws: ModelPackError.notAPack) { try ModelPackManifest.decode(Data("hello".utf8)) }
        #expect(throws: ModelPackError.notAPack) { try ModelPackManifest.decode(Data("[1, 2]".utf8)) }
    }

    @Test func fileNamesCannotLeaveThePack() throws {
        for name in ["../LICENSE.txt", "sub/LICENSE.txt", "..", ".", ".hidden", "a\\b", "/etc/passwd"] {
            let data = try manifestJSON(["licenceFile": name])
            #expect(throws: ModelPackError.unsafeName(name)) { try ModelPackManifest.decode(data) }
        }
        let model = try manifestJSON(["model": "../Model.mlpackage"])
        #expect(throws: ModelPackError.unsafeName("../Model.mlpackage")) { try ModelPackManifest.decode(model) }
    }

    @Test func idNamesAFolder() throws {
        for id in ["../x", "a/b", "with space", ".hidden", String(repeating: "a", count: 65)] {
            let data = try manifestJSON(["id": id])
            #expect(throws: ModelPackError.unsafeName(id)) { try ModelPackManifest.decode(data) }
        }
        #expect(ModelPackManifest.isSafeID("rife-4.6_b"))
        #expect(!ModelPackManifest.isSafeID("rife é"))
    }

    @Test func modelMustBeCoreML() throws {
        let data = try manifestJSON(["model": "model.onnx"])
        #expect(throws: ModelPackError.unsupportedModel("model.onnx")) { try ModelPackManifest.decode(data) }
        let old = try ModelPackManifest.decode(manifestJSON(["model": "Model.mlmodel"]))
        #expect(old.model == "Model.mlmodel")
    }

    @Test func licenceAndModelMustBePresent() throws {
        let manifest = try ModelPackManifest.decode(manifestJSON())
        #expect(throws: ModelPackError.missingFile("LICENSE.txt")) {
            try manifest.checkContents { $0 == "Model.mlpackage" }
        }
        #expect(throws: ModelPackError.missingFile("Model.mlpackage")) {
            try manifest.checkContents { $0 == "LICENSE.txt" }
        }
        try manifest.checkContents { _ in true }
    }

    @Test func everyErrorHasAMessage() {
        let errors: [ModelPackError] = [.notAPack, .unsupportedFormat(2), .unknownKind("x"), .missingField("id"), .unsafeName("../a"),
                                        .unsupportedModel("a.onnx"), .missingFile("LICENSE.txt"), .wrongModel("x"), .compileFailed("x")]
        for error in errors {
            let text = error.errorDescription ?? ""
            #expect(!text.isEmpty)
        }
        #expect(!ModelKind.frameInterpolation.title.isEmpty)
    }
}

struct ModelContractTests {
    @Test func flexibleModelPasses() throws {
        try ModelContract.validate(goodIO(), for: .frameInterpolation)
    }

    @Test func fixedAndHalfPrecisionPass() throws {
        let io = ModelIODescription(
            inputs: ["img0": tensor(.float16, [1, 3, 256, 448]), "img1": tensor(.float16, [1, 3, 256, 448]),
                     "timestep": tensor(.float16, [1])],
            outputs: ["output": tensor(.float16, [1, 3, 256, 448])]
        )
        try ModelContract.validate(io, for: .frameInterpolation)
    }

    @Test func enumeratedShapesNeedOneGoodSize() throws {
        var io = goodIO()
        let enumerated = TensorShapeConstraint.enumerated([[1, 3, 100, 100], [1, 3, 128, 192]])
        io.inputs["img0"] = tensor(.float32, [1, 3, 100, 100], enumerated)
        try ModelContract.validate(io, for: .frameInterpolation)
        io.inputs["img0"] = tensor(.float32, [1, 3, 100, 100], .enumerated([[1, 3, 100, 100]]))
        #expect(throws: ModelPackError.self) { try ModelContract.validate(io, for: .frameInterpolation) }
    }

    @Test func sizesMustBeMultiplesOf64() {
        var io = goodIO()
        io.inputs["img1"] = tensor(.float32, [1, 3, 100, 128])
        #expect(throws: ModelPackError.self) { try ModelContract.validate(io, for: .frameInterpolation) }
        io = goodIO()
        io.outputs["output"] = tensor(.float32, [1, 3, 10, 10], .ranges([1...1, 3...3, 10...60, 10...60]))
        #expect(throws: ModelPackError.self) { try ModelContract.validate(io, for: .frameInterpolation) }
    }

    @Test func missingFeaturesAreRefused() {
        for name in ["img0", "img1", "timestep"] {
            var io = goodIO()
            io.inputs.removeValue(forKey: name)
            #expect(throws: ModelPackError.self) { try ModelContract.validate(io, for: .frameInterpolation) }
        }
        var io = goodIO()
        io.outputs = ["result": tensor(.float32, [1, 3, 64, 64])]
        #expect(throws: ModelPackError.self) { try ModelContract.validate(io, for: .frameInterpolation) }
    }

    @Test func wrongTypesAndShapesAreRefused() {
        var io = goodIO()
        io.inputs["img0"] = tensor(.int32, [1, 3, 64, 64])
        #expect(throws: ModelPackError.self) { try ModelContract.validate(io, for: .frameInterpolation) }
        io = goodIO()
        io.inputs["img0"] = .other
        #expect(throws: ModelPackError.self) { try ModelContract.validate(io, for: .frameInterpolation) }
        io = goodIO()
        io.inputs["img0"] = tensor(.float32, [1, 4, 64, 64])
        #expect(throws: ModelPackError.self) { try ModelContract.validate(io, for: .frameInterpolation) }
        io = goodIO()
        io.inputs["img0"] = tensor(.float32, [3, 64, 64])
        #expect(throws: ModelPackError.self) { try ModelContract.validate(io, for: .frameInterpolation) }
        io = goodIO()
        io.inputs["timestep"] = tensor(.float32, [2])
        #expect(throws: ModelPackError.self) { try ModelContract.validate(io, for: .frameInterpolation) }
        io = goodIO()
        io.inputs["timestep"] = tensor(.int32, [1])
        #expect(throws: ModelPackError.self) { try ModelContract.validate(io, for: .frameInterpolation) }
        io = goodIO()
        io.outputs["output"] = tensor(.double, [1, 3, 64, 64])
        #expect(throws: ModelPackError.self) { try ModelContract.validate(io, for: .frameInterpolation) }
    }

    @Test func extraInputsAreRefused() {
        var io = goodIO()
        io.inputs["scale"] = tensor(.float32, [1])
        do {
            try ModelContract.validate(io, for: .frameInterpolation)
            Issue.record("an extra input was accepted")
        } catch let ModelPackError.wrongModel(detail) {
            #expect(detail.contains("scale"))
        } catch {
            Issue.record("unexpected error \(error)")
        }
    }

    @Test func rangeMultiples() {
        #expect(ModelContract.containsMultiple(64...2048))
        #expect(ModelContract.containsMultiple(100...128))
        #expect(!ModelContract.containsMultiple(1...63))
        #expect(!ModelContract.containsMultiple(65...127))
        #expect(ModelContract.containsMultiple(0...Int.max))
    }
}

/// Install, list, replace and remove with the tiny fixture pack (a real ML Program: img0 * (1 - t) + img1 * t).
struct ModelPackStoreTests {
    private func fixture() throws -> URL {
        let bundle = Bundle(for: ModelPackBundleAnchor.self)
        let candidates: [URL?] = [
            bundle.url(forResource: "TinyBlend", withExtension: "opencutmodel", subdirectory: "ModelPacks"),
            bundle.url(forResource: "TinyBlend", withExtension: "opencutmodel", subdirectory: "Fixtures/ModelPacks"),
            bundle.url(forResource: "TinyBlend", withExtension: "opencutmodel"),
            // The simulator can read the source tree.
            URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("Fixtures/ModelPacks/TinyBlend.opencutmodel", isDirectory: true),
        ]
        let found = candidates.compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
        return try #require(found)
    }

    private func tempFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("packs-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A copy of the fixture with its manifest edited.
    private func editedCopy(in base: URL, _ edit: (inout [String: Any]) -> Void) throws -> URL {
        let copy = base.appendingPathComponent("Edited.opencutmodel", isDirectory: true)
        try FileManager.default.copyItem(at: fixture(), to: copy)
        let manifestURL = copy.appendingPathComponent("manifest.json")
        var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any])
        edit(&json)
        try JSONSerialization.data(withJSONObject: json).write(to: manifestURL)
        return copy
    }

    @Test func fixtureManifestIsValid() throws {
        let data = try Data(contentsOf: fixture().appendingPathComponent("manifest.json"))
        let manifest = try ModelPackManifest.decode(data)
        #expect(manifest.kind == .frameInterpolation)
    }

    @Test func installListAndRemove() async throws {
        let base = try tempFolder()
        defer { try? FileManager.default.removeItem(at: base) }
        let store = ModelPackStore(root: base.appendingPathComponent("ModelPacks", isDirectory: true))
        #expect(store.installed().isEmpty)
        #expect(store.installed(kind: .frameInterpolation) == nil)

        let model = try await store.install(packFolder: fixture())
        #expect(model.manifest.kind == .frameInterpolation)
        #expect(model.compiledURL.lastPathComponent == "Model.mlmodelc")
        #expect(FileManager.default.fileExists(atPath: model.compiledURL.path))
        #expect(!model.licenceText.isEmpty)
        #expect(model.folder.lastPathComponent == model.manifest.id)
        #expect(store.installed() == [model])
        #expect(store.installed(kind: .frameInterpolation) == model)
        #expect(ModelPackStore.size(of: model.folder) > 0)

        // The stored compiled model still honours the contract.
        let io = try ModelPackStore.describe(compiledAt: model.compiledURL)
        try ModelContract.validate(io, for: .frameInterpolation)

        try store.remove(id: model.manifest.id)
        #expect(store.installed().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: model.folder.path))
        // Removing again is harmless.
        try store.remove(id: model.manifest.id)
    }

    @Test func installingTheSameIDReplaces() async throws {
        let base = try tempFolder()
        defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appendingPathComponent("ModelPacks", isDirectory: true)
        let store = ModelPackStore(root: root)
        let first = try await store.install(packFolder: fixture())
        let newer = try editedCopy(in: base) { json in json["version"] = "9.9.9" }
        let second = try await store.install(packFolder: newer)
        #expect(second.manifest.id == first.manifest.id)
        let installed = store.installed()
        #expect(installed.count == 1)
        #expect(installed.first?.manifest.version == "9.9.9")
        // No staging or old folders are left behind.
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path)
        #expect(names == [first.manifest.id])
    }

    @Test func twoIDsAreListedByName() async throws {
        let base = try tempFolder()
        defer { try? FileManager.default.removeItem(at: base) }
        let store = ModelPackStore(root: base.appendingPathComponent("ModelPacks", isDirectory: true))
        _ = try await store.install(packFolder: fixture())
        let other = try editedCopy(in: base) { json in
            json["id"] = "aaa-other"
            json["name"] = "AAA"
        }
        _ = try await store.install(packFolder: other)
        let names = store.installed().map { $0.manifest.name }
        #expect(names.count == 2)
        #expect(names.contains("AAA"))
        let sorted = names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        #expect(names == sorted)
    }

    @Test func badPacksChangeNothing() async throws {
        let base = try tempFolder()
        defer { try? FileManager.default.removeItem(at: base) }
        let store = ModelPackStore(root: base.appendingPathComponent("ModelPacks", isDirectory: true))

        let newer = try editedCopy(in: base) { json in json["format"] = 2 }
        await #expect(throws: ModelPackError.unsupportedFormat(2)) { try await store.install(packFolder: newer) }
        try FileManager.default.removeItem(at: newer)

        let noLicence = try editedCopy(in: base) { json in json["licenceFile"] = "MISSING.txt" }
        await #expect(throws: ModelPackError.missingFile("MISSING.txt")) { try await store.install(packFolder: noLicence) }

        let empty = base.appendingPathComponent("Empty.opencutmodel", isDirectory: true)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        await #expect(throws: ModelPackError.notAPack) { try await store.install(packFolder: empty) }

        #expect(store.installed().isEmpty)
    }

    @Test func aModelThatIsNotCoreMLFailsToCompile() async throws {
        let base = try tempFolder()
        defer { try? FileManager.default.removeItem(at: base) }
        let store = ModelPackStore(root: base.appendingPathComponent("ModelPacks", isDirectory: true))
        let pack = base.appendingPathComponent("Broken.opencutmodel", isDirectory: true)
        try FileManager.default.createDirectory(at: pack, withIntermediateDirectories: true)
        try manifestJSON(["model": "Model.mlmodel", "id": "broken"]).write(to: pack.appendingPathComponent("manifest.json"))
        try Data("MIT".utf8).write(to: pack.appendingPathComponent("LICENSE.txt"))
        try Data("not a model".utf8).write(to: pack.appendingPathComponent("Model.mlmodel"))
        await #expect(throws: ModelPackError.self) { try await store.install(packFolder: pack) }
        #expect(store.installed().isEmpty)
    }
}

import Foundation
import Testing
@testable import OpenCut

private final class ZipBundleAnchor {}

/// A stored (uncompressed) ZIP built in memory, for archives the tests need to shape by hand.
private func storedZip(_ files: [(name: String, contents: Data)]) -> Data {
    func u16(_ value: Int) -> [UInt8] { [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF)] }
    func u32(_ value: Int) -> [UInt8] { u16(value & 0xFFFF) + u16((value >> 16) & 0xFFFF) }
    var body: [UInt8] = []
    var directory: [UInt8] = []
    for file in files {
        let name = Array(file.name.utf8)
        let offset = body.count
        let size = file.contents.count
        body += u32(0x0403_4B50) + u16(20) + u16(0) + u16(0) + u16(0) + u16(0) + u32(0) + u32(size) + u32(size)
            + u16(name.count) + u16(0) + name + Array(file.contents)
        directory += u32(0x0201_4B50) + u16(20) + u16(20) + u16(0) + u16(0) + u16(0) + u16(0) + u32(0) + u32(size) + u32(size)
            + u16(name.count) + u16(0) + u16(0) + u16(0) + u16(0) + u32(0) + u32(offset) + name
    }
    let end = u32(0x0605_4B50) + u16(0) + u16(0) + u16(files.count) + u16(files.count) + u32(directory.count)
        + u32(body.count) + u16(0)
    return Data(body + directory + end)
}

private func tempFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("zip-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

struct ZipExtractorTests {
    @Test func storedEntriesAreExtracted() throws {
        let base = try tempFolder()
        defer { try? FileManager.default.removeItem(at: base) }
        let zip = storedZip([("Pack/", Data()), ("Pack/a.txt", Data("hello".utf8)), ("Pack/sub/b.bin", Data([0, 1, 2, 255]))])
        let written = try ZipExtractor.extract(zip, to: base)
        #expect(written == ["Pack/a.txt", "Pack/sub/b.bin"])
        #expect(try Data(contentsOf: base.appendingPathComponent("Pack/a.txt")) == Data("hello".utf8))
        #expect(try Data(contentsOf: base.appendingPathComponent("Pack/sub/b.bin")) == Data([0, 1, 2, 255]))
    }

    @Test func macOSMetadataIsSkipped() throws {
        let base = try tempFolder()
        defer { try? FileManager.default.removeItem(at: base) }
        let zip = storedZip([("__MACOSX/Pack/._a.txt", Data("x".utf8)), ("Pack/.DS_Store", Data("x".utf8)), ("Pack/a.txt", Data("a".utf8))])
        #expect(try ZipExtractor.extract(zip, to: base) == ["Pack/a.txt"])
        #expect(!FileManager.default.fileExists(atPath: base.appendingPathComponent("__MACOSX").path))
    }

    @Test func namesThatLeaveTheFolderAreRefused() throws {
        let base = try tempFolder()
        defer { try? FileManager.default.removeItem(at: base) }
        let target = base.appendingPathComponent("out", isDirectory: true)
        for name in ["../evil.txt", "Pack/../../evil.txt", "/etc/evil.txt"] {
            #expect(throws: ZipExtractor.Failure.unsafeName(name)) {
                try ZipExtractor.extract(storedZip([("ok.txt", Data("a".utf8)), (name, Data("x".utf8))]), to: target)
            }
        }
        #expect(!FileManager.default.fileExists(atPath: base.appendingPathComponent("evil.txt").path))
        // Nothing is written when any name is unsafe: the directory is checked first.
        #expect(!FileManager.default.fileExists(atPath: target.appendingPathComponent("ok.txt").path))
    }

    @Test func safePaths() {
        #expect(ZipExtractor.safePath("a/b.txt") == "a/b.txt")
        #expect(ZipExtractor.safePath("./a//b/") == "a/b")
        #expect(ZipExtractor.safePath("a/../b") == nil)
        #expect(ZipExtractor.safePath("/a") == nil)
        #expect(ZipExtractor.safePath("C:/a") == nil)
        #expect(ZipExtractor.safePath("") == nil)
    }

    @Test func somethingElseIsNotAZip() throws {
        let base = try tempFolder()
        defer { try? FileManager.default.removeItem(at: base) }
        #expect(throws: ZipExtractor.Failure.notAZip) { try ZipExtractor.extract(Data("not a zip at all, sorry".utf8), to: base) }
        #expect(throws: ZipExtractor.Failure.notAZip) { try ZipExtractor.extract(Data(), to: base) }
        // A truncated archive: the end record survives but the directory points past the data.
        var zip = storedZip([("a.txt", Data("abc".utf8))])
        zip.removeSubrange(0 ..< 10)
        #expect(throws: (any Error).self) { try ZipExtractor.extract(zip, to: base) }
    }
}

/// Importing a model pack as the `.zip` from the Releases page (deflated, made by `zip -r -X` like the workflow).
struct ModelPackZipImportTests {
    private func fixtureZip() throws -> URL {
        let bundle = Bundle(for: ZipBundleAnchor.self)
        let candidates: [URL?] = [
            bundle.url(forResource: "TinyBlend.opencutmodel", withExtension: "zip", subdirectory: "ModelPacks"),
            bundle.url(forResource: "TinyBlend.opencutmodel", withExtension: "zip", subdirectory: "Fixtures/ModelPacks"),
            bundle.url(forResource: "TinyBlend.opencutmodel", withExtension: "zip"),
            URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("Fixtures/ModelPacks/TinyBlend.opencutmodel.zip"),
        ]
        let found = candidates.compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
        return try #require(found)
    }

    @Test func deflatedArchiveExtracts() throws {
        let base = try tempFolder()
        defer { try? FileManager.default.removeItem(at: base) }
        let written = try ZipExtractor.extract(fixtureZip(), to: base)
        #expect(written.contains("TinyBlend.opencutmodel/manifest.json"))
        let pack = try ModelPackStore.packFolder(in: base)
        #expect(pack.lastPathComponent == "TinyBlend.opencutmodel")
        let manifest = try ModelPackManifest.decode(Data(contentsOf: pack.appendingPathComponent("manifest.json")))
        #expect(manifest.kind == .frameInterpolation)
    }

    @Test func installFromTheZip() async throws {
        let base = try tempFolder()
        defer { try? FileManager.default.removeItem(at: base) }
        let store = ModelPackStore(root: base.appendingPathComponent("ModelPacks", isDirectory: true))
        let model = try await store.install(importing: fixtureZip())
        #expect(model.manifest.kind == .frameInterpolation)
        #expect(store.installed() == [model])
        let io = try ModelPackStore.describe(compiledAt: model.compiledURL)
        try ModelContract.validate(io, for: .frameInterpolation)
    }

    @Test func aZipWithoutAPackIsRefused() async throws {
        let base = try tempFolder()
        defer { try? FileManager.default.removeItem(at: base) }
        let zipURL = base.appendingPathComponent("photos.zip")
        try storedZip([("a.txt", Data("a".utf8))]).write(to: zipURL)
        let store = ModelPackStore(root: base.appendingPathComponent("ModelPacks", isDirectory: true))
        await #expect(throws: ModelPackError.notAPack) { try await store.install(importing: zipURL) }
        #expect(store.installed().isEmpty)
    }

    @Test func packAtTheTopOfTheArchiveIsFound() throws {
        let base = try tempFolder()
        defer { try? FileManager.default.removeItem(at: base) }
        try Data("{}".utf8).write(to: base.appendingPathComponent("manifest.json"))
        #expect(try ModelPackStore.packFolder(in: base) == base)
    }
}

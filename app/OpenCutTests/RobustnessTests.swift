import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import OpenCut

// Robustness work of cycle 2026-12-05: caches, proxy queue, unreadable projects, lenient decoding,
// caption recognition, voice-over interruptions, picker failures, package export and export space.

// MARK: - Helpers

@MainActor
private func makeStore() -> (store: ProjectStore, base: URL) {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("robust-\(UUID().uuidString)")
    let store = ProjectStore(documents: base)
    store.temporaryRoot = base.appendingPathComponent("tmp", isDirectory: true)
    try? FileManager.default.createDirectory(at: store.temporaryRoot, withIntermediateDirectories: true)
    return (store, base)
}

private func photoRef(_ name: String, width: Double = 64, height: Double = 48) -> MediaRef {
    MediaRef(fileName: name, kind: .photo, width: width, height: height, duration: 0, hasAudio: false)
}

private func writeJPEG(to url: URL, width: Int = 64, height: Int = 48) throws {
    let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let image = try #require(context.makeImage())
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
}

private func pixelImage(_ side: Int) throws -> SendableImage {
    let context = try #require(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    return SendableImage(image: try #require(context.makeImage()))
}

/// Writes a short AAC file at `url` (a stand-in for a voice-over take).
private func writeSound(to url: URL, seconds: Double = 0.5) throws {
    let file = try AVAudioFile(forWriting: url, settings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
    ])
    let frames = AVAudioFrameCount(seconds * 44_100)
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames))
    buffer.frameLength = frames
    if let samples = buffer.floatChannelData?[0] {
        for index in 0 ..< Int(frames) { samples[index] = 0.3 * sin(Float(index) * 0.05) }
    }
    try file.write(from: buffer)
}

/// Waits (up to `seconds`) until `condition` holds.
@MainActor
private func eventually(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(25))
    }
    return condition()
}

/// Counts what a fake worker was asked to do, safely across tasks.
private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String] = []

    func add(_ value: String) {
        lock.lock()
        values.append(value)
        lock.unlock()
    }

    var all: [String] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}

// MARK: - Caches

@Suite("Caches")
@MainActor
struct CacheTests {
    @Test func leastRecentlyUsedEntriesGoFirst() {
        var cache = LRUCache<String, Int>(maxCost: 10)
        cache.insert(1, cost: 4, for: "a")
        cache.insert(2, cost: 4, for: "b")
        #expect(cache.value(for: "a") == 1) // "b" is now the oldest
        cache.insert(3, cost: 4, for: "c")
        #expect(!cache.contains("b"))
        #expect(cache.contains("a") && cache.contains("c"))
        #expect(cache.totalCost == 8)
    }

    @Test func theNewestEntryStaysEvenWhenItAloneIsOverTheCap() {
        var cache = LRUCache<String, Int>(maxCost: 5)
        cache.insert(1, cost: 3, for: "a")
        cache.insert(2, cost: 50, for: "big")
        #expect(cache.contains("big"))
        #expect(!cache.contains("a"))
        cache.removeAll()
        #expect(cache.count == 0 && cache.totalCost == 0)
    }

    @Test func replacingAKeyUpdatesTheCost() {
        var cache = LRUCache<String, Int>(maxCost: 10)
        cache.insert(1, cost: 6, for: "a")
        cache.insert(2, cost: 2, for: "a")
        #expect(cache.totalCost == 2 && cache.count == 1)
    }

    @Test func thumbnailCacheIsCappedByPixels() throws {
        // Each image is 10x10 = 100 pixels; the budget holds three sets.
        let cache = TimelineMediaCache(pixelBudget: 300)
        let image = try pixelImage(10)
        for key in ["a", "b", "c"] { #expect(cache.storeFrames([image], for: key, cancelled: false)) }
        #expect(cache.frames["a"] != nil) // touch: "b" becomes the oldest
        #expect(cache.storeFrames([image], for: "d", cancelled: false))
        #expect(cache.frames["b"] == nil)
        #expect(cache.frames["a"] != nil && cache.frames["c"] != nil && cache.frames["d"] != nil)
        #expect(cache.storedPixels <= 300)
    }

    @Test func clearingEmptiesBothCaches() throws {
        let cache = TimelineMediaCache()
        #expect(cache.storeFrames([try pixelImage(4)], for: "a", cancelled: false))
        #expect(cache.storeWaveform([0.5], for: "w", cancelled: false))
        cache.removeAll()
        #expect(cache.frames["a"] == nil && cache.waveforms["w"] == nil)
        #expect(cache.frameCount == 0)
    }

    @Test func aFailedWaveformReadIsNotRemembered() {
        let cache = TimelineMediaCache()
        #expect(!cache.storeWaveform([], for: "w", cancelled: false))
        #expect(cache.waveforms["w"] == nil)
        #expect(cache.storeWaveform([0.2, 0.4], for: "w", cancelled: false))
        #expect(cache.waveforms["w"]?.count == 2)
    }

    @Test func closingTheEditorClearsTheSharedCache() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        let model = EditorModel(project: try store.create(), store: store, permissions: FakePermissions())
        TimelineMediaCache.shared.storeWaveform([0.1], for: "closing-test", cancelled: false)
        model.close()
        #expect(TimelineMediaCache.shared.waveforms["closing-test"] == nil)
    }

    @Test func blankVideoIsWrittenAgainWhenTheFileIsPurged() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("blank-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = try await BlankVideo.url(in: folder)
        #expect(FileManager.default.fileExists(atPath: first.path))
        try FileManager.default.removeItem(at: first)
        let second = try await BlankVideo.url(in: folder)
        #expect(FileManager.default.fileExists(atPath: second.path))
    }
}

// MARK: - Proxies

@Suite("Proxy queue")
@MainActor
struct ProxyQueueTests {
    private let folder = URL(fileURLWithPath: "/tmp/media-fake")

    @Test func eachFileIsMadeOnceEvenWhenQueuedTwice() async {
        let seen = Counter()
        var idle: [Int] = []
        let queue = ProxyQueue(folder: folder, generator: { url in
            seen.add(url.lastPathComponent)
            try await Task.sleep(for: .milliseconds(30))
        }, onIdle: { idle.append($0) })
        queue.enqueue(["a.mov", "b.mov"])
        queue.enqueue(["b.mov", "c.mov"])
        #expect(queue.inFlightNames == ["a.mov", "b.mov", "c.mov"])
        await queue.waitUntilIdle()
        #expect(seen.all == ["a.mov", "b.mov", "c.mov"])
        #expect(idle == [0])
        #expect(!queue.isRunning)
    }

    @Test func aFileQueuedWhileTheQueueRunsJoinsThisRun() async {
        let seen = Counter()
        var idle = 0
        let queue = ProxyQueue(folder: folder, generator: { url in
            seen.add(url.lastPathComponent)
            try await Task.sleep(for: .milliseconds(40))
        }, onIdle: { _ in idle += 1 })
        queue.enqueue(["a.mov"])
        try? await Task.sleep(for: .milliseconds(10))
        queue.enqueue(["b.mov"])
        await queue.waitUntilIdle()
        #expect(seen.all == ["a.mov", "b.mov"])
        #expect(idle == 1)
    }

    @Test func failuresAreCountedAndReportedOnce() async {
        struct Boom: Error {}
        var reported: [Int] = []
        let queue = ProxyQueue(folder: folder, generator: { url in
            if url.lastPathComponent != "ok.mov" { throw Boom() }
        }, onIdle: { reported.append($0) })
        queue.enqueue(["bad1.mov", "ok.mov", "bad2.mov"])
        await queue.waitUntilIdle()
        #expect(reported == [2])
        // A failed file can be tried again later.
        queue.enqueue(["bad1.mov"])
        await queue.waitUntilIdle()
        #expect(reported == [2, 1])
    }

    @Test func cancelStopsTheRunningExportAndForgetsTheQueue() async {
        let started = Counter()
        let cancelled = Counter()
        var idle = 0
        let queue = ProxyQueue(folder: folder, generator: { url in
            started.add(url.lastPathComponent)
            do { try await Task.sleep(for: .seconds(30)) } catch {
                cancelled.add(url.lastPathComponent)
                throw error
            }
        }, onIdle: { _ in idle += 1 })
        queue.enqueue(["a.mov", "b.mov"])
        #expect(await eventually { started.all == ["a.mov"] })
        queue.cancel()
        #expect(await eventually { cancelled.all == ["a.mov"] })
        #expect(queue.inFlightNames.isEmpty && !queue.isRunning)
        #expect(started.all == ["a.mov"], "the second file never starts")
        #expect(idle == 0)
    }

    @Test func closingTheEditorCancelsTheProxies() async throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        var project = try store.create()
        let big = MediaRef(fileName: "big.mov", kind: .video, width: 3840, height: 2160, duration: 5, hasAudio: false)
        project.clips = [Clip(media: big, sourceDuration: 5)]
        try store.save(project)
        let cancelled = Counter()
        let started = Counter()
        let model = EditorModel(project: project, store: store, permissions: FakePermissions(), proxyGenerator: { url in
            started.add(url.lastPathComponent)
            do { try await Task.sleep(for: .seconds(30)) } catch {
                cancelled.add(url.lastPathComponent)
                throw error
            }
        })
        #expect(model.proxiesInFlight == ["big.mov"])
        #expect(await eventually { started.all == ["big.mov"] })
        model.close()
        #expect(await eventually { cancelled.all == ["big.mov"] })
        #expect(model.proxiesInFlight.isEmpty)
    }

    @Test func aProxyFailureShowsAToast() async throws {
        struct Boom: Error {}
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        var project = try store.create()
        project.clips = [Clip(media: MediaRef(fileName: "big.mov", kind: .video, width: 3840, height: 2160, duration: 5, hasAudio: false),
                              sourceDuration: 5)]
        let model = EditorModel(project: project, store: store, permissions: FakePermissions(), proxyGenerator: { _ in throw Boom() })
        await model.waitForProxies()
        #expect(model.toast?.contains("1") == true)
        model.close()
    }

    @Test func aFailedProxyLeavesNothingInTheProxiesFolder() async throws {
        let media = FileManager.default.temporaryDirectory.appendingPathComponent("proxy-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: media) }
        let broken = media.appendingPathComponent("broken.mov")
        try Data("not a movie".utf8).write(to: broken)
        await #expect(throws: (any Error).self) { try await MediaProxy.generate(for: broken) }
        let left = (try? FileManager.default.contentsOfDirectory(atPath: MediaProxy.folder(in: broken).path)) ?? []
        #expect(left.isEmpty)
    }
}

// MARK: - Lenient decoding and migration

@Suite("Lenient decoding")
@MainActor
struct LenientDecodingTests {
    private func richProject() -> Project {
        var media = MediaRef(fileName: "a.mov", kind: .video, width: 1920, height: 1080, duration: 8, hasAudio: true)
        media.orientation = 6
        media.displayName = "Praia"
        var clip = Clip(media: media, sourceStart: 1, sourceDuration: 4)
        clip.speed = 2
        clip.speedCurve = .hero
        clip.volume = 0.5
        clip.muted = true
        clip.fadeIn = 0.2
        clip.fadeOut = 0.3
        clip.crop = Crop(x: 0.1, y: 0.1, width: 0.5, height: 0.5)
        clip.rotationSteps = 1
        clip.flipH = true
        clip.flipV = true
        clip.transform = Transform(x: 0.1, y: -0.1, scale: 1.2, rotation: 10)
        clip.opacity = 0.8
        clip.blend = .multiply
        clip.filter = FilterSetting(id: "mono", intensity: 0.4)
        clip.adjust = Adjustments(brightness: 0.1, contrast: 0.2, saturation: 0.3, exposure: 0.4, warmth: 0.5, tint: 0.6,
                                  vibrance: 0.7, highlights: 0.8, shadows: 0.9, sharpen: 0.1, vignette: 0.2, fade: 0.3)
        clip.effects = [EffectSetting(id: "blur", amount: 0.9)]
        clip.chromaKey = ChromaKey(color: .blue, tolerance: 0.3, softness: 0.2)
        clip.mask = ClipMask(kind: .linear, x: 0.1, y: 0.2, size: 0.3, feather: 0.4, rotation: 5, invert: true)
        clip.stabilization = ClipStabilization(start: 0, rate: 10, zoom: 1.1, corrections: [Correction(x: 0.1, y: -0.2)])
        clip.removeBackground = true
        clip.animationIn = ItemAnimation(kind: .zoomIn, duration: 0.7)
        clip.animationOut = ItemAnimation(kind: .fade, duration: 0.9)
        clip.keyframes = [Keyframe(time: 1, transform: Transform(x: 0.2), opacity: 0.5)]
        clip.transitionOut = ClipTransition(kind: .glitch, duration: 0.8)

        var project = Project(name: "Rico")
        // File dates keep whole seconds only.
        project.created = Date(timeIntervalSince1970: 1_700_000_000)
        project.modified = Date(timeIntervalSince1970: 1_700_000_100)
        project.canvas = CanvasSettings(aspect: .r9x16, background: .color(.pink))
        project.clips = [clip]
        var text = TextItem(text: "Oi", style: TextStyle(fontName: "Courier", size: 0.1, color: .red, strokeColor: .black, strokeWidth: 0.3,
                                                        backgroundColor: .yellow, shadow: true, glowColor: .cyan, alignment: .right,
                                                        letterSpacing: 0.1),
                            isSticker: true, isCaption: true, duration: 2)
        text.transform = Transform(x: 0.3)
        text.opacity = 0.7
        text.animationIn = ItemAnimation(kind: .typewriter, duration: 1)
        text.animationOut = ItemAnimation(kind: .bounce, duration: 0.4)
        text.keyframes = [Keyframe(time: 0.5, transform: Transform(y: 0.1), opacity: 0.3)]
        var overlay = OverlayItem(start: 1, content: .text(text))
        overlay.layer = 2
        var clipOverlay = OverlayItem(start: 2, content: .clip(clip))
        clipOverlay.layer = 1
        project.overlays = [overlay, clipOverlay]
        var audio = AudioItem(media: MediaRef(fileName: "m.m4a", kind: .audio, width: 0, height: 0, duration: 9, hasAudio: true),
                              role: .voiceover, start: 3, sourceStart: 1, sourceDuration: 4)
        audio.speed = 1.5
        audio.volume = 0.6
        audio.fadeIn = 0.1
        audio.fadeOut = 0.2
        audio.beats = [1, 2, 3]
        project.audio = [audio]
        project.export = ExportSettings(resolution: .p2160, frameRate: 60, codec: .hevc)
        project.markers = [1.5, 3]
        return project
    }

    @Test func aFullProjectRoundTrips() throws {
        let project = richProject()
        let data = try ProjectStore.encode(project)
        let decoded = try ProjectStore.decode(data)
        #expect(decoded == project)
    }

    /// Every stored property of every struct must be read by its `init(from:)`. A new property that is
    /// not added to `LenientDecoding.swift` would silently be dropped from saved files.
    @Test func everyStoredPropertyIsDecoded() throws {
        let project = richProject()
        let data = try ProjectStore.encode(project)
        let log = DecodedKeyLog()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        decoder.userInfo[.decodedKeyLog] = log

        func labels(_ value: Any) -> [String] {
            let name = String(describing: type(of: value))
            return Mirror(reflecting: value).children.compactMap { $0.label }.map { "\(name).\($0)" }
        }
        _ = try decoder.decode(Project.self, from: data)
        let clip = project.clips[0]
        let text = try #require(project.overlays[0].text)
        let samples: [Any] = [
            project, clip, clip.media, clip.crop, clip.transform, clip.adjust, clip.filter!, clip.effects[0], clip.chromaKey!, clip.mask!,
            clip.stabilization!, clip.stabilization!.corrections[0], clip.animationIn, clip.keyframes[0], clip.transitionOut!,
            text, text.style, text.style.color, project.overlays[0], project.audio[0], project.canvas, project.export,
        ]
        for sample in samples {
            for label in labels(sample) {
                #expect(log.keys.contains(label), "\(label) is not read by its init(from:); add it to LenientDecoding.swift")
            }
        }
    }

    @Test func missingKeysKeepTheirDefaults() throws {
        let json = """
        {"name": "Velho", "clips": [{"media": {"fileName": "a.mov", "kind": "video"}, "sourceDuration": 2}],
         "overlays": [{"content": {"text": {"_0": {"text": "Oi"}}}}], "audio": []}
        """
        let project = try ProjectStore.decode(Data(json.utf8))
        #expect(project.name == "Velho")
        #expect(project.version == Project.currentVersion)
        let clip = try #require(project.clips.first)
        #expect(clip.speed == 1 && clip.volume == 1 && clip.opacity == 1)
        #expect(clip.crop.isFull && clip.adjust.isNeutral)
        #expect(clip.media.orientation == 1 && clip.media.displayName == "")
        let overlay = try #require(project.overlays.first)
        #expect(overlay.text?.text == "Oi")
        #expect(overlay.text?.duration == 3)
        #expect(overlay.layer == nil)
        #expect(project.export == ExportSettings())
        #expect(project.canvas == CanvasSettings())
    }

    @Test func aMissingRequiredKeyStillFails() {
        let json = #"{"name": "x", "clips": [{"sourceDuration": 2}]}"#
        #expect(throws: (any Error).self) { try ProjectStore.decode(Data(json.utf8)) }
        #expect(throws: (any Error).self) { try ProjectStore.decode(Data("{}".utf8)) }
    }

    @Test func migrationStepsRunInOrderFromTheFileVersion() {
        var project = Project(name: "X")
        project.version = 1
        let steps: [Int: ProjectMigration.Step] = [
            1: { $0.name += "a" },
            2: { $0.name += "b" },
            3: { $0.name += "c" },
        ]
        #expect(ProjectMigration.migrate(&project, steps: steps, to: 3))
        #expect(project.name == "Xab" && project.version == 3)
        #expect(!ProjectMigration.migrate(&project, steps: steps, to: 3))
        #expect(project.name == "Xab")
    }

    @Test func aMissingStepStillAdvancesTheVersion() {
        var project = Project(name: "X")
        project.version = 1
        ProjectMigration.migrate(&project, steps: [:], to: 3)
        #expect(project.version == 3)
    }

    @Test func currentFilesAreNotMigrated() throws {
        var project = Project(name: "X")
        project.version = Project.currentVersion
        #expect(!ProjectMigration.migrate(&project))
    }
}

// MARK: - Unreadable projects, deletes, duplicates and packages

@Suite("Store robustness")
@MainActor
struct StoreRobustnessTests {
    private func plantFolder(_ store: ProjectStore, json: String?, backup: String? = nil, media: [String] = []) throws -> UUID {
        let id = UUID()
        let folder = store.folder(for: id)
        try FileManager.default.createDirectory(at: store.mediaFolder(for: id), withIntermediateDirectories: true)
        if let json { try Data(json.utf8).write(to: folder.appendingPathComponent("project.json")) }
        if let backup { try Data(backup.utf8).write(to: folder.appendingPathComponent("project.json.bak")) }
        for name in media { try writeJPEG(to: store.mediaURL(project: id, fileName: name)) }
        return id
    }

    @Test func aDamagedFileGetsARowWithRecoverAndDelete() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        let id = try plantFolder(store, json: "{ not json", media: ["a.jpg"])
        store.reload()
        let item = try #require(store.unreadable.first)
        #expect(store.unreadable.count == 1 && store.summaries.isEmpty)
        #expect(item.folderName == id.uuidString && item.reason == .damaged && item.canRecover)
        #expect(store.loadError != nil)
        try store.deleteUnreadable(item)
        #expect(store.unreadable.isEmpty && store.loadError == nil)
        #expect(!FileManager.default.fileExists(atPath: store.folder(for: id).path))
    }

    @Test func aDamagedFileWithAGoodBackupIsStillOpened() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        let good = String(decoding: try ProjectStore.encode(Project(name: "Salvo")), as: UTF8.self)
        _ = try plantFolder(store, json: "{ broken", backup: good)
        store.reload()
        #expect(store.unreadable.isEmpty)
        #expect(store.summaries.first?.name == "Salvo")
    }

    @Test func aNewerFileIsListedButNeverOfferedForRecovery() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        _ = try plantFolder(store, json: #"{"version": 99, "name": "Futuro", "novo": 1}"#, media: ["a.jpg"])
        store.reload()
        let item = try #require(store.unreadable.first)
        #expect(item.reason == .newer && !item.canRecover)
    }

    @Test func aFolderWithOnlyMediaIsListed() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        _ = try plantFolder(store, json: nil, media: ["a.jpg"])
        store.reload()
        #expect(store.unreadable.first?.reason == .missingFile)
        #expect(store.unreadable.first?.canRecover == true)
    }

    @Test func aFolderNotNamedAfterAProjectCannotBeRecovered() {
        let item = UnreadableProject(folderName: "lixo", reason: .damaged, hasMedia: true)
        #expect(!item.canRecover)
        #expect(!UnreadableProject(folderName: UUID().uuidString, reason: .damaged, hasMedia: false).canRecover)
    }

    @Test func recoveryRebuildsAProjectFromTheMedia() async throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        let id = try plantFolder(store, json: "{ not json", media: ["a.jpg", "b.jpg"])
        store.reload()
        let item = try #require(store.unreadable.first)
        let project = try await store.recover(item)
        #expect(project.id == id && project.clips.count == 2)
        #expect(store.unreadable.isEmpty)
        #expect(FileManager.default.fileExists(atPath: store.folder(for: id).appendingPathComponent("project.json.damaged").path))
        store.reload()
        #expect(store.summaries.count == 1 && store.unreadable.isEmpty)
        #expect(try store.load(id).clips.count == 2)
    }

    @Test func recoveryWithoutUsableMediaFailsAndKeepsTheFolder() async throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        let id = try plantFolder(store, json: "{ not json")
        store.reload()
        let item = try #require(store.unreadable.first)
        await #expect(throws: PackageError.self) { try await store.recover(item) }
        #expect(FileManager.default.fileExists(atPath: store.folder(for: id).path))
        #expect(store.unreadable.count == 1)
    }

    @Test func renamingAMissingProjectThrowsAndChangesNothing() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        let project = try store.create()
        #expect(throws: (any Error).self) { try store.rename(UUID(), to: "Novo") }
        try store.rename(project.id, to: "  Novo  ")
        #expect(try store.load(project.id).name == "Novo")
        #expect(store.summaries.first?.name == "Novo")
    }

    @Test func aFailedDeleteKeepsTheProjectInTheList() throws {
        let (store, base) = makeStore()
        let project = try store.create()
        // A read-only parent folder makes removing the project fail.
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: store.projectsFolder.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: store.projectsFolder.path)
            try? FileManager.default.removeItem(at: base)
        }
        #expect(throws: (any Error).self) { try store.delete(project.id) }
        #expect(store.summaries.contains { $0.id == project.id })
    }

    @Test func duplicateCopiesOnlyTheMediaTheProjectUses() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        var project = try store.create()
        try writeJPEG(to: store.mediaURL(project: project.id, fileName: "used.jpg"))
        try writeJPEG(to: store.mediaURL(project: project.id, fileName: "unused.jpg"))
        let proxies = store.mediaFolder(for: project.id).appendingPathComponent("Proxies", isDirectory: true)
        try FileManager.default.createDirectory(at: proxies, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: proxies.appendingPathComponent("used.mp4"))
        project.clips = [Clip(media: photoRef("used.jpg"), sourceDuration: 3)]
        try store.save(project)
        let copy = try store.duplicate(project.id)
        let names = Set(try FileManager.default.contentsOfDirectory(atPath: store.mediaFolder(for: copy.id).path))
        #expect(names == ["used.jpg"])
        #expect(try store.load(copy.id).clips.count == 1)
    }

    @Test func aFailedDuplicateLeavesNoHalfCopy() throws {
        let (store, base) = makeStore()
        var project = try store.create()
        let source = store.mediaURL(project: project.id, fileName: "used.jpg")
        try writeJPEG(to: source)
        project.clips = [Clip(media: photoRef("used.jpg"), sourceDuration: 3)]
        try store.save(project)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: source.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: source.path)
            try? FileManager.default.removeItem(at: base)
        }
        #expect(throws: (any Error).self) { try store.duplicate(project.id) }
        let folders = try FileManager.default.contentsOfDirectory(atPath: store.projectsFolder.path)
        #expect(folders == [project.id.uuidString])
        #expect(store.summaries.count == 1)
    }

    @Test func aPackageSaysWhichMediaWasMissing() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        var project = try store.create()
        try writeJPEG(to: store.mediaURL(project: project.id, fileName: "here.jpg"))
        project.clips = [Clip(media: photoRef("here.jpg"), sourceDuration: 3), Clip(media: photoRef("gone.jpg"), sourceDuration: 3)]
        try store.save(project)
        let export = try store.exportPackageReport(project.id)
        #expect(export.missing == ["gone.jpg"])
        let media = export.url.appendingPathComponent("Media")
        #expect(try FileManager.default.contentsOfDirectory(atPath: media.path) == ["here.jpg"])
    }

    @Test func discardingAnExportEmptiesTheTemporaryFolder() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        let project = try store.create()
        let export = try store.exportPackageReport(project.id)
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.temporaryRoot.path).count == 1)
        ProjectStore.discardExport(export.url)
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.temporaryRoot.path).isEmpty)
    }

    @Test func aFailedPackageExportCleansUpAfterItself() throws {
        let (store, base) = makeStore()
        var project = try store.create()
        let source = store.mediaURL(project: project.id, fileName: "used.jpg")
        try writeJPEG(to: source)
        project.clips = [Clip(media: photoRef("used.jpg"), sourceDuration: 3)]
        try store.save(project)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: source.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: source.path)
            try? FileManager.default.removeItem(at: base)
        }
        #expect(throws: (any Error).self) { try store.exportPackageReport(project.id) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.temporaryRoot.path).isEmpty)
    }

    @Test func launchCleanupRemovesPackagesAndStrayTakesOnly() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("clean-\(UUID().uuidString)")
        let manager = FileManager.default
        defer { try? manager.removeItem(at: root) }
        let package = root.appendingPathComponent(UUID().uuidString).appendingPathComponent("Meu.opencutproj")
        try manager.createDirectory(at: package, withIntermediateDirectories: true)
        let otherFolder = root.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: otherFolder, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: otherFolder.appendingPathComponent("keep.txt"))
        try Data("x".utf8).write(to: root.appendingPathComponent("captions-1.m4a"))
        try Data("x".utf8).write(to: root.appendingPathComponent("voice-1.m4a"))
        try Data("x".utf8).write(to: root.appendingPathComponent("keep.dat"))
        ProjectStore.cleanTemporaryFiles(in: root)
        let left = Set(try manager.contentsOfDirectory(atPath: root.path))
        #expect(left == ["keep.dat", otherFolder.lastPathComponent])
    }

    @Test func aNewerPackageWithUnknownKeysIsReportedAsNewer() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        let package = base.appendingPathComponent("novo.opencutproj")
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        try Data(#"{"version": 99, "campoNovo": [1, 2]}"#.utf8).write(to: package.appendingPathComponent("project.json"))
        #expect(throws: PackageError.newerVersion) { try store.importPackage(package) }
        #expect(store.summaries.isEmpty)
    }
}

// MARK: - Caption recognition

@Suite("Caption recognition")
struct CaptionRecognitionTests {
    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        func set() { lock.lock(); value = true; lock.unlock() }
        var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
    }

    private let word = HeardWord(text: "oi", start: 0, duration: 0.3)

    @Test func aRecogniserThatNeverAnswersTimesOutAndIsCancelled() async {
        let cancelled = Flag()
        do {
            _ = try await Captioner.recognize(timeout: .milliseconds(100)) { _ in
                Captioner.RecognitionHandle { cancelled.set() }
            }
            Issue.record("expected a timeout")
        } catch {
            #expect(error as? CaptionError == .timedOut)
        }
        #expect(cancelled.isSet)
    }

    @Test func cancellingTheTaskEndsTheWaitAndTheRecognition() async {
        let cancelled = Flag()
        let task = Task {
            try await Captioner.recognize(timeout: .seconds(30)) { _ in
                Captioner.RecognitionHandle { cancelled.set() }
            }
        }
        try? await Task.sleep(for: .milliseconds(100))
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("expected a cancellation")
        } catch {
            #expect(error is CancellationError)
        }
        #expect(cancelled.isSet)
    }

    @Test func aTaskCancelledBeforeItStartsStillEnds() async {
        let task = Task {
            try await Task.sleep(for: .milliseconds(50))
            return try await Captioner.recognize(timeout: .seconds(30)) { _ in Captioner.RecognitionHandle {} }
        }
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("expected a cancellation")
        } catch {
            #expect(error is CancellationError)
        }
    }

    @Test func aResultFromAnotherThreadIsReturned() async throws {
        let word = word
        let words = try await Captioner.recognize(timeout: .seconds(30)) { deliver in
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { deliver(.finished([word])) }
            return Captioner.RecognitionHandle {}
        }
        #expect(words == [word])
    }

    @Test func aResultDeliveredImmediatelyIsReturned() async throws {
        let word = word
        let words = try await Captioner.recognize(timeout: .seconds(30)) { deliver in
            deliver(.finished([word]))
            return Captioner.RecognitionHandle {}
        }
        #expect(words == [word])
    }

    @Test func theFirstEventWins() async {
        struct Boom: Error {}
        let word = word
        do {
            _ = try await Captioner.recognize(timeout: .seconds(30)) { deliver in
                deliver(.failed(Boom()))
                deliver(.finished([word]))
                return Captioner.RecognitionHandle {}
            }
            Issue.record("expected the error")
        } catch {
            #expect(error is Boom)
        }
    }

    @Test func aStartThatThrowsIsReported() async {
        do {
            _ = try await Captioner.recognize(timeout: .seconds(30)) { _ in throw CaptionError.unavailable }
            Issue.record("expected an error")
        } catch {
            #expect(error as? CaptionError == .unavailable)
        }
    }

    @Test func theTimeoutGrowsWithTheAudio() {
        #expect(Captioner.timeout(forAudioSeconds: 0) == .seconds(30))
        #expect(Captioner.timeout(forAudioSeconds: 600) > .seconds(1200))
    }
}

// MARK: - Voice-over

@MainActor
private final class FakeCapture: AudioCaptureBackend {
    var time = 1.0
    private(set) var began: URL?
    private(set) var ended = 0
    var writes = true

    func begin(to url: URL) throws {
        began = url
        if writes { try writeSound(to: url) }
    }

    var currentTime: Double { time }
    func level() -> Float { 0.5 }
    func end() { ended += 1 }
}

@Suite("Voice-over")
@MainActor
struct VoiceOverTests {
    @Test func stoppingReturnsTheTake() throws {
        let capture = FakeCapture()
        let recorder = VoiceRecorder(backend: capture, observesSystem: false)
        try recorder.start()
        #expect(recorder.isRecording)
        let take = try #require(recorder.stop())
        #expect(take.duration == 1 && take.url == capture.began)
        #expect(!recorder.isRecording && capture.ended == 1)
        #expect(recorder.stop() == nil, "a second stop does nothing")
        try? FileManager.default.removeItem(at: take.url)
    }

    @Test func aTooShortTakeIsDiscarded() throws {
        let capture = FakeCapture()
        capture.time = 0.1
        let recorder = VoiceRecorder(backend: capture, observesSystem: false)
        try recorder.start()
        #expect(recorder.stop() == nil)
        let url = try #require(capture.began)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func aSystemInterruptionEndsTheTakeAndHandsItOn() throws {
        let capture = FakeCapture()
        let recorder = VoiceRecorder(backend: capture, observesSystem: false)
        var received: [VoiceTake] = []
        recorder.onInterrupted = { received.append($0) }
        try recorder.start()
        recorder.handleInterruption()
        #expect(received.count == 1 && !recorder.isRecording)
        recorder.handleInterruption()
        #expect(received.count == 1, "nothing to end the second time")
        received.forEach { try? FileManager.default.removeItem(at: $0.url) }
    }

    @Test func theSystemNotificationEndsTheTake() async throws {
        let capture = FakeCapture()
        let recorder = VoiceRecorder(backend: capture, observesSystem: true)
        var received: [VoiceTake] = []
        recorder.onInterrupted = { received.append($0) }
        try recorder.start()
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: nil,
                                        userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
        #expect(await eventually { received.count == 1 })
        #expect(!recorder.isRecording)
        received.forEach { try? FileManager.default.removeItem(at: $0.url) }
    }

    @Test func anInterruptionKeepsTheRecordingAsAVoiceOver() async throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        let project = try store.create()
        let capture = FakeCapture()
        let recorder = VoiceRecorder(backend: capture, observesSystem: false)
        let model = EditorModel(project: project, store: store, permissions: FakePermissions(), recorder: recorder)
        try recorder.start()
        recorder.handleInterruption()
        #expect(await eventually { model.project.audio.count == 1 })
        #expect(model.project.audio.first?.role == .voiceover)
        #expect(model.toast != nil)
        model.close()
    }

    @Test func closingTheEditorDuringATakeKeepsIt() async throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        let project = try store.create()
        let capture = FakeCapture()
        let recorder = VoiceRecorder(backend: capture, observesSystem: false)
        let model = EditorModel(project: project, store: store, permissions: FakePermissions(), recorder: recorder)
        try recorder.start()
        model.close()
        #expect(await eventually { (try? store.load(project.id).audio.count) == 1 })
        let saved = try store.load(project.id)
        let file = try #require(saved.audio.first?.media.fileName)
        #expect(FileManager.default.fileExists(atPath: store.mediaURL(project: project.id, fileName: file).path),
                "the media of the take survives the clean-up")
    }
}

// MARK: - Picker failures

@Suite("Picker failures")
struct PickerFailureTests {
    @Test func failedItemsAreCountedAndTheRestKeepTheirOrder() async {
        let result = await PickResult.load([1, 2, 3, 4]) { number in
            number % 2 == 0 ? nil : URL(fileURLWithPath: "/tmp/\(number).mov")
        }
        #expect(result.urls.map(\.lastPathComponent) == ["1.mov", "3.mov"])
        #expect(result.failures == 2)
    }

    @Test func everyItemFailingGivesNoFiles() async {
        let result = await PickResult.load(["a", "b"]) { _ in nil }
        #expect(result.urls.isEmpty && result.failures == 2)
        #expect(PickResult.skippedMessage(result.failures) != nil)
    }

    @Test func noFailureNoMessage() {
        #expect(PickResult.skippedMessage(0) == nil)
        #expect(PickResult.skippedMessage(3)?.contains("3") == true)
    }

    @Test @MainActor func importingOnlyUnsupportedFilesAddsNothing() async throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        let model = EditorModel(project: try store.create(), store: store, permissions: FakePermissions())
        let odd = base.appendingPathComponent("picked.dat")
        try Data("x".utf8).write(to: odd)
        let refs = await model.importMedia([odd], move: true)
        #expect(refs.isEmpty)
        #expect(model.toast != nil, "the importer says why")
        model.close()
    }
}

// MARK: - Export space

@Suite("Export space")
@MainActor
struct ExportSpaceTests {
    @Test func biggerExportsNeedMoreRoom() {
        func bytes(_ resolution: ExportResolution, codec: VideoCodec = .h264, audioOnly: Bool = false) -> Int64 {
            ExportSpace.estimatedBytes(duration: 600, settings: ExportSettings(resolution: resolution, frameRate: 30, codec: codec), audioOnly: audioOnly)
        }
        #expect(bytes(.p2160) > bytes(.p1080))
        #expect(bytes(.p1080) > bytes(.p480))
        #expect(bytes(.p1080, codec: .hevc) < bytes(.p1080))
        #expect(bytes(.p1080, audioOnly: true) < bytes(.p480))
        #expect(ExportSpace.estimatedBytes(duration: 1, settings: ExportSettings(), audioOnly: false) == 5_000_000)
        // 10 minutes of 1080p H.264 at ~10 Mbit/s is about 750 MB, with the margin about 940 MB.
        #expect(bytes(.p1080) > 700_000_000 && bytes(.p1080) < 1_200_000_000)
    }

    @Test func aFullDiskStopsTheExportBeforeItStarts() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("exp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let exporter = Exporter(mediaURL: { folder.appendingPathComponent($0) }, exportsFolder: folder, availableSpace: { 1_000 })
        var project = Project(name: "Cheio")
        project.clips = [Clip(media: photoRef("a.jpg"), sourceDuration: 3)]
        exporter.start(project)
        #expect(await eventually { if case .failed = exporter.phase { true } else { false } })
        #expect(!exporter.isRunning)
        let exports = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        #expect(exports.isEmpty)
    }

    @Test func aCancelledExportLeavesNoPartialFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("exp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let exporter = Exporter(mediaURL: { folder.appendingPathComponent($0) }, exportsFolder: folder, availableSpace: { Int64.max })
        var project = Project(name: "Longo")
        project.clips = [Clip(media: photoRef("missing.jpg"), sourceDuration: 300)]
        exporter.start(project)
        // Past the space check it exports; once it reports progress the file exists. Cancel it there.
        let running = await eventually(20) {
            switch exporter.phase {
            case .exporting, .finished, .failed: true
            default: false
            }
        }
        #expect(running)
        guard case .exporting = exporter.phase else { return } // finished or failed early: nothing to cancel
        exporter.cancel()
        #expect(await eventually(20) { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).isEmpty })
        #expect(exporter.phase == .idle)
    }
}

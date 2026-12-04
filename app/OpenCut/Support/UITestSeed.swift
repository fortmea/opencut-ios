#if DEBUG
import AVFoundation
import Foundation

/// Sets the app up for the UI tests: a private, empty documents folder and, depending on the
/// `-UITestScenario` launch argument, projects made of generated media. Not part of release builds.
///
/// Scenarios: `library` (two projects, stays on the project list), `empty` (nothing),
/// `blank` (opens an empty project), `basic` (opens a project with three clips, an overlay clip,
/// a text, a sticker and music), `reopen` (opens the newest project already in the documents folder).
///
/// Launch arguments: `-UITestDocuments <name>` keeps the documents folder between launches (so a
/// test can terminate the app and start it again); `-UITestNoAutosave` turns the 0.7 s autosave off,
/// so only the explicit saves (leaving the foreground, closing) can persist an edit.
enum UITestSeed {
    static var scenario: String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-UITestScenario"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    static var persistentDocumentsName: String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-UITestDocuments"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    static func intArgument(_ name: String) -> Int? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
        return Int(arguments[index + 1])
    }

    static var autosaveDisabled: Bool { ProcessInfo.processInfo.arguments.contains("-UITestNoAutosave") }

    /// A new folder, so tests never see each other's projects.
    static func freshDocuments() -> URL {
        let name = persistentDocumentsName.map { "uitest-keep-\($0)" } ?? "uitest-\(UUID().uuidString)"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Creates what the scenario needs. Returns the project to open, if any.
    @MainActor
    static func run(_ scenario: String, in store: ProjectStore) async -> UUID? {
        // A snap toggle from an earlier test must not leak (a `-snapEnabled` launch argument still wins).
        UserDefaults.standard.removeObject(forKey: EditorModel.snapKey)
        UserDefaults.standard.removeObject(forKey: "timelineHeight")
        do {
            switch scenario {
            case "library":
                try await cached("library2", in: store) {
                    _ = try await makeBasicProject(named: "Alpha", in: store)
                    _ = try await makeBasicProject(named: "Beta", in: store)
                }
                return nil
            case "blank":
                var project = try store.create()
                project.name = "Teste"
                try store.save(project)
                return project.id
            case "basic":
                try await cached("basic2", in: store) { _ = try await makeBasicProject(named: "Teste", in: store) }
                let id = store.summaries.first { $0.name == "Teste" }?.id
                // `-UITestLayers N` stacks N more text layers over the first seconds (many-layers tests).
                if let id, let extra = intArgument("-UITestLayers"), extra > 0, var project = try? store.load(id) {
                    for index in 0 ..< extra {
                        project.addOverlay(.text(TextItem(text: "L\(index)", duration: 2)), at: 0)
                    }
                    try store.save(project)
                }
                return id
            case "reopen":
                return store.summaries.max(by: { $0.modified < $1.modified })?.id
            default:
                return nil
            }
        } catch {
            return nil
        }
    }

    /// Generating the media takes a while, so the result is kept in the Caches folder and copied
    /// into each test's own documents folder.
    @MainActor
    private static func cached(_ key: String, in store: ProjectStore, build: () async throws -> Void) async throws {
        let manager = FileManager.default
        let caches = try manager.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let template = caches.appendingPathComponent("uitest-template-\(key)", isDirectory: true)
        if !manager.fileExists(atPath: template.path) {
            try await build()
            try? manager.removeItem(at: template)
            try manager.copyItem(at: store.projectsFolder, to: template)
        } else {
            try? manager.removeItem(at: store.projectsFolder)
            try manager.copyItem(at: template, to: store.projectsFolder)
        }
        store.reload()
    }

    @MainActor
    private static func makeBasicProject(named name: String, in store: ProjectStore) async throws -> Project {
        var project = try store.create()
        project.name = name
        let folder = store.mediaFolder(for: project.id)
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("seed-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        func video(_ file: String, seconds: Int, red: UInt8, green: UInt8, blue: UInt8) async throws -> MediaRef {
            let url = scratch.appendingPathComponent(file)
            try await writeVideo(to: url, seconds: seconds, red: red, green: green, blue: blue)
            return try await MediaImporter.importFile(url, into: folder, move: true)
        }

        let red = try await video("red.mov", seconds: 3, red: 230, green: 40, blue: 40)
        let blue = try await video("blue.mov", seconds: 3, red: 40, green: 60, blue: 230)
        // The green clip has a sound track.
        let tone = scratch.appendingPathComponent("tone.caf")
        try writeTone(to: tone, seconds: 9)
        let greenSilent = scratch.appendingPathComponent("green-silent.mov")
        try await writeVideo(to: greenSilent, seconds: 3, red: 40, green: 200, blue: 60)
        let greenSound = scratch.appendingPathComponent("green.mov")
        try await merge(video: greenSilent, sound: tone, into: greenSound)
        let green = try await MediaImporter.importFile(greenSound, into: folder, move: true)
        let yellow = try await video("yellow.mov", seconds: 2, red: 250, green: 220, blue: 30)
        var music = try await MediaImporter.importFile(tone, into: folder, move: true)
        music.displayName = "Música"

        project.canvas = CanvasSettings(aspect: .r16x9, background: .color(.black))
        project.clips = [Clip(media: red, sourceDuration: 3), Clip(media: green, sourceDuration: 3), Clip(media: blue, sourceDuration: 3)]
        var overlay = Clip(media: yellow, sourceDuration: 2)
        overlay.transform.scale = 0.5
        project.addOverlay(.clip(overlay), at: 1)
        var text = TextItem(text: "Olá", style: TextStyle(strokeColor: .black), duration: 2.5)
        text.transform.y = 0.3
        project.addOverlay(.text(text), at: 0.5)
        var sticker = TextItem(text: "😀", isSticker: true, duration: 2)
        sticker.style.size = 0.14
        project.addOverlay(.text(sticker), at: 4)
        project.addAudio(music, role: .music, at: 0)
        try store.save(project)
        return project
    }

    // MARK: Media

    private static func writeVideo(to url: URL, seconds: Int, red: UInt8, green: UInt8, blue: UInt8) async throws {
        let width = 320
        let height = 240
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? MediaError.unreadable }
        writer.startSession(atSourceTime: .zero)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, nil, &buffer)
        guard let pixels = buffer else { throw MediaError.unreadable }
        CVPixelBufferLockBaseAddress(pixels, [])
        if let base = CVPixelBufferGetBaseAddress(pixels)?.assumingMemoryBound(to: UInt8.self) {
            let rowBytes = CVPixelBufferGetBytesPerRow(pixels)
            for y in 0 ..< height {
                for x in 0 ..< width {
                    // A sky gradient with a sun and a dark ground: readable thumbnails and a preview with something to move.
                    let t = Double(y) / Double(height)
                    let dx = Double(x) / Double(height) - 0.95
                    let dy = t - 0.38
                    let sun = (dx * dx + dy * dy) < 0.035
                    let ground = t > 0.78
                    let shade = ground ? 0.28 : 0.55 + 0.45 * (1 - t)
                    func channel(_ value: UInt8) -> UInt8 {
                        if sun { return UInt8(min(255, Int(value) / 3 + 190)) }
                        return UInt8(Double(value) * shade)
                    }
                    let offset = y * rowBytes + x * 4
                    base[offset] = channel(blue)
                    base[offset + 1] = channel(green)
                    base[offset + 2] = channel(red)
                    base[offset + 3] = 255
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(pixels, [])
        for frame in 0 ..< seconds * 10 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(seconds), timescale: 1))
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? MediaError.unreadable }
    }

    private static func writeTone(to url: URL, seconds: Int) throws {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44_100, channels: 2, interleaved: false) else {
            throw MediaError.unreadable
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let frames = 44_100 * seconds
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { throw MediaError.unreadable }
        buffer.frameLength = AVAudioFrameCount(frames)
        for channel in 0 ..< 2 {
            guard let samples = buffer.floatChannelData?[channel] else { continue }
            for index in 0 ..< frames {
                // A beat every half second, so beat detection has something to find.
                let envelope: Float = (index % 22_050) < 4_000 ? 0.8 : 0.05
                samples[index] = envelope * sin(Float(index) * 2 * .pi * 440 / 44_100)
            }
        }
        try file.write(from: buffer)
    }

    private static func merge(video: URL, sound: URL, into target: URL) async throws {
        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: video)
        let soundAsset = AVURLAsset(url: sound)
        let duration = try await videoAsset.load(.duration)
        if let source = try await videoAsset.loadTracks(withMediaType: .video).first,
           let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: source, at: .zero)
        }
        if let source = try await soundAsset.loadTracks(withMediaType: .audio).first,
           let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: source, at: .zero)
        }
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetMediumQuality) else {
            throw MediaError.unreadable
        }
        try await session.export(to: target, as: .mov)
    }
}
#endif

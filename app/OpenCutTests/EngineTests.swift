import AVFoundation
import CoreImage
import Testing
@testable import OpenCut

/// Writes a short H.264 video filled with one colour (BGRA bytes).
private func makeVideo(at url: URL, seconds: Int, blue: UInt8, green: UInt8, red: UInt8, width: Int = 128, height: Int = 96) async throws {
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: width,
        AVVideoHeightKey: height,
    ])
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
    writer.add(input)
    #expect(writer.startWriting())
    writer.startSession(atSourceTime: .zero)
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, nil, &buffer)
    let pixels = try #require(buffer)
    CVPixelBufferLockBaseAddress(pixels, [])
    let base = try #require(CVPixelBufferGetBaseAddress(pixels)).assumingMemoryBound(to: UInt8.self)
    let rowBytes = CVPixelBufferGetBytesPerRow(pixels)
    for y in 0 ..< height {
        for x in 0 ..< width {
            let offset = y * rowBytes + x * 4
            base[offset] = blue
            base[offset + 1] = green
            base[offset + 2] = red
            base[offset + 3] = 255
        }
    }
    CVPixelBufferUnlockBaseAddress(pixels, [])
    for frame in 0 ..< seconds * 10 {
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
        adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10))
    }
    input.markAsFinished()
    writer.endSession(atSourceTime: CMTime(value: CMTimeValue(seconds), timescale: 1))
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
        writer.finishWriting { continuation.resume() }
    }
    #expect(writer.status == .completed)
}

/// Colour (r, g, b in 0...255) at the centre of an image.
private func centreColor(_ image: CGImage) -> (Int, Int, Int) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    var pixel = [UInt8](repeating: 0, count: 4)
    pixel.withUnsafeMutableBytes { bytes in
        let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.interpolationQuality = .none
        let x = CGFloat(image.width / 2)
        let y = CGFloat(image.height / 2)
        context.draw(image, in: CGRect(x: -x, y: -y, width: CGFloat(image.width), height: CGFloat(image.height)))
    }
    return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
}

/// Renders frames of a built timeline through the custom compositor, off the main actor.
private final class FrameGrabber: @unchecked Sendable {
    private let generator: AVAssetImageGenerator

    init(_ built: BuiltTimeline) {
        generator = AVAssetImageGenerator(asset: built.composition)
        generator.videoComposition = built.videoComposition
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
    }

    func image(at seconds: Double) async throws -> SendableImage {
        SendableImage(image: try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image)
    }
}

@Suite("Engine", .serialized)
@MainActor
struct EngineTests {
    let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("engine-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func project() async throws -> Project {
        try await makeVideo(at: folder.appendingPathComponent("red.mov"), seconds: 2, blue: 0, green: 0, red: 255)
        try await makeVideo(at: folder.appendingPathComponent("blue.mov"), seconds: 2, blue: 255, green: 0, red: 0)
        let red = try await MediaImporter.probe(folder.appendingPathComponent("red.mov"), kind: .video)
        let blue = try await MediaImporter.probe(folder.appendingPathComponent("blue.mov"), kind: .video)
        #expect(abs(red.duration - 2) < 0.05)
        #expect(red.width == 128)
        #expect(red.hasAudio == false)
        var project = Project(name: "Teste")
        project.canvas = CanvasSettings(aspect: .r4x3, background: .color(.black))
        var first = Clip(media: red, sourceDuration: 2)
        first.transitionOut = ClipTransition(kind: .dissolve, duration: 0.5)
        project.clips = [first, Clip(media: blue, sourceDuration: 2)]
        var text = TextItem(text: "Olá", style: TextStyle(strokeColor: .black), duration: 1)
        text.transform.y = 0.35
        project.addOverlay(.text(text), at: 4)
        return project
    }

    private func builder() -> CompositionBuilder {
        let folder = folder
        return CompositionBuilder(mediaURL: { folder.appendingPathComponent($0) })
    }

    @Test func buildsTheWholeTimeline() async throws {
        let project = try await project()
        let built = try await builder().build(project, renderSize: CGSize(width: 320, height: 240), frameRate: 30)
        // 2 + 2 - 0.5 of main track, then a text until 5 s.
        #expect(abs(built.duration - 5) < 0.02)
        let instructions = built.videoComposition.instructions
        #expect(instructions.count == 1)
        let instruction = try #require(instructions.first as? RenderInstruction)
        #expect(instruction.timeRange.duration == built.composition.duration)
        #expect(instruction.plan.main.count == 2)
        #expect(instruction.plan.main[1].transitionIn?.duration == 0.5)
        #expect(instruction.plan.overlays.count == 1)
        // Blank track + two main tracks.
        #expect(built.composition.tracks(withMediaType: .video).count == 3)
    }

    @Test func speedCurvesKeepTheCompositionLength() async throws {
        var project = try await project()
        project.overlays = []
        project.clips[0].transitionOut = nil
        project.clips[0].speed = 2
        project.clips[0].speedCurve = .bullet
        // 2 s of source at 2x average = 1 s, then 2 s of the second clip.
        let built = try await builder().build(project, renderSize: CGSize(width: 160, height: 120), frameRate: 30)
        #expect(abs(built.duration - 3) < 0.05)
    }

    /// Renders the frame at `seconds` and waits for it to be ready: on a slow or busy machine (a shared CI
    /// runner) the first requests can come back before the decoder has delivered the source frame, and
    /// the compositor then draws black. The frame is asked for again, with a new generator, until
    /// `accept` holds or the attempts run out; the last attempt is returned so a real defect still fails
    /// with the colour it drew.
    private func settledFrame(of built: BuiltTimeline, at seconds: Double, attempts: Int = 5,
                              accept: ((Int, Int, Int)) -> Bool) async throws -> (image: CGImage, color: (Int, Int, Int)) {
        var last: (image: CGImage, color: (Int, Int, Int))?
        for attempt in 0 ..< attempts {
            if attempt > 0 { try await Task.sleep(for: .milliseconds(400 * attempt)) }
            let image = try await FrameGrabber(built).image(at: seconds).image
            let color = centreColor(image)
            last = (image, color)
            if accept(color) { break }
        }
        return try #require(last)
    }

    @Test func compositorDrawsTheRightClipAtEachMoment() async throws {
        let project = try await project()
        let built = try await builder().build(project, renderSize: CGSize(width: 320, height: 240), frameRate: 30)

        let early = try await settledFrame(of: built, at: 0.5) { $0.0 > 200 && $0.2 < 60 }
        #expect(early.image.width == 320)
        let (r1, _, b1) = early.color
        #expect(r1 > 200 && b1 < 60)

        let late = try await settledFrame(of: built, at: 3) { $0.2 > 200 && $0.0 < 60 }
        let (r2, _, b2) = late.color
        #expect(b2 > 200 && r2 < 60)

        let middle = try await settledFrame(of: built, at: 1.75) { $0.0 > 60 && $0.2 > 60 }
        let (r3, _, b3) = middle.color
        #expect(r3 > 60 && b3 > 60, "the dissolve mixes both clips")

        // After the main track only the text is on a black canvas.
        let after = try await settledFrame(of: built, at: 4.5) { $0.0 < 30 && $0.1 < 30 && $0.2 < 30 }
        let (r4, g4, b4) = after.color
        #expect(r4 < 30 && g4 < 30 && b4 < 30)
    }

    @Test func effectsAndFiltersRender() async throws {
        var project = try await project()
        project.clips[0].filter = FilterSetting(id: "mono")
        project.clips[0].effects = FilterLibrary.effects.map { EffectSetting(id: $0.id, amount: 0.4) }
        project.clips[0].adjust = Adjustments(brightness: 0.2, contrast: 0.2, saturation: 0.2, exposure: 0.1, warmth: 0.3, tint: 0.1,
                                              vibrance: 0.2, highlights: -0.2, shadows: 0.2, sharpen: 0.3, vignette: 0.4, fade: 0.2)
        project.clips[0].chromaKey = ChromaKey()
        project.clips[0].mask = ClipMask(kind: .mirror)
        project.clips[0].crop = Crop(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
        project.clips[0].rotationSteps = 1
        project.clips[0].flipH = true
        project.clips[0].animationIn = ItemAnimation(kind: .spin, duration: 0.5)
        project.canvas.background = .blur(0.5)
        for kind in TransitionKind.allCases {
            project.clips[0].transitionOut = ClipTransition(kind: kind, duration: 0.5)
            let built = try await builder().build(project, renderSize: CGSize(width: 160, height: 120), frameRate: 30)
            let generator = FrameGrabber(built)
            for seconds in [0.2, 1.75] {
                let image = try await generator.image(at: seconds).image
                #expect(image.width == 160, "transition \(kind.rawValue)")
            }
        }
        for preset in FilterLibrary.filters {
            let image = FilterLibrary.apply(FilterSetting(id: preset.id), to: CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8)))
            #expect(image.extent.width == 8, "filter \(preset.id)")
        }
    }

    @Test func masksKeepTheShapeAndHideTheRest() throws {
        let extent = CGRect(x: 0, y: 0, width: 100, height: 100)
        let red = CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: extent)
        let context = CIContext()
        func alpha(_ image: CIImage, _ x: Int, _ y: Int) -> UInt8 {
            var pixel = [UInt8](repeating: 0, count: 4)
            context.render(image, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: x, y: y, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            return pixel[3]
        }
        for kind in MaskKind.allCases {
            var mask = ClipMask(kind: kind, x: kind == .linear ? 0.2 : 0, size: 0.4, feather: 0)
            let masked = Masker.apply(mask, to: red)
            #expect(alpha(masked, 50, 50) > 250, "\(kind) keeps the centre")
            mask.invert = true
            #expect(alpha(Masker.apply(mask, to: red), 50, 50) < 5, "\(kind) inverted hides the centre")
        }
        let circle = Masker.apply(ClipMask(kind: .circle, size: 0.4, feather: 0), to: red)
        #expect(alpha(circle, 2, 2) < 5)
    }

    @Test func exportsAPlayableMovie() async throws {
        var project = try await project()
        project.export = ExportSettings(resolution: .p480, frameRate: 24, codec: .h264)
        let exports = folder.appendingPathComponent("Exports")
        let folder = folder
        let exporter = Exporter(mediaURL: { folder.appendingPathComponent($0) }, exportsFolder: exports)
        exporter.start(project)
        var waited = 0
        while exporter.isRunning, waited < 600 {
            try await Task.sleep(for: .milliseconds(100))
            waited += 1
        }
        guard case .finished(let url) = exporter.phase else {
            Issue.record("export ended in \(exporter.phase)")
            return
        }
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        #expect(abs(duration - 5) < 0.2)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let size = try await track.load(.naturalSize)
        #expect(size.height == 480)
        #expect(size.width == 640)
    }
}

struct AudioEffectTests {
    /// A caf with `quiet` seconds of faint noise followed by `loud` seconds of a 440 Hz tone.
    private func makeSound(quiet: Int, loud: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fx-\(UUID().uuidString).caf")
        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44_100, channels: 2, interleaved: false))
        let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let frames = 44_100 * (quiet + loud)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
        buffer.frameLength = AVAudioFrameCount(frames)
        for channel in 0 ..< 2 {
            let samples = try #require(buffer.floatChannelData?[channel])
            for index in 0 ..< frames {
                samples[index] = index < 44_100 * quiet
                    ? Float.random(in: -0.01 ... 0.01)
                    : 0.5 * sin(Float(index) * 2 * .pi * 440 / 44_100)
            }
        }
        try file.write(from: buffer)
        return url
    }

    private func level(_ url: URL, from: Double, to: Double) throws -> Float {
        let file = try AVAudioFile(forReading: url)
        let start = AVAudioFramePosition(from * 44_100)
        let count = AVAudioFrameCount(min(Double(file.length), to * 44_100) - Double(start))
        file.framePosition = start
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: count))
        try file.read(into: buffer, frameCount: count)
        let samples = try #require(buffer.floatChannelData?[0])
        var sum: Float = 0
        for index in 0 ..< Int(buffer.frameLength) { sum += samples[index] * samples[index] }
        return (sum / Float(buffer.frameLength)).squareRoot()
    }

    @Test func everyEffectKeepsTheLength() async throws {
        let source = try makeSound(quiet: 1, loud: 1)
        defer { try? FileManager.default.removeItem(at: source) }
        for effect in VoiceEffect.allCases {
            let target = FileManager.default.temporaryDirectory.appendingPathComponent("out-\(UUID().uuidString).caf")
            defer { try? FileManager.default.removeItem(at: target) }
            try await AudioEffects.process(source, effect: effect, to: target)
            let length = try AVAudioFile(forReading: target).length
            #expect(abs(length - 88_200) < 2_000, "\(effect.rawValue)")
            #expect(try level(target, from: 1.2, to: 1.8) > 0.05, "\(effect.rawValue) keeps the sound")
        }
    }

    @Test func noiseReductionQuietsTheNoiseButNotTheVoice() async throws {
        let source = try makeSound(quiet: 1, loud: 1)
        let target = FileManager.default.temporaryDirectory.appendingPathComponent("out-\(UUID().uuidString).caf")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: target)
        }
        try await AudioEffects.process(source, effect: .noiseReduction, to: target)
        let before = try level(source, from: 0.3, to: 0.9)
        let after = try level(target, from: 0.3, to: 0.9)
        #expect(after < before * 0.3, "noise \(before) -> \(after)")
        #expect(try level(target, from: 1.2, to: 1.8) > 0.25)
    }
}

struct StabilizerTests {
    /// A noisy picture, optionally moved `dx` pixels right and `dy` pixels up.
    private func picture(dx: Int, dy: Int) throws -> CGImage {
        let width = 160
        let height = 120
        var seed: UInt32 = 12345
        var base = [UInt8](repeating: 0, count: (width + 40) * (height + 40))
        for index in base.indices {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            base[index] = UInt8(truncatingIfNeeded: seed >> 24)
        }
        var pixels = [UInt8](repeating: 0, count: width * height)
        for y in 0 ..< height {
            for x in 0 ..< width {
                // Row 0 of the bitmap is the top; moving up by dy means sampling lower rows.
                pixels[y * width + x] = base[(y + 20 + dy) * (width + 40) + (x + 20 - dx)]
            }
        }
        let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
        return try #require(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                                    provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }

    @Test func measuresWhichWayThePictureMoved() throws {
        let still = try picture(dx: 0, dy: 0)
        let moved = try picture(dx: 8, dy: 0)
        let shift = try Stabilizer.shift(from: still, to: moved)
        #expect(abs(shift.0 - 8.0 / 160) < 0.01, "x \(shift.0)")
        #expect(abs(shift.1) < 0.01)
        let up = try Stabilizer.shift(from: still, to: picture(dx: 0, dy: 6))
        #expect(abs(up.1 - 6.0 / 120) < 0.01, "y \(up.1)")
    }

    @Test func correctionsPullTheFramesBackToTheSmoothPath() {
        // A steady drift plus a jerk: after correcting, the jerk is mostly removed.
        var shifts = [(Double, Double)](repeating: (0.001, 0), count: 60)
        shifts[30] = (0.05, 0)
        shifts[31] = (-0.05, 0)
        let corrections = Stabilizer.corrections(forShifts: shifts, window: 10)
        #expect(corrections.count == 60)
        // At the jerk the frame is displaced by +0.05 from the smooth path, so it must move back (negative).
        #expect(corrections[30].x < -0.02)
        #expect(abs(corrections[10].x) < 0.01)
    }

    @Test func correctionInterpolatesAndHoldsAtTheEnds() {
        let s = ClipStabilization(start: 2, rate: 10, zoom: 1.1, corrections: [Correction(x: 0, y: 0), Correction(x: 1, y: 2)])
        #expect(s.correction(at: 0).x == 0)
        #expect(abs(s.correction(at: 2.05).x - 0.5) < 1e-6)
        #expect(s.correction(at: 9).y == 2)
    }
}

@Suite("Proxies")
struct ProxyTests {
    @Test func onlyLargeVideosNeedOne() {
        func video(_ w: Double, _ h: Double) -> MediaRef { MediaRef(fileName: "a.mov", kind: .video, width: w, height: h, duration: 1, hasAudio: true) }
        #expect(MediaProxy.needsProxy(video(3840, 2160)))
        #expect(MediaProxy.needsProxy(video(2160, 3840)))
        #expect(!MediaProxy.needsProxy(video(1920, 1080)))
        var photo = video(4000, 3000)
        photo.kind = .photo
        #expect(!MediaProxy.needsProxy(photo))
    }

    @Test func previewUsesTheProxyOnlyWhenItExists() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let original = folder.appendingPathComponent("v.mov")
        #expect(MediaProxy.previewURL(for: original) == original)
        try FileManager.default.createDirectory(at: MediaProxy.folder(in: original), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: MediaProxy.proxyURL(for: original).path, contents: Data([0]))
        #expect(MediaProxy.previewURL(for: original) == MediaProxy.proxyURL(for: original))
        try? FileManager.default.removeItem(at: folder)
    }
}

@Suite("Look thumbnails")
@MainActor
struct LookThumbnailTests {
    @Test func everyFilterEffectAndTransitionHasAPicture() {
        for preset in FilterLibrary.filters { #expect(LookThumbnails.image(for: .filter(preset.id)) != nil, "\(preset.id)") }
        for preset in FilterLibrary.effects { #expect(LookThumbnails.image(for: .effect(preset.id)) != nil, "\(preset.id)") }
        for kind in TransitionKind.allCases { #expect(LookThumbnails.image(for: .transition(kind)) != nil, "\(kind)") }
    }

    @Test func aFilterChangesThePicture() throws {
        let plain = try #require(LookThumbnails.image(for: .filter("mono")))
        let other = try #require(LookThumbnails.image(for: .filter("vivid")))
        #expect(plain.dataProvider?.data as Data? != other.dataProvider?.data as Data?)
    }
}

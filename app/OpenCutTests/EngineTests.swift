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

    @Test func compositorDrawsTheRightClipAtEachMoment() async throws {
        let project = try await project()
        let built = try await builder().build(project, renderSize: CGSize(width: 320, height: 240), frameRate: 30)
        let generator = FrameGrabber(built)

        let early = try await generator.image(at: 0.5).image
        #expect(early.width == 320)
        let (r1, _, b1) = centreColor(early)
        #expect(r1 > 200 && b1 < 60)

        let late = try await generator.image(at: 3).image
        let (r2, _, b2) = centreColor(late)
        #expect(b2 > 200 && r2 < 60)

        let middle = try await generator.image(at: 1.75).image
        let (r3, _, b3) = centreColor(middle)
        #expect(r3 > 60 && b3 > 60, "the dissolve mixes both clips")

        // After the main track only the text is on a black canvas.
        let after = try await generator.image(at: 4.5).image
        let (r4, g4, b4) = centreColor(after)
        #expect(r4 < 30 && g4 < 30 && b4 < 30)
    }

    @Test func effectsAndFiltersRender() async throws {
        var project = try await project()
        project.clips[0].filter = FilterSetting(id: "mono")
        project.clips[0].effects = FilterLibrary.effects.map { EffectSetting(id: $0.id, amount: 0.4) }
        project.clips[0].adjust = Adjustments(brightness: 0.2, contrast: 0.2, saturation: 0.2, exposure: 0.1, warmth: 0.3, tint: 0.1,
                                              vibrance: 0.2, highlights: -0.2, shadows: 0.2, sharpen: 0.3, vignette: 0.4, fade: 0.2)
        project.clips[0].chromaKey = ChromaKey()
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

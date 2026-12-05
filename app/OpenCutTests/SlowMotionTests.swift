import AVFoundation
import CoreML
import Foundation
import Testing
@testable import OpenCut

private func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-9) -> Bool { abs(a - b) < tolerance }

private func video(_ name: String = "a.mov", duration: Double = 10) -> MediaRef {
    MediaRef(fileName: name, kind: .video, width: 1920, height: 1080, duration: duration, hasAudio: true)
}

// MARK: - Frame schedule

@Suite("Slow motion: plan")
struct SlowMotionPlanTests {
    @Test func framesBetweenTwoOriginalsAreEvenlySpaced() {
        let frames = InterpolationPlan.between(1, 1.1, factor: 4)
        #expect(frames.count == 3)
        #expect(frames.map { $0.timestep } == [0.25, 0.5, 0.75])
        #expect(near(frames[0].time, 1.025) && near(frames[1].time, 1.05) && near(frames[2].time, 1.075))
        #expect(frames.allSatisfy { !$0.isOriginal })
        #expect(InterpolationPlan.between(1, 1.1, factor: 1).isEmpty)
        #expect(InterpolationPlan.between(1, 1, factor: 2).isEmpty)
    }

    @Test(arguments: [2, 4, 8])
    func scheduleKeepsOriginalsAndMultipliesFrames(factor: Int) {
        let times = (0 ..< 30).map { Double($0) / 30 }
        let frames = InterpolationPlan.schedule(frameTimes: times, factor: factor)
        #expect(frames.count == InterpolationPlan.expectedFrameCount(sourceFrames: 30, factor: factor))
        #expect(frames.count == 29 * factor + 1)
        let originals = frames.filter { $0.isOriginal }
        #expect(originals.map { $0.time } == times)
        // Strictly increasing, one output frame every 1/(30 × factor) s.
        for index in 1 ..< frames.count {
            #expect(near(frames[index].time - frames[index - 1].time, 1 / (30 * Double(factor)), 1e-9))
        }
        // The last frame is the last original: the file is as long as the source part.
        #expect(frames.last?.time == times.last)
    }

    @Test func counts() {
        #expect(InterpolationPlan.expectedFrameCount(sourceFrames: 10, factor: 2) == 19)
        #expect(InterpolationPlan.expectedFrameCount(sourceFrames: 1, factor: 8) == 1)
        #expect(InterpolationPlan.expectedFrameCount(sourceFrames: 0, factor: 8) == 0)
        #expect(InterpolationPlan.sourceFrameCount(frameRate: 30, duration: 2) == 60)
        #expect(InterpolationPlan.sourceFrameCount(frameRate: 29.97, duration: 1) == 30)
        #expect(InterpolationPlan.sourceFrameCount(frameRate: 0, duration: 1) == 0)
        #expect(InterpolationPlan.outputFrameRate(sourceFrameRate: 30, factor: 8) == 240)
        #expect(InterpolationPlan.outputFrameRate(sourceFrameRate: 240, factor: 8) > InterpolationPlan.maxOutputFrameRate)
        #expect(InterpolationPlan.outputFrameRate(sourceFrameRate: 120, factor: 8) <= InterpolationPlan.maxOutputFrameRate)
    }

    @Test func speeds() {
        #expect(InterpolationPlan.factors == [2, 4, 8])
        #expect(InterpolationPlan.factors.map { InterpolationPlan.speedLabel(factor: $0) } == ["0.5x", "0.25x", "0.125x"])
        #expect(InterpolationPlan.slowedSpeed(1, factor: 4) == 0.25)
        #expect(InterpolationPlan.slowedSpeed(2, factor: 2) == 1)
        #expect(InterpolationPlan.canSlow(speed: 1, factor: 8))
        #expect(InterpolationPlan.canSlow(speed: 0.5, factor: 4))
        #expect(!InterpolationPlan.canSlow(speed: 0.5, factor: 8))
        #expect(InterpolationPlan.canSlow(speed: 0.8, factor: 8))
    }

    @Test func outputTimesDivideCommonFrameDurationsExactly() {
        // 1/30 s split in 8, 1001/30000 s split in 8, 1/25 s split in 4: whole units of the time scale.
        let cases: [(seconds: Double, factor: Int)] = [(1.0 / 30, 8), (1001.0 / 30000, 8), (1.0 / 25, 4), (1.0 / 24, 8), (1.0 / 60, 8)]
        for (seconds, factor) in cases {
            let step = SlowMotionRenderer.outputTime(seconds / Double(factor))
            #expect(near(step.seconds * Double(factor), seconds, 1e-7))
        }
        #expect(SlowMotionRenderer.outputTime(-0.001) == .zero)
    }
}

// MARK: - Checks and the edit

@Suite("Slow motion: checks and edit")
struct SlowMotionEditTests {
    @Test func checks() {
        let clip = Clip(media: video(), sourceDuration: 5)
        #expect(SlowMotionProblem.check(clip: nil, factor: 2, hasModel: true) == .notVideo)
        let photo = Clip(media: MediaRef(fileName: "p.jpg", kind: .photo, width: 10, height: 10, duration: 0, hasAudio: false),
                         sourceDuration: 3)
        #expect(SlowMotionProblem.check(clip: photo, factor: 2, hasModel: true) == .notVideo)
        #expect(SlowMotionProblem.check(clip: Clip.gap(duration: 2), factor: 2, hasModel: true) == .notVideo)
        #expect(SlowMotionProblem.check(clip: clip, factor: 2, hasModel: false) == .noModel)
        #expect(SlowMotionProblem.check(clip: clip, factor: 8, hasModel: true) == nil)
        var slow = clip
        slow.speed = 0.5
        #expect(SlowMotionProblem.check(clip: slow, factor: 8, hasModel: true) == .tooSlow)
        #expect(SlowMotionProblem.check(clip: slow, factor: 4, hasModel: true) == nil)
        #expect(SlowMotionProblem.noModel.message.contains("RIFE"))
    }

    @Test func applyReplacesTheMediaAndSlowsTheClip() {
        var clip = Clip(media: video(), sourceStart: 2, sourceDuration: 3)
        clip.keyframes = [Keyframe(time: 1, transform: Transform(), opacity: 1)]
        clip.stabilization = ClipStabilization(start: 2.5, rate: 10, zoom: 1.1, corrections: [])
        clip.faceBlur = FaceBlur(faces: [FaceTrack(samples: [FaceSample(time: 3), FaceSample(time: 4.5)])])
        var project = Project(name: "Slow")
        project.clips = [clip, Clip(media: video("b.mov"), sourceDuration: 2)]
        var slowed = video("slow.mov", duration: 3.0001)
        slowed.displayName = "Câmera lenta 4×"

        project.applySlowMotion(clip.id, media: slowed, factor: 4)

        let result = project.clips[0]
        #expect(result.media == slowed)
        #expect(result.sourceStart == 0)
        #expect(result.sourceDuration == 3)
        #expect(result.speed == 0.25)
        #expect(near(result.duration, 12))
        #expect(result.keyframes.map { $0.time } == [4])
        #expect(result.stabilization.map { near($0.start, 0.5) } == true)
        #expect(result.faceBlur?.faces.first?.samples.map { $0.time } == [1, 2.5])
        #expect(project.clips[1].media.fileName == "b.mov")
        #expect(near(Timeline.duration(of: project), 14))
    }

    @Test func applyKeepsTheSourceLengthWhenTheFileIsShorter() {
        let clip = Clip(media: video(), sourceStart: 1, sourceDuration: 2)
        var project = Project(name: "Slow")
        project.clips = [clip]
        project.applySlowMotion(clip.id, media: video("slow.mov", duration: 1.98), factor: 2)
        #expect(project.clips[0].sourceDuration == 1.98)
        #expect(project.clips[0].speed == 0.5)
    }

    @Test func applyWorksOnOverlayClips() {
        var project = Project(name: "Slow")
        project.clips = [Clip(media: video("base.mov"), sourceDuration: 10)]
        let overlay = Clip(media: video(), sourceStart: 4, sourceDuration: 2)
        let id = project.addOverlay(.clip(overlay), at: 1)
        project.applySlowMotion(id, media: video("slow.mov", duration: 2), factor: 2)
        let result = project.clip(id)
        #expect(result?.media.fileName == "slow.mov")
        #expect(result?.sourceStart == 0)
        #expect(result?.speed == 0.5)
        #expect(result.map { near($0.duration, 4) } == true)
    }
}

// MARK: - Model size

@Suite("Slow motion: model size")
struct InterpolationSizingTests {
    private let flexible = InterpolationShape.range(width: 64 ... 2048, height: 64 ... 2048)

    @Test func flexibleModelsTakeTheFramePaddedToMultiplesOf64() {
        let hd = InterpolationSizing.layout(frame: PixelSize(width: 1920, height: 1080), shape: flexible)
        #expect(hd == ProcessingLayout(frame: PixelSize(width: 1920, height: 1080), content: PixelSize(width: 1920, height: 1080),
                                       tensor: PixelSize(width: 1920, height: 1088)))
        #expect(hd?.needsScaling == false)
        let small = InterpolationSizing.layout(frame: PixelSize(width: 128, height: 96), shape: flexible)
        #expect(small?.tensor == PixelSize(width: 128, height: 128))
        let portrait = InterpolationSizing.layout(frame: PixelSize(width: 1080, height: 1920), shape: flexible)
        #expect(portrait?.tensor == PixelSize(width: 1088, height: 1920))
    }

    @Test func framesAboveTheLimitAreScaledDownWithTheirShape() {
        let layout = InterpolationSizing.layout(frame: PixelSize(width: 4096, height: 1024), shape: flexible)
        #expect(layout?.content == PixelSize(width: 2048, height: 512))
        #expect(layout?.tensor == PixelSize(width: 2048, height: 512))
        #expect(layout?.needsScaling == true)
    }

    @Test func minimumAndInvalidRanges() {
        let large = InterpolationShape.range(width: 256 ... 2048, height: 256 ... 2048)
        let layout = InterpolationSizing.layout(frame: PixelSize(width: 128, height: 96), shape: large)
        #expect(layout?.content == PixelSize(width: 128, height: 96))
        #expect(layout?.tensor == PixelSize(width: 256, height: 256))
        // No multiple of 64 inside 100...120.
        let none = InterpolationShape.range(width: 100 ... 120, height: 64 ... 2048)
        #expect(InterpolationSizing.layout(frame: PixelSize(width: 128, height: 96), shape: none) == nil)
        #expect(InterpolationSizing.layout(frame: PixelSize(width: 0, height: 96), shape: flexible) == nil)
        // "No limit" is read as the largest size.
        let open = InterpolationShape.range(width: 64 ... Int.max, height: 64 ... Int.max)
        #expect(InterpolationSizing.layout(frame: PixelSize(width: 1920, height: 1080), shape: open)?.tensor
            == PixelSize(width: 1920, height: 1088))
    }

    @Test func fixedSizesPreferTheLeastScalingThenTheLeastPadding() {
        let sizes = InterpolationShape.sizes([PixelSize(width: 512, height: 512), PixelSize(width: 1024, height: 576),
                                              PixelSize(width: 1920, height: 1088)])
        let hd = InterpolationSizing.layout(frame: PixelSize(width: 1920, height: 1080), shape: sizes)
        #expect(hd?.tensor == PixelSize(width: 1920, height: 1088))
        #expect(hd?.content == PixelSize(width: 1920, height: 1080))
        let small = InterpolationSizing.layout(frame: PixelSize(width: 640, height: 360), shape: sizes)
        #expect(small?.tensor == PixelSize(width: 1024, height: 576))
        #expect(small?.needsScaling == false)
        let tiny = InterpolationShape.sizes([PixelSize(width: 256, height: 256), PixelSize(width: 512, height: 288)])
        let scaled = InterpolationSizing.layout(frame: PixelSize(width: 1920, height: 1080), shape: tiny)
        #expect(scaled?.tensor == PixelSize(width: 512, height: 288))
        #expect(scaled?.content == PixelSize(width: 512, height: 288))
        #expect(InterpolationSizing.layout(frame: PixelSize(width: 640, height: 360), shape: .sizes([])) == nil)
    }

    @Test func rounding() {
        #expect(InterpolationSizing.roundUp(1080) == 1088)
        #expect(InterpolationSizing.roundUp(1088) == 1088)
        #expect(InterpolationSizing.roundUp(0) == 64)
        #expect(InterpolationSizing.roundDown(2047) == 1984)
        #expect(InterpolationSizing.fitted(PixelSize(width: 100, height: 50), into: PixelSize(width: 400, height: 400))
            == PixelSize(width: 100, height: 50))
    }
}

// MARK: - Tensors

@Suite("Slow motion: tensors")
struct TensorPackingTests {
    /// A 3 × 2 BGRA picture: pixel (x, y) has blue 10x+y, green 100+x, red 200+y.
    private let width = 3
    private let height = 2
    private var pixels: [UInt8] {
        var bytes: [UInt8] = []
        for y in 0 ..< height {
            for x in 0 ..< width {
                bytes += [UInt8(10 * x + y), UInt8(100 + x), UInt8(200 + y), 255]
            }
        }
        return bytes
    }

    private func pack(tensor: PixelSize, strides: TensorStrides, count: Int) -> [Float] {
        var floats = [Float](repeating: -1, count: count)
        let source = pixels
        source.withUnsafeBytes { bytes in
            floats.withUnsafeMutableBufferPointer { buffer in
                TensorPacking.pack(bgra: bytes.baseAddress!, bytesPerRow: width * 4, width: width, height: height,
                                   into: buffer.baseAddress!, tensor: tensor, strides: strides)
            }
        }
        return floats
    }

    @Test func packWritesRGBPlanesAndRepeatsTheEdges() {
        let tensor = PixelSize(width: 4, height: 4)
        let floats = pack(tensor: tensor, strides: .contiguous(width: 4, height: 4), count: 48)
        func value(_ channel: Int, _ x: Int, _ y: Int) -> Float { floats[channel * 16 + y * 4 + x] }
        #expect(abs(value(0, 0, 0) - Float(200) / 255) < 1e-5)
        #expect(abs(value(0, 0, 1) - Float(201) / 255) < 1e-5)
        #expect(abs(value(1, 2, 0) - Float(102) / 255) < 1e-5)
        #expect(abs(value(2, 1, 1) - Float(11) / 255) < 1e-5)
        // Right of the picture: the last column again; below it: the last row again.
        #expect(value(1, 3, 0) == value(1, 2, 0))
        #expect(value(2, 3, 3) == value(2, 2, 1))
        #expect(value(0, 1, 3) == value(0, 1, 1))
        #expect(!floats.contains(-1))
    }

    @Test func unpackRestoresThePicture() {
        let tensor = PixelSize(width: 4, height: 4)
        let strides = TensorStrides.contiguous(width: 4, height: 4)
        let floats = pack(tensor: tensor, strides: strides, count: 48)
        var restored = [UInt8](repeating: 0, count: width * height * 4)
        floats.withUnsafeBufferPointer { source in
            restored.withUnsafeMutableBytes { bytes in
                TensorPacking.unpack(source.baseAddress!, strides: strides, into: bytes.baseAddress!,
                                     bytesPerRow: width * 4, width: width, height: height)
            }
        }
        #expect(restored == pixels)
    }

    @Test func stridedTensorsAreHonoured() {
        // Rows padded to 8 elements, channels 40 apart (as Core ML may lay out outputs).
        let strides = TensorStrides(channel: 40, row: 8, column: 1)
        let floats = pack(tensor: PixelSize(width: 4, height: 4), strides: strides, count: 120)
        #expect(abs(floats[0] - Float(200) / 255) < 1e-5)
        #expect(abs(floats[40 + 8 + 2] - Float(102) / 255) < 1e-5)
        #expect(floats[4] == -1) // padding of the row is left alone
        var restored = [UInt8](repeating: 0, count: width * height * 4)
        floats.withUnsafeBufferPointer { source in
            restored.withUnsafeMutableBytes { bytes in
                TensorPacking.unpack(source.baseAddress!, strides: strides, into: bytes.baseAddress!,
                                     bytesPerRow: width * 4, width: width, height: height)
            }
        }
        #expect(restored == pixels)
    }

    @Test func halfPrecisionOutputs() {
        #expect(HalfFloat.float(fromBits: 0x3C00) == 1)
        #expect(HalfFloat.float(fromBits: 0x3800) == 0.5)
        #expect(HalfFloat.float(fromBits: 0xC000) == -2)
        #expect(HalfFloat.float(fromBits: 0x0000) == 0)
        #expect(HalfFloat.float(fromBits: 0x0001) == Float(bitPattern: 0x3380_0000))
        #expect(HalfFloat.float(fromBits: 0x7BFF) == 65504)
        #expect(HalfFloat.float(fromBits: 0x7C00) == .infinity)
        #expect(HalfFloat.float(fromBits: 0x7E00).isNaN)
        // One pixel, planes of one element: red 1, green 0.5, blue 0.
        let half: [UInt16] = [0x3C00, 0x3800, 0x0000]
        var pixel = [UInt8](repeating: 0, count: 4)
        half.withUnsafeBufferPointer { source in
            pixel.withUnsafeMutableBytes { bytes in
                TensorPacking.unpack(halfBits: source.baseAddress!, strides: .contiguous(width: 1, height: 1),
                                     into: bytes.baseAddress!, bytesPerRow: 4, width: 1, height: 1)
            }
        }
        #expect(pixel == [0, 128, 255, 255])
    }

    @Test func bytesAreClamped() {
        #expect(TensorPacking.byte(-0.5) == 0)
        #expect(TensorPacking.byte(.nan) == 0)
        #expect(TensorPacking.byte(1.5) == 255)
        #expect(TensorPacking.byte(0.5) == 128)
    }
}

// MARK: - Editor

@Suite("Slow motion: editor", .serialized)
@MainActor
struct SlowMotionEditorTests {
    @Test func applyIsOneUndoStep() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("slowmo-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let store = ProjectStore(documents: base)
        var project = try store.create()
        let clip = Clip(media: video(), sourceStart: 1, sourceDuration: 4)
        project.clips = [clip]
        try store.save(project)
        let model = EditorModel(project: project, store: store, permissions: FakePermissions())
        model.selection = .clip(clip.id)

        model.applySlowMotion(video("slow.mov", duration: 4), factor: 8, to: clip.id)
        #expect(model.project.clips[0].media.fileName == "slow.mov")
        #expect(model.project.clips[0].speed == 0.125)
        #expect(model.toast != nil)
        model.undo()
        #expect(model.project.clips[0] == clip)
        #expect(!model.canUndo)
    }

    @Test func photosAreRefusedWithAMessage() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("slowmo-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let store = ProjectStore(documents: base)
        var project = try store.create()
        project.clips = [Clip(media: MediaRef(fileName: "p.jpg", kind: .photo, width: 10, height: 10, duration: 0, hasAudio: false),
                              sourceDuration: 3)]
        try store.save(project)
        let model = EditorModel(project: project, store: store, permissions: FakePermissions())
        model.selection = .clip(project.clips[0].id)
        model.smoothSlowMotion(factor: 2)
        #expect(model.toast == SlowMotionProblem.notVideo.message)
        #expect(model.slowMotionTask == nil)
        #expect(!model.canUndo)
    }
}

// MARK: - End to end with the tiny test model

private final class SlowMotionBundleAnchor {}

/// The TinyBlend test pack (`img0 × (1 − t) + img1 × t`): in the test bundle, or next to this file.
private func tinyBlendPack() -> URL? {
    var candidates: [URL] = []
    if let resources = Bundle(for: SlowMotionBundleAnchor.self).resourceURL {
        candidates.append(resources.appendingPathComponent("ModelPacks/TinyBlend.opencutmodel"))
        candidates.append(resources.appendingPathComponent("Fixtures/ModelPacks/TinyBlend.opencutmodel"))
        candidates.append(resources.appendingPathComponent("TinyBlend.opencutmodel"))
    }
    candidates.append(URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("Fixtures/ModelPacks/TinyBlend.opencutmodel"))
    return candidates.first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("manifest.json").path) }
}

private func tinyBlendModel() async throws -> InstalledModel {
    let pack = try #require(tinyBlendPack(), "TinyBlend.opencutmodel fixture not found")
    let manifest = try JSONDecoder().decode(ModelPackManifest.self, from: Data(contentsOf: pack.appendingPathComponent("manifest.json")))
    let compiled = try await MLModel.compileModel(at: pack.appendingPathComponent(manifest.model))
    return InstalledModel(manifest: manifest, compiledURL: compiled, licenceText: "MIT (test fixture)")
}

/// A grey BGRA buffer.
private func greyBuffer(_ value: UInt8, width: Int, height: Int) throws -> CVPixelBuffer {
    var buffer: CVPixelBuffer?
    let attributes: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
    CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &buffer)
    let pixels = try #require(buffer)
    CVPixelBufferLockBaseAddress(pixels, [])
    let base = try #require(CVPixelBufferGetBaseAddress(pixels)).assumingMemoryBound(to: UInt8.self)
    let rowBytes = CVPixelBufferGetBytesPerRow(pixels)
    for y in 0 ..< height {
        for x in 0 ..< width {
            let offset = y * rowBytes + x * 4
            base[offset] = value
            base[offset + 1] = value
            base[offset + 2] = value
            base[offset + 3] = 255
        }
    }
    CVPixelBufferUnlockBaseAddress(pixels, [])
    return pixels
}

/// The colour (blue channel) at the centre of a BGRA buffer.
private func centre(_ buffer: CVPixelBuffer) -> Int {
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { return -1 }
    let offset = (CVPixelBufferGetHeight(buffer) / 2) * CVPixelBufferGetBytesPerRow(buffer) + (CVPixelBufferGetWidth(buffer) / 2) * 4
    return Int(base.assumingMemoryBound(to: UInt8.self)[offset])
}

/// Writes a 128 × 96 H.264 video at 10 fps whose frame `i` is grey 40 + 20i.
private func makeRamp(at url: URL, frames: Int) async throws {
    let width = 128
    let height = 96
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
    for frame in 0 ..< frames {
        let pixels = try greyBuffer(UInt8(40 + 20 * frame), width: width, height: height)
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
        let appended = adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10))
        #expect(appended)
    }
    input.markAsFinished()
    writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frames), timescale: 10))
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
        writer.finishWriting { continuation.resume() }
    }
    #expect(writer.status == .completed)
}

/// Every frame of a video: time and centre grey level.
private func readFrames(_ url: URL) async throws -> [(time: Double, grey: Int)] {
    let asset = AVURLAsset(url: url)
    let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
    ])
    reader.add(output)
    let started = reader.startReading()
    #expect(started)
    var frames: [(time: Double, grey: Int)] = []
    while let sample = output.copyNextSampleBuffer() {
        guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
        frames.append((time: CMSampleBufferGetPresentationTimeStamp(sample).seconds, grey: centre(buffer)))
    }
    return frames
}

@Suite("Slow motion: rendering with the test model", .serialized)
struct SlowMotionRenderTests {
    @Test func theInterpolatorBlendsWithTheTimestep() async throws {
        let installed = try await tinyBlendModel()
        let interpolator = try FrameInterpolator(model: installed, frame: PixelSize(width: 128, height: 96))
        #expect(interpolator.layout.tensor.width % 64 == 0 && interpolator.layout.tensor.height % 64 == 0)
        #expect(interpolator.layout.content == PixelSize(width: 128, height: 96))
        var pool: CVPixelBufferPool?
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: 128,
            kCVPixelBufferHeightKey as String: 96,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ]
        CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &pool)
        let black = try greyBuffer(0, width: 128, height: 96)
        let light = try greyBuffer(200, width: 128, height: 96)
        let bufferPool = try #require(pool)
        let frames = try interpolator.interpolate(black, light, timesteps: [0.25, 0.5], pool: bufferPool)
        #expect(frames.count == 2)
        #expect(abs(centre(frames[0]) - 50) <= 2)
        #expect(abs(centre(frames[1]) - 100) <= 2)
    }

    @Test(arguments: [2, 4])
    func renderedFileHasFactorTimesTheFramesOverTheSameSpan(factor: Int) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("slowmo-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("ramp.mov")
        try await makeRamp(at: source, frames: 10)
        let installed = try await tinyBlendModel()

        let ref = try await SlowMotionRenderer.render(source, start: 0, duration: 1, factor: factor, model: installed,
                                                      into: folder.appendingPathComponent("Media"), progress: { _ in })

        #expect(ref.kind == .video)
        #expect(!ref.hasAudio)
        #expect(ref.width == 128 && ref.height == 96)
        // The same span as the source part; the clip then plays it `factor` times slower.
        #expect(abs(ref.duration - 1) < 0.05)
        let frames = try await readFrames(folder.appendingPathComponent("Media").appendingPathComponent(ref.fileName))
        #expect(frames.count == InterpolationPlan.expectedFrameCount(sourceFrames: 10, factor: factor))
        // Made frames sit between their originals: halfway from grey 40 to 60 is 50.
        if frames.count > factor {
            #expect(abs(frames[factor].grey - 60) <= 6)
            #expect(abs(frames[factor / 2].grey - 50) <= 6)
            #expect(abs(frames[factor / 2].time - 0.05) < 0.002)
        }
        // No leftover files: just the result.
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("Media").path)
        #expect(files == [ref.fileName])
    }

    @Test func soundIsCopiedIntoTheSlowedFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("slowmo-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let pictures = folder.appendingPathComponent("ramp.mov")
        try await makeRamp(at: pictures, frames: 10)
        // A one-second tone, muxed with the pictures into one file.
        let toneURL = folder.appendingPathComponent("tone.caf")
        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44_100, channels: 1, interleaved: false))
        do {
            let file = try AVAudioFile(forWriting: toneURL, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100))
            buffer.frameLength = 44_100
            let samples = try #require(buffer.floatChannelData?[0])
            for index in 0 ..< 44_100 { samples[index] = 0.3 * sin(Float(index) * 2 * .pi * 440 / 44_100) }
            try file.write(from: buffer)
        }
        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: pictures)
        let audioAsset = AVURLAsset(url: toneURL)
        let videoTrack = try #require(try await videoAsset.loadTracks(withMediaType: .video).first)
        let audioTrack = try #require(try await audioAsset.loadTracks(withMediaType: .audio).first)
        let range = CMTimeRange(start: .zero, duration: CMTime(value: 1, timescale: 1))
        try composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)?
            .insertTimeRange(range, of: videoTrack, at: .zero)
        try composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)?
            .insertTimeRange(range, of: audioTrack, at: .zero)
        let session = try #require(AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality))
        let source = folder.appendingPathComponent("clip.mov")
        try await session.export(to: source, as: .mov)
        let installed = try await tinyBlendModel()

        let ref = try await SlowMotionRenderer.render(source, start: 0.2, duration: 0.6, factor: 2, model: installed,
                                                      into: folder.appendingPathComponent("Media"), progress: { _ in })

        #expect(ref.hasAudio)
        #expect(abs(ref.duration - 0.6) < 0.06)
    }

    @Test func cancellingLeavesNoFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("slowmo-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("ramp.mov")
        try await makeRamp(at: source, frames: 10)
        let installed = try await tinyBlendModel()
        let media = folder.appendingPathComponent("Media")
        let task = Task {
            try await SlowMotionRenderer.render(source, start: 0, duration: 1, factor: 8, model: installed, into: media,
                                                progress: { _ in })
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: media.path)) ?? []
        #expect(files.isEmpty)
    }
}

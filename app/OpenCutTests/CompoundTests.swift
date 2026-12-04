import AVFoundation
import CoreImage
import Testing
@testable import OpenCut

private func video(_ name: String, duration: Double = 2) -> MediaRef {
    MediaRef(fileName: name, kind: .video, width: 128, height: 96, duration: duration, hasAudio: true)
}

private func clip(_ name: String, seconds: Double = 2) -> Clip {
    Clip(media: video(name, duration: seconds), sourceDuration: seconds)
}

private struct CouldNotGroup: Error {}

private func mustGroup(_ project: inout Project, _ ids: [UUID]) throws -> UUID {
    guard let id = project.group(ids) else { throw CouldNotGroup() }
    return id
}

private func threeClips() -> Project {
    var project = Project(name: "Grupo")
    var a = clip("a.mov")
    a.transitionOut = ClipTransition(kind: .dissolve, duration: 0.5)
    var b = clip("b.mov")
    b.transitionOut = ClipTransition(kind: .dissolve, duration: 0.5)
    project.clips = [a, b, clip("c.mov")]
    return project
}

@Suite("Compound clips: model")
@MainActor
struct CompoundModelTests {
    @Test func groupingKeepsPlaceAndLength() throws {
        var project = threeClips()
        let before = Timeline.starts(of: project.clips)
        let total = Timeline.mainDuration(of: project.clips)
        let ids = project.clips.prefix(2).map(\.id)
        let id = try mustGroup(&project, ids)
        #expect(project.clips.count == 2)
        #expect(project.clips[0].id == id)
        #expect(project.clips[0].isCompound)
        #expect(project.clips[0].compound?.clips.map(\.id) == ids)
        let after = Timeline.starts(of: project.clips)
        #expect(abs(after[0] - before[0]) < 1e-9)
        #expect(abs(after[1] - before[2]) < 1e-9)
        #expect(abs(Timeline.mainDuration(of: project.clips) - total) < 1e-9)
        // The transition after the last grouped clip moved to the compound.
        #expect(project.clips[0].transitionOut?.duration == 0.5)
        #expect(project.clips[0].compound?.clips.last?.transitionOut == nil)
        #expect(project.clips[0].media.width == 128 && project.clips[0].media.hasAudio)
    }

    @Test func groupingRefusesWhatCannotBeGrouped() {
        var project = threeClips()
        let original = project
        let ids = project.clips.map(\.id)
        #expect(project.group([ids[0]]) == nil)
        #expect(project.group([ids[0], ids[2]]) == nil, "not contiguous")
        #expect(project.group([ids[0], ids[0]]) == nil)
        #expect(project.group([ids[0], UUID()]) == nil)
        #expect(project == original)
        var overlay = original
        overlay.addOverlay(.clip(clip("o.mov")), at: 0)
        let overlayID = overlay.overlays[0].id
        #expect(overlay.group([ids[0], overlayID]) == nil, "overlays are not main-track clips")
        // A compound is not grouped again.
        _ = project.group([ids[0], ids[1]])
        #expect(project.group(project.clips.map(\.id)) == nil)
    }

    @Test func ungroupingBringsTheClipsBack() throws {
        var project = threeClips()
        let original = project
        let id = try mustGroup(&project, project.clips.prefix(2).map(\.id))
        #expect(project.ungroup(id) == original.clips.prefix(2).map(\.id))
        #expect(project.clips == original.clips)
        #expect(project.ungroup(UUID()) == nil)
        #expect(project.ungroup(project.clips[0].id) == nil, "an ordinary clip is not a compound")
    }

    @Test func ungroupingPassesVolumeAndMuteOn() throws {
        var project = threeClips()
        let id = try mustGroup(&project, project.clips.prefix(2).map(\.id))
        project.updateClip(id) {
            $0.volume = 0.5
            $0.fadeIn = 0.4
            $0.filter = FilterSetting(id: "mono")
        }
        #expect(project.clips[0].hasOwnLook)
        project.ungroup(id)
        #expect(project.clips[0].volume == 0.5 && project.clips[1].volume == 0.5)
        #expect(project.clips[0].fadeIn == 0.4)
        #expect(project.clips[0].filter == nil, "the group's look is dropped")
    }

    @Test func splitTrimAndSpeedLeaveACompoundAlone() throws {
        var project = threeClips()
        let id = try mustGroup(&project, project.clips.prefix(2).map(\.id))
        let original = project
        #expect(project.splitClip(at: 1) == nil)
        project.trimClip(id, sourceStart: 0.5, sourceDuration: 1)
        project.setSpeed(id, 2)
        #expect(project == original)
        #expect(project.extractAudio(fromClip: id) == nil)
    }

    @Test func mediaFilesIncludeTheInnerClips() throws {
        var project = threeClips()
        project.clips[1].media.fileName = "b.mov"
        _ = project.group(project.clips.prefix(2).map(\.id))
        #expect(Set(project.allMedia.map(\.fileName)) == ["a.mov", "b.mov", "c.mov"])
        #expect(ProjectStore.usedMedia(of: project) == ["a.mov", "b.mov", "c.mov"])
        #expect(ClipboardContent.clip(project.clips[0]).mediaFiles == ["a.mov", "b.mov"])
        #expect(ProjectStore.summary(of: project).cover?.fileName == "a.mov")
    }

    @Test func aCompoundSurvivesSavingAndOldFilesStayReadable() throws {
        var project = threeClips()
        let id = try mustGroup(&project, project.clips.prefix(2).map(\.id))
        project.updateClip(id) { $0.adjust.contrast = 0.3 }
        let data = try ProjectStore.encode(project)
        #expect(try ProjectStore.decode(data).clips == project.clips)
        // A clip written before compound clips existed has no `compound` key.
        let old = #"{"name": "x", "clips": [{"media": {"fileName": "a.mov", "kind": "video"}, "sourceDuration": 2}]}"#
        let decoded = try ProjectStore.decode(Data(old.utf8))
        #expect(decoded.clips[0].compound == nil && !decoded.clips[0].isCompound)
    }

    @Test func editingInsideAndMergingBackRecomputesTheLength() throws {
        var project = threeClips()
        let id = try mustGroup(&project, project.clips.prefix(2).map(\.id))
        var view = try #require(project.compoundView(of: id))
        #expect(view.clips.count == 2 && view.overlays.isEmpty && view.audio.isEmpty)
        let cutting = view.clips[1].id
        view.deleteClip(cutting)
        let merged = project.mergingCompoundEdit(view, clipID: id)
        #expect(merged.clips[0].compound?.clips.count == 1)
        #expect(abs(merged.clips[0].duration - 2) < 1e-9)
        #expect(merged.clips.count == 2)
        // Emptying the group removes it.
        var empty = view
        empty.clips = []
        #expect(project.mergingCompoundEdit(empty, clipID: id).clips.count == 1)
    }
}

@Suite("Compound clips: editor", .serialized)
@MainActor
struct CompoundEditorTests {
    private func makeModel() throws -> (EditorModel, URL) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("compound-\(UUID().uuidString)")
        let store = ProjectStore(documents: base)
        var project = try store.create()
        project.clips = threeClips().clips
        try store.save(project)
        return (EditorModel(project: project, store: store, permissions: FakePermissions()), base)
    }

    @Test func groupAndUngroupAreOneUndoStepEach() throws {
        let (model, base) = try makeModel()
        defer { try? FileManager.default.removeItem(at: base) }
        let ids = model.project.clips.map(\.id)
        model.setMultiSelect(true)
        model.select(.clip(ids[0]))
        #expect(!model.canGroupPicked)
        model.select(.clip(ids[1]))
        #expect(model.canGroupPicked)
        model.groupPicked()
        #expect(model.project.clips.count == 2)
        #expect(!model.multiSelect)
        #expect(model.selection == .clip(ids[0]) || model.selectedClip?.isCompound == true)
        model.ungroupSelected()
        #expect(model.project.clips.map(\.id) == ids)
        model.undo()
        #expect(model.project.clips.count == 2)
        model.undo()
        #expect(model.project.clips.map(\.id) == ids)
    }

    @Test func enteringAndLeavingAGroupKeepsItsOwnHistory() throws {
        let (model, base) = try makeModel()
        defer { try? FileManager.default.removeItem(at: base) }
        let ids = model.project.clips.map(\.id)
        var id: UUID?
        model.edit { id = $0.group([ids[0], ids[1]]) }
        let groupID = try #require(id)
        model.selection = .clip(groupID)
        model.enterCompound()
        #expect(model.isEditingCompound)
        #expect(model.project.clips.map(\.id) == [ids[0], ids[1]])
        #expect(!model.canUndo, "the group starts with a fresh history")
        // Edits inside.
        model.edit { $0.deleteClip(ids[1]) }
        #expect(model.project.clips.count == 1 && model.canUndo)
        model.undo()
        #expect(model.project.clips.count == 2)
        model.edit { $0.deleteClip(ids[1]) }
        // Texts and sound stay outside a group.
        model.edit { $0.addOverlay(.text(TextItem(text: "x")), at: 0) }
        #expect(model.project.overlays.isEmpty && model.toast != nil)
        // The whole project is what is saved.
        #expect(model.fullProject.clips.count == 2)
        #expect(model.fullProject.clips[0].compound?.clips.count == 1)
        model.exitCompound()
        #expect(!model.isEditingCompound)
        #expect(model.project.clips.count == 2)
        #expect(model.project.clips[0].compound?.clips.count == 1)
        #expect(abs(model.project.clips[0].duration - 2) < 1e-9)
        #expect(model.selection == .clip(groupID))
        // All the inner edits are one step back.
        model.undo()
        #expect(model.project.clips[0].compound?.clips.count == 2)
        model.undo()
        #expect(model.project.clips.map(\.id) == ids)
    }

    @Test func leavingWithoutChangesLeavesNoUndoStep() throws {
        let (model, base) = try makeModel()
        defer { try? FileManager.default.removeItem(at: base) }
        let ids = model.project.clips.map(\.id)
        model.edit { $0.group([ids[0], ids[1]]) }
        model.undo()
        model.redo()
        let groupID = model.project.clips[0].id
        model.selection = .clip(groupID)
        model.enterCompound()
        model.exitCompound()
        model.undo()
        #expect(model.project.clips.map(\.id) == ids, "one undo reverts the grouping, not an empty visit")
    }
}

// MARK: - Rendering

private func makeVideo(at url: URL, seconds: Int, blue: UInt8, green: UInt8, red: UInt8) async throws {
    let width = 128
    let height = 96
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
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
}

private func centre(_ image: CGImage) -> (Int, Int, Int) {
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

private final class Grabber: @unchecked Sendable {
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

@Suite("Compound clips: rendering", .serialized)
@MainActor
struct CompoundRenderTests {
    let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("compound-render-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// Red, blue and green clips of 2 s with dissolves between them.
    private func flatProject() async throws -> Project {
        let colors: [(String, UInt8, UInt8, UInt8)] = [("red.mov", 255, 0, 0), ("blue.mov", 0, 0, 255), ("green.mov", 0, 255, 0)]
        var clips: [Clip] = []
        for (name, r, g, b) in colors {
            try await makeVideo(at: folder.appendingPathComponent(name), seconds: 2, blue: b, green: g, red: r)
            var next = Clip(media: try await MediaImporter.probe(folder.appendingPathComponent(name), kind: .video), sourceDuration: 2)
            next.media.fileName = name
            next.transitionOut = ClipTransition(kind: .dissolve, duration: 0.5)
            clips.append(next)
        }
        clips[2].transitionOut = nil
        var project = Project(name: "Render")
        project.canvas = CanvasSettings(aspect: .r4x3, background: .color(.black))
        project.clips = clips
        return project
    }

    private func build(_ project: Project) async throws -> BuiltTimeline {
        let folder = folder
        return try await CompositionBuilder(mediaURL: { folder.appendingPathComponent($0) })
            .build(project, renderSize: CGSize(width: 160, height: 120), frameRate: 30)
    }

    /// The centre colour at `seconds`, asked for again until `accept` holds (a busy machine can deliver
    /// the first frames late and the compositor then draws black).
    private func settled(_ built: BuiltTimeline, at seconds: Double, accept: ((Int, Int, Int)) -> Bool) async throws -> (Int, Int, Int) {
        var last = (0, 0, 0)
        for attempt in 0 ..< 5 {
            if attempt > 0 { try await Task.sleep(for: .milliseconds(400 * attempt)) }
            last = centre(try await Grabber(built).image(at: seconds).image)
            if accept(last) { break }
        }
        return last
    }

    @Test func aCompoundDrawsTheSameFramesAsTheFlatClips() async throws {
        let flat = try await flatProject()
        var grouped = flat
        let id = try mustGroup(&grouped, flat.clips.prefix(2).map(\.id))
        #expect(grouped.clips[0].id == id)
        let flatBuilt = try await build(flat)
        let groupBuilt = try await build(grouped)
        #expect(abs(flatBuilt.duration - groupBuilt.duration) < 0.02)
        // 0.5 red, 1.75 red/blue dissolve inside the group, 2.5 blue, 3.25 blue/green dissolve into the next, 4.5 green.
        for seconds in [0.5, 1.75, 2.5, 3.25, 4.5] {
            let expected = try await settled(flatBuilt, at: seconds) { $0 != (0, 0, 0) }
            let actual = try await settled(groupBuilt, at: seconds) { abs($0.0 - expected.0) < 4 && abs($0.1 - expected.1) < 4 && abs($0.2 - expected.2) < 4 }
            #expect(abs(actual.0 - expected.0) < 4 && abs(actual.1 - expected.1) < 4 && abs(actual.2 - expected.2) < 4,
                    "at \(seconds) s: flat \(expected), group \(actual)")
        }
        let instruction = try #require(groupBuilt.videoComposition.instructions.first as? RenderInstruction)
        guard case .nested(let inner) = instruction.plan.main[0].source else {
            Issue.record("the compound is not drawn as a nested plan")
            return
        }
        #expect(inner.main.count == 2 && inner.main[1].transitionIn?.duration == 0.5)
    }

    @Test func theGroupsOwnLookAppliesToTheWholePicture() async throws {
        var project = try await flatProject()
        let id = try mustGroup(&project, project.clips.prefix(2).map(\.id))
        project.updateClip(id) { $0.filter = FilterSetting(id: "mono") }
        let built = try await build(project)
        // Red through a black-and-white filter is grey; the same at the blue part.
        for seconds in [0.5, 2.5] {
            let color = try await settled(built, at: seconds) { abs($0.0 - $0.2) < 12 && $0 != (0, 0, 0) }
            #expect(abs(color.0 - color.1) < 12 && abs(color.1 - color.2) < 12, "at \(seconds) s: \(color)")
        }
    }

    @Test func aGroupHasItsOwnTracksAndTheStructureSeesThem() async throws {
        var project = try await flatProject()
        let flatStructure = TimelineStructure(project: project)
        _ = project.group(project.clips.prefix(2).map(\.id))
        let built = try await build(project)
        // Blank + the group's pair + the pair the outer track opens for its second clip.
        #expect(built.composition.tracks(withMediaType: .video).count == 5)
        let structure = TimelineStructure(project: project)
        #expect(structure.spans.count == flatStructure.spans.count)
        #expect(structure.spans.map(\.file).sorted() == flatStructure.spans.map(\.file).sorted())
        #expect(structure.spans.map(\.start) == flatStructure.spans.map(\.start))
    }
}

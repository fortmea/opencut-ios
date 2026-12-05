import CoreGraphics
import Foundation
import Testing
@testable import OpenCut

private func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-6) -> Bool { abs(a - b) < tolerance }

private func videoClip(width: Double = 1920, height: Double = 1080, duration: Double = 10) -> Clip {
    Clip(media: MediaRef(fileName: "v-\(UUID().uuidString).mov", kind: .video, width: width, height: height, duration: duration,
                         hasAudio: false), sourceDuration: duration)
}

// MARK: - Shared geometry

@Suite("Vision: picture mapping")
struct PictureMappingTests {
    @Test func shownIsTheInverseOfTheTapMapping() {
        let crop = Crop(x: 0.1, y: 0.2, width: 0.6, height: 0.5)
        let source = CGPoint(x: 0.3, y: 0.45)
        for steps in -1 ... 4 {
            for flipH in [false, true] {
                for flipV in [false, true] {
                    let shown = PictureMapping.shown(fromSource: source, crop: crop, rotationSteps: steps, flipH: flipH, flipV: flipV)
                    #expect(PictureMapping.isInside(shown))
                    // With an identity transform on a canvas the picture fills, a tap at `shown` lands on `source`.
                    let back = Tracking.subjectPoint(tap: shown, state: MotionState(transform: .identity, opacity: 1), canvasAspect: 1,
                                                     fitWidth: 1, fitHeight: 1, crop: crop, rotationSteps: steps, flipH: flipH, flipV: flipV)
                    #expect(back.map { near(Double($0.x), 0.3) && near(Double($0.y), 0.45) } == true,
                            "steps \(steps) flipH \(flipH) flipV \(flipV)")
                }
            }
        }
    }

    @Test func pointsOutsideTheCropFallOutside() {
        let shown = PictureMapping.shown(fromSource: CGPoint(x: 0.05, y: 0.5), crop: Crop(x: 0.1, y: 0, width: 0.8, height: 1),
                                         rotationSteps: 0, flipH: false, flipV: false)
        #expect(!PictureMapping.isInside(shown))
    }

    @Test func fitFollowsCropAndTurns() {
        var clip = videoClip()
        let wide = PictureMapping.fit(of: clip, canvasAspect: 9.0 / 16)
        #expect(near(wide.width, 1) && near(wide.height, (9.0 / 16) / (16.0 / 9)))
        clip.rotationSteps = 1
        let turned = PictureMapping.fit(of: clip, canvasAspect: 9.0 / 16)
        #expect(near(turned.width, 1) && near(turned.height, 1))
    }

    @Test func sampleTimesStayInsideTheClipAndAreCapped() {
        let times = PictureMapping.sampleTimes(start: 2, duration: 4, rate: 5)
        #expect(times.first == 2)
        #expect(times.count == 21)
        #expect((times.last ?? 0) < 6 && (times.last ?? 0) > 5.9)
        #expect(zip(times, times.dropFirst()).allSatisfy { $0 < $1 })
        #expect(PictureMapping.sampleTimes(start: 0, duration: 3600, rate: 5, maximumSamples: 600).count == 600)
        #expect(PictureMapping.sampleTimes(start: 1, duration: 0).count == 1)
    }
}

// MARK: - 042 Object cutout

@Suite("Vision: object cutout")
@MainActor
struct CutoutTests {
    /// 4×2 map: object 1 on the left column pair, object 2 at the bottom right, background top right.
    private let map = LabelMap(width: 4, height: 2, labels: [1, 1, 0, 0,
                                                             1, 1, 0, 2])

    @Test func labelUnderAPointUsesTopLeftRows() {
        #expect(map.label(at: CGPoint(x: 0.1, y: 0.1)) == 1)
        #expect(map.label(at: CGPoint(x: 0.9, y: 0.9)) == 2)
        #expect(map.label(at: CGPoint(x: 0.9, y: 0.1)) == 0)
        #expect(map.label(at: CGPoint(x: 5, y: -3)) == 0, "points outside are clamped to the edge")
        #expect(LabelMap(width: 0, height: 0, labels: []).label(at: CGPoint(x: 0.5, y: 0.5)) == 0)
    }

    @Test func centroidsAreSortedByLabel() {
        let centres = map.centroids()
        #expect(centres.map(\.label) == [1, 2])
        #expect(near(centres[0].x, 0.25) && near(centres[0].y, 0.5))
        #expect(near(centres[1].x, 0.875) && near(centres[1].y, 0.75))
    }

    @Test func picksKeepTheObjectUnderThemOrTheNearestOne() {
        #expect(Cutout.instances(in: map, picks: [CGPoint(x: 0.1, y: 0.5)]) == IndexSet([1]))
        #expect(Cutout.instances(in: map, picks: [CGPoint(x: 0.1, y: 0.5), CGPoint(x: 0.9, y: 0.9)]) == IndexSet([1, 2]))
        // On the background (the object moved away): the nearest centre wins.
        #expect(Cutout.instances(in: map, picks: [CGPoint(x: 0.85, y: 0.2)]) == IndexSet([2]))
        #expect(Cutout.instances(in: LabelMap(width: 2, height: 1, labels: [0, 0]), picks: [CGPoint(x: 0.5, y: 0.5)]).isEmpty)
    }

    @Test func tappingNextToAPickRemovesIt() {
        var picks = Cutout.toggling(CutoutPoint(x: 0.5, y: 0.5), in: [])
        picks = Cutout.toggling(CutoutPoint(x: 0.2, y: 0.2), in: picks)
        #expect(picks.count == 2)
        picks = Cutout.toggling(CutoutPoint(x: 0.52, y: 0.49), in: picks)
        #expect(picks == [CutoutPoint(x: 0.2, y: 0.2)])
    }

    @Test func shownPicksFollowTheCropAndDropHiddenOnes() {
        var clip = videoClip()
        clip.crop = Crop(x: 0.5, y: 0, width: 0.5, height: 1)
        clip.cutoutPicks = [CutoutPoint(x: 0.75, y: 0.5), CutoutPoint(x: 0.2, y: 0.5)]
        let shown = Cutout.shownPicks(of: clip)
        #expect(shown.count == 1)
        #expect(near(Double(shown[0].x), 0.5) && near(Double(shown[0].y), 0.5))
        clip.cutoutPicks = nil
        #expect(Cutout.shownPicks(of: clip).isEmpty)
    }

    @Test func oldClipsCutOutPeopleAndTheChoiceRoundTrips() throws {
        let old = #"{"name": "x", "clips": [{"media": {"fileName": "a.mov", "kind": "video"}, "sourceDuration": 2, "removeBackground": true}]}"#
        let clip = try #require(ProjectStore.decode(Data(old.utf8)).clips.first)
        #expect(clip.removeBackground && clip.cutoutSubject == nil && clip.cutoutPicks == nil && !clip.cutsOutObjects)
        var project = Project(name: "y")
        var picked = videoClip()
        picked.removeBackground = true
        picked.cutoutSubject = .object
        picked.cutoutPicks = [CutoutPoint(x: 0.3, y: 0.7)]
        project.clips = [picked]
        let decoded = try ProjectStore.decode(ProjectStore.encode(project))
        #expect(decoded.clips == project.clips)
        #expect(decoded.clips[0].cutsOutObjects)
    }
}

// MARK: - 044 Face blur

@Suite("Vision: face blur")
@MainActor
struct FaceBlurTests {
    private func rect(_ x: Double, _ y: Double, _ size: Double = 0.1) -> FaceRect {
        FaceRect(x: x, y: y, width: size, height: size)
    }

    @Test func overlapIsIntersectionOverUnion() {
        #expect(near(FaceTracking.overlap(rect(0, 0), rect(0, 0)), 1))
        #expect(FaceTracking.overlap(rect(0, 0), rect(0.5, 0.5)) == 0)
        // Half overlapping squares: 0.005 / 0.015.
        #expect(near(FaceTracking.overlap(rect(0, 0), rect(0.05, 0)), 1.0 / 3))
    }

    @Test func twoFacesBecomeTwoTracks() {
        let frames: [(time: Double, rects: [FaceRect])] = (0 ..< 5).map { index in
            let t = Double(index) * 0.2
            // Listed in a different order each time; the left face drifts right, the right face stays.
            let left = rect(0.1 + 0.02 * Double(index), 0.3)
            let right = rect(0.7, 0.3)
            return (time: t, rects: index % 2 == 0 ? [left, right] : [right, left])
        }
        let tracks = FaceTracking.associate(frames)
        #expect(tracks.count == 2)
        let moving = tracks.first { $0.samples[0].rect.x < 0.5 }
        #expect(moving?.samples.count == 5)
        #expect(moving?.samples.map(\.rect.x) == (0 ..< 5).map { 0.1 + 0.02 * Double($0) })
        #expect(tracks.allSatisfy { $0.isOn })
    }

    @Test func fastMovesWithoutOverlapStillContinueATrack() {
        let frames: [(time: Double, rects: [FaceRect])] = [(time: 0, rects: [rect(0.1, 0.1)]), (time: 0.2, rects: [rect(0.19, 0.1)])]
        #expect(FaceTracking.overlap(rect(0.1, 0.1), rect(0.19, 0.1)) < FaceTracking.minimumOverlap)
        #expect(FaceTracking.associate(frames).count == 1)
    }

    @Test func strayDetectionsAndLongGapsSplitOrDrop() {
        let frames: [(time: Double, rects: [FaceRect])] = [
            (time: 0, rects: [rect(0.1, 0.1)]), (time: 0.2, rects: [rect(0.1, 0.1), rect(0.8, 0.8)]), (time: 0.4, rects: [rect(0.1, 0.1)]),
            (time: 3, rects: [rect(0.1, 0.1)]), (time: 3.2, rects: [rect(0.1, 0.1)]),
        ]
        let tracks = FaceTracking.associate(frames)
        // The one-sample face at 0.8 is dropped; the gap of 2.6 s starts a new track.
        #expect(tracks.count == 2)
        #expect(tracks.map(\.samples.count) == [3, 2])
    }

    @Test func rectangleIsInterpolatedHeldAtTheEdgesAndHiddenInGaps() throws {
        let track = FaceTrack(samples: [FaceSample(time: 1, rect: rect(0.1, 0.1)), FaceSample(time: 2, rect: rect(0.3, 0.1)),
                                        FaceSample(time: 5, rect: rect(0.5, 0.5))])
        let middle = try #require(track.rect(at: 1.5))
        #expect(near(middle.x, 0.2) && near(middle.y, 0.1))
        #expect(track.rect(at: 0.8) == rect(0.1, 0.1), "held just before the first sample")
        #expect(track.rect(at: 0.5) == nil)
        #expect(track.rect(at: 5.2) == rect(0.5, 0.5))
        #expect(track.rect(at: 6) == nil)
        // 3 s between samples: shown near both, hidden in the middle.
        #expect(track.rect(at: 2.2) == rect(0.3, 0.1))
        #expect(track.rect(at: 3.5) == nil)
        #expect(track.rect(at: 4.8) == rect(0.5, 0.5))
        #expect(FaceTrack().rect(at: 1) == nil)
    }

    @Test func regionFlipsToCoreImageCoordinatesAndGrows() {
        let extent = CGRect(x: 0, y: 0, width: 1000, height: 500)
        let region = FaceBlurGeometry.region(of: FaceRect(x: 0.4, y: 0.1, width: 0.2, height: 0.2), in: extent, padding: 0)
        #expect(near(Double(region.minX), 400) && near(Double(region.minY), 350))
        #expect(near(Double(region.width), 200) && near(Double(region.height), 100))
        let grown = FaceBlurGeometry.region(of: FaceRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2), in: extent, padding: 0.25)
        #expect(near(Double(grown.minX), 350) && near(Double(grown.width), 300) && near(Double(grown.height), 150))
        // Clipped at the picture's edge; empty when outside.
        let edge = FaceBlurGeometry.region(of: FaceRect(x: -0.1, y: 0, width: 0.2, height: 0.2), in: extent, padding: 0)
        #expect(edge.minX == 0 && near(Double(edge.width), 100))
        #expect(FaceBlurGeometry.region(of: FaceRect(x: 2, y: 2, width: 0.1, height: 0.1), in: extent).isEmpty)
    }

    @Test func strengthGrowsTheBlurAndThePixels() {
        #expect(FaceBlurGeometry.blurRadius(size: 100, strength: 1) > FaceBlurGeometry.blurRadius(size: 100, strength: 0))
        #expect(FaceBlurGeometry.pixelSize(size: 100, strength: 1) > FaceBlurGeometry.pixelSize(size: 100, strength: 0))
        #expect(FaceBlurGeometry.blurRadius(size: 200, strength: 0.5) == 2 * FaceBlurGeometry.blurRadius(size: 100, strength: 0.5))
        #expect(FaceBlurGeometry.pixelSize(size: 1, strength: 0) == 2)
    }

    @Test func faceBlurRoundTripsAndOldClipsHaveNone() throws {
        var project = Project(name: "f")
        var clip = videoClip()
        clip.faceBlur = FaceBlur(style: .pixelate, strength: 0.3,
                                 faces: [FaceTrack(isOn: false, samples: [FaceSample(time: 1, rect: rect(0.2, 0.3))])])
        project.clips = [clip]
        #expect(try ProjectStore.decode(ProjectStore.encode(project)).clips == project.clips)
        let old = #"{"name": "x", "clips": [{"media": {"fileName": "a.mov", "kind": "video"}, "sourceDuration": 2}]}"#
        #expect(try ProjectStore.decode(Data(old.utf8)).clips[0].faceBlur == nil)
        let partial = try JSONDecoder().decode(FaceBlur.self, from: Data(#"{"faces": [{"samples": [{"time": 2}]}]}"#.utf8))
        #expect(partial.style == .blur && partial.strength == 0.6 && partial.faces[0].isOn && partial.faces[0].samples[0].time == 2)
    }
}

// MARK: - 043 Auto reframe

@Suite("Vision: auto reframe")
struct ReframeTests {
    private func samples(_ x: (Double) -> Double, count: Int = 11, step: Double = 0.2) -> [ReframeSample] {
        (0 ..< count).map { index in
            let t = Double(index) * step
            return ReframeSample(time: t, faces: [CGRect(x: x(t) - 0.05, y: 0.4, width: 0.1, height: 0.2)])
        }
    }

    @Test func facesWinOverSaliencyAndBiggerFacesWeighMore() throws {
        let both = ReframeSample(time: 0, faces: [CGRect(x: 0, y: 0, width: 0.2, height: 0.2), CGRect(x: 0.8, y: 0, width: 0.1, height: 0.1)],
                                 salient: CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2))
        let point = try #require(Reframe.target(of: both))
        // Centres 0.1 (weight 0.04) and 0.85 (weight 0.01).
        #expect(near(Double(point.x), (0.1 * 0.04 + 0.85 * 0.01) / 0.05))
        let salient = try #require(Reframe.target(of: ReframeSample(time: 0, salient: CGRect(x: 0.6, y: 0.2, width: 0.2, height: 0.2))))
        #expect(near(Double(salient.x), 0.7) && near(Double(salient.y), 0.3))
        #expect(Reframe.target(of: ReframeSample(time: 0)) == nil)
    }

    @Test func gapsHoldTheLastKnownPoint() {
        let a = CGPoint(x: 0.2, y: 0.2)
        let b = CGPoint(x: 0.8, y: 0.8)
        #expect(Reframe.filled([nil, a, nil, b, nil]) == [a, a, a, b, b])
        #expect(Reframe.filled([nil, nil]) == [CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.5, y: 0.5)])
    }

    @Test func smoothingAveragesNeighbours() {
        #expect(Reframe.smooth([0, 0, 3, 0, 0], window: 1) == [0, 1, 1, 1, 0])
        #expect(Reframe.smooth([1, 2], window: 3) == [1, 2])
        #expect(Reframe.smooth([5, 5, 5, 5], window: 2) == [5, 5, 5, 5])
    }

    @Test func simplifyDropsKeyframesOnAStraightLine() {
        let line = (0 ..< 6).map { Keyframe(time: Double($0), transform: Transform(x: Double($0) * 0.1, scale: 2), opacity: 1) }
        let simple = Reframe.simplify(line)
        #expect(simple.map(\.time) == [0, 5])
        var bent = line
        bent[3].transform.x = 0.6
        #expect(Reframe.simplify(bent).count > 2)
        #expect(Reframe.simplify(Array(line.prefix(2))).count == 2)
    }

    @Test func aLandscapeClipFillsAPortraitCanvasAndKeepsTheSubjectInView() throws {
        let clip = videoClip()
        let frames = Reframe.keyframes(samples: samples { _ in 0.25 }, clip: clip, canvasAspect: 9.0 / 16, localTime: { $0 })
        let fit = PictureMapping.fit(of: clip, canvasAspect: 9.0 / 16)
        let zoom = Tracking.fillZoom(fitWidth: fit.width, fitHeight: fit.height)
        #expect(frames.count == 2, "a still subject needs only the ends")
        let first = try #require(frames.first)
        #expect(near(first.transform.scale, zoom))
        // The subject at a quarter of the width: the picture moves right by a quarter of its zoomed width.
        #expect(near(first.transform.x, 0.25 * zoom, 1e-6))
        #expect(near(first.transform.y, 0, 1e-6))
        #expect(frames.allSatisfy { $0.easing == .linear })
        #expect(near(frames.last?.time ?? 0, 2))
    }

    @Test func aMovingSubjectIsFollowedWithinTheEdges() {
        let clip = videoClip()
        let frames = Reframe.keyframes(samples: samples({ 0.05 + 0.9 * $0 / 4 }, count: 21), clip: clip, canvasAspect: 9.0 / 16,
                                       localTime: { $0 / 2 })
        let fit = PictureMapping.fit(of: clip, canvasAspect: 9.0 / 16)
        let zoom = Tracking.fillZoom(fitWidth: fit.width, fitHeight: fit.height)
        let limit = (zoom * fit.width - 1) / 2
        #expect(frames.count >= 2)
        #expect(zip(frames, frames.dropFirst()).allSatisfy { $0.transform.x >= $1.transform.x - 1e-9 })
        #expect(frames.allSatisfy { abs($0.transform.x) <= limit + 1e-9 })
        #expect((frames.first?.transform.x ?? 0) > 0 && (frames.last?.transform.x ?? 0) < 0)
        #expect(near(frames.last?.time ?? 0, 2), "times go through the clip's local time")
    }

    @Test func nothingSeenGivesNoKeyframesAndMatchingShapesNeedNoReframe() {
        #expect(Reframe.keyframes(samples: [ReframeSample(time: 0), ReframeSample(time: 1)], clip: videoClip(), canvasAspect: 9.0 / 16,
                                  localTime: { $0 }).isEmpty)
        #expect(!Reframe.needsReframe(fitWidth: 1, fitHeight: 1))
        #expect(Reframe.needsReframe(fitWidth: 1, fitHeight: 0.3))
    }

    @Test func turnedAndFlippedClipsMapTheSubjectThroughTheirShownPicture() throws {
        var clip = videoClip()
        clip.flipH = true
        let frames = Reframe.keyframes(samples: samples { _ in 0.25 }, clip: clip, canvasAspect: 9.0 / 16, localTime: { $0 })
        // Mirrored: the subject shows at three quarters, so the picture moves left.
        let first = try #require(frames.first)
        #expect(first.transform.x < 0)
    }
}

// MARK: - Decoding and the editor

@Suite("Vision: decoding and editor", .serialized)
@MainActor
struct VisionEditorTests {
    private func makeModel(clip: Clip = videoClip()) throws -> (EditorModel, URL) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("vision-\(UUID().uuidString)")
        let store = ProjectStore(documents: base)
        var project = try store.create()
        project.clips = [clip]
        try store.save(project)
        return (EditorModel(project: project, store: store, permissions: FakePermissions()), base)
    }

    @Test func everyNewStoredPropertyIsDecoded() throws {
        var project = Project(name: "keys")
        var clip = videoClip()
        clip.cutoutSubject = .object
        clip.cutoutPicks = [CutoutPoint(x: 0.1, y: 0.2)]
        clip.faceBlur = FaceBlur(faces: [FaceTrack(samples: [FaceSample(time: 0, rect: FaceRect(x: 0.1, y: 0.1, width: 0.1, height: 0.1))])])
        project.clips = [clip]
        let log = DecodedKeyLog()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        decoder.userInfo[.decodedKeyLog] = log
        _ = try decoder.decode(Project.self, from: ProjectStore.encode(project))
        let blur = try #require(clip.faceBlur)
        let samples: [Any] = [clip, clip.cutoutPicks![0], blur, blur.faces[0], blur.faces[0].samples[0], blur.faces[0].samples[0].rect]
        for sample in samples {
            let name = String(describing: type(of: sample))
            for label in Mirror(reflecting: sample).children.compactMap(\.label) {
                #expect(log.keys.contains("\(name).\(label)"), "\(name).\(label) is not read by its init(from:)")
            }
        }
    }

    @Test func reframeResultIsOneUndoStep() throws {
        let (model, base) = try makeModel()
        defer { try? FileManager.default.removeItem(at: base) }
        model.setAspect(.r9x16)
        let id = model.project.clips[0].id
        let before = model.project
        let samples = (0 ..< 10).map { ReframeSample(time: Double($0) * 0.2, faces: [CGRect(x: 0.2, y: 0.4, width: 0.1, height: 0.2)]) }
        model.applyReframe(samples, to: id)
        #expect(!model.project.clips[0].keyframes.isEmpty)
        model.undo()
        #expect(model.project.clips == before.clips)
        model.applyReframe([ReframeSample(time: 0)], to: id)
        #expect(model.project.clips[0].keyframes.isEmpty, "nothing found changes nothing")
    }

    @Test func autoReframeRefusesClipsThatAlreadyFit() throws {
        let (model, base) = try makeModel()
        defer { try? FileManager.default.removeItem(at: base) }
        model.selection = .clip(model.project.clips[0].id)
        model.autoReframeSelected()
        #expect(model.visionTask == nil)
        #expect(model.toast == String(localized: "O clipe já tem o formato do quadro."))
    }

    @Test func facesAreStoredInOneStepKeepingTheStyle() throws {
        let (model, base) = try makeModel()
        defer { try? FileManager.default.removeItem(at: base) }
        let id = model.project.clips[0].id
        model.selection = .clip(id)
        model.updateSelectedClip { $0.faceBlur = FaceBlur(style: .pixelate, strength: 0.9, faces: []) }
        let track = FaceTrack(samples: [FaceSample(time: 0, rect: FaceRect(x: 0.1, y: 0.1, width: 0.1, height: 0.1)),
                                        FaceSample(time: 1, rect: FaceRect(x: 0.2, y: 0.1, width: 0.1, height: 0.1))])
        model.applyFaces([track], to: id)
        #expect(model.project.clips[0].faceBlur?.faces == [track])
        #expect(model.project.clips[0].faceBlur?.style == .pixelate && model.project.clips[0].faceBlur?.strength == 0.9)
        model.setFace(track.id, on: false)
        #expect(model.project.clips[0].faceBlur?.faces[0].isOn == false)
        model.undo()
        model.undo()
        #expect(model.project.clips[0].faceBlur?.faces.isEmpty == true)
        model.applyFaces([], to: id)
        #expect(model.project.clips[0].faceBlur?.faces.isEmpty == true)
    }

    @Test func pickingObjectsOnThePreview() throws {
        let (model, base) = try makeModel()
        defer { try? FileManager.default.removeItem(at: base) }
        model.selection = .clip(model.project.clips[0].id)
        model.panel = .cutout
        model.startPickingCutout()
        #expect(model.cutoutPicking && model.panel == nil)
        #expect(model.project.clips[0].cutsOutObjects)
        model.pickCutout(atCanvas: CGPoint(x: 0.5, y: 0.5))
        model.pickCutout(atCanvas: CGPoint(x: 0.2, y: 0.3))
        #expect(model.project.clips[0].cutoutPicks?.count == 2)
        let first = try #require(model.project.clips[0].cutoutPicks?.first)
        #expect(near(first.x, 0.5) && near(first.y, 0.5))
        model.pickCutout(atCanvas: CGPoint(x: 0.51, y: 0.5))
        #expect(model.project.clips[0].cutoutPicks?.count == 1, "a tap next to a pick removes it")
        model.finishPickingCutout()
        #expect(!model.cutoutPicking)
        model.clearCutoutPicks()
        #expect(model.project.clips[0].cutoutPicks == nil)
        model.setCutoutSubject(.people)
        #expect(model.project.clips[0].removeBackground && model.project.clips[0].cutoutSubject == nil)
    }

    @Test func changingTheSelectionStopsPicking() throws {
        let (model, base) = try makeModel()
        defer { try? FileManager.default.removeItem(at: base) }
        model.selection = .clip(model.project.clips[0].id)
        model.startPickingCutout()
        model.selection = nil
        #expect(!model.cutoutPicking)
    }

    @Test func visionPanelsFollowClipsOnly() {
        for panel in [Panel.cutout, .faceBlur] {
            #expect(panel.follows(.mainClip) && panel.follows(.overlayClip))
            #expect(!panel.follows(.text) && !panel.follows(.audio) && !panel.follows(.none))
        }
    }
}

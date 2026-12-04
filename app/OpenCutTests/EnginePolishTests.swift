import CoreGraphics
import Foundation
import Testing
@testable import OpenCut

@Suite("Ducking trigger")
struct DuckTriggerTests {
    private let voice: [(start: Double, end: Double)] = [(2, 3)]
    private let all: [(start: Double, end: Double)] = [(2, 3), (10, 12)]

    @Test func voiceChoiceUsesOnlyVoiceSpans() {
        let spans = DuckTrigger.voice.spans(voice: voice, allSound: all)
        #expect(spans.count == 1 && spans[0].start == 2)
        #expect(DuckTrigger.allSound.spans(voice: voice, allSound: all).count == 2)
    }

    @Test func voiceChoiceLeavesMusicUpWhereOnlyOtherSoundPlays() {
        let duck = Ducking.gainPoints(triggers: DuckTrigger.voice.spans(voice: voice, allSound: all), itemStart: 0, itemEnd: 20, amount: 0.6)
        #expect(Ducking.value(of: duck, at: 11) == 1)
        let everything = Ducking.gainPoints(triggers: DuckTrigger.allSound.spans(voice: voice, allSound: all), itemStart: 0, itemEnd: 20, amount: 0.6)
        #expect(abs(Ducking.value(of: everything, at: 11) - 0.4) < 1e-9)
    }

    @Test func newDuckingFollowsTheVoice() {
        #expect(AudioDucking().trigger == .voice)
    }

    @Test func oldFileWithoutTheChoiceKeepsDuckingUnderAllSound() throws {
        let old = try JSONDecoder().decode(AudioDucking.self, from: Data(#"{"amount":0.7}"#.utf8))
        #expect(old.trigger == .allSound)
        #expect(old.amount == 0.7)
        let new = try JSONDecoder().decode(AudioDucking.self, from: Data(#"{"amount":0.5,"trigger":"voice"}"#.utf8))
        #expect(new.trigger == .voice)
    }

    @Test func choiceRoundTrips() throws {
        for trigger in DuckTrigger.allCases {
            let value = AudioDucking(amount: 0.3, trigger: trigger)
            #expect(try JSONDecoder().decode(AudioDucking.self, from: JSONEncoder().encode(value)) == value)
        }
    }

    @Test @MainActor func oldProjectFileMigratesItsMusicItem() throws {
        var project = Project(name: "Velho")
        project.addAudio(MediaRef(fileName: "m.m4a", kind: .audio, width: 0, height: 0, duration: 30, hasAudio: true), role: .music, at: 0)
        project.audio[0].ducking = AudioDucking(amount: 0.6, trigger: .voice)
        var json = try #require(String(data: ProjectStore.encode(project), encoding: .utf8))
        json = json.replacingOccurrences(of: "\"trigger\"", with: "\"other\"")
        let decoded = try ProjectStore.decode(Data(json.utf8))
        #expect(decoded.audio[0].ducking?.trigger == .allSound)
    }
}

@Suite("Subject choice and time mapping")
struct SubjectPickTests {
    private func state(x: Double = 0, y: Double = 0, scale: Double = 1, rotation: Double = 0) -> MotionState {
        MotionState(transform: Transform(x: x, y: y, scale: scale, rotation: rotation), opacity: 1)
    }

    private func near(_ p: CGPoint?, _ x: Double, _ y: Double) -> Bool {
        guard let p else { return false }
        return abs(Double(p.x) - x) < 1e-6 && abs(Double(p.y) - y) < 1e-6
    }

    @Test func centreAndCornersOfAFullPicture() {
        #expect(near(Tracking.subjectPoint(tap: CGPoint(x: 0.5, y: 0.5), state: state(), canvasAspect: 1, fitWidth: 1, fitHeight: 1), 0.5, 0.5))
        #expect(near(Tracking.subjectPoint(tap: CGPoint(x: 0.25, y: 0.75), state: state(), canvasAspect: 1, fitWidth: 1, fitHeight: 1), 0.25, 0.75))
    }

    @Test func letterboxedPictureMissesOutsideItsBars() {
        // 16:9 picture on a square canvas covers the middle 56 % of the height.
        let fit = Tracking.fit(pictureAspect: 16 / 9, canvasAspect: 1)
        #expect(Tracking.subjectPoint(tap: CGPoint(x: 0.5, y: 0.05), state: state(), canvasAspect: 1, fitWidth: fit.width, fitHeight: fit.height) == nil)
        #expect(near(Tracking.subjectPoint(tap: CGPoint(x: 0.5, y: 0.5 - fit.height / 4), state: state(), canvasAspect: 1,
                                           fitWidth: fit.width, fitHeight: fit.height), 0.5, 0.25))
    }

    @Test func scaleAndOffsetAreUndone() {
        // Zoomed 2x: the canvas centre is still the picture centre; a tap a quarter right is an eighth right of it.
        #expect(near(Tracking.subjectPoint(tap: CGPoint(x: 0.75, y: 0.5), state: state(scale: 2), canvasAspect: 1, fitWidth: 1, fitHeight: 1), 0.625, 0.5))
        // Picture moved right by 0.25 of the canvas: the canvas centre now shows its left-of-centre part.
        #expect(near(Tracking.subjectPoint(tap: CGPoint(x: 0.5, y: 0.5), state: state(x: 0.25), canvasAspect: 1, fitWidth: 1, fitHeight: 1), 0.25, 0.5))
    }

    @Test func rotationOf90DegreesTurnsTheTap() {
        // Clockwise 90 degrees: the picture's top edge is now on the right, so a tap on the right of the canvas centre
        // is toward the picture's top.
        #expect(near(Tracking.subjectPoint(tap: CGPoint(x: 0.75, y: 0.5), state: state(rotation: 90), canvasAspect: 1, fitWidth: 1, fitHeight: 1), 0.5, 0.25))
    }

    @Test func cropMapsBackToTheWholeSource() {
        let crop = Crop(x: 0.5, y: 0, width: 0.5, height: 1)
        #expect(near(Tracking.subjectPoint(tap: CGPoint(x: 0.5, y: 0.5), state: state(), canvasAspect: 1, fitWidth: 1, fitHeight: 1, crop: crop), 0.75, 0.5))
    }

    @Test func flipsAndQuarterTurnsMapBack() {
        let tap = CGPoint(x: 0.25, y: 0.5)
        #expect(near(Tracking.subjectPoint(tap: tap, state: state(), canvasAspect: 1, fitWidth: 1, fitHeight: 1, flipH: true), 0.75, 0.5))
        #expect(near(Tracking.subjectPoint(tap: CGPoint(x: 0.5, y: 0.25), state: state(), canvasAspect: 1, fitWidth: 1, fitHeight: 1, flipV: true), 0.5, 0.75))
        // One clockwise quarter turn: the source's top is on the right, so the display's right edge is the source's top.
        #expect(near(Tracking.subjectPoint(tap: CGPoint(x: 1, y: 0.5), state: state(), canvasAspect: 1, fitWidth: 1, fitHeight: 1, rotationSteps: 1), 0.5, 0))
        #expect(near(Tracking.subjectPoint(tap: tap, state: state(), canvasAspect: 1, fitWidth: 1, fitHeight: 1, rotationSteps: 2), 0.75, 0.5))
        #expect(near(Tracking.subjectPoint(tap: CGPoint(x: 1, y: 0.5), state: state(), canvasAspect: 1, fitWidth: 1, fitHeight: 1, rotationSteps: 3), 0.5, 1))
    }

    @Test func boxIsKeptInsideThePicture() {
        let corner = Tracking.subjectBox(around: CGPoint(x: 0.01, y: 0.99), size: 0.2)
        #expect(corner.minX == 0 && abs(corner.maxY - 1) < 1e-9 && abs(corner.width - 0.2) < 1e-9)
        let middle = Tracking.subjectBox(around: CGPoint(x: 0.5, y: 0.5))
        #expect(abs(middle.midX - 0.5) < 1e-9 && abs(middle.midY - 0.5) < 1e-9)
    }

    @Test func plainClipMapsSourceTimeByTheSpeed() {
        #expect(abs(Tracking.localTime(ofSourceOffset: 4, slices: [(10, 2)]) - 2) < 1e-9)
        #expect(Tracking.localTime(ofSourceOffset: -1, slices: [(10, 1)]) == 0)
        // Past the end: the whole clip.
        #expect(abs(Tracking.localTime(ofSourceOffset: 50, slices: [(10, 2)]) - 5) < 1e-9)
    }

    @Test func speedCurveSlicesGiveTheSameTimeAsTheClipsOwnMapping() {
        var clip = Clip(media: MediaRef(fileName: "a.mov", kind: .video, width: 1920, height: 1080, duration: 20, hasAudio: true), sourceDuration: 16)
        for curve in SpeedCurve.allCases {
            clip.speedCurve = curve
            let slices = clip.speedSlices
            for local in stride(from: 0.0, through: clip.duration, by: clip.duration / 9) {
                let offset = clip.sourceOffset(atLocal: local)
                #expect(abs(Tracking.localTime(ofSourceOffset: offset, slices: slices) - local) < 1e-6)
            }
        }
    }
}

@Suite("LUT management")
struct LUTManagementTests {
    private func media(_ name: String) -> MediaRef {
        MediaRef(fileName: name, kind: .video, width: 1920, height: 1080, duration: 5, hasAudio: false)
    }

    @Test func removingALookClearsItFromMainAndOverlayClips() {
        let lut = ImportedLUT(id: "lut-1.cube", name: "Teal")
        let other = ImportedLUT(id: "lut-2.cube", name: "Warm")
        var project = Project(name: "P")
        project.luts = [lut, other]
        var a = Clip(media: media("a.mov"), sourceDuration: 5)
        a.filter = FilterSetting(id: lut.filterID, intensity: 0.5)
        var b = Clip(media: media("b.mov"), sourceDuration: 5)
        b.filter = FilterSetting(id: other.filterID)
        project.clips = [a, b]
        var overlayClip = Clip(media: media("c.mov"), sourceDuration: 5)
        overlayClip.filter = FilterSetting(id: lut.filterID)
        project.overlays = [OverlayItem(start: 0, content: .clip(overlayClip))]

        project.removeLUT(lut.id)
        #expect(project.luts == [other])
        #expect(project.clips[0].filter == nil)
        #expect(project.clips[1].filter?.id == other.filterID)
        #expect(project.overlays[0].clip?.filter == nil)
        project.removeLUT(other.id)
        #expect(project.luts == nil)
    }

    @Test func registeringLooksSkipsOnesAlreadyThere() {
        var project = Project(name: "P")
        let lut = ImportedLUT(id: "lut-1.cube", name: "Teal")
        project.registerLUTs([lut])
        project.registerLUTs([lut, ImportedLUT(id: "lut-2.cube", name: "Warm")])
        #expect(project.luts?.map(\.id) == ["lut-1.cube", "lut-2.cube"])
        project.registerLUTs([])
        #expect(project.luts?.count == 2)
    }

    @Test func clipboardContentNamesItsLooks() {
        var clip = Clip(media: media("a.mov"), sourceDuration: 5)
        #expect(ClipboardContent.clip(clip).lutIDs.isEmpty)
        clip.filter = FilterSetting(id: "lut:lut-1.cube")
        #expect(ClipboardContent.clip(clip).lutIDs == ["lut-1.cube"])
        #expect(ClipboardContent.overlay(OverlayItem(start: 0, content: .clip(clip))).lutIDs == ["lut-1.cube"])
        clip.filter = FilterSetting(id: "mono")
        #expect(ClipboardContent.clip(clip).lutIDs.isEmpty)
    }

    @Test @MainActor func pastingIntoAnotherProjectCopiesAndRegistersTheLook() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("lutpaste-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ProjectStore(documents: root)
        var source = Project(name: "Origem")
        let lut = ImportedLUT(id: "lut-1.cube", name: "Teal")
        source.luts = [lut]
        var clip = Clip(media: media("a.mov"), sourceDuration: 5)
        clip.filter = FilterSetting(id: lut.filterID)
        source.clips = [clip]
        let sourceMedia = store.mediaFolder(for: source.id)
        try FileManager.default.createDirectory(at: sourceMedia, withIntermediateDirectories: true)
        try "LUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n".write(to: sourceMedia.appendingPathComponent(lut.id), atomically: true, encoding: .utf8)
        try Data([0]).write(to: sourceMedia.appendingPathComponent("a.mov"))

        let from = EditorModel(project: source, store: store)
        from.selection = .clip(clip.id)
        from.copySelected()
        #expect(store.clipboardLUTs == [lut])

        let target = Project(name: "Destino")
        let into = EditorModel(project: target, store: store)
        into.paste()
        #expect(into.project.luts == [lut])
        #expect(FileManager.default.fileExists(atPath: store.mediaFolder(for: target.id).appendingPathComponent(lut.id).path))
        #expect(into.project.clips.first?.filter?.id == lut.filterID)
    }
}

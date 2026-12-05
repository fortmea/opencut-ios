import Foundation
import Testing
@testable import OpenCut

// Squad L, cycle 2026-12-07: auto colour (048), highlights (049), sound classification (050).

private func video(_ name: String, duration: Double = 20, audio: Bool = true) -> MediaRef {
    MediaRef(fileName: name, kind: .video, width: 1920, height: 1080, duration: duration, hasAudio: audio)
}

private func near(_ a: Double?, _ b: Double, _ tolerance: Double = 1e-6) -> Bool {
    guard let a else { return false }
    return abs(a - b) < tolerance
}

// MARK: - 048 Auto colour

@Suite("Auto colour mapping")
struct AutoColorTests {
    @Test func exposureIsTheInverseOfHowItIsRendered() {
        let s = AutoColor.suggestion(from: [AutoFilterReading(name: "CIExposureAdjust", scalars: ["inputEV": 0.6])])
        #expect(near(s.exposure, 0.4))
        // FilterLibrary renders inputEV = exposure * 1.5.
        #expect(near((s.exposure ?? 0) * 1.5, 0.6))
    }

    @Test func vibranceHighlightsAndShadows() {
        let s = AutoColor.suggestion(from: [
            AutoFilterReading(name: "CIVibrance", scalars: ["inputAmount": 0.35]),
            AutoFilterReading(name: "CIHighlightShadowAdjust", scalars: ["inputHighlightAmount": 0.8, "inputShadowAmount": 0.3]),
        ])
        #expect(near(s.vibrance, 0.35))
        #expect(near(s.highlights, -0.2))
        #expect(near(s.shadows, 0.3))
    }

    @Test func highlightAmountAboveOneHasNoSliderAndIsLeftOut() {
        let s = AutoColor.suggestion(from: [AutoFilterReading(name: "CIHighlightShadowAdjust", scalars: ["inputHighlightAmount": 1.4])])
        #expect(s.highlights == nil)
    }

    @Test func toneCurveMiddleIsBrightnessAndSlopeIsContrast() {
        let lifted = AutoColor.suggestion(from: [AutoFilterReading(name: "CIToneCurve", vectors: [
            "inputPoint0": [0, 0], "inputPoint1": [0.25, 0.3], "inputPoint2": [0.5, 0.55], "inputPoint3": [0.75, 0.8], "inputPoint4": [1, 1],
        ])])
        #expect(near(lifted.brightness, 0.2))
        #expect(lifted.contrast == nil)
        let steeper = AutoColor.suggestion(from: [AutoFilterReading(name: "CIToneCurve", vectors: [
            "inputPoint1": [0.25, 0.2], "inputPoint2": [0.5, 0.5], "inputPoint3": [0.75, 0.8],
        ])])
        #expect(near(steeper.contrast, 0.4))
        #expect(steeper.brightness == nil)
    }

    @Test func colorControlsAndTemperature() {
        let s = AutoColor.suggestion(from: [
            AutoFilterReading(name: "CIColorControls", scalars: ["inputBrightness": 0.05, "inputContrast": 1.1, "inputSaturation": 1.2]),
            AutoFilterReading(name: "CITemperatureAndTint", vectors: ["inputNeutral": [7750, -30], "inputTargetNeutral": [6500, 0]]),
        ])
        #expect(near(s.brightness, 0.2))
        #expect(near(s.contrast, 0.2))
        #expect(near(s.saturation, 0.2))
        #expect(near(s.warmth, 0.5))
        #expect(near(s.tint, 0.5))
    }

    @Test func faceBalanceIsASmallHint() {
        let s = AutoColor.suggestion(from: [AutoFilterReading(name: "CIFaceBalance", scalars: [
            "inputOrigI": -0.5, "inputOrigQ": 0.5, "inputStrength": 1,
        ])])
        #expect(near(s.warmth, 0.3))
        #expect(near(s.tint, -0.3))
        let none = AutoColor.suggestion(from: [AutoFilterReading(name: "CIFaceBalance", scalars: [
            "inputOrigI": AutoColor.skinI, "inputOrigQ": AutoColor.skinQ, "inputStrength": 1,
        ])])
        #expect(none.isEmpty)
    }

    @Test func valuesAreClampedAndNoiseIsDropped() {
        let s = AutoColor.suggestion(from: [
            AutoFilterReading(name: "CIExposureAdjust", scalars: ["inputEV": 5]),
            AutoFilterReading(name: "CIVibrance", scalars: ["inputAmount": 0.01]),
        ])
        #expect(s.exposure == 1)
        #expect(s.vibrance == nil)
    }

    @Test func redEyeAndUnknownFiltersAreIgnored() {
        let s = AutoColor.suggestion(from: [
            AutoFilterReading(name: "CIRedEyeCorrection", scalars: ["inputAmount": 1]),
            AutoFilterReading(name: "CISomethingNew", scalars: ["inputAmount": 1]),
        ])
        #expect(s.isEmpty)
        #expect(AutoColor.suggestion(from: []).isEmpty)
    }

    @Test func framesAreAveraged() {
        var a = AutoColorSuggestion()
        a.exposure = 0.4
        a.vibrance = 0.03
        var b = AutoColorSuggestion()
        b.shadows = 0.2
        let mean = AutoColor.average([a, b])
        #expect(near(mean.exposure, 0.2))
        #expect(near(mean.shadows, 0.1))
        #expect(mean.vibrance == nil) // 0.015 is under the dead zone
        #expect(AutoColor.average([]).isEmpty)
    }

    @Test func applyKeepsCreativeValuesAndIsIdempotent() {
        var adjust = Adjustments()
        adjust.sharpen = 0.4
        adjust.vignette = 0.3
        adjust.fade = 0.2
        adjust.saturation = 0.5
        var s = AutoColorSuggestion()
        s.exposure = 0.25
        s.contrast = 0.1
        let once = AutoColor.apply(s, to: adjust)
        #expect(once.exposure == 0.25 && once.contrast == 0.1)
        #expect(once.sharpen == 0.4 && once.vignette == 0.3 && once.fade == 0.2)
        #expect(once.saturation == 0.5)
        #expect(AutoColor.apply(s, to: once) == once)
    }

    @Test func fieldsAndTargetsLineUp() {
        #expect(AutoColorSuggestion.fields.count == AutoColorSuggestion.targets.count)
        var s = AutoColorSuggestion()
        for (index, field) in AutoColorSuggestion.fields.enumerated() { s[keyPath: field] = Double(index + 1) / 20 }
        let adjust = AutoColor.apply(s, to: Adjustments())
        #expect(adjust.brightness == 0.05 && adjust.shadows == 0.45 && adjust.warmth == 0.25)
    }

    @Test func sampleTimesSpreadOverTheClip() {
        #expect(AutoColor.sampleTimes(sourceStart: 2, sourceDuration: 10, isPhoto: false) == [4, 7, 10])
        #expect(AutoColor.sampleTimes(sourceStart: 0, sourceDuration: 3, isPhoto: true) == [0])
    }
}

// MARK: - 049 Highlights

@Suite("Highlight selection")
struct HighlightTests {
    private func samples(_ scores: [Double], step: Double = 0.5, start: Double = 0, cutsAt: Set<Int> = []) -> [HighlightSample] {
        scores.enumerated().map { index, score in
            HighlightSample(time: start + step * (Double(index) + 0.5), score: score, change: index == 0 ? 0 : (cutsAt.contains(index) ? 1 : 0.05))
        }
    }

    @Test func sampleTimesAreCapped() {
        let short = Highlights.sampleTimes(start: 10, end: 15)
        #expect(short.count == 10)
        #expect(short.first.map { $0 > 10 && $0 < 10.5 } == true)
        #expect(Highlights.sampleTimes(start: 0, end: 3600).count == Highlights.maximumSamples)
        #expect(Highlights.sampleTimes(start: 5, end: 5).isEmpty)
    }

    @Test func pieceLengthFollowsTheTarget() {
        #expect(Highlights.pieceLength(for: 15) == 2)
        #expect(Highlights.pieceLength(for: 30) == 3.75)
        #expect(Highlights.pieceLength(for: 60) == 5)
    }

    @Test func scoresPreferBeautyFacesAndPenaliseUtility() {
        let plain = FrameMeasure(time: 0, aesthetics: 0, faces: 0, sharpness: 0.5, brightness: 0.5, change: 0.05)
        var pretty = plain
        pretty.aesthetics = 0.8
        var faces = plain
        faces.faces = 2
        var utility = plain
        utility.isUtility = true
        var dark = plain
        dark.brightness = 0.02
        let scores = Highlights.scores([plain, pretty, faces, utility, dark])
        #expect(scores[1] > scores[0])
        #expect(scores[2] > scores[0])
        #expect(scores[3] < scores[0])
        #expect(scores[4] < scores[0])
    }

    @Test func withoutAestheticsSharpnessDecides() {
        let blurry = FrameMeasure(time: 0, sharpness: 0.1)
        let sharp = FrameMeasure(time: 1, sharpness: 0.6)
        let scores = Highlights.scores([blurry, sharp])
        #expect(scores[1] > scores[0])
        #expect(Highlights.scores([]).isEmpty)
    }

    @Test func aCutIsNotRewardedAsMotion() {
        let still = FrameMeasure(time: 0, change: 0.05)
        let moving = FrameMeasure(time: 1, change: 0.1)
        let cut = FrameMeasure(time: 2, change: 2)
        let scores = Highlights.scores([still, moving, cut, still])
        #expect(scores[1] > scores[0])
        #expect(scores[2] < scores[1])
    }

    @Test func scenesSplitAtLargeChanges() {
        let list = samples([0.5, 0.5, 0.5, 0.5, 0.5, 0.5], cutsAt: [3])
        let scenes = Highlights.scenes(samples: list, start: 0, end: 3)
        #expect(scenes.count == 2)
        #expect(scenes[0].start == 0 && scenes[0].end == 1.5)
        #expect(scenes[1].start == 1.5 && scenes[1].end == 3)
        #expect(scenes[0].samples.count == 3)
        #expect(Highlights.scenes(samples: [], start: 0, end: 3).isEmpty)
        // No change at all: one scene.
        #expect(Highlights.scenes(samples: samples([0.1, 0.2, 0.3]), start: 0, end: 1.5).count == 1)
    }

    @Test func bestWindowFindsTheHighScores() {
        let list = samples([0.1, 0.1, 0.1, 0.1, 0.9, 0.9, 0.9, 0.9, 0.1, 0.1])
        let scene = HighlightScene(start: 0, end: 5, samples: list)
        let from = Highlights.bestWindow(in: scene, length: 2)
        #expect(from >= 1.9 && from <= 2.3)
        // A window as long as the scene starts at the scene start.
        #expect(Highlights.bestWindow(in: scene, length: 5) == 0)
    }

    @Test func selectFillsTheTargetInStoryOrder() {
        let id = UUID()
        func pick(_ start: Double, _ score: Double, order: Int = 0) -> HighlightPick {
            HighlightPick(clipID: id, order: order, start: start, duration: 3, score: score, sceneStart: start, sceneEnd: start + 5)
        }
        let candidates = [pick(0, 0.2), pick(10, 0.9), pick(20, 0.5), pick(30, 0.8), pick(5, 0.7, order: 1)]
        let chosen = Highlights.select(candidates, target: 10)
        let total = chosen.reduce(0) { $0 + $1.duration }
        #expect(abs(total - 10) < 1e-9)
        // The best three (0.9, 0.8, 0.7) plus 1 s of the next (0.5), back in order.
        #expect(chosen.map(\.start) == [10, 21, 30, 5])
        #expect(chosen.last?.order == 1)
        #expect(chosen[1].duration == 1)
    }

    @Test func tooLittleMaterialUsesEverything() {
        let id = UUID()
        let candidates = [HighlightPick(clipID: id, order: 0, start: 0, duration: 2, score: 0.1, sceneStart: 0, sceneEnd: 2),
                          HighlightPick(clipID: id, order: 0, start: 4, duration: 2, score: 0.2, sceneStart: 4, sceneEnd: 6)]
        #expect(Highlights.select(candidates, target: 60).count == 2)
        #expect(Highlights.select([], target: 30).isEmpty)
    }

    @Test func aLeftoverShorterThanAPieceIsNotAdded() {
        let id = UUID()
        let candidates = [HighlightPick(clipID: id, order: 0, start: 0, duration: 2.5, score: 0.9, sceneStart: 0, sceneEnd: 3),
                          HighlightPick(clipID: id, order: 0, start: 4, duration: 2, score: 0.8, sceneStart: 4, sceneEnd: 6)]
        let chosen = Highlights.select(candidates, target: 3)
        #expect(chosen.count == 1)
    }

    @Test func cutsSnapToNearbyBeats() {
        let id = UUID()
        let picks = [HighlightPick(clipID: id, order: 0, start: 0, duration: 2, score: 1, sceneStart: 0, sceneEnd: 6),
                     HighlightPick(clipID: id, order: 0, start: 10, duration: 2, score: 1, sceneStart: 10, sceneEnd: 11.8)]
        let snapped = Highlights.snap(picks, toBeats: [2.4, 4.3])
        #expect(near(snapped[0].duration, 2.4))
        // The second cut wants 4.4, the beat is 4.3: 1.9 s is inside its scene.
        #expect(near(snapped[1].duration, 1.9))
        // Beats too far away change nothing; no beats change nothing.
        #expect(Highlights.snap(picks, toBeats: [10]) == picks)
        #expect(Highlights.snap(picks, toBeats: []) == picks)
    }

    @Test func snappingNeverMakesAPieceTooShortOrLeavesItsScene() {
        let id = UUID()
        let picks = [HighlightPick(clipID: id, order: 0, start: 0, duration: 1.2, score: 1, sceneStart: 0, sceneEnd: 1.2)]
        // 0.7 would be too short; 1.7 is past the scene end.
        #expect(Highlights.snap(picks, toBeats: [0.7, 1.7]) == picks)
    }

    @Test func planEndToEnd() throws {
        let a = UUID()
        let b = UUID()
        // Clip a: a dull first scene and a great second scene; clip b: good all along.
        let sourceA = HighlightSource(clipID: a, start: 0, end: 10,
                                      samples: samples([0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1,
                                                        0.9, 0.9, 0.9, 0.9, 0.9, 0.9, 0.9, 0.9, 0.9, 0.9], cutsAt: [10]))
        let sourceB = HighlightSource(clipID: b, start: 5, end: 10, samples: samples(Array(repeating: 0.6, count: 10), start: 5))
        let picks = Highlights.plan([sourceA, sourceB], target: 15)
        #expect(!picks.isEmpty)
        let total = picks.reduce(0) { $0 + $1.duration }
        #expect(total <= 15 + 1e-9)
        #expect(picks.first?.clipID == a)
        // Too little material for 15 s: every scene gives a piece, in story order; the best is in a's second scene.
        let best = try #require(picks.max { $0.score < $1.score })
        #expect(best.clipID == a && best.start >= 5)
        #expect(picks.contains { $0.clipID == b })
    }

    @Test func applyingReplacesTheMainTrackWithCopies() {
        var project = Project(name: "Reel")
        var clip = Clip(media: video("a.mov"), sourceStart: 2, sourceDuration: 10)
        clip.speed = 2
        clip.speedCurve = .hero
        clip.adjust.contrast = 0.3
        clip.keyframes = [Keyframe(time: 1, transform: Transform(), opacity: 1)]
        clip.transitionOut = ClipTransition(kind: .dissolve)
        clip.fadeIn = 0.5
        project.clips = [clip, Clip.gap(duration: 1)]
        project.overlays = []
        project.markers = [3]
        let picks = [HighlightPick(clipID: clip.id, order: 0, start: 8, duration: 2, score: 1, sceneStart: 7, sceneEnd: 12),
                     HighlightPick(clipID: clip.id, order: 0, start: 3, duration: 1.5, score: 1, sceneStart: 2, sceneEnd: 5)]
        let applied = project.applyHighlights(picks)
        #expect(applied)
        #expect(project.clips.count == 2)
        #expect(project.clips[0].sourceStart == 8 && project.clips[0].sourceDuration == 2)
        #expect(project.clips[0].speed == 1 && project.clips[0].speedCurve == nil)
        #expect(project.clips[0].keyframes.isEmpty && project.clips[0].transitionOut == nil && project.clips[0].fadeIn == 0)
        #expect(project.clips[0].adjust.contrast == 0.3)
        #expect(project.clips[0].id != clip.id && project.clips[0].id != project.clips[1].id)
        #expect(project.markers == [3])
        #expect(abs(Timeline.duration(of: project) - 3.5) < 1e-9)
    }

    @Test func picksOfUnknownClipsChangeNothing() {
        var project = Project(name: "Reel")
        project.clips = [Clip(media: video("a.mov"), sourceDuration: 5)]
        let before = project
        let appliedUnknown = project.applyHighlights([HighlightPick(clipID: UUID(), order: 0, start: 0, duration: 2, score: 1, sceneStart: 0, sceneEnd: 2)])
        #expect(!appliedUnknown)
        #expect(project == before)
    }

    @Test func onlyVideosAreSources() {
        var project = Project(name: "Reel")
        let photo = MediaRef(fileName: "p.jpg", kind: .photo, width: 100, height: 100, duration: 0, hasAudio: false)
        project.clips = [Clip(media: video("a.mov"), sourceDuration: 5), Clip(media: photo, sourceDuration: 3), Clip.gap(duration: 1)]
        #expect(project.highlightSourceClips.count == 1)
    }
}

// MARK: - 050 Sound classification

@Suite("Sound classification")
struct SoundDetectionTests {
    private func window(_ start: Double, _ end: Double, _ confidences: [String: Double]) -> SoundWindow {
        SoundWindow(start: start, end: end, confidences: confidences)
    }

    @Test func groupConfidenceIsItsMostConfidentIdentifier() {
        let w = window(0, 1, ["giggling": 0.4, "belly_laugh": 0.7, "speech": 0.9])
        #expect(SoundGroup.laughter.confidence(in: w) == 0.7)
        #expect(SoundGroup.speech.confidence(in: w) == 0.9)
        #expect(SoundGroup.applause.confidence(in: w) == 0)
    }

    @Test func windowsAboveTheThresholdMergeAcrossShortGaps() {
        let windows = [
            window(0, 1, ["speech": 0.8]), window(0.5, 1.5, ["speech": 0.7]),
            window(2, 3, ["speech": 0.6]), // gap 0.5: merged
            window(5, 6, ["speech": 0.9]), // gap 2: new span
            window(7, 8, ["speech": 0.3]), // too weak
        ]
        let spans = SoundDetection.spans(of: .speech, in: windows)
        #expect(spans == [SoundSpan(start: 0, end: 3), SoundSpan(start: 5, end: 6)])
        #expect(SoundDetection.spans(of: .music, in: windows).isEmpty)
    }

    @Test func markersAreLabelledSpacedAndShortOnesSkipped() {
        let windows = [
            window(1, 2, ["laughter": 0.9]),
            window(1.3, 2.3, ["applause": 0.9]), // within a second of the laughter marker
            window(10, 10.3, ["music": 0.9]), // shorter than music's minimum
            window(20, 21, ["applause": 0.8]),
            window(30, 31, ["laughter": 0.9]), // next to an existing marker
        ]
        let markers = SoundDetection.markers(for: [.laughter, .applause, .music], in: windows, existing: [30.4])
        #expect(markers.map(\.time) == [1, 20])
        #expect(markers[0].text == SoundGroup.laughter.label)
        #expect(markers[1].text == SoundGroup.applause.label)
        #expect(SoundDetection.markers(for: [], in: windows).isEmpty)
    }

    @Test func markerCountIsCapped() {
        let windows = (0 ..< 100).map { window(Double($0) * 3, Double($0) * 3 + 1, ["applause": 0.9]) }
        #expect(SoundDetection.markers(for: [.applause], in: windows).count == SoundDetection.maximumMarkers)
    }

    @Test func speechOfAFile() {
        let entry = SoundDetection.speech(fileName: "a.mov", windows: [window(1, 2, ["speech": 0.9]), window(4, 5, ["music": 0.9])])
        #expect(entry == DetectedSpeech(fileName: "a.mov", spans: [SoundSpan(start: 1, end: 2)]))
    }

    @Test func sourceSpansMapToTheTimeline() {
        let spans = [SoundSpan(start: 0, end: 3), SoundSpan(start: 6, end: 8), SoundSpan(start: 20, end: 25)]
        // Clip uses source 2...12 at speed 2, placed at 10 s.
        let mapped = SoundDetection.timelineSpans(spans, start: 10, sourceStart: 2, sourceDuration: 10, slices: [(10, 2)])
        #expect(mapped.count == 2)
        #expect(near(mapped[0].start, 10) && near(mapped[0].end, 10.5))
        #expect(near(mapped[1].start, 12) && near(mapped[1].end, 13))
    }

    @Test func speedCurveMappingMatchesTheClip() {
        var clip = Clip(media: video("a.mov"), sourceStart: 0, sourceDuration: 8)
        clip.speedCurve = .montage
        let mapped = SoundDetection.timelineSpans([SoundSpan(start: 2, end: 6)], start: 0, sourceStart: 0, sourceDuration: 8,
                                                  slices: clip.speedSlices)
        #expect(mapped.count == 1)
        #expect(near(clip.sourceOffset(atLocal: mapped[0].start), 2, 1e-6))
        #expect(near(clip.sourceOffset(atLocal: mapped[0].end), 6, 1e-6))
    }

    @Test func duckChoiceMapsOntoTriggerAndFlag() {
        var ducking = AudioDucking()
        #expect(ducking.choice == .voice)
        ducking.setChoice(.speech)
        #expect(ducking.trigger == .voice && ducking.detectedSpeech == true && ducking.choice == .speech)
        ducking.setChoice(.allSound)
        #expect(ducking.trigger == .allSound && ducking.detectedSpeech == nil && ducking.choice == .allSound)
        ducking.setChoice(.voice)
        #expect(ducking.choice == .voice && ducking.detectedSpeech == nil)
    }

    @Test func speechChoiceDucksUnderVoiceAndDetectedSpeechOnly() {
        let voice: [(start: Double, end: Double)] = [(1, 2)]
        let all: [(start: Double, end: Double)] = [(1, 2), (5, 9), (20, 22)]
        let speech: [(start: Double, end: Double)] = [(6, 7)]
        var ducking = AudioDucking()
        ducking.setChoice(.speech)
        let spans = ducking.triggerSpans(voice: voice, allSound: all, speech: speech)
        #expect(spans.count == 2)
        let duck = Ducking.gainPoints(triggers: spans, itemStart: 0, itemEnd: 30, amount: 0.6)
        #expect(abs(Ducking.value(of: duck, at: 6.5) - 0.4) < 1e-9)
        #expect(Ducking.value(of: duck, at: 21) == 1) // other sound, no speech
        ducking.setChoice(.allSound)
        #expect(ducking.triggerSpans(voice: voice, allSound: all, speech: speech).count == 3)
        ducking.setChoice(.voice)
        #expect(ducking.triggerSpans(voice: voice, allSound: all, speech: speech).count == 1)
    }

    @Test func speechChoiceStaysReadableAsVoiceForOlderVersions() throws {
        var ducking = AudioDucking()
        ducking.setChoice(.speech)
        let json = try #require(String(data: JSONEncoder().encode(ducking), encoding: .utf8))
        #expect(json.contains("\"trigger\":\"voice\""))
        #expect(try JSONDecoder().decode(AudioDucking.self, from: Data(json.utf8)) == ducking)
        let old = try JSONDecoder().decode(AudioDucking.self, from: Data(#"{"amount":0.5,"trigger":"voice"}"#.utf8))
        #expect(old.detectedSpeech == nil && old.choice == .voice)
    }
}

@Suite("Detected speech and labelled markers in the project")
@MainActor
struct SoundProjectTests {
    private func project() -> Project {
        var project = Project(name: "Sons")
        var group = Clip.compound(of: [Clip(media: video("in.mov"), sourceDuration: 3)])
        group.volume = 1
        project.clips = [Clip(media: video("a.mov"), sourceDuration: 5), Clip(media: video("mute.mov", audio: false), sourceDuration: 5), group]
        project.addOverlay(.clip(Clip(media: video("o.mov"), sourceDuration: 2)), at: 1)
        let music = MediaRef(fileName: "m.m4a", kind: .audio, width: 0, height: 0, duration: 30, hasAudio: true)
        let voice = MediaRef(fileName: "v.m4a", kind: .audio, width: 0, height: 0, duration: 4, hasAudio: true)
        project.addAudio(music, role: .music, at: 0)
        project.addAudio(voice, role: .extracted, at: 2)
        return project
    }

    @Test func candidateFilesSkipMusicSilentAndPhotos() {
        let p = project()
        #expect(p.speechCandidateFiles == ["a.mov", "in.mov", "o.mov", "v.m4a"])
        #expect(p.filesWithoutSpeechAnalysis == p.speechCandidateFiles)
    }

    @Test func storingReplacesAndPrunes() {
        var p = project()
        p.detectedSpeech = [DetectedSpeech(fileName: "gone.mov", spans: [SoundSpan(start: 0, end: 1)]),
                            DetectedSpeech(fileName: "a.mov", spans: [])]
        p.storeDetectedSpeech([DetectedSpeech(fileName: "a.mov", spans: [SoundSpan(start: 1, end: 2)]),
                               DetectedSpeech(fileName: "o.mov")])
        #expect(p.detectedSpeech?.map(\.fileName) == ["a.mov", "o.mov"])
        #expect(p.speechByFile["a.mov"] == [SoundSpan(start: 1, end: 2)])
        #expect(p.filesWithoutSpeechAnalysis == ["in.mov", "v.m4a"])
        var empty = Project(name: "x")
        empty.storeDetectedSpeech([DetectedSpeech(fileName: "a.mov")])
        #expect(empty.detectedSpeech == nil)
    }

    @Test func labelledMarkersAddRemoveAndLookUp() {
        var p = project()
        p.markers = [10]
        let added = p.addLabelledMarkers([MarkerLabel(time: 3, text: "Risadas"), MarkerLabel(time: 10.05, text: "Aplausos")])
        #expect(added == 1)
        #expect(p.sortedMarkers == [3, 10])
        #expect(p.markerLabel(near: 3.1) == "Risadas")
        #expect(p.markerLabel(near: 10) == nil)
        #expect(p.removeLabelledMarkers() == 1)
        #expect(p.sortedMarkers == [10])
        #expect(p.markerLabels == nil)
    }

    @Test func togglingALabelledMarkerOffDropsItsLabel() {
        var p = project()
        p.addLabelledMarkers([MarkerLabel(time: 3, text: "Música")])
        let toggled = p.toggleMarker(at: 3)
        #expect(!toggled)
        #expect(p.markerLabels == nil && p.markers == nil)
    }

    @Test func rippleDeleteMovesLabelsWithTheirMarkers() {
        var p = Project(name: "R")
        p.clips = [Clip(media: video("a.mov"), sourceDuration: 4), Clip(media: video("b.mov"), sourceDuration: 4)]
        p.addLabelledMarkers([MarkerLabel(time: 2, text: "Fala"), MarkerLabel(time: 6, text: "Risadas")])
        p.rippleDeleteClip(p.clips[0].id)
        #expect(p.sortedMarkers == [2])
        #expect(p.markerLabel(near: 2) == "Risadas")
        #expect(p.markerLabels?.count == 1)
    }

    @Test func newFieldsRoundTripAndOldFilesDecode() throws {
        var p = project()
        p.addLabelledMarkers([MarkerLabel(time: 3, text: "Risadas")])
        p.storeDetectedSpeech([DetectedSpeech(fileName: "a.mov", spans: [SoundSpan(start: 1, end: 2)])])
        p.audio[0].ducking = AudioDucking()
        p.audio[0].ducking?.setChoice(.speech)
        let decoded = try ProjectStore.decode(ProjectStore.encode(p))
        #expect(decoded.markerLabels == p.markerLabels)
        #expect(decoded.detectedSpeech == p.detectedSpeech)
        #expect(decoded.audio[0].ducking?.choice == .speech)
        let old = try ProjectStore.decode(Data(#"{"name": "Velho", "markers": [1]}"#.utf8))
        #expect(old.markerLabels == nil && old.detectedSpeech == nil)
    }

    @Test func newStructsReadEveryStoredProperty() throws {
        let label = MarkerLabel(time: 1, text: "Fala")
        let entry = DetectedSpeech(fileName: "a.mov", spans: [SoundSpan(start: 1, end: 2)])
        var ducking = AudioDucking()
        ducking.setChoice(.speech)
        let log = DecodedKeyLog()
        let decoder = JSONDecoder()
        decoder.userInfo[.decodedKeyLog] = log
        _ = try decoder.decode(MarkerLabel.self, from: JSONEncoder().encode(label))
        _ = try decoder.decode(DetectedSpeech.self, from: JSONEncoder().encode(entry))
        _ = try decoder.decode(AudioDucking.self, from: JSONEncoder().encode(ducking))
        for sample in [label, entry, entry.spans[0], ducking] as [Any] {
            let name = String(describing: type(of: sample))
            for child in Mirror(reflecting: sample).children {
                guard let property = child.label else { continue }
                #expect(log.keys.contains("\(name).\(property)"), "\(name).\(property) is not decoded")
            }
        }
        // Missing optional keys keep their defaults.
        let bare = try JSONDecoder().decode(DetectedSpeech.self, from: Data(#"{"fileName":"x.mov"}"#.utf8))
        #expect(bare.spans.isEmpty)
    }
}

// MARK: - Editor: one undo step per applied result

@Suite("Auto edit in the editor", .serialized)
@MainActor
struct AutoEditEditorTests {
    private func makeModel(_ setup: (inout Project) -> Void) throws -> (EditorModel, URL) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("autoedit-\(UUID().uuidString)")
        let store = ProjectStore(documents: base)
        var project = try store.create()
        setup(&project)
        try store.save(project)
        return (EditorModel(project: project, store: store, permissions: FakePermissions()), base)
    }

    @Test func autoColorIsOneUndoStep() throws {
        let (model, base) = try makeModel { $0.clips = [Clip(media: video("a.mov"), sourceDuration: 5)] }
        defer { try? FileManager.default.removeItem(at: base) }
        let id = model.project.clips[0].id
        model.selection = .clip(id)
        #expect(model.canAutoColorSelection)
        var suggestion = AutoColorSuggestion()
        suggestion.exposure = 0.3
        suggestion.vibrance = 0.2
        #expect(model.applyAutoColor(suggestion, toClip: id))
        #expect(model.project.clips[0].adjust.exposure == 0.3 && model.project.clips[0].adjust.vibrance == 0.2)
        model.undo()
        #expect(model.project.clips[0].adjust.isNeutral)
        #expect(!model.canUndo)
    }

    @Test func anEmptySuggestionChangesNothing() throws {
        let (model, base) = try makeModel { $0.clips = [Clip(media: video("a.mov"), sourceDuration: 5)] }
        defer { try? FileManager.default.removeItem(at: base) }
        #expect(!model.applyAutoColor(AutoColorSuggestion(), toClip: model.project.clips[0].id))
        #expect(!model.canUndo)
        #expect(model.toast != nil)
    }

    @Test func autoColorIsNotOfferedForGapsAndGroups() throws {
        let (model, base) = try makeModel {
            $0.clips = [Clip.gap(duration: 1), Clip.compound(of: [Clip(media: video("a.mov"), sourceDuration: 2)])]
        }
        defer { try? FileManager.default.removeItem(at: base) }
        model.selection = .clip(model.project.clips[0].id)
        #expect(!model.canAutoColorSelection)
        model.selection = .clip(model.project.clips[1].id)
        #expect(!model.canAutoColorSelection)
    }

    @Test func highlightsAreOneUndoStep() throws {
        let (model, base) = try makeModel {
            $0.clips = [Clip(media: video("a.mov"), sourceDuration: 20), Clip(media: video("b.mov"), sourceDuration: 20)]
        }
        defer { try? FileManager.default.removeItem(at: base) }
        let original = model.project.clips
        let picks = [HighlightPick(clipID: original[1].id, order: 1, start: 4, duration: 3, score: 1, sceneStart: 0, sceneEnd: 10)]
        #expect(model.applyHighlightPicks(picks))
        #expect(model.project.clips.count == 1 && model.project.clips[0].media.fileName == "b.mov")
        model.undo()
        #expect(model.project.clips == original)
        #expect(!model.applyHighlightPicks([]))
    }

    @Test func soundMarkersAreOneUndoStep() throws {
        let (model, base) = try makeModel { $0.clips = [Clip(media: video("a.mov"), sourceDuration: 20)] }
        defer { try? FileManager.default.removeItem(at: base) }
        let added = model.applySoundMarkers([MarkerLabel(time: 2, text: "Risadas"), MarkerLabel(time: 8, text: "Aplausos")])
        #expect(added == 2)
        #expect(model.project.sortedMarkers == [2, 8])
        model.undo()
        #expect(model.project.markers == nil && model.project.markerLabels == nil)
        model.redo()
        model.removeSoundMarkers()
        #expect(model.project.markers == nil)
        #expect(model.applySoundMarkers([]) == 0)
    }

    @Test func detectedSpeechAndTheChoiceAreOneUndoStep() throws {
        let music = MediaRef(fileName: "m.m4a", kind: .audio, width: 0, height: 0, duration: 30, hasAudio: true)
        var musicID = UUID()
        let (model, base) = try makeModel { project in
            project.clips = [Clip(media: video("a.mov"), sourceDuration: 20)]
            musicID = project.addAudio(music, role: .music, at: 0)
            project.audio[0].ducking = AudioDucking()
        }
        defer { try? FileManager.default.removeItem(at: base) }
        model.applyDetectedSpeech([DetectedSpeech(fileName: "a.mov", spans: [SoundSpan(start: 1, end: 3)])], thenDuck: musicID)
        #expect(model.project.audio[0].ducking?.choice == .speech)
        #expect(model.project.speechByFile["a.mov"]?.count == 1)
        model.undo()
        #expect(model.project.audio[0].ducking?.choice == .voice)
        #expect(model.project.detectedSpeech == nil)
    }

    @Test func choosingAnAnalysedChoiceIsImmediate() throws {
        let music = MediaRef(fileName: "m.m4a", kind: .audio, width: 0, height: 0, duration: 30, hasAudio: true)
        let (model, base) = try makeModel { project in
            project.clips = [Clip(media: video("a.mov"), sourceDuration: 20)]
            project.addAudio(music, role: .music, at: 0)
            project.audio[0].ducking = AudioDucking()
            project.detectedSpeech = [DetectedSpeech(fileName: "a.mov")]
        }
        defer { try? FileManager.default.removeItem(at: base) }
        model.selection = .audio(model.project.audio[0].id)
        model.setDuckChoice(.allSound)
        #expect(model.project.audio[0].ducking?.choice == .allSound)
        // Every file is analysed already: no analysis runs, the choice is set at once.
        model.setDuckChoice(.speech)
        #expect(model.project.audio[0].ducking?.choice == .speech)
        #expect(model.autoEditTask == nil)
        model.undo()
        #expect(model.project.audio[0].ducking?.choice == .allSound)
    }
}

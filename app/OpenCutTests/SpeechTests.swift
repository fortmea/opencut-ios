import Foundation
import Testing
@testable import OpenCut

private func speechVideo(_ name: String = "a.mov", duration: Double = 10, audio: Bool = true) -> MediaRef {
    MediaRef(fileName: name, kind: .video, width: 1920, height: 1080, duration: duration, hasAudio: audio)
}

private func speechPhoto() -> MediaRef {
    MediaRef(fileName: "p.jpg", kind: .photo, width: 1000, height: 1500, duration: 0, hasAudio: false)
}

private func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-6) -> Bool { abs(a - b) < tolerance }

private func caption(_ text: String, start: Double, duration: Double, karaoke: Bool = false) -> OverlayItem {
    var item = TextItem(text: text, isCaption: true, duration: duration)
    if karaoke {
        item.words = Karaoke.timedWords(text.split(separator: " ").enumerated().map { index, word in
            HeardWord(text: String(word), start: start + Double(index) * 0.3, duration: 0.3)
        }, lineStart: start, lineEnd: start + duration)
        item.karaoke = .yellow
    }
    return OverlayItem(start: start, content: .text(item))
}

// MARK: - 045 SpeechAnalyzer captions

@Suite("Speech analyser: transcript words")
struct TranscriptWordsTests {
    @Test func timedPiecesWithSpacesBecomeWords() {
        let words = TranscriptWords.words(from: [[
            TranscriptRun(text: "Hello", start: 0, duration: 0.4),
            TranscriptRun(text: " world", start: 0.5, duration: 0.5),
        ]])
        #expect(words == [HeardWord(text: "Hello", start: 0, duration: 0.4), HeardWord(text: "world", start: 0.5, duration: 0.5)])
    }

    @Test func piecesWithoutASpaceBeforeContinueTheWord() {
        let words = TranscriptWords.words(from: [[
            TranscriptRun(text: " walk", start: 1, duration: 0.3),
            TranscriptRun(text: "ing", start: 1.3, duration: 0.2),
            TranscriptRun(text: ",", start: 1.5, duration: 0.05),
            TranscriptRun(text: " now", start: 2, duration: 0.3),
        ]])
        #expect(words.map(\.text) == ["walking,", "now"])
        #expect(near(words[0].start, 1) && near(words[0].duration, 0.55))
    }

    @Test func untimedPunctuationJoinsThePreviousWord() {
        let words = TranscriptWords.words(from: [[
            TranscriptRun(text: "Done ", start: 0, duration: 0.5),
            TranscriptRun(text: ".", start: nil, duration: 0),
        ]])
        #expect(words == [HeardWord(text: "Done.", start: 0, duration: 0.5)])
    }

    @Test func aPieceWithSeveralWordsSharesItsTimeByLetters() {
        let words = TranscriptWords.words(from: [[TranscriptRun(text: "ab cdef", start: 2, duration: 1.2)]])
        #expect(words.map(\.text) == ["ab", "cdef"])
        #expect(near(words[0].start, 2) && near(words[0].duration, 0.4))
        #expect(near(words[1].start, 2.4) && near(words[1].duration, 0.8))
    }

    @Test func eachResultStartsANewWord() {
        let words = TranscriptWords.words(from: [
            [TranscriptRun(text: "one", start: 0, duration: 0.3)],
            [TranscriptRun(text: "two", start: 1, duration: 0.3)],
        ])
        #expect(words.map(\.text) == ["one", "two"])
    }

    @Test func emptyAndSpaceOnlyPiecesAreSkipped() {
        let words = TranscriptWords.words(from: [[
            TranscriptRun(text: " ", start: 0, duration: 0.1),
            TranscriptRun(text: "", start: nil, duration: 0),
            TranscriptRun(text: "hi", start: 0.2, duration: 0.2),
        ], []])
        #expect(words == [HeardWord(text: "hi", start: 0.2, duration: 0.2)])
        #expect(TranscriptWords.words(from: []).isEmpty)
    }

    @Test func wordTimesFeedTheKaraokeCaptions() {
        let words = TranscriptWords.words(from: [[
            TranscriptRun(text: "Olá", start: 0, duration: 0.4),
            TranscriptRun(text: " pessoal", start: 0.5, duration: 0.5),
            TranscriptRun(text: ".", start: 1.0, duration: 0.05),
            TranscriptRun(text: " Tudo", start: 2.0, duration: 0.3),
            TranscriptRun(text: " bem", start: 2.4, duration: 0.3),
        ]])
        let lines = Captioner.lines(from: words)
        #expect(lines.map(\.text) == ["Olá pessoal.", "Tudo bem"])
        let timed = Karaoke.timedWords(lines[1].words, lineStart: lines[1].start, lineEnd: lines[1].end)
        #expect(timed.map(\.text) == ["Tudo", "bem"])
        #expect(near(timed[1].start, 0.4))
        var item = TextItem(text: lines[1].text, isCaption: true, duration: lines[1].end - lines[1].start)
        item.words = timed
        item.karaoke = .yellow
        #expect(Karaoke.highlightedCharacters(item, at: 0.1) == 4)
        #expect(Karaoke.highlightedCharacters(item, at: 0.5) == 8)
    }
}

@Suite("Speech analyser: engine choice")
struct SpeechSupportTests {
    @Test func installedAnalyserComesFirst() {
        #expect(SpeechSupport(analyzer: .installed, recognizer: true).engine == .analyzer)
        #expect(SpeechSupport(analyzer: .installed, recognizer: false).engine == .analyzer)
    }

    @Test func otherwiseTheOlderRecogniserIsTheFallback() {
        #expect(SpeechSupport(analyzer: .installable, recognizer: true).engine == .recognizer)
        #expect(SpeechSupport(analyzer: .unsupported, recognizer: true).engine == .recognizer)
    }

    @Test func noEngineMeansAMessageNotAServer() {
        #expect(SpeechSupport(analyzer: .unsupported, recognizer: false).engine == nil)
        #expect(SpeechSupport(analyzer: .installable, recognizer: false).engine == nil)
    }

    @Test func installIsOfferedOnlyWhenTheSystemCanInstall() {
        #expect(SpeechSupport(analyzer: .installable, recognizer: true).canInstall)
        #expect(!SpeechSupport(analyzer: .installed, recognizer: true).canInstall)
        #expect(!SpeechSupport(analyzer: .unsupported, recognizer: true).canInstall)
    }
}

// MARK: - 046 Caption translation

@Suite("Caption translation")
struct CaptionTranslationTests {
    private func project() -> Project {
        var project = Project(name: "T")
        project.overlays = [
            caption("segunda", start: 3, duration: 1),
            OverlayItem(start: 0, content: .text(TextItem(text: "Título"))),
            caption("primeira legenda", start: 1, duration: 1.5, karaoke: true),
        ]
        return project
    }

    @Test func sourcesAreTheCaptionsInTimeOrder() {
        let sources = CaptionTranslation.sources(in: project())
        #expect(sources.map(\.text) == ["primeira legenda", "segunda"])
    }

    @Test func translationsAreMatchedByCaptionID() {
        let id = UUID()
        let texts = CaptionTranslation.texts(from: [(id: id.uuidString, text: " first caption "), (id: "nope", text: "x"),
                                                    (id: nil, text: "y"), (id: UUID().uuidString, text: "  ")])
        #expect(texts == [id: "first caption"])
    }

    @Test func replacingKeepsTimesStyleAndPosition() {
        var project = project()
        let before = project
        let ids = CaptionTranslation.sources(in: project).map(\.id)
        let count = project.replaceCaptionTexts([ids[1]: "second", UUID(): "ghost"])
        #expect(count == 1)
        let changed = project.overlays.first { $0.id == ids[1] }
        let original = before.overlays.first { $0.id == ids[1] }
        #expect(changed?.text?.text == "second")
        #expect(changed?.start == original?.start)
        #expect(changed?.text?.duration == original?.text?.duration)
        #expect(changed?.text?.style == original?.text?.style)
        #expect(changed?.text?.transform == original?.text?.transform)
        // The title is not a caption and is left alone.
        #expect(project.overlays.contains { $0.text?.text == "Título" })
    }

    @Test func translatedKaraokeCaptionsKeepHighlighting() throws {
        var project = project()
        let id = CaptionTranslation.sources(in: project)[0].id
        project.replaceCaptionTexts([id: "first   caption"])
        let item = try #require(project.overlays.first { $0.id == id }?.text)
        #expect(item.text == "first caption")
        #expect(item.words?.map(\.text) == ["first", "caption"])
        #expect(Karaoke.highlightedCharacters(item, at: 0) == 5)
        #expect(Karaoke.highlightedCharacters(item, at: 1.4) == 13)
        #expect(item.words?.last.map { near($0.end, 1.5) } == true)
    }

    @Test func wordTimesAreSharedByLetters() {
        let words = CaptionTranslation.timedWords(for: "ab abcd", duration: 3)
        #expect(words.count == 2)
        #expect(near(words[0].end, 1) && near(words[1].start, 1) && near(words[1].end, 3))
        #expect(CaptionTranslation.timedWords(for: "   ", duration: 2).isEmpty)
    }

    @Test func translatedCuesLeaveTheProjectAlone() {
        let project = project()
        let ids = CaptionTranslation.sources(in: project).map(\.id)
        let cues = project.translatedCaptionCues([ids[0]: "first caption"])
        #expect(cues.map(\.text) == ["first caption", "segunda"])
        #expect(cues.map(\.start) == [1, 3])
        #expect(project.captionCues.map(\.text) == ["primeira legenda", "segunda"])
    }
}

@Suite("Caption translation: editor", .serialized)
@MainActor
struct CaptionTranslationEditorTests {
    private func makeModel() throws -> (EditorModel, URL) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("translate-\(UUID().uuidString)")
        let store = ProjectStore(documents: base)
        var project = try store.create()
        project.overlays = [caption("olá", start: 0, duration: 1), caption("tchau", start: 2, duration: 1)]
        try store.save(project)
        return (EditorModel(project: project, store: store, permissions: FakePermissions()), base)
    }

    @Test func replacingIsOneUndoStep() throws {
        let (model, base) = try makeModel()
        defer { try? FileManager.default.removeItem(at: base) }
        let ids = CaptionTranslation.sources(in: model.project).map(\.id)
        model.applyCaptionTranslation([ids[0]: "hello", ids[1]: "bye"])
        #expect(model.project.captionCues.map(\.text) == ["hello", "bye"])
        model.undo()
        #expect(model.project.captionCues.map(\.text) == ["olá", "tchau"])
        #expect(!model.canUndo)
    }

    @Test func nothingTranslatedChangesNothing() throws {
        let (model, base) = try makeModel()
        defer { try? FileManager.default.removeItem(at: base) }
        model.applyCaptionTranslation([:])
        #expect(!model.canUndo)
        #expect(model.toast != nil)
    }

    @Test func translatedSRTKeepsTheProjectCaptions() throws {
        let (model, base) = try makeModel()
        defer { try? FileManager.default.removeItem(at: base) }
        let ids = CaptionTranslation.sources(in: model.project).map(\.id)
        let url = try #require(model.exportTranslatedSRT([ids[0]: "hello"], language: "en"))
        #expect(url.lastPathComponent.hasSuffix(".en.srt"))
        let cues = SRT.parse(try String(contentsOf: url, encoding: .utf8))
        #expect(cues.map(\.text) == ["hello", "tchau"])
        #expect(model.project.captionCues.map(\.text) == ["olá", "tchau"])
        #expect(!model.canUndo)
    }
}

// MARK: - 047 Silence and filler cut

@Suite("Silence cut: levels and silences")
struct SilenceLevelTests {
    @Test func meterGivesOneRMSPerWindowAndClosesThePartialOne() {
        let levels = SilenceCut.levels(samples: [Float](repeating: 0.5, count: 250), sampleRate: 100, window: 1)
        #expect(levels.count == 3)
        #expect(levels.allSatisfy { abs($0 - 0.5) < 1e-6 })
        let square = SilenceCut.levels(samples: [1, -1, 1, -1], sampleRate: 4, window: 1)
        #expect(square == [1])
    }

    @Test func chunksGiveTheSameLevelsAsOneBuffer() {
        let samples = (0 ..< 1000).map { Float(sin(Double($0) * 0.1)) * Float($0 % 7) / 7 }
        var meter = LevelMeter(sampleRate: 100, window: 0.3)
        meter.add(samples[0 ..< 123])
        meter.add(samples[123 ..< 700])
        meter.add(samples[700...])
        meter.finish()
        #expect(meter.levels == SilenceCut.levels(samples: samples, sampleRate: 100, window: 0.3))
    }

    @Test func decibelsOfSilenceAreFinite() {
        #expect(near(SilenceCut.decibels(1), 0))
        #expect(near(SilenceCut.decibels(0.01), -40, 1e-4))
        #expect(SilenceCut.decibels(0).isFinite)
    }

    /// Levels of 0.1 s windows: loud (0.5) except where `quiet` says.
    private func levels(count: Int, quiet: [Range<Int>]) -> [Float] {
        (0 ..< count).map { index in quiet.contains { $0.contains(index) } ? 0.001 : 0.5 }
    }

    @Test func longSilencesArePaddedShortOnesKept() {
        let settings = SilenceSettings(threshold: -40, minimumSilence: 0.6, padding: 0.1)
        // Quiet 2.0–3.0 s (cut) and 5.0–5.3 s (too short).
        let found = SilenceCut.silences(levels: levels(count: 80, quiet: [20 ..< 30, 50 ..< 53]), window: 0.1, settings: settings)
        #expect(found.count == 1)
        #expect(near(found[0].start, 2.1) && near(found[0].end, 2.9))
    }

    @Test func silenceAtTheStartAndEndIsNotPaddedOnTheOuterSide() {
        let settings = SilenceSettings(threshold: -40, minimumSilence: 0.5, padding: 0.2)
        let found = SilenceCut.silences(levels: levels(count: 30, quiet: [0 ..< 8, 22 ..< 30]), window: 0.1, settings: settings)
        #expect(found.count == 2)
        #expect(near(found[0].start, 0) && near(found[0].end, 0.6))
        #expect(near(found[1].start, 2.4) && near(found[1].end, 3.0))
    }

    @Test func thresholdDecidesWhatIsQuiet() {
        let quiet: [Float] = [Float](repeating: 0.02, count: 20) // about -34 dB
        #expect(SilenceCut.silences(levels: quiet, window: 0.1, settings: SilenceSettings(threshold: -40)).isEmpty)
        #expect(SilenceCut.silences(levels: quiet, window: 0.1, settings: SilenceSettings(threshold: -30)).count == 1)
    }
}

@Suite("Silence cut: filler words")
struct FillerWordTests {
    private func words(_ texts: [String]) -> [HeardWord] {
        texts.enumerated().map { HeardWord(text: $1, start: Double($0), duration: 0.5) }
    }

    @Test func defaultsPerLanguage() {
        #expect(SilenceCut.defaultFillers(language: "pt-BR") == ["é", "ãh", "hum", "tipo", "né"])
        #expect(SilenceCut.defaultFillers(language: "en-US") == ["um", "uh", "like", "you know"])
        #expect(SilenceCut.defaultFillers(language: "de-DE").isEmpty)
    }

    @Test func listTypedByTheUserIsNormalised() {
        #expect(SilenceCut.fillers(fromList: " Um, UH ,, you   know ") == ["um", "uh", "you know"])
    }

    @Test func fillersAreFoundIgnoringCaseAndPunctuation() {
        let cuts = SilenceCut.fillerCuts(words: words(["So", "um,", "this", "is", "Uh.", "fine"]), fillers: ["um", "uh"])
        #expect(cuts.map(\.text) == ["um", "uh"])
        #expect(cuts.map(\.start) == [1, 4])
        #expect(near(cuts[0].end, 1.5))
        #expect(cuts.allSatisfy { $0.enabled })
    }

    @Test func phrasesAreMatchedAcrossWordsAndLongestFirst() {
        let cuts = SilenceCut.fillerCuts(words: words(["I", "you", "know", "think", "you"]), fillers: ["you", "you know"])
        #expect(cuts.map(\.text) == ["you know", "you"])
        #expect(near(cuts[0].start, 1) && near(cuts[0].end, 2.5))
    }

    @Test func fillersThatAreAlsoRealWordsStartUnticked() {
        let cuts = SilenceCut.fillerCuts(words: words(["é", "hum", "tipo", "né"]), fillers: SilenceCut.defaultFillers(language: "pt"))
        #expect(cuts.map(\.enabled) == [false, true, false, false])
        // "e" (and) is not "é" (is).
        #expect(SilenceCut.fillerCuts(words: words(["e"]), fillers: ["é"]).isEmpty)
    }
}

@Suite("Silence cut: proposals and cutting")
struct SilenceCutTests {
    @Test func eligibleSpansAreAudibleVideoClipsWithoutTransitions() {
        var muted = Clip(media: speechVideo(), sourceDuration: 2)
        muted.muted = true
        var first = Clip(media: speechVideo(), sourceDuration: 4)
        first.transitionOut = ClipTransition(kind: .dissolve, duration: 1)
        let clips = [first, Clip(media: speechVideo(), sourceDuration: 4), Clip(media: speechPhoto(), sourceDuration: 2),
                     Clip.gap(duration: 1), muted, Clip(media: speechVideo(audio: false), sourceDuration: 2)]
        let spans = SilenceCut.eligibleSpans(clips)
        // first: 0–4 minus the last second; second starts at 3, its first second shared.
        #expect(spans == [TimeSpan(start: 0, end: 3), TimeSpan(start: 4, end: 7)])
    }

    @Test func clipAndUnion() {
        let parts = SilenceCut.clip([TimeSpan(start: 1, end: 6)], to: [TimeSpan(start: 0, end: 2), TimeSpan(start: 5.95, end: 9)])
        #expect(parts == [TimeSpan(start: 1, end: 2)])
        let joined = SilenceCut.union([TimeSpan(start: 3, end: 4), TimeSpan(start: 1, end: 2), TimeSpan(start: 1.5, end: 3.005)])
        #expect(joined == [TimeSpan(start: 1, end: 4)])
    }

    @Test func proposalsCombineSilencesAndFillersInsideEligibleSpans() {
        // 10 s of 0.1 s windows, quiet 1–2 s and 8–9 s; only 0–6 s is eligible.
        let levels: [Float] = (0 ..< 100).map { (10 ..< 20).contains($0) || (80 ..< 90).contains($0) ? 0 : 0.5 }
        let words = [HeardWord(text: "um", start: 4, duration: 0.3), HeardWord(text: "um", start: 7, duration: 0.3)]
        let cuts = SilenceCut.proposals(levels: levels, window: 0.1, settings: SilenceSettings(minimumSilence: 0.5, padding: 0.1),
                                        words: words, fillers: ["um"], eligible: [TimeSpan(start: 0, end: 6)])
        #expect(cuts.map(\.reason) == [.silence, .filler])
        #expect(near(cuts[0].start, 1.1) && near(cuts[0].end, 1.9))
        #expect(cuts[1].start == 4)
        // Silence analysis can be off.
        #expect(SilenceCut.proposals(levels: nil, settings: SilenceSettings(), words: words, fillers: ["um"],
                                     eligible: [TimeSpan(start: 0, end: 10)]).count == 2)
    }

    @Test func cuttingSplitsTheClipAndClosesTheGap() throws {
        var project = Project(name: "S")
        project.clips = [Clip(media: speechVideo(), sourceDuration: 10)]
        project.overlays = [OverlayItem(start: 5, content: .text(TextItem(text: "after"))),
                            caption("inside", start: 2.2, duration: 0.5),
                            caption("across", start: 1.5, duration: 1)]
        _ = project.addAudio(MediaRef(fileName: "m.m4a", kind: .audio, width: 0, height: 0, duration: 20, hasAudio: true), role: .music, at: 8)
        project.markers = [2.5, 6]
        let removed = project.cutMainSpans([TimeSpan(start: 2, end: 3)])
        #expect(near(removed, 1))
        #expect(project.clips.count == 2)
        #expect(near(project.clips[0].sourceDuration, 2) && near(project.clips[1].sourceStart, 3) && near(project.clips[1].sourceDuration, 7))
        #expect(near(Timeline.mainDuration(of: project.clips), 9))
        #expect(project.overlays.first { $0.text?.text == "after" }?.start == 4)
        #expect(!project.overlays.contains { $0.text?.text == "inside" })
        #expect(project.overlays.first { $0.text?.text == "across" }?.start == 1.5)
        #expect(project.audio.first?.start == 7)
        #expect(project.markers == [5])
    }

    @Test func severalCutsKeepTheRightSourceTimes() {
        var project = Project(name: "S")
        project.clips = [Clip(media: speechVideo(), sourceDuration: 10)]
        let removed = project.cutMainSpans([TimeSpan(start: 5, end: 6), TimeSpan(start: 1, end: 2)])
        #expect(near(removed, 2))
        #expect(project.clips.map(\.sourceStart) == [0, 2, 6])
        #expect(zip(project.clips.map(\.sourceDuration), [1.0, 3.0, 4.0]).allSatisfy { pair in near(pair.0, pair.1) })
    }

    @Test func cutsNearAnEdgeTakeTheSliverWithThem() {
        var project = Project(name: "S")
        project.clips = [Clip(media: speechVideo(), sourceDuration: 10)]
        project.cutMainSpans([TimeSpan(start: 0.05, end: 1), TimeSpan(start: 9, end: 9.97)])
        #expect(project.clips.count == 1)
        #expect(near(project.clips[0].sourceStart, 1) && near(project.clips[0].sourceDuration, 8))
    }

    @Test func aCutAcrossTwoClipsCutsBoth() {
        var project = Project(name: "S")
        project.clips = [Clip(media: speechVideo("a.mov"), sourceDuration: 4), Clip(media: speechVideo("b.mov"), sourceDuration: 4)]
        project.cutMainSpans([TimeSpan(start: 3, end: 5)])
        #expect(near(Timeline.mainDuration(of: project.clips), 6))
        #expect(project.clips.map(\.media.fileName) == ["a.mov", "b.mov"])
        #expect(near(project.clips[0].sourceDuration, 3) && near(project.clips[1].sourceStart, 1))
    }

    @Test func fasterClipsCutTheMatchingSource() {
        var project = Project(name: "S")
        var clip = Clip(media: speechVideo(duration: 20), sourceDuration: 20)
        clip.speed = 2
        project.clips = [clip]
        project.cutMainSpans([TimeSpan(start: 1, end: 2)])
        #expect(near(Timeline.mainDuration(of: project.clips), 9))
        #expect(near(project.clips[1].sourceStart, 4))
    }

    @Test func photosGapsAndShortCutsAreLeftAlone() {
        var project = Project(name: "S")
        project.clips = [Clip(media: speechPhoto(), sourceDuration: 3), Clip.gap(duration: 2)]
        #expect(project.cutMainSpans([TimeSpan(start: 0.5, end: 4)]) == 0)
        #expect(project.clips.count == 2)
        project.clips = [Clip(media: speechVideo(), sourceDuration: 10)]
        #expect(project.cutMainSpans([TimeSpan(start: 3, end: 3.05)]) == 0)
        #expect(project.clips.count == 1)
    }
}

@Suite("Silence cut: editor", .serialized)
@MainActor
struct SilenceCutEditorTests {
    private func makeModel() throws -> (EditorModel, URL) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("silence-\(UUID().uuidString)")
        let store = ProjectStore(documents: base)
        var project = try store.create()
        project.clips = [Clip(media: speechVideo(), sourceDuration: 10)]
        try store.save(project)
        return (EditorModel(project: project, store: store, permissions: FakePermissions()), base)
    }

    @Test func applyingIsOneUndoStepAndSkipsUntickedCuts() throws {
        let (model, base) = try makeModel()
        defer { try? FileManager.default.removeItem(at: base) }
        let analysis = CutAnalysis(clips: model.project.clips, cuts: [
            ProposedCut(start: 1, end: 2, reason: .silence),
            ProposedCut(start: 4, end: 4.5, reason: .filler, text: "tipo", enabled: false),
            ProposedCut(start: 6, end: 7, reason: .filler, text: "hum"),
        ])
        model.applyCuts(analysis)
        #expect(near(model.duration, 8))
        #expect(model.project.clips.count == 3)
        model.undo()
        #expect(model.project.clips.count == 1 && near(model.duration, 10))
        #expect(!model.canUndo)
    }

    @Test func aChangedMainTrackIsRefused() throws {
        let (model, base) = try makeModel()
        defer { try? FileManager.default.removeItem(at: base) }
        let analysis = CutAnalysis(clips: model.project.clips, cuts: [ProposedCut(start: 1, end: 2, reason: .silence)])
        model.edit { _ = $0.splitClip(at: 5) }
        model.applyCuts(analysis)
        #expect(model.project.clips.count == 2)
        #expect(near(model.duration, 10))
        #expect(model.toast != nil)
    }

    @Test func nothingTickedDoesNothing() throws {
        let (model, base) = try makeModel()
        defer { try? FileManager.default.removeItem(at: base) }
        model.applyCuts(CutAnalysis(clips: model.project.clips, cuts: [ProposedCut(start: 1, end: 2, reason: .silence, enabled: false)]))
        #expect(!model.canUndo)
    }

    @Test func analysisNeedsAVideoWithSound() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("silence-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let store = ProjectStore(documents: base)
        var project = try store.create()
        project.clips = [Clip(media: speechPhoto(), sourceDuration: 3)]
        try store.save(project)
        let model = EditorModel(project: project, store: store, permissions: FakePermissions())
        #expect(model.silenceCutSpans.isEmpty)
        let result = await model.analyzeCuts(silence: SilenceSettings(), fillers: [], language: "en-US")
        #expect(result == nil)
        #expect(model.toast != nil)
    }
}

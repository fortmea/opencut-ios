import Foundation
import Testing
@testable import OpenCut

// Spec 051: everything the on-device assistant does after the model answered, tested without the model.

private func video(_ name: String, duration: Double = 20) -> MediaRef {
    MediaRef(fileName: name, kind: .video, width: 1920, height: 1080, duration: duration, hasAudio: true)
}

private func caption(_ text: String, at start: Double, duration: Double = 1, words: [TimedWord]? = nil) -> OverlayItem {
    var item = TextItem(text: text, isCaption: true, duration: duration)
    item.words = words
    return OverlayItem(start: start, content: .text(item))
}

private func line(_ index: Int, _ text: String, start: Double, end: Double) -> AssistantTranscript.Line {
    AssistantTranscript.Line(index: index, id: UUID(), start: start, end: end, text: text)
}

@Suite("Assistant: transcript and availability")
struct AssistantTranscriptTests {
    @Test func everyUnavailableReasonHasAMessage() {
        #expect(AssistantAvailability.available.message == nil)
        for reason in [AssistantAvailability.deviceNotEligible, .appleIntelligenceOff, .modelNotReady, .unavailable] {
            #expect(reason.message?.isEmpty == false)
            #expect(AssistantError.unavailable(reason).errorDescription?.isEmpty == false)
        }
    }

    @Test func linesAreTheCaptionsInTimeOrderOnly() {
        var project = Project(name: "P")
        project.overlays = [
            caption("segunda  linha", at: 4),
            OverlayItem(start: 1, content: .text(TextItem(text: "Título"))),
            caption("primeira\nlinha", at: 2),
            caption("   ", at: 6),
        ]
        let lines = AssistantTranscript.lines(of: project)
        #expect(lines.map(\.text) == ["primeira linha", "segunda linha"])
        #expect(lines.map(\.index) == [0, 1])
        #expect(lines[0].id == project.overlays[2].id)
        #expect(lines[1].start == 4 && lines[1].end == 5)
    }

    @Test func numberedTextKeepsWholeLinesInsideTheBudget() {
        let lines = (0 ..< 10).map { line($0, "linha número \($0)", start: Double($0), end: Double($0) + 1.25) }
        let all = AssistantTranscript.numbered(lines)
        #expect(all.count == 10)
        #expect(all.text.hasPrefix("[0] linha número 0\n[1] linha"))
        let cut = AssistantTranscript.numbered(lines, budget: 45)
        #expect(cut.count == 2)
        #expect(cut.text.split(separator: "\n").count == 2)
        // At least one line, even when it alone is over the budget.
        #expect(AssistantTranscript.numbered(lines, budget: 3).count == 1)
        #expect(AssistantTranscript.numbered(lines, durations: true).text.hasPrefix("[0] (1.2 s) linha número 0") ||
                AssistantTranscript.numbered(lines, durations: true).text.hasPrefix("[0] (1.3 s) linha número 0"))
    }

    @Test func plainTextIsCutAtAWord() {
        let lines = [line(0, "um dois três", start: 0, end: 1), line(1, "quatro cinco", start: 1, end: 2)]
        #expect(AssistantTranscript.plain(lines) == "um dois três quatro cinco")
        #expect(AssistantTranscript.plain(lines, budget: 15) == "um dois três")
    }

    @Test func publishingSuggestionIsCleaned() {
        let s = PublishingSuggestion.cleaned(title: "  \"Meu  vídeo\"\n", summary: " Um passeio. ",
                                             hashtags: ["#viagem", "viagem", "##Praia", "fim de semana", "", "#"])
        #expect(s.title == "Meu vídeo")
        #expect(s.summary == "Um passeio.")
        #expect(s.hashtags == ["#viagem", "#Praia", "#fimdesemana"])
        #expect(s.combined == "Meu vídeo\n\nUm passeio.\n\n#viagem #Praia #fimdesemana")
        let many = PublishingSuggestion.cleaned(title: "t", summary: "", hashtags: (0 ..< 20).map { "#t\($0)" })
        #expect(many.hashtags.count == 10)
        #expect(many.combined == "t\n\n" + many.hashtags.joined(separator: " "))
    }
}

@Suite("Assistant: caption clean-up")
struct CaptionCleanupTests {
    @Test func onlyPunctuationCaseAndAccentsMayChange() {
        #expect(CaptionCleanup.isAcceptable(original: "ola tudo bem", fixed: "Olá, tudo bem?"))
        #expect(!CaptionCleanup.isAcceptable(original: "ola tudo bem", fixed: "Olá, tudo ótimo?"))
        #expect(!CaptionCleanup.isAcceptable(original: "ola tudo bem", fixed: "Olá, tudo bem com você?"))
        #expect(!CaptionCleanup.isAcceptable(original: "ola tudo bem", fixed: "tudo bem, olá"))
        #expect(!CaptionCleanup.isAcceptable(original: "ola", fixed: "ola"))
        #expect(!CaptionCleanup.isAcceptable(original: "ola", fixed: ""))
        let long = String(repeating: "a ", count: 40) + "a"
        #expect(!CaptionCleanup.isAcceptable(original: long, fixed: long + String(repeating: "!", count: 20)))
    }

    @Test func fixesDropUnknownRepeatedAndRewrittenLines() {
        let lines = [line(0, "ola tudo bem", start: 0, end: 1), line(1, "vamos la", start: 1, end: 2), line(2, "fim", start: 2, end: 3)]
        let fixes = CaptionCleanup.fixes(lines: lines, proposals: [
            (index: 1, text: "Vamos  lá!"),
            (index: 0, text: "Olá, tudo bem?"),
            (index: 0, text: "Olá! Tudo bem?"),
            (index: 7, text: "Fora"),
            (index: 2, text: "Acabou."),
        ])
        #expect(fixes.map(\.fixed) == ["Olá, tudo bem?", "Vamos lá!"])
        #expect(fixes.map(\.id) == [lines[0].id, lines[1].id])
        #expect(fixes[0].original == "ola tudo bem")
    }

    @Test func chunksCoverEveryLineOnce() {
        let lines = (0 ..< 60).map { line($0, "l\($0)", start: Double($0), end: Double($0) + 1) }
        let chunks = CaptionCleanup.chunks(lines)
        #expect(chunks.map(\.count) == [25, 25, 10])
        #expect(chunks.flatMap { $0 }.map(\.index) == Array(0 ..< 60))
        #expect(CaptionCleanup.chunks([]).isEmpty)
    }

    @Test func applyingKeepsTimingsAndKaraoke() {
        var project = Project(name: "P")
        let words = [TimedWord(text: "ola", start: 0, end: 0.3), TimedWord(text: "tudo", start: 0.3, end: 0.6), TimedWord(text: "bem", start: 0.6, end: 1)]
        var first = caption("ola tudo bem", at: 2, words: words)
        first.text?.karaoke = .yellow
        project.overlays = [first, caption("vamos la", at: 5, words: [TimedWord(text: "vamos", start: 0, end: 0.5), TimedWord(text: "la", start: 0.5, end: 1)])]
        let ids = project.overlays.map(\.id)
        let changed = project.applyCaptionFixes([
            CaptionFix(id: ids[0], original: "ola tudo bem", fixed: "Olá, tudo bem?"),
            CaptionFix(id: ids[1], original: "vamos la", fixed: "Vamos - lá!"),
            CaptionFix(id: UUID(), original: "x", fixed: "X"),
        ])
        #expect(changed == 2)
        let fixed = project.overlays[0]
        #expect(fixed.start == 2 && fixed.duration == 1)
        #expect(fixed.text?.text == "Olá, tudo bem?")
        #expect(fixed.text?.words?.map(\.text) == ["Olá,", "tudo", "bem?"])
        #expect(fixed.text?.words?.map(\.start) == [0, 0.3, 0.6])
        // The words still match the text, so the highlight keeps working ("Olá, tudo" has begun at 0.4 s).
        #expect(fixed.text.map { Karaoke.highlightedCharacters($0, at: 0.4) } == 9)
        // A different word count drops the word times instead of highlighting the wrong words.
        #expect(project.overlays[1].text?.words == nil)
        #expect(project.overlays[1].start == 5)
    }
}

@Suite("Assistant: highlights")
struct AssistantHighlightTests {
    private let lines = (0 ..< 6).map { line($0, "l\($0)", start: Double($0) * 3, end: Double($0) * 3 + 2) }

    @Test func validationIsStrict() throws {
        #expect(throws: TranscriptHighlights.Problem.empty) { try TranscriptHighlights.validated([], lineCount: 6) }
        #expect(throws: TranscriptHighlights.Problem.outOfRange) { try TranscriptHighlights.validated([TranscriptPick(first: 4, last: 6)], lineCount: 6) }
        #expect(throws: TranscriptHighlights.Problem.outOfRange) { try TranscriptHighlights.validated([TranscriptPick(first: -1, last: 2)], lineCount: 6) }
        #expect(throws: TranscriptHighlights.Problem.reversed) { try TranscriptHighlights.validated([TranscriptPick(first: 3, last: 2)], lineCount: 6) }
        #expect(throws: TranscriptHighlights.Problem.overlapping) {
            try TranscriptHighlights.validated([TranscriptPick(first: 0, last: 2), TranscriptPick(first: 2, last: 3)], lineCount: 6)
        }
        let valid = try TranscriptHighlights.validated([TranscriptPick(first: 4, last: 5), TranscriptPick(first: 0, last: 1), TranscriptPick(first: 4, last: 5)], lineCount: 6)
        #expect(valid == [TranscriptPick(first: 0, last: 1), TranscriptPick(first: 4, last: 5)])
    }

    @Test func planPadsClampsAndMerges() {
        // Lines: 0-2, 3-5, 6-8, 9-11, 12-14, 15-17.
        let plan = TranscriptHighlights.plan([TranscriptPick(first: 0, last: 0), TranscriptPick(first: 1, last: 1), TranscriptPick(first: 5, last: 5)],
                                   lines: lines, limit: 16)
        #expect(plan.spans.count == 3)
        #expect(plan.spans[0].start == 0 && abs(plan.spans[0].end - 2.15) < 1e-9)
        #expect(abs(plan.spans[1].start - 2.85) < 1e-9)
        #expect(plan.spans[2].end == 16)
        #expect(plan.lines.map(\.index) == [0, 1, 5])
        // Lines that touch after padding become one span.
        let close = (0 ..< 2).map { line($0, "l", start: Double($0) * 2.2, end: Double($0) * 2.2 + 2) }
        #expect(TranscriptHighlights.plan([TranscriptPick(first: 0, last: 0), TranscriptPick(first: 1, last: 1)], lines: close, limit: 100).spans.count == 1)
        // Nothing left inside the main track.
        #expect(TranscriptHighlights.plan([TranscriptPick(first: 5, last: 5)], lines: lines, limit: 10).spans.isEmpty)
    }

    private func twoClips() -> Project {
        var project = Project(name: "P")
        project.clips = [Clip(media: video("a.mov"), sourceDuration: 10), Clip(media: video("b.mov"), sourceDuration: 10)]
        return project
    }

    @Test func keepOnlyCutsTheMainTrackAndMovesEverythingElse() {
        var project = twoClips()
        let original = project.clips.map(\.id)
        project.overlays = [caption("dentro", at: 3), caption("fora", at: 6), caption("depois", at: 10),
                            OverlayItem(start: 6, content: .text(TextItem(text: "Título")))]
        project.addAudio(MediaRef(fileName: "m.m4a", kind: .audio, width: 0, height: 0, duration: 60, hasAudio: true), role: .music, at: 0)
        project.markers = [3, 7]
        let done = project.keepOnlyMainTrack([KeptSpan(start: 2, end: 4), KeptSpan(start: 9, end: 12), KeptSpan(start: 15, end: 16)])
        #expect(done)
        #expect(project.clips.count == 4)
        #expect(project.clips.map(\.sourceStart) == [2, 9, 0, 5])
        #expect(project.clips.map(\.duration).map { ($0 * 1000).rounded() / 1000 } == [2, 1, 2, 1])
        #expect(abs(Timeline.mainDuration(of: project.clips) - 6) < 1e-9)
        #expect(Set(project.clips.map(\.id)).count == 4, "every piece has its own id")
        #expect(project.clips.contains { $0.id == original[1] })
        let texts = project.overlays.compactMap { item in item.text.map { ($0.text, item.start) } }
        #expect(texts.map { $0.0 } == ["dentro", "depois", "Título"])
        #expect(abs(texts[0].1 - 1) < 1e-9)
        #expect(abs(texts[1].1 - 3) < 1e-9)
        #expect(abs(texts[2].1 - 2) < 1e-9, "a text in removed time moves to the next kept span")
        #expect(project.audio[0].start == 0)
        #expect(project.markers == [1])
    }

    @Test func keepOnlyKeepsTransitionsOnlyWhereTimeRunsOn() {
        var project = twoClips()
        project.clips[0].transitionOut = ClipTransition(kind: .dissolve)
        var across = project
        let changed1 = across.keepOnlyMainTrack([KeptSpan(start: 8, end: 12)])
        #expect(changed1)
        #expect(across.clips.count == 2)
        #expect(across.clips[0].transitionOut?.kind == .dissolve)
        #expect(across.clips[1].transitionOut == nil)
        var apart = project
        let changed2 = apart.keepOnlyMainTrack([KeptSpan(start: 2, end: 4), KeptSpan(start: 12, end: 13)])
        #expect(changed2)
        #expect(apart.clips.allSatisfy { $0.transitionOut == nil })
    }

    @Test func keepOnlyWithNothingOnTheMainTrackChangesNothing() {
        var project = twoClips()
        let before = project
        let changed3 = project.keepOnlyMainTrack([KeptSpan(start: 30, end: 40)])
        #expect(!changed3)
        let changed4 = project.keepOnlyMainTrack([])
        #expect(!changed4)
        #expect(project == before)
    }

    @Test func pieceDoesNotLeaveSlivers() {
        let clip = Clip(media: video("a.mov"), sourceDuration: 10)
        let whole = Project.mainTrackPiece(of: clip, from: 0.05, to: 9.95)
        #expect(whole?.sourceStart == 0 && whole?.duration == 10)
        let middle = Project.mainTrackPiece(of: clip, from: 2, to: 5)
        #expect(middle?.sourceStart == 2 && middle.map { abs($0.duration - 3) < 1e-9 } == true)
        #expect(Project.mainTrackPiece(of: clip, from: 2, to: 2.05) == nil)
    }
}

@Suite("Assistant: commands")
struct AssistantCommandTests {
    private func raw(_ action: String, scope: String = "selection", number: Double = 0, name: String = "") -> AssistantRawCommand {
        AssistantRawCommand(action: action, scope: scope, number: number, name: name)
    }

    @Test func parsesEveryAction() {
        #expect(AssistantCommand.parse(raw("faster", scope: "all")) == .multiplySpeed(1.5, .all))
        #expect(AssistantCommand.parse(raw("faster", number: 2)) == .multiplySpeed(2, .selection))
        #expect(AssistantCommand.parse(raw("slower", number: 2)) == .multiplySpeed(0.5, .selection))
        #expect(AssistantCommand.parse(raw("slower", number: 0.5)) == .multiplySpeed(0.5, .selection))
        #expect(AssistantCommand.parse(raw("slower")) == .multiplySpeed(1 / 1.5, .selection))
        #expect(AssistantCommand.parse(raw("setSpeed", number: 3)) == .setSpeed(3, .selection))
        #expect(AssistantCommand.parse(raw("setSpeed", number: 50)) == nil)
        #expect(AssistantCommand.parse(raw("Mute", scope: "Tudo")) == .mute(true, .all))
        #expect(AssistantCommand.parse(raw("unmute")) == .mute(false, .selection))
        #expect(AssistantCommand.parse(raw("volume", number: 50)) == .volume(0.5, .selection))
        #expect(AssistantCommand.parse(raw("volume", number: 1.5)) == .volume(1.5, .selection))
        #expect(AssistantCommand.parse(raw("volume", number: 900)) == nil)
        #expect(AssistantCommand.parse(raw("captionColor", name: "Amarelo")) == .captionColor(.yellow))
        #expect(AssistantCommand.parse(raw("captionColor", name: "magenta brilhante")) == nil)
        #expect(AssistantCommand.parse(raw("addMarker")) == .addMarker)
        #expect(AssistantCommand.parse(raw("aspectRatio", name: "9:16")) == .aspect(.r9x16))
        #expect(AssistantCommand.parse(raw("aspectRatio", name: "quadrado")) == .aspect(.r1x1))
        #expect(AssistantCommand.parse(raw("aspectRatio", name: "5:7")) == nil)
        #expect(AssistantCommand.parse(raw("filter", scope: "all", name: "Sépia")) == .filter("sepia", .all))
        #expect(AssistantCommand.parse(raw("filter", name: "preto e branco")) == .filter("mono", .selection))
        #expect(AssistantCommand.parse(raw("filter", name: "dramatico")) == .filter("dramatic", .selection))
        #expect(AssistantCommand.parse(raw("filter", name: "inexistente")) == nil)
        #expect(AssistantCommand.parse(raw("removeFilter")) == .filter(nil, .selection))
        #expect(AssistantCommand.parse(raw("deleteProject")) == nil)
        #expect(AssistantCommand.parse(raw("setSpeed", number: .nan)) == nil)
    }

    @Test func requestKeepsKnownUniqueCommandsUpToTheLimit() {
        let parsed = AssistantCommand.parse([raw("faster"), raw("explode"), raw("faster"), raw("addMarker"), raw("mute"),
                                             raw("unmute"), raw("aspectRatio", name: "16:9"), raw("removeFilter"), raw("volume", number: 20)])
        #expect(parsed == [.multiplySpeed(1.5, .selection), .addMarker, .mute(true, .selection), .mute(false, .selection), .aspect(.r16x9)])
        #expect(AssistantCommand.parse([AssistantRawCommand]()).isEmpty)
    }

    @Test func everyCommandHasASummary() {
        let all: [AssistantCommand] = [.setSpeed(2, .all), .multiplySpeed(1.5, .selection), .multiplySpeed(0.5, .all), .mute(true, .all),
                                       .mute(false, .selection), .volume(0.5, .all), .captionColor(.yellow), .captionColor(RGBA.palette[9]),
                                       .addMarker, .aspect(.r9x16), .filter("mono", .all), .filter(nil, .selection)]
        for command in all { #expect(!command.summary.isEmpty) }
    }

    /// A (0–5 s), a 2 s gap (5–7 s), B (7–12 s), an overlay clip, a caption and a music item.
    private func project() -> Project {
        var project = Project(name: "P")
        project.clips = [Clip(media: video("a.mov"), sourceDuration: 5), .gap(duration: 2), Clip(media: video("b.mov"), sourceDuration: 5)]
        project.addOverlay(.clip(Clip(media: video("o.mov"), sourceDuration: 3)), at: 1)
        project.overlays.append(caption("oi", at: 0))
        project.addAudio(MediaRef(fileName: "m.m4a", kind: .audio, width: 0, height: 0, duration: 30, hasAudio: true), role: .music, at: 0)
        return project
    }

    @Test func speedForAllSkipsGapsAndSelectionFallsBackToThePlayhead() {
        var p = project()
        let noSelection = AssistantContext(selection: nil, time: 8)
        let changed5 = p.applyAssistant(.setSpeed(2, .all), context: noSelection)
        #expect(changed5)
        #expect(p.clips.map(\.speed) == [2, 1, 2])
        #expect(p.overlays[0].clip?.speed == 2)
        #expect(p.audio[0].speed == 1)
        // B is now 4.5–7 s on the timeline: the playhead at 5 s is on it.
        let changed6 = p.applyAssistant(.multiplySpeed(1.5, .selection), context: AssistantContext(selection: nil, time: 5))
        #expect(changed6)
        #expect(p.clips.map(\.speed) == [2, 1, 3])
        // A selected audio item is a target for speed.
        let changed7 = p.applyAssistant(.multiplySpeed(0.5, .selection), context: AssistantContext(selection: .audio(p.audio[0].id), time: 0))
        #expect(changed7)
        #expect(p.audio[0].speed == 0.5)
        // The playhead on the gap: nothing to change.
        var gap = project()
        let changed8 = gap.applyAssistant(.setSpeed(2, .selection), context: AssistantContext(selection: nil, time: 6))
        #expect(!changed8)
    }

    @Test func muteVolumeColourMarkerFormatAndFilter() {
        var p = project()
        let a = p.clips[0].id
        let context = AssistantContext(selection: .clip(a), time: 2)
        let changed9 = p.applyAssistant(.mute(true, .all), context: context)
        #expect(changed9)
        #expect(p.clips.filter { !$0.isGapClip }.allSatisfy { $0.muted })
        let changed10 = p.applyAssistant(.volume(0.5, .selection), context: context)
        #expect(changed10)
        #expect(p.clips[0].volume == 0.5 && !p.clips[0].muted)
        #expect(p.clips[2].muted)
        let changed11 = p.applyAssistant(.captionColor(.yellow), context: context)
        #expect(changed11)
        #expect(p.overlays.compactMap(\.text).allSatisfy { $0.style.color == .yellow })
        let changed12 = p.applyAssistant(.addMarker, context: context)
        #expect(changed12)
        let changed13 = p.applyAssistant(.addMarker, context: context)
        #expect(!changed13, "a second marker in the same place is not added (nor removed)")
        #expect(p.markers == [2])
        let changed14 = p.applyAssistant(.aspect(.r9x16), context: context)
        #expect(changed14)
        #expect(p.canvas.aspect == .r9x16)
        let changed15 = p.applyAssistant(.filter("mono", .all), context: context)
        #expect(changed15)
        #expect(p.clips.map { $0.filter?.id } == ["mono", nil, "mono"])
        #expect(p.overlays[0].clip?.filter?.id == "mono")
        let changed16 = p.applyAssistant(.filter(nil, .selection), context: context)
        #expect(changed16)
        #expect(p.clips.map { $0.filter?.id } == [nil, nil, "mono"])
    }

    @Test func aTextSelectionIsNotAClipTarget() {
        var p = project()
        let text = p.overlays[1].id
        #expect(p.commandTargets(.selection, context: AssistantContext(selection: .overlay(text), time: 0)).isEmpty)
        let changed17 = p.applyAssistant(.mute(true, .selection), context: AssistantContext(selection: .overlay(text), time: 0))
        #expect(!changed17)
        var empty = Project(name: "E")
        let changed18 = empty.applyAssistant(.captionColor(.red), context: AssistantContext(selection: nil, time: 0))
        #expect(!changed18)
    }

    @Test func severalCommandsCountWhatChanged() {
        var p = project()
        let changed = p.applyAssistantCommands([.aspect(.r1x1), .aspect(.r1x1), .addMarker], context: AssistantContext(selection: nil, time: 1))
        #expect(changed == 2)
    }
}

@Suite("Assistant: editor", .serialized)
@MainActor
struct AssistantEditorTests {
    private func makeModel(_ body: (inout Project) -> Void) throws -> (EditorModel, URL) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("assistant-\(UUID().uuidString)")
        let store = ProjectStore(documents: base)
        var project = try store.create()
        body(&project)
        try store.save(project)
        return (EditorModel(project: project, store: store, permissions: FakePermissions()), base)
    }

    @Test func commandsAreOneUndoStep() throws {
        let (model, base) = try makeModel { $0.clips = [Clip(media: video("a.mov"), sourceDuration: 5)] }
        defer { try? FileManager.default.removeItem(at: base) }
        let before = model.project
        model.applyAssistantCommands([.setSpeed(2, .selection), .addMarker, .aspect(.r9x16)])
        #expect(model.project.clips[0].speed == 2)
        #expect(model.project.markers == [0])
        #expect(model.project.canvas.aspect == .r9x16)
        model.undo()
        #expect(model.project.clips == before.clips)
        #expect(model.project.markers == nil)
        #expect(model.project.canvas == before.canvas)
        #expect(!model.canUndo)
        model.close()
    }

    @Test func captionFixesAreOneUndoStep() throws {
        let (model, base) = try makeModel { $0.overlays = [caption("ola", at: 0), caption("tchau", at: 2)] }
        defer { try? FileManager.default.removeItem(at: base) }
        let lines = model.assistantLines
        #expect(lines.count == 2)
        let fixes = CaptionCleanup.fixes(lines: lines, proposals: [(index: 0, text: "Olá!"), (index: 1, text: "Tchau.")])
        model.applyCaptionFixes(fixes)
        #expect(model.project.overlays.compactMap(\.text?.text) == ["Olá!", "Tchau."])
        model.undo()
        #expect(model.project.overlays.compactMap(\.text?.text) == ["ola", "tchau"])
        #expect(!model.canUndo)
        model.close()
    }

    @Test func highlightPlanIsValidatedAndAppliedAsOneUndoStep() throws {
        let (model, base) = try makeModel { project in
            project.clips = [Clip(media: video("a.mov"), sourceDuration: 20)]
            project.overlays = [caption("um", at: 1, duration: 2), caption("dois", at: 5, duration: 2), caption("três", at: 12, duration: 2)]
        }
        defer { try? FileManager.default.removeItem(at: base) }
        let lines = model.assistantLines
        #expect(throws: AssistantError.unusableAnswer) {
            try model.highlightPlan(picks: [TranscriptPick(first: 0, last: 1), TranscriptPick(first: 1, last: 2)], lines: lines)
        }
        #expect(throws: AssistantError.unusableAnswer) { try model.highlightPlan(picks: [TranscriptPick(first: 0, last: 9)], lines: lines) }
        let plan = try model.highlightPlan(picks: [TranscriptPick(first: 0, last: 0), TranscriptPick(first: 2, last: 2)], lines: lines)
        #expect(plan.spans.count == 2)
        let before = model.project
        model.applyHighlights(plan)
        #expect(model.project.clips.count == 2)
        #expect(abs(Timeline.mainDuration(of: model.project.clips) - plan.duration) < 1e-6)
        #expect(model.project.overlays.compactMap(\.text?.text) == ["um", "três"])
        model.undo()
        #expect(model.project.clips == before.clips)
        #expect(model.project.overlays == before.overlays)
        model.close()
    }

    @Test func assistantPanelFollowsEverySelection() {
        for kind in [SelectionKind.none, .mainClip, .overlayClip, .text, .sticker, .audio, .transition] {
            #expect(Panel.assistant.follows(kind))
        }
    }
}

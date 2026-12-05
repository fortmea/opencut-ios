import Foundation

/// The on-device assistant (spec 051): asks `Assistant` (Foundation Models), validates the answer
/// with the pure code in `AssistantEdits.swift`, and applies what the user confirmed as one undo step.
extension EditorModel {
    var assistantAvailability: AssistantAvailability { Assistant.availability }

    /// The captions in time order, as the assistant reads them.
    var assistantLines: [AssistantTranscript.Line] { AssistantTranscript.lines(of: project) }

    private func readyLines() throws -> [AssistantTranscript.Line] {
        let availability = assistantAvailability
        guard availability == .available else { throw AssistantError.unavailable(availability) }
        let lines = assistantLines
        guard !lines.isEmpty else { throw AssistantError.noCaptions }
        return lines
    }

    // MARK: Title, description and hashtags

    func assistantPublishing() async throws -> PublishingSuggestion {
        let lines = try readyLines()
        let suggestion = try await Assistant.publishing(transcript: AssistantTranscript.plain(lines))
        guard !suggestion.title.isEmpty || !suggestion.summary.isEmpty else { throw AssistantError.unusableAnswer }
        return suggestion
    }

    // MARK: Caption clean-up

    /// Corrections for every caption, asked in chunks. Only acceptable fixes come back (see `CaptionCleanup`).
    func assistantCaptionFixes() async throws -> [CaptionFix] {
        let lines = try readyLines()
        var fixes: [CaptionFix] = []
        for chunk in CaptionCleanup.chunks(lines) {
            try Task.checkCancellation()
            let numbered = AssistantTranscript.numbered(chunk, budget: Int.max).text
            let proposals = try await Assistant.captionFixes(numbered: numbered)
            fixes += CaptionCleanup.fixes(lines: chunk, proposals: proposals)
        }
        return fixes
    }

    /// Writes reviewed fixes into the captions: one undo step.
    func applyCaptionFixes(_ fixes: [CaptionFix]) {
        var changed = 0
        edit { changed = $0.applyCaptionFixes(fixes) }
        toast = changed == 0 ? String(localized: "Nenhuma legenda foi alterada.") : String(localized: "\(changed) legenda(s) corrigida(s).")
    }

    // MARK: Highlights

    /// The spans of the main track worth keeping for a video of about `target` seconds.
    func assistantHighlights(target: Int) async throws -> TranscriptCut {
        guard !project.clips.isEmpty else { throw AssistantError.noMainTrack }
        let lines = try readyLines()
        let numbered = AssistantTranscript.numbered(lines, durations: true)
        let picks = try await Assistant.highlights(numbered: numbered.text, target: target)
        return try highlightPlan(picks: picks, lines: Array(lines.prefix(numbered.count)))
    }

    /// Validates the model's picks and turns them into spans of the main track.
    func highlightPlan(picks: [TranscriptPick], lines: [AssistantTranscript.Line]) throws -> TranscriptCut {
        guard let valid = try? TranscriptHighlights.validated(picks, lineCount: lines.count) else { throw AssistantError.unusableAnswer }
        let plan = TranscriptHighlights.plan(valid, lines: lines, limit: Timeline.mainDuration(of: project.clips))
        guard !plan.spans.isEmpty else { throw AssistantError.unusableAnswer }
        return plan
    }

    /// Cuts the main track down to the plan: one undo step.
    func applyHighlights(_ plan: TranscriptCut) {
        var done = false
        edit { done = $0.keepOnlyMainTrack(plan.spans) }
        guard done else {
            toast = String(localized: "Nenhum trecho escolhido está na trilha principal.")
            return
        }
        selection = nil
        seek(0)
        let length = String(format: "%.1f", plan.duration)
        toast = String(localized: "Vídeo cortado para os melhores momentos (\(length) s).")
    }

    // MARK: Commands

    /// The commands a request asks for, decoded and limited to the safe set.
    func assistantCommands(for request: String) async throws -> [AssistantCommand] {
        let availability = assistantAvailability
        guard availability == .available else { throw AssistantError.unavailable(availability) }
        let text = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw AssistantError.nothingUnderstood }
        let raws = try await Assistant.commands(for: String(text.prefix(500)))
        let commands = AssistantCommand.parse(raws)
        guard !commands.isEmpty else { throw AssistantError.nothingUnderstood }
        return commands
    }

    /// Applies confirmed commands at the current selection and playhead: one undo step.
    func applyAssistantCommands(_ commands: [AssistantCommand]) {
        let context = AssistantContext(selection: selection, time: time)
        var changed = 0
        edit { changed = $0.applyAssistantCommands(commands, context: context) }
        toast = changed == 0 ? String(localized: "Nada para mudar: selecione um clipe ou ponha o cursor sobre um.") : String(localized: "Pronto.")
    }
}

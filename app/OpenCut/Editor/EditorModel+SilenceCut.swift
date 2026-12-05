import CoreGraphics
import Foundation

/// The result of looking for silences and filler words, kept by the panel for review.
struct CutAnalysis: Sendable, Equatable {
    /// The main track that was analysed; the cuts are only applied to the same main track.
    var clips: [Clip]
    var cuts: [ProposedCut]
}

extension EditorModel {
    /// Main-track stretches whose sound can be judged (video clips with audible sound).
    var silenceCutSpans: [TimeSpan] { SilenceCut.eligibleSpans(project.clips) }

    /// Finds silences (from the sound level) and filler words (from on-device speech recognition)
    /// on the main track. Nothing changes until `applyCuts`. Returns nil (with a toast) on failure.
    func analyzeCuts(silence: SilenceSettings?, fillers: [String], language: String) async -> CutAnalysis? {
        let eligible = silenceCutSpans
        guard !eligible.isEmpty else {
            toast = String(localized: "Nenhum clipe de vídeo com som na trilha principal.")
            return nil
        }
        guard silence != nil || !fillers.isEmpty else { return nil }
        if !fillers.isEmpty {
            guard await speechAllowed() else {
                toast = String(localized: "Reconhecimento de fala sem permissão. Ative em Ajustes.")
                return nil
            }
        }
        let clips = project.clips
        showBusy(String(localized: "Analisando o som no dispositivo…"))
        defer { showBusy(nil) }
        do {
            // Only the main track's own sound: music, voice-overs and overlays would hide its silences.
            var mainOnly = project
            mainOnly.overlays = []
            mainOnly.audio = []
            let folder = store.mediaFolder(for: project.id)
            let builder = CompositionBuilder(mediaURL: { name in folder.appendingPathComponent(name) })
            let built = try await builder.build(mainOnly, renderSize: CGSize(width: 64, height: 64), frameRate: 30)
            let sound = FileManager.default.temporaryDirectory.appendingPathComponent("silences-\(UUID().uuidString).m4a")
            defer { try? FileManager.default.removeItem(at: sound) }
            try await Captioner.exportSound(of: built, to: sound)
            var levels: [Float]?
            if silence != nil {
                levels = try await SoundLevels.levels(in: sound, window: SilenceCut.window)
            }
            var words: [HeardWord] = []
            if !fillers.isEmpty {
                words = try await SpeechTranscription.words(in: sound, locale: Locale(identifier: language), audioSeconds: built.duration)
            }
            let cuts = SilenceCut.proposals(levels: levels, settings: silence ?? SilenceSettings(), words: words,
                                            fillers: fillers, eligible: eligible)
            if cuts.isEmpty { toast = String(localized: "Nada para cortar.") }
            return CutAnalysis(clips: clips, cuts: cuts)
        } catch {
            toast = error is CancellationError ? String(localized: "Cancelado.") : error.localizedDescription
            return nil
        }
    }

    /// Cuts the ticked stretches out of the main track and closes the gaps: one undo step. Refused
    /// when the main track changed since the analysis (the times would no longer match).
    func applyCuts(_ analysis: CutAnalysis) {
        guard analysis.clips == project.clips else {
            toast = String(localized: "A trilha principal mudou desde a análise. Analise de novo.")
            return
        }
        let spans = analysis.cuts.filter(\.enabled).map(\.span)
        guard !spans.isEmpty else {
            toast = String(localized: "Nenhum trecho marcado.")
            return
        }
        var removed = 0.0
        edit { removed = $0.cutMainSpans(spans) }
        let seconds = String(format: "%.1f", removed)
        toast = String(localized: "\(seconds) s removidos.")
    }

    /// Whether speech recognition may run, asking the first time.
    private func speechAllowed() async -> Bool {
        switch permissions.speechStatus() {
        case .granted: return true
        case .denied: return false
        case .undetermined:
            // The system prompt can end the process on some hosts: keep the work first.
            saveNow()
            return await permissions.requestSpeech()
        }
    }
}

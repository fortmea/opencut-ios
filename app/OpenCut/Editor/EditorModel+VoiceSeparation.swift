import Foundation

/// "Separar voz" (056): separates the voice of the selected clip or audio item from its music with the installed
/// Demucs model pack, adds the parts as new audio items and silences the original, in one undo step.
extension EditorModel {
    /// The installed source separation pack, if any.
    var separationModel: InstalledModel? {
        ModelPackStore.shared.installed(kind: .sourceSeparation)
    }

    /// What "Separar voz" would separate now.
    var separationSource: SeparationSource? {
        project.separationSource(for: selection)
    }

    /// Starts the separation of the selected clip with sound or audio item.
    func separateVoice(mode: VoiceSeparationMode) {
        guard separationTask == nil, busy == nil else { return }
        let installed = separationModel
        let source = separationSource
        if let problem = VoiceSeparationProblem.check(source: source, hasModel: installed != nil) {
            toast = problem.message
            return
        }
        guard let source, let installed else { return }
        if source.sourceDuration > SeparationSource.maximumDuration + 1 {
            toast = SourceSeparationError.tooLong.localizedDescription
            return
        }
        preview.pause()
        separationTask = Task { await runSeparation(source: source, mode: mode, model: installed) }
    }

    private func runSeparation(source: SeparationSource, mode: VoiceSeparationMode, model: InstalledModel) async {
        setBusy(String(localized: "Separando a voz…"), progress: 0, cancellable: true)
        defer {
            setBusy(nil)
            separationTask = nil
        }
        do {
            let files = try await SourceSeparator.separate(
                mediaURL(source.media), start: source.sourceStart, duration: source.sourceDuration, mode: mode,
                model: model, into: store.mediaFolder(for: project.id),
                progress: { value in Task { @MainActor [weak self] in self?.setBusyProgress(value) } })
            applySeparation(files, from: source)
        } catch is CancellationError {
            toast = String(localized: "Cancelado.")
        } catch {
            toast = error.localizedDescription
        }
    }

    /// Adds the separated files and silences the original (one undo step). Separate from the job so it can be tested
    /// without a model.
    func applySeparation(_ files: SeparatedFiles, from source: SeparationSource) {
        guard project.exists(source.selection), files.voice != nil || files.music != nil else { return }
        var added: [UUID] = []
        edit { added = $0.addSeparatedAudio(from: source, voice: files.voice, music: files.music) }
        if let first = added.first { selection = .audio(first) }
        toast = String(localized: "Voz separada. O som original foi silenciado.")
    }
}

import AVFoundation
import Foundation

/// Automatic editing (cycle 2026-12-07, squad L): one-tap colour (048), highlight reel (049) and sound
/// classification for markers and ducking under speech (050). The analyses run on the device in
/// `autoEditTask`, which the busy overlay can cancel; each result is applied with one `edit` (one undo step).
extension EditorModel {
    private func finishAutoEdit() {
        setBusy(nil)
        autoEditTask = nil
    }

    private func report(_ error: Error) {
        toast = error is CancellationError || Task.isCancelled ? String(localized: "Cancelado.") : error.localizedDescription
    }

    // MARK: Auto colour (048)

    /// Whether Auto can look at the selected clip (a video or photo, not a gap or group).
    var canAutoColorSelection: Bool {
        guard let clip = selectedClip else { return false }
        return !clip.isGapClip && !clip.isCompound && clip.media.kind != .audio
    }

    /// Looks at a few frames of the selected clip and sets its adjustments to Core Image's automatic
    /// enhancement. One undo step; the sliders can then be tweaked as usual.
    func autoColorSelected() {
        guard let clip = selectedClip, canAutoColorSelection else {
            toast = String(localized: "Selecione um clipe de vídeo ou foto.")
            return
        }
        guard autoEditTask == nil else { return }
        let id = clip.id
        let url = mediaURL(clip.media)
        let isPhoto = clip.isPhoto
        let times = AutoColor.sampleTimes(sourceStart: clip.sourceStart, sourceDuration: clip.sourceDuration, isPhoto: isPhoto)
        setBusy("Analisando as cores…", cancellable: true)
        autoEditTask = Task {
            defer { self.finishAutoEdit() }
            do {
                let frames = try await AutoColorAnalyzer.readings(url: url, isPhoto: isPhoto, times: times)
                try Task.checkCancellation()
                let suggestion = AutoColor.average(frames.map { AutoColor.suggestion(from: $0) })
                self.applyAutoColor(suggestion, toClip: id)
            } catch {
                self.report(error)
            }
        }
    }

    /// Puts an Auto suggestion into a clip's adjustments (one undo step). Returns false when there was
    /// nothing to change.
    @discardableResult
    func applyAutoColor(_ suggestion: AutoColorSuggestion, toClip id: UUID) -> Bool {
        guard !suggestion.isEmpty, project.clip(id) != nil else {
            toast = String(localized: "A imagem já parece equilibrada.")
            return false
        }
        edit { $0.updateClip(id) { $0.adjust = AutoColor.apply(suggestion, to: $0.adjust) } }
        toast = String(localized: "Cor automática aplicada. Ajuste os controles se quiser.")
        return true
    }

    // MARK: Highlights (049)

    /// The music whose beats the reel's cuts can follow: the selected music, or the first one with beats.
    var highlightBeatsSource: AudioItem? {
        if let selected = selectedAudio, selected.role == .music, !selected.timelineBeats.isEmpty { return selected }
        return project.audio.first { $0.role == .music && !$0.timelineBeats.isEmpty }
    }

    /// Analyses the main track's videos and replaces the main track with their best moments, about
    /// `target` seconds long (one undo step).
    func createHighlights(target: Double, snapToBeats: Bool) {
        guard !isEditingCompound else {
            toast = String(localized: "Saia do grupo para criar destaques.")
            return
        }
        let sources = project.highlightSourceClips
        guard !sources.isEmpty else {
            toast = String(localized: "Adicione vídeos à trilha principal primeiro.")
            return
        }
        guard autoEditTask == nil else { return }
        let beats = snapToBeats ? (highlightBeatsSource?.timelineBeats ?? []) : []
        let jobs = sources.map { (id: $0.id, url: mediaURL($0.media), start: $0.sourceStart, end: $0.sourceStart + $0.sourceDuration) }
        preview.pause()
        panel = nil
        setBusy("Procurando os melhores momentos…", progress: 0, cancellable: true)
        autoEditTask = Task {
            defer { self.finishAutoEdit() }
            do {
                var analysed: [HighlightSource] = []
                let count = Double(jobs.count)
                for (index, job) in jobs.enumerated() {
                    let measures: [FrameMeasure]
                    do {
                        measures = try await HighlightAnalyzer.measure(url: job.url, start: job.start, end: job.end) { value in
                            Task { @MainActor [weak self] in self?.setBusyProgress((Double(index) + value) / count) }
                        }
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        // An unreadable clip is left out; the others still make the reel.
                        continue
                    }
                    try Task.checkCancellation()
                    let scores = Highlights.scores(measures)
                    let samples = zip(measures, scores).map { HighlightSample(time: $0.time, score: $1, change: $0.change) }
                    analysed.append(HighlightSource(clipID: job.id, start: job.start, end: job.end, samples: samples))
                }
                guard !analysed.isEmpty else { throw MediaError.unreadable }
                self.applyHighlightPicks(Highlights.plan(analysed, target: target, beats: beats))
            } catch {
                self.report(error)
            }
        }
    }

    /// Replaces the main track with the picks (one undo step). Returns false when nothing was applied.
    @discardableResult
    func applyHighlightPicks(_ picks: [HighlightPick]) -> Bool {
        var applied = false
        edit { applied = $0.applyHighlights(picks) }
        guard applied else {
            toast = String(localized: "Nenhum bom trecho encontrado.")
            return false
        }
        seek(0)
        let total = Int(picks.reduce(0) { $0 + $1.duration }.rounded())
        toast = String(localized: "Destaques: \(picks.count) trechos, \(total) s. Desfazer volta ao original.")
        return true
    }

    // MARK: Sound markers (050)

    /// Listens to the project's mix and puts a labelled marker where the chosen kinds of sound start.
    func markSounds(_ groups: [SoundGroup]) {
        guard !project.isEmpty, autoEditTask == nil else { return }
        guard !groups.isEmpty else {
            toast = String(localized: "Escolha ao menos um tipo de som.")
            return
        }
        guard project.allMedia.contains(where: { $0.hasAudio }) else {
            toast = String(localized: "O projeto não tem som.")
            return
        }
        let snapshot = project
        let folder = store.mediaFolder(for: project.id)
        preview.pause()
        panel = nil
        setBusy("Ouvindo o projeto no dispositivo…", cancellable: true)
        autoEditTask = Task {
            defer { self.finishAutoEdit() }
            do {
                let builder = CompositionBuilder(mediaURL: { name in folder.appendingPathComponent(name) })
                let built = try await builder.build(snapshot, renderSize: CGSize(width: 64, height: 64), frameRate: 30)
                let sound = FileManager.default.temporaryDirectory.appendingPathComponent("sounds-\(UUID().uuidString).m4a")
                defer { try? FileManager.default.removeItem(at: sound) }
                try await Captioner.exportSound(of: built, to: sound)
                try Task.checkCancellation()
                let windows = try await SoundClassifier.windows(in: sound)
                try Task.checkCancellation()
                self.applySoundMarkers(SoundDetection.markers(for: groups, in: windows, existing: self.project.sortedMarkers))
            } catch {
                self.report(error)
            }
        }
    }

    /// Adds sound markers (one undo step). Returns how many were added.
    @discardableResult
    func applySoundMarkers(_ markers: [MarkerLabel]) -> Int {
        guard !markers.isEmpty else {
            toast = String(localized: "Nenhum desses sons foi encontrado.")
            return 0
        }
        var added = 0
        edit { added = $0.addLabelledMarkers(markers) }
        toast = String(localized: "\(added) marcador(es) de som adicionados.")
        return added
    }

    /// Removes every labelled (sound) marker, one undo step.
    func removeSoundMarkers() {
        var removed = 0
        edit { removed = $0.removeLabelledMarkers() }
        toast = String(localized: "\(removed) marcador(es) de som removidos.")
    }

    // MARK: Ducking under detected speech (050)

    /// Sets "Abaixar sob" of the selected music. "Fala" first finds the speech in clips not analysed yet.
    func setDuckChoice(_ choice: DuckChoice) {
        guard let item = selectedAudio, item.ducking != nil else { return }
        let id = item.id
        if choice == .speech, !project.filesWithoutSpeechAnalysis.isEmpty {
            analyseSpeech(files: project.filesWithoutSpeechAnalysis, thenDuck: id)
            return
        }
        edit { $0.updateAudio(id) { $0.ducking?.setChoice(choice) } }
    }

    /// Finds where speech is heard in the given media files; with `id`, that music then ducks under it.
    /// Everything is applied in one undo step.
    func analyseSpeech(files: [String], thenDuck id: UUID?) {
        guard autoEditTask == nil, !files.isEmpty else { return }
        let targets = files.map { (name: $0, url: store.mediaURL(project: project.id, fileName: $0)) }
        preview.pause()
        setBusy("Procurando fala nos clipes…", progress: 0, cancellable: true)
        autoEditTask = Task {
            defer { self.finishAutoEdit() }
            var found: [DetectedSpeech] = []
            var failures = 0
            for (index, target) in targets.enumerated() {
                if Task.isCancelled { break }
                do {
                    let windows = try await SoundClassifier.windows(in: target.url)
                    found.append(SoundDetection.speech(fileName: target.name, windows: windows))
                } catch {
                    failures += 1
                }
                self.setBusyProgress(Double(index + 1) / Double(targets.count))
            }
            if Task.isCancelled {
                self.toast = String(localized: "Cancelado.")
                return
            }
            self.applyDetectedSpeech(found, thenDuck: id, failures: failures)
        }
    }

    /// Stores detected speech and (with `id`) switches that music to duck under it, in one undo step.
    func applyDetectedSpeech(_ entries: [DetectedSpeech], thenDuck id: UUID?, failures: Int = 0) {
        guard !entries.isEmpty else {
            toast = String(localized: "Não foi possível analisar o som dos clipes.")
            return
        }
        edit { project in
            project.storeDetectedSpeech(entries)
            if let id { project.updateAudio(id) { $0.ducking?.setChoice(.speech) } }
        }
        let spans = entries.reduce(0) { $0 + $1.spans.count }
        toast = failures > 0
            ? String(localized: "Fala encontrada em \(spans) trecho(s); \(failures) arquivo(s) não puderam ser analisados.")
            : String(localized: "Fala encontrada em \(spans) trecho(s).")
    }
}

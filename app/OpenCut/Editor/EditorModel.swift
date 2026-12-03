import AVFoundation
import Foundation
import Observation

/// The tool panels shown under the preview.
enum Panel: String, Identifiable, Sendable {
    case speed, volume, animation, filters, adjust, effects, text, transition
    case canvas, background, export, captions, stickers, transform, crop, chromaKey, blend, voiceover

    var id: String { rawValue }
}

/// State and actions of the editor screen. Every change goes through `edit`, which records one
/// undo step (or none while a gesture or slider is being dragged), autosaves and refreshes the
/// preview.
@MainActor
@Observable
final class EditorModel {
    let store: ProjectStore
    let preview: PreviewPlayer
    let exporter: Exporter
    let recorder = VoiceRecorder()

    private(set) var project: Project
    var selection: Selection? {
        didSet { if selection != oldValue, panel != .export, panel != .canvas { panel = nil } }
    }
    var panel: Panel?
    /// Timeline zoom.
    var pixelsPerSecond: Double = 60
    /// A short message shown over the editor.
    var toast: String?
    /// A long task in progress, with a description.
    private(set) var busy: String?
    private(set) var busyProgress: Double?

    @ObservationIgnored private var undoStack: [Project] = []
    @ObservationIgnored private var redoStack: [Project] = []
    private(set) var canUndo = false
    private(set) var canRedo = false
    @ObservationIgnored private var interacting = false
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var recordingStart: Double = 0

    init(project: Project, store: ProjectStore) {
        self.project = project
        self.store = store
        let folder = store.mediaFolder(for: project.id)
        let resolver: (String) -> URL = { name in folder.appendingPathComponent(name) }
        preview = PreviewPlayer(mediaURL: resolver)
        exporter = Exporter(mediaURL: resolver, exportsFolder: store.exportsFolder)
        preview.schedule(project, delay: .zero)
    }

    var time: Double { preview.currentTime }
    var duration: Double { Timeline.duration(of: project) }

    func mediaURL(_ media: MediaRef) -> URL {
        store.mediaURL(project: project.id, fileName: media.fileName)
    }

    // MARK: Changes and undo

    func edit(_ body: (inout Project) -> Void) {
        var next = project
        body(&next)
        guard next != project else { return }
        if !interacting {
            undoStack.append(project)
            if undoStack.count > 100 { undoStack.removeFirst() }
            redoStack.removeAll()
        }
        apply(next)
    }

    /// Starts a gesture or slider drag: the whole drag becomes one undo step.
    func beginInteraction() {
        guard !interacting else { return }
        undoStack.append(project)
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack.removeAll()
        interacting = true
        canUndo = true
    }

    func endInteraction() {
        interacting = false
        if let last = undoStack.last, last == project { undoStack.removeLast() }
        updateUndoFlags()
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(project)
        apply(previous)
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(project)
        apply(next)
    }

    private func apply(_ next: Project) {
        project = next
        project.modified = Date()
        if let selection, !project.exists(selection) { self.selection = nil }
        updateUndoFlags()
        preview.schedule(project)
        scheduleSave()
    }

    private func updateUndoFlags() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled, let self else { return }
            self.saveNow()
        }
    }

    func saveNow() {
        do {
            try store.save(project)
        } catch {
            toast = "Não foi possível salvar: \(error.localizedDescription)"
        }
    }

    /// Saves, frees unused media and stops playback when leaving the editor.
    func close() {
        saveTask?.cancel()
        preview.pause()
        exporter.cancel()
        _ = recorder.stop()
        saveNow()
        store.removeUnusedMedia(of: project)
    }

    func rename(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        edit { $0.name = trimmed }
    }

    // MARK: Selection

    var selectedClip: Clip? {
        switch selection {
        case .clip(let id), .overlay(let id): project.clip(id)
        default: nil
        }
    }

    var selectedClipIsMain: Bool {
        if case .clip = selection { return true }
        return false
    }

    var selectedOverlay: OverlayItem? {
        if case .overlay(let id) = selection, let index = project.overlayIndex(id) { return project.overlays[index] }
        return nil
    }

    var selectedText: TextItem? { selectedOverlay?.text }

    var selectedAudio: AudioItem? {
        if case .audio(let id) = selection, let index = project.audioIndex(id) { return project.audio[index] }
        return nil
    }

    var selectedTransitionIndex: Int? {
        if case .transition(let id) = selection { return project.clipIndex(id) }
        return nil
    }

    /// The main clip under the playhead.
    var clipAtPlayhead: Clip? {
        Timeline.clipIndex(at: time, in: project.clips).map { project.clips[$0] }
    }

    func select(_ newSelection: Selection?) {
        selection = selection == newSelection ? nil : newSelection
    }

    /// Selects the main clip under the playhead (for "Editar" with nothing selected).
    func selectClipAtPlayhead() {
        if let clip = clipAtPlayhead { selection = .clip(clip.id) } else { toast = "Nenhum clipe no cursor." }
    }

    func updateSelectedClip(_ body: (inout Clip) -> Void) {
        guard let id = selectedClip?.id else { return }
        edit { $0.updateClip(id, body) }
    }

    func updateSelectedText(_ body: (inout TextItem) -> Void) {
        guard case .overlay(let id) = selection else { return }
        edit { $0.updateText(id, body) }
    }

    func updateSelectedAudio(_ body: (inout AudioItem) -> Void) {
        guard case .audio(let id) = selection else { return }
        edit { $0.updateAudio(id, body) }
    }

    // MARK: Transport

    func seek(_ time: Double) {
        preview.seek(to: time)
    }

    func togglePlay() {
        preview.toggle()
    }

    // MARK: Importing media

    /// Copies files into the project and returns their references (failures become a toast).
    func importMedia(_ urls: [URL], move: Bool) async -> [MediaRef] {
        var refs: [MediaRef] = []
        let folder = store.mediaFolder(for: project.id)
        busy = "Importando…"
        defer { busy = nil }
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                refs.append(try await MediaImporter.importFile(url, into: folder, move: move))
            } catch {
                toast = error.localizedDescription
            }
        }
        return refs
    }

    static func clip(for media: MediaRef) -> Clip {
        Clip(media: media, sourceDuration: media.kind == .photo ? 3 : media.duration)
    }

    func addToMainTrack(_ refs: [MediaRef]) {
        let clips = refs.filter { $0.kind != .audio }.map(Self.clip(for:))
        guard !clips.isEmpty else { return }
        let wasEmpty = project.clips.isEmpty
        let at = time
        edit { project in
            if wasEmpty { project.clips = clips } else { project.insertClips(clips, at: at) }
        }
        selection = .clip(clips[0].id)
    }

    func addOverlay(_ ref: MediaRef) {
        guard ref.kind != .audio else { return }
        var clip = Self.clip(for: ref)
        clip.transform.scale = 0.6
        let at = time
        edit { $0.addOverlay(.clip(clip), at: at) }
        selection = .overlay(clip.id)
    }

    func addMusic(_ ref: MediaRef) {
        guard ref.hasAudio else {
            toast = "O arquivo não tem áudio."
            return
        }
        var id: UUID?
        let at = time
        edit { id = $0.addAudio(ref, role: .music, at: at) }
        if let id { selection = .audio(id) }
    }

    /// Replaces the media of the selected clip, keeping its place and settings.
    func replaceSelected(with ref: MediaRef) {
        guard ref.kind != .audio, let id = selectedClip?.id else { return }
        edit { project in
            project.updateClip(id) { clip in
                let length = ref.kind == .photo ? clip.sourceDuration : min(clip.sourceDuration, ref.duration)
                clip.media = ref
                clip.sourceStart = 0
                clip.sourceDuration = max(Timeline.minimumDuration, length)
                clip.crop = Crop()
            }
        }
    }

    // MARK: Tools

    func splitSelected() {
        let at = time
        if let selection {
            var next: Selection?
            edit { next = $0.split(selection, at: at) }
            if let next { self.selection = next } else { toast = "Posicione o cursor dentro do item." }
        } else {
            var id: UUID?
            edit { id = $0.splitClip(at: at) }
            if id == nil { toast = "Nada para dividir no cursor." }
        }
    }

    func deleteSelected() {
        guard let selection else { return }
        edit { $0.delete(selection) }
        self.selection = nil
    }

    func duplicateSelected() {
        guard let selection else { return }
        var next: Selection?
        edit { next = $0.duplicate(selection) }
        if let next { self.selection = next }
    }

    func moveSelected(by offset: Int) {
        guard case .clip(let id) = selection else { return }
        edit { $0.moveClip(id, by: offset) }
    }

    func setSpeed(_ speed: Double) {
        switch selection {
        case .clip(let id), .overlay(let id), .audio(let id):
            edit { $0.setSpeed(id, speed) }
        default:
            break
        }
    }

    func extractAudio() {
        guard let id = selectedClip?.id else { return }
        var audioID: UUID?
        edit { audioID = $0.extractAudio(fromClip: id) }
        if let audioID { selection = .audio(audioID) } else { toast = "Este clipe não tem áudio." }
    }

    /// Inserts a 3-second still of the current frame after the playhead.
    func freezeFrame() async {
        guard let clip = selectedClip ?? clipAtPlayhead, clip.media.kind == .video,
              let start = project.start(ofClip: clip.id) ?? selectedOverlay?.start
        else {
            toast = "Selecione um clipe de vídeo."
            return
        }
        let local = Motion.clamp(time - start, 0, clip.duration)
        let sourceTime = clip.sourceStart + local * clip.speed
        busy = "Congelando quadro…"
        defer { busy = nil }
        do {
            let ref = try await MediaTools.freezeFrame(of: mediaURL(clip.media), at: sourceTime, into: store.mediaFolder(for: project.id))
            var still = Self.clip(for: ref)
            still.transform = clip.transform
            still.filter = clip.filter
            still.adjust = clip.adjust
            let at = time
            if selectedClipIsMain || selection == nil {
                edit { project in
                    project.splitClip(at: at)
                    project.insertClips([still], at: at + 0.001)
                }
            } else {
                still.transform = clip.transform
                edit { $0.addOverlay(.clip(still), at: at) }
            }
            selection = selectedClipIsMain || selection == nil ? .clip(still.id) : .overlay(still.id)
        } catch {
            toast = error.localizedDescription
        }
    }

    /// Replaces the selected video clip with a reversed copy (without sound).
    func reverseSelected() async {
        guard let clip = selectedClip, clip.media.kind == .video else {
            toast = "Selecione um clipe de vídeo."
            return
        }
        let id = clip.id
        busy = "Invertendo clipe…"
        busyProgress = 0
        defer {
            busy = nil
            busyProgress = nil
        }
        do {
            let ref = try await MediaTools.reversed(mediaURL(clip.media), start: clip.sourceStart, duration: clip.sourceDuration,
                                                    into: store.mediaFolder(for: project.id)) { value in
                Task { @MainActor [weak self] in self?.busyProgress = value }
            }
            edit { project in
                project.updateClip(id) { clip in
                    clip.media = ref
                    clip.sourceStart = 0
                    clip.sourceDuration = ref.duration
                    clip.muted = true
                }
            }
            toast = "Clipe invertido (sem som)."
        } catch {
            toast = error.localizedDescription
        }
    }

    // MARK: Text, stickers and captions

    func addText() {
        let item = TextItem(text: "Texto", style: TextStyle(strokeColor: .black))
        let at = time
        var id: UUID?
        edit { id = $0.addOverlay(.text(item), at: at) }
        if let id {
            selection = .overlay(id)
            panel = .text
        }
    }

    func addSticker(_ emoji: String) {
        var item = TextItem(text: emoji, isSticker: true)
        item.style.size = 0.14
        item.animationIn = ItemAnimation(kind: .pop, duration: 0.4)
        let at = time
        var id: UUID?
        edit { id = $0.addOverlay(.text(item), at: at) }
        if let id { selection = .overlay(id) }
    }

    func generateCaptions(language: String) async {
        guard !project.isEmpty else { return }
        busy = "Gerando legendas no dispositivo…"
        defer { busy = nil }
        guard await Captioner.authorize() else {
            toast = CaptionError.denied.localizedDescription
            return
        }
        do {
            let folder = store.mediaFolder(for: project.id)
            let builder = CompositionBuilder(mediaURL: { name in folder.appendingPathComponent(name) })
            let built = try await builder.build(project, renderSize: CGSize(width: 64, height: 64), frameRate: 30)
            let sound = FileManager.default.temporaryDirectory.appendingPathComponent("captions-\(UUID().uuidString).m4a")
            defer { try? FileManager.default.removeItem(at: sound) }
            try await Captioner.exportSound(of: built, to: sound)
            let words = try await Captioner.words(in: sound, locale: Locale(identifier: language))
            let lines = Captioner.lines(from: words)
            guard !lines.isEmpty else { throw CaptionError.noSpeech }
            edit { project in
                project.overlays.removeAll { $0.text?.isCaption == true }
                for line in lines {
                    var item = TextItem(text: line.text, style: TextStyle(size: 0.042, strokeColor: .black), isCaption: true,
                                        duration: line.end - line.start)
                    item.transform.y = 0.3
                    project.addOverlay(.text(item), at: line.start)
                }
            }
            toast = "\(lines.count) legendas criadas."
        } catch {
            toast = error.localizedDescription
        }
    }

    // MARK: Voice-over

    func toggleRecording() async {
        if recorder.isRecording {
            preview.pause()
            guard let result = recorder.stop() else { return }
            let refs = await importMedia([result.url], move: true)
            guard var ref = refs.first else { return }
            ref.displayName = "Narração"
            var id: UUID?
            let at = recordingStart
            edit { id = $0.addAudio(ref, role: .voiceover, at: at) }
            if let id { selection = .audio(id) }
        } else {
            guard await recorder.requestPermission() else {
                toast = "Sem permissão para o microfone. Ative em Ajustes > OpenCut."
                return
            }
            do {
                recordingStart = time
                try recorder.start()
                preview.play()
            } catch {
                toast = error.localizedDescription
            }
        }
    }

    // MARK: Transform and keyframes

    /// Seconds since the selected visual item started, at the playhead.
    var selectedLocalTime: Double? {
        switch selection {
        case .clip(let id): project.start(ofClip: id).map { time - $0 }
        case .overlay(let id): project.overlayIndex(id).map { time - project.overlays[$0].start }
        default: nil
        }
    }

    /// Transform and opacity of the selected visual item at the playhead, before animations.
    var selectedMotion: MotionState? {
        guard let local = selectedLocalTime else { return nil }
        if let clip = selectedClip { return Motion.keyframed(clip, at: local) }
        if let text = selectedText { return Motion.keyframed(text, at: local) }
        return nil
    }

    var selectedKeyframes: [Keyframe] {
        selectedClip?.keyframes ?? selectedText?.keyframes ?? []
    }

    var hasKeyframeAtPlayhead: Bool {
        guard let local = selectedLocalTime else { return false }
        return selectedKeyframes.contains { abs($0.time - local) < 1.0 / 30 }
    }

    /// Sets the transform and opacity of the selected item. With keyframes, it sets (or adds) the
    /// keyframe at the playhead instead.
    func setSelectedMotion(transform: Transform, opacity: Double) {
        guard let local = selectedLocalTime else { return }
        func update<Item: VisualItem>(_ item: inout Item) {
            if item.keyframes.isEmpty {
                item.transform = transform
                item.opacity = opacity
            } else {
                let at = Motion.clamp(local, 0, item.duration)
                item.keyframes = Project.upsertKeyframe(item.keyframes, at: at, transform: transform, opacity: opacity)
            }
        }
        if selectedClip != nil {
            updateSelectedClip { update(&$0) }
        } else if selectedText != nil {
            updateSelectedText { update(&$0) }
        }
    }

    /// Adds a keyframe at the playhead, or removes the one there.
    func toggleKeyframe() {
        guard let local = selectedLocalTime, let motion = selectedMotion else {
            toast = "Selecione um clipe, texto ou sticker."
            return
        }
        func toggle<Item: VisualItem>(_ item: inout Item) {
            if let index = item.keyframes.firstIndex(where: { abs($0.time - local) < 1.0 / 30 }) {
                item.keyframes.remove(at: index)
            } else {
                let at = Motion.clamp(local, 0, item.duration)
                item.keyframes = Project.upsertKeyframe(item.keyframes, at: at, transform: motion.transform, opacity: motion.opacity)
            }
        }
        if selectedClip != nil {
            updateSelectedClip { toggle(&$0) }
        } else if selectedText != nil {
            updateSelectedText { toggle(&$0) }
        }
    }

    // MARK: Canvas

    func setAspect(_ aspect: AspectRatio) {
        edit { $0.canvas.aspect = aspect }
    }

    func setBackground(_ background: CanvasBackground) {
        edit { $0.canvas.background = background }
    }

    func showBusy(_ text: String?) {
        busy = text
    }
}

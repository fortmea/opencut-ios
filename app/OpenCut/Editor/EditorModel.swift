import AVFoundation
import Foundation
import Observation

/// The tool panels shown under the preview.
enum Panel: String, Identifiable, Sendable {
    case speed, volume, animation, filters, adjust, effects, text, transition
    case canvas, background, export, captions, stickers, transform, crop, chromaKey, blend, voiceover, mask, speech, voiceEffects, beats
    case assistant
    case cutout, faceBlur
    case highlights, sounds
    case silenceCut
    case voiceSeparation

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
    let recorder: VoiceRecorder
    let permissions: any PermissionProvider

    private(set) var project: Project
    var selection: Selection? {
        didSet {
            guard selection != oldValue else { return }
            // A gesture on the old selection can no longer finish (its handles are gone).
            endDanglingInteraction()
            if cutoutPicking { cutoutPicking = false }
            // Tool panels follow the new item when they can edit it; the others close.
            if panel != .export, panel != .canvas, panel?.follows(selectionKind) != true { panel = nil }
        }
    }
    var panel: Panel? {
        didSet {
            // Exporting always uses the whole project, not the inside of a group.
            if panel == .export, compoundSession != nil { exitCompound() }
        }
    }
    /// "Select several" mode: taps on timeline items add or remove them from `picked`.
    private(set) var multiSelect = false
    private(set) var picked: [Selection] = []
    /// Timeline zoom.
    var pixelsPerSecond: Double = 60
    /// Whether moving and trimming on the timeline snaps to edges, markers and the playhead. A user
    /// setting (UserDefaults), not part of the project.
    var snapEnabled: Bool = UserDefaults.standard.object(forKey: EditorModel.snapKey) == nil ? true : UserDefaults.standard.bool(forKey: EditorModel.snapKey) {
        didSet {
            UserDefaults.standard.set(snapEnabled, forKey: Self.snapKey)
            if !snapEnabled { snapGuide = nil }
        }
    }
    static let snapKey = "snapEnabled"
    /// Time of the candidate an edge is snapped to right now (for the guide line and the haptic).
    var snapGuide: Double?
    /// A short message shown over the editor.
    var toast: String?
    /// A long task in progress, with a description.
    private(set) var busy: String?
    private(set) var busyProgress: Double?

    @ObservationIgnored private var undoStack: [Project] = []
    @ObservationIgnored private var redoStack: [Project] = []
    /// Set while editing inside a compound clip: `project` is then the group's own timeline.
    private(set) var compoundSession: CompoundSession?
    private(set) var canUndo = false
    private(set) var canRedo = false
    @ObservationIgnored private var interacting = false
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var recordingStart: Double = 0

    /// Makes the preview copies of large videos, one at a time.
    @ObservationIgnored private var proxyQueue: ProxyQueue?
    /// The caption recognition in progress, so the busy overlay can cancel it.
    @ObservationIgnored private var captionTask: Task<Void, Never>?
    /// The subject tracking in progress (cancellable from the busy overlay too).
    @ObservationIgnored private var trackingTask: Task<Void, Never>?
    /// The automatic-editing analysis in progress (auto colour, highlights, sounds), cancellable from the busy overlay.
    @ObservationIgnored var autoEditTask: Task<Void, Never>?
    /// Waiting for a tap on the preview that names the subject to follow.
    private(set) var subjectPicking = false
    private(set) var busyCancellable = false
    /// The Vision analysis in progress (auto reframe, face search; `EditorModel+Vision.swift`).
    @ObservationIgnored var visionTask: Task<Void, Never>?
    /// The smooth slow motion render in progress (`EditorModel+SlowMotion.swift`), cancellable from the busy overlay.
    @ObservationIgnored var slowMotionTask: Task<Void, Never>?
    /// The voice separation in progress (`EditorModel+VoiceSeparation.swift`), cancellable from the busy overlay.
    @ObservationIgnored var separationTask: Task<Void, Never>?
    /// Waiting for taps on the preview that pick the objects to keep (object cutout).
    var cutoutPicking = false

    init(project: Project, store: ProjectStore, permissions: any PermissionProvider = LivePermissions(),
         proxyGenerator: ProxyQueue.Generator? = nil, recorder: VoiceRecorder = VoiceRecorder()) {
        self.project = project
        self.store = store
        self.permissions = permissions
        self.recorder = recorder
        let folder = store.mediaFolder(for: project.id)
        let resolver: (String) -> URL = { name in folder.appendingPathComponent(name) }
        // The preview reads lighter proxies of large videos; exports read the originals.
        preview = PreviewPlayer(mediaURL: { name in MediaProxy.previewURL(for: resolver(name)) })
        exporter = Exporter(mediaURL: resolver, exportsFolder: store.exportsFolder)
        proxyQueue = ProxyQueue(folder: folder, generator: proxyGenerator ?? { try await MediaProxy.generate(for: $0) }) { [weak self] failures in
            guard let self else { return }
            self.preview.schedule(self.project, delay: .zero)
            if failures > 0 {
                self.toast = String(localized: "Não foi possível criar a cópia leve de \(failures) vídeo(s); a prévia usa o original.")
            }
        }
        recorder.onInterrupted = { [weak self] take in
            guard let self else { return }
            Task {
                await self.importVoiceTake(take)
                self.toast = String(localized: "Gravação interrompida pelo sistema. O trecho gravado foi mantido.")
            }
        }
        preview.schedule(project, delay: .zero)
        makeProxies()
    }

    /// Builds missing proxies in the background, then rebuilds the preview to use them.
    private func makeProxies(extra: [MediaRef] = []) {
        let folder = store.mediaFolder(for: project.id)
        let names = Set((project.allMedia + extra).filter(MediaProxy.needsProxy).map(\.fileName))
            .filter { !FileManager.default.fileExists(atPath: MediaProxy.proxyURL(for: folder.appendingPathComponent($0)).path) }
        guard !names.isEmpty else { return }
        proxyQueue?.enqueue(names.sorted())
    }

    /// Names whose proxy is being made or waits for its turn (tests).
    var proxiesInFlight: Set<String> { proxyQueue?.inFlightNames ?? [] }

    /// Waits for the proxy queue to empty (tests).
    func waitForProxies() async { await proxyQueue?.waitUntilIdle() }

    var time: Double { preview.currentTime }
    var duration: Double { Timeline.duration(of: project) }

    func mediaURL(_ media: MediaRef) -> URL {
        store.mediaURL(project: project.id, fileName: media.fileName)
    }

    // MARK: Changes and undo

    func edit(_ body: (inout Project) -> Void) {
        var next = project
        body(&next)
        if compoundSession != nil, !next.overlays.isEmpty || !next.audio.isEmpty {
            // A group holds only clips: texts, overlays and sound stay outside of it.
            next.overlays = []
            next.audio = []
            toast = String(localized: "Textos, sobreposições e áudio ficam fora do grupo.")
            Task { [weak self] in
                guard let self, let selection = self.selection, !self.project.exists(selection) else { return }
                self.selection = nil
            }
        }
        next.normalizeOverlayLayers()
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

    /// Ends a gesture or slider drag that never reported its end (cancelled, view removed, app left
    /// the foreground). No-op when nothing is in progress.
    func endDanglingInteraction() {
        guard interacting else { return }
        endInteraction()
    }

    var isInteracting: Bool { interacting }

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
        picked.removeAll { !project.exists($0) }
        updateUndoFlags()
        preview.schedule(project)
        scheduleSave()
    }

    private func updateUndoFlags() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    private func scheduleSave() {
        #if DEBUG
        if UITestSeed.autosaveDisabled { return }
        #endif
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled, let self else { return }
            self.saveNow()
        }
    }

    func saveNow() {
        do {
            try store.save(fullProject)
        } catch {
            toast = String(localized: "Não foi possível salvar: \(error.localizedDescription)")
        }
    }

    /// Saves, frees unused media and stops playback when leaving the editor.
    func close() {
        saveTask?.cancel()
        preview.pause()
        exporter.cancel()
        proxyQueue?.cancel()
        captionTask?.cancel()
        trackingTask?.cancel()
        visionTask?.cancel()
        autoEditTask?.cancel()
        slowMotionTask?.cancel()
        separationTask?.cancel()
        TimelineMediaCache.shared.removeAll()
        if let take = recorder.stop() {
            // A take in progress is kept: it becomes a voice-over before the project is saved and cleaned.
            Task {
                await importVoiceTake(take)
                saveNow()
                store.removeUnusedMedia(of: fullProject)
            }
            return
        }
        saveNow()
        store.removeUnusedMedia(of: fullProject)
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
        if multiSelect, let newSelection {
            if let index = picked.firstIndex(of: newSelection) { picked.remove(at: index) } else { picked.append(newSelection) }
            return
        }
        selection = selection == newSelection ? nil : newSelection
    }

    func isSelected(_ item: Selection) -> Bool {
        selection == item || picked.contains(item)
    }

    /// Turns the "select several" mode on or off.
    func setMultiSelect(_ on: Bool) {
        multiSelect = on
        picked = []
        if on { selection = nil }
    }

    func deletePicked() {
        let items = picked
        edit { $0.delete(items) }
        picked = []
    }

    func duplicatePicked() {
        let items = picked
        var copies: [Selection] = []
        edit { copies = $0.duplicate(items) }
        picked = copies
    }

    func setSpeedPicked(_ speed: Double) {
        let items = picked
        edit { $0.setSpeed(speed, for: items) }
    }

    func mutePicked(_ muted: Bool) {
        let items = picked
        edit { $0.setMuted(muted, for: items) }
    }

    func shareLookPicked() {
        let items = picked
        edit { $0.shareLook(of: items) }
        toast = "Visual do primeiro item copiado para os outros."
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

    /// Marker at the playhead: adds one, or removes the one there.
    func toggleMarker() {
        let at = time
        var added = false
        edit { added = $0.toggleMarker(at: at) }
        toast = added ? "Marcador adicionado." : "Marcador removido."
    }

    func jumpToMarker(forward: Bool) {
        guard let target = forward ? project.marker(after: time) : project.marker(before: time) else {
            toast = "Sem mais marcadores."
            return
        }
        preview.pause()
        seek(target)
        if let label = project.markerLabel(near: target) { toast = label }
    }

    /// Moves the playhead by whole frames (paused).
    func stepFrame(_ frames: Int) {
        preview.pause()
        seek(min(max(0, time + Double(frames) / Double(project.export.frameRate)), duration))
    }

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
        makeProxies(extra: refs)
        return refs
    }

    /// Reads a `.cube` look, stores a copy in the project and applies it to the selected clip.
    func importLUT(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            let table = try CubeLUT.parse(text)
            let folder = store.mediaFolder(for: project.id)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let fileName = "lut-\(UUID().uuidString).cube"
            try text.write(to: folder.appendingPathComponent(fileName), atomically: true, encoding: .utf8)
            let title = table.title.flatMap { $0.isEmpty ? nil : $0 }
            let lut = ImportedLUT(id: fileName, name: title ?? url.deletingPathExtension().lastPathComponent)
            edit { project in
                project.luts = (project.luts ?? []) + [lut]
            }
            updateSelectedClip { $0.filter = FilterSetting(id: lut.filterID, intensity: $0.filter?.intensity ?? 1) }
        } catch {
            toast = error.localizedDescription
        }
    }

    /// Deletes an imported look: it leaves the project and every clip that used it falls back to no filter,
    /// in one undo step. The file goes away with the unused-media cleanup when the editor closes.
    func deleteLUT(_ id: String) {
        edit { $0.removeLUT(id) }
    }

    /// Where an imported look's file lives (for thumbnails).
    func lutURL(_ id: String) -> URL {
        store.mediaURL(project: project.id, fileName: id)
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
        guard ref.kind != .audio, let id = selectedClip?.id, selectedClip?.isCompound != true else { return }
        edit { project in
            project.updateClip(id) { clip in
                let length = ref.kind == .photo ? clip.sourceDuration : min(clip.sourceDuration, ref.duration)
                clip.media = ref
                clip.isGap = nil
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

    /// Cuts the head ("cut start") or the tail ("cut end") of the selected item at the playhead.
    func trimToPlayhead(keep: TrimKeep) {
        guard let selection else { return }
        let at = time
        var done = false
        edit { done = $0.trim(selection, keep: keep, at: at) }
        if !done { toast = "Cursor fora do item." }
    }

    // MARK: Snapping

    /// Snap candidates for dragging the item `id`, captured when the drag begins.
    func snapCandidates(excluding id: UUID?) -> [Double] {
        project.snapCandidates(excluding: id, playhead: time)
    }

    /// A time pulled to a candidate when snapping is on; sets `snapGuide`.
    func snapped(_ time: Double, to candidates: [Double]) -> Double {
        guard snapEnabled,
              let hit = Timeline.snap(time, candidates: candidates, threshold: Timeline.snapThreshold(pixelsPerSecond: pixelsPerSecond))
        else {
            snapGuide = nil
            return time
        }
        snapGuide = hit
        return hit
    }

    /// The start of an item of `duration` seconds moved to `start`, with either edge pulled to a candidate.
    func snappedStart(_ start: Double, duration: Double, to candidates: [Double]) -> Double {
        guard snapEnabled,
              let hit = Timeline.snapSpan(start: start, duration: duration, candidates: candidates,
                                          threshold: Timeline.snapThreshold(pixelsPerSecond: pixelsPerSecond))
        else {
            snapGuide = nil
            return start
        }
        snapGuide = hit.guide
        return hit.start
    }

    func deleteSelected() {
        guard let selection else { return }
        edit { $0.delete(selection) }
        self.selection = nil
    }

    /// Deletes the selected main clip and moves everything after it earlier by its length.
    func rippleDeleteSelected() {
        guard let selection else { return }
        edit { $0.rippleDelete(selection) }
        self.selection = nil
    }

    /// Adds an empty stretch (a gap) on the main track at the playhead and selects it.
    func insertGap(duration: Double = 1) {
        let at = time
        var id: UUID?
        edit { id = $0.insertGap(duration: duration, at: at) }
        if let id { selection = .clip(id) }
    }

    func copySelected() {
        guard let selection, let content = project.clipboardContent(of: selection) else { return }
        store.clipboard = (content, project.id)
        let used = Set(content.lutIDs)
        store.clipboardLUTs = (project.luts ?? []).filter { used.contains($0.id) }
        toast = "Copiado."
    }

    func cutSelected() {
        copySelected()
        if store.clipboard != nil { deleteSelected() }
    }

    var canPaste: Bool { store.clipboard != nil }

    /// Pastes the clipboard at the playhead, copying its media when it came from another project.
    func paste() {
        guard let entry = store.clipboard else { return }
        let from = store.mediaFolder(for: entry.source)
        let manager = FileManager.default
        guard entry.content.mediaFiles.allSatisfy({ manager.fileExists(atPath: from.appendingPathComponent($0).path) }) else {
            toast = "A mídia copiada não existe mais."
            return
        }
        if entry.source != project.id {
            let to = store.mediaFolder(for: project.id)
            do {
                try FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
                for name in entry.content.mediaFiles where !FileManager.default.fileExists(atPath: to.appendingPathComponent(name).path) {
                    try FileManager.default.copyItem(at: from.appendingPathComponent(name), to: to.appendingPathComponent(name))
                }
            } catch {
                toast = "Não foi possível copiar a mídia."
                return
            }
        }
        // Looks the content uses travel with it: the file is copied and the look registered in this project.
        var looks: [ImportedLUT] = []
        if entry.source != project.id {
            let to = store.mediaFolder(for: project.id)
            for lut in store.clipboardLUTs where entry.content.lutIDs.contains(lut.id) {
                let target = to.appendingPathComponent(lut.id)
                if !manager.fileExists(atPath: target.path) {
                    try? manager.copyItem(at: from.appendingPathComponent(lut.id), to: target)
                }
                if manager.fileExists(atPath: target.path) { looks.append(lut) }
            }
        }
        let at = time
        var next: Selection?
        edit {
            $0.registerLUTs(looks)
            next = $0.paste(entry.content, at: at)
        }
        if let next { selection = next }
    }

    func duplicateSelected() {
        guard let selection else { return }
        var next: Selection?
        edit { next = $0.duplicate(selection) }
        if let next { self.selection = next }
    }

    /// Moves the selected overlay one layer up (in front) or down.
    func moveSelectedLayer(by rows: Int) {
        guard case .overlay(let id) = selection else { return }
        edit { $0.moveOverlayLayer(id, by: rows) }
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
        let sourceTime = clip.sourceStart + clip.sourceOffset(atLocal: local)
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

    /// Measures the selected video's shake and steadies it; with it already on, turns it off.
    func toggleStabilization() async {
        guard let clip = selectedClip, clip.media.kind == .video else {
            toast = "Selecione um clipe de vídeo."
            return
        }
        let id = clip.id
        if clip.stabilization != nil {
            edit { $0.updateClip(id) { $0.stabilization = nil } }
            return
        }
        busy = "Analisando o movimento…"
        busyProgress = 0
        defer {
            busy = nil
            busyProgress = nil
        }
        do {
            let result = try await Stabilizer.analyse(mediaURL(clip.media), start: clip.sourceStart, duration: clip.sourceDuration) { value in
                Task { @MainActor [weak self] in self?.busyProgress = value }
            }
            edit { $0.updateClip(id) { $0.stabilization = result } }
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

    /// Applies a text template (style and animations) to the selected text.
    func applyTextTemplate(_ template: TextTemplate) {
        updateSelectedText { template.apply(to: &$0) }
    }

    /// Saves how the selected text looks as a template of the user's own.
    func saveSelectedTextAsTemplate(named name: String) {
        guard let text = selectedText else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.addTextTemplate(.capturing(text, name: trimmed))
        toast = String(localized: "Estilo “\(trimmed)” salvo.")
    }

    /// Starts "Seguir objeto": closes the panel and waits for a tap on the preview that names the subject.
    func startPickingSubject() {
        guard let clip = selectedClip, clip.media.kind == .video else {
            toast = String(localized: "Selecione um clipe de vídeo.")
            return
        }
        guard selectedLocalTime != nil else {
            toast = String(localized: "Leve o cursor até o clipe.")
            return
        }
        preview.pause()
        panel = nil
        subjectPicking = true
    }

    func cancelPickingSubject() {
        subjectPicking = false
    }

    /// The tap that names the subject (`point` on the canvas, 0...1, top-left origin). Misses of the
    /// picture are ignored so the user can tap again.
    func pickSubject(atCanvas point: CGPoint) {
        guard subjectPicking, let clip = selectedClip, let state = selectedMotion, let local = selectedLocalTime else {
            subjectPicking = false
            return
        }
        let fit = subjectFit(of: clip)
        guard let spot = Tracking.subjectPoint(tap: point, state: state, canvasAspect: project.canvasAspect,
                                               fitWidth: fit.width, fitHeight: fit.height, crop: clip.crop,
                                               rotationSteps: clip.rotationSteps, flipH: clip.flipH, flipV: clip.flipV)
        else {
            toast = String(localized: "Toque sobre a imagem do clipe.")
            return
        }
        subjectPicking = false
        let task = Task { await followSubject(clip: clip, from: Tracking.subjectBox(around: spot), atLocal: local) }
        trackingTask = task
    }

    private func subjectFit(of clip: Clip) -> (width: Double, height: Double) {
        var aspect = clip.media.aspect * clip.crop.width / max(0.001, clip.crop.height)
        if ((clip.rotationSteps % 4) + 4) % 4 % 2 == 1 { aspect = 1 / aspect }
        return Tracking.fit(pictureAspect: aspect, canvasAspect: project.canvasAspect)
    }

    /// Writes position keyframes that keep the chosen subject of a video clip in the middle of the canvas
    /// (it zooms to fill the canvas, so the picture never shows empty edges). Tracks from `local` seconds
    /// into the clip to its end; one undo step. Cancellable from the busy overlay.
    private func followSubject(clip: Clip, from box: CGRect, atLocal local: Double) async {
        busy = String(localized: "Seguindo o objeto no dispositivo…")
        busyProgress = 0
        busyCancellable = true
        defer {
            busy = nil
            busyProgress = nil
            busyCancellable = false
            trackingTask = nil
        }
        do {
            let slices = clip.speedSlices
            let from = clip.sourceStart + clip.sourceOffset(atLocal: local)
            let boxes = try await SubjectTracker.track(
                url: mediaURL(clip.media), orientation: clip.media.orientation,
                sourceFrom: from, sourceTo: clip.sourceStart + clip.sourceDuration, box: box,
                localTime: { Tracking.localTime(ofSourceOffset: $0 + (from - clip.sourceStart), slices: slices) },
                progress: { value in Task { @MainActor [weak self] in self?.busyProgress = value } })
            let fit = subjectFit(of: clip)
            let zoom = max(clip.transform.scale, Tracking.fillZoom(fitWidth: fit.width, fitHeight: fit.height))
            let keyframes = Tracking.keyframes(from: boxes, fitWidth: fit.width, fitHeight: fit.height, zoom: zoom,
                                               rotation: clip.transform.rotation, opacity: clip.opacity)
            guard !keyframes.isEmpty else {
                toast = String(localized: "Nenhum objeto encontrado.")
                return
            }
            edit { project in project.updateClip(clip.id) { $0.keyframes = keyframes } }
            toast = String(localized: "Objeto seguido: \(keyframes.count) keyframes criados.")
        } catch is CancellationError {
            toast = String(localized: "Cancelado.")
        } catch {
            toast = error.localizedDescription
        }
    }

    /// Makes captions from the project's sound. The work runs in a task the busy overlay can cancel
    /// (`cancelBusy`) and the recogniser has a time limit, so the editor is never stuck.
    func generateCaptions(language: String, karaoke: Bool = true) async {
        guard !project.isEmpty, captionTask == nil else { return }
        let task = Task { await runCaptions(language: language, karaoke: karaoke) }
        captionTask = task
        busyCancellable = true
        await task.value
        busyCancellable = false
        captionTask = nil
    }

    /// Cancels the long task the busy overlay offers to cancel (caption recognition).
    func cancelBusy() {
        captionTask?.cancel()
        trackingTask?.cancel()
        visionTask?.cancel()
        autoEditTask?.cancel()
        slowMotionTask?.cancel()
        separationTask?.cancel()
    }

    private func runCaptions(language: String, karaoke: Bool) async {
        guard !project.isEmpty else { return }
        busy = "Gerando legendas no dispositivo…"
        defer { busy = nil }
        switch permissions.speechStatus() {
        case .denied:
            toast = "Reconhecimento de fala sem permissão. Ative em Ajustes."
            return
        case .undetermined:
            // The system prompt can end the process on some hosts: keep the work first.
            saveNow()
            guard await permissions.requestSpeech() else {
                toast = "Reconhecimento de fala sem permissão. Ative em Ajustes."
                return
            }
        case .granted:
            break
        }
        do {
            let folder = store.mediaFolder(for: project.id)
            let builder = CompositionBuilder(mediaURL: { name in folder.appendingPathComponent(name) })
            let built = try await builder.build(project, renderSize: CGSize(width: 64, height: 64), frameRate: 30)
            let sound = FileManager.default.temporaryDirectory.appendingPathComponent("captions-\(UUID().uuidString).m4a")
            defer { try? FileManager.default.removeItem(at: sound) }
            try await Captioner.exportSound(of: built, to: sound)
            try Task.checkCancellation()
            // SpeechAnalyzer when its model is installed, otherwise the older on-device recogniser.
            let words = try await SpeechTranscription.words(in: sound, locale: Locale(identifier: language), audioSeconds: built.duration)
            let lines = Captioner.lines(from: words)
            guard !lines.isEmpty else { throw CaptionError.noSpeech }
            edit { project in
                project.overlays.removeAll { $0.text?.isCaption == true }
                for line in lines {
                    var item = TextItem(text: line.text, style: TextStyle(size: 0.042, strokeColor: .black), isCaption: true,
                                        duration: line.end - line.start)
                    item.transform.y = 0.3
                    if karaoke {
                        item.words = Karaoke.timedWords(line.words, lineStart: line.start, lineEnd: line.end)
                        item.karaoke = .yellow
                    }
                    project.addOverlay(.text(item), at: line.start)
                }
            }
            toast = String(localized: "\(lines.count) legendas criadas.")
        } catch {
            toast = error is CancellationError || Task.isCancelled
                ? String(localized: "Legendas canceladas.") : error.localizedDescription
        }
    }

    // MARK: Text to speech

    /// Speaks `text` with a system voice and adds it as a voice-over at the playhead.
    func addSpeech(_ text: String, voiceID: String?, rate: Float) async {
        busy = "Gerando fala no dispositivo…"
        defer { busy = nil }
        do {
            let file = try await TextToSpeech.render(text, voiceID: voiceID, rate: rate)
            let refs = await importMedia([file], move: true)
            guard var ref = refs.first else { return }
            ref.displayName = "Fala"
            var id: UUID?
            let at = time
            edit { id = $0.addAudio(ref, role: .voiceover, at: at) }
            if let id { selection = .audio(id) }
            panel = nil
        } catch {
            toast = error.localizedDescription
        }
    }

    /// Replaces the selected audio's file with a processed copy (effect or noise reduction).
    func applyVoiceEffect(_ effect: VoiceEffect) async {
        guard let item = selectedAudio else { return }
        let id = item.id
        busy = String(localized: "Aplicando efeito de áudio…")
        defer { busy = nil }
        let folder = store.mediaFolder(for: project.id)
        let target = folder.appendingPathComponent("\(UUID().uuidString).caf")
        do {
            try await AudioEffects.process(mediaURL(item.media), effect: effect, to: target)
            var ref = try await MediaImporter.probe(target, kind: .audio)
            ref.displayName = item.media.displayName
            edit { $0.updateAudio(id) { $0.media = ref } }
        } catch {
            try? FileManager.default.removeItem(at: target)
            toast = error.localizedDescription
        }
    }

    /// Finds the beats of the selected audio and marks them on the timeline.
    func findBeats() async {
        guard let item = selectedAudio else { return }
        let id = item.id
        busy = "Procurando batidas…"
        defer { busy = nil }
        do {
            let beats = try await BeatDetector.beats(in: mediaURL(item.media))
            guard !beats.isEmpty else {
                toast = "Nenhuma batida clara encontrada."
                return
            }
            edit { $0.updateAudio(id) { $0.beats = beats } }
            toast = String(localized: "\(beats.count) batidas marcadas.")
        } catch {
            toast = error.localizedDescription
        }
    }

    func clearBeats() {
        updateSelectedAudio { $0.beats = nil }
    }

    /// Moves the cuts between main-track clips onto the beats of the selected audio.
    func snapCutsToBeats() {
        guard let beats = selectedAudio?.timelineBeats, !beats.isEmpty else {
            toast = "Marque as batidas da música primeiro."
            return
        }
        var moved = 0
        edit { moved = $0.snapCuts(to: beats) }
        toast = moved == 0 ? String(localized: "Nenhum corte pôde ser movido.") : String(localized: "\(moved) corte(s) alinhados às batidas.")
    }

    // MARK: Voice-over

    func toggleRecording() async {
        if recorder.isRecording {
            preview.pause()
            guard let result = recorder.stop() else { return }
            await importVoiceTake(result)
        } else {
            switch permissions.microphoneStatus() {
            case .denied:
                toast = "Microfone sem permissão. Ative em Ajustes ou importe um arquivo de áudio."
                return
            case .undetermined:
                saveNow()
                guard await permissions.requestMicrophone() else {
                    toast = "Microfone sem permissão. Ative em Ajustes ou importe um arquivo de áudio."
                    return
                }
            case .granted:
                break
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

    /// Adds a finished recording as a voice-over where the take began. Used when the user stops, when
    /// the system interrupts the recording (a call) and when the editor closes during a take.
    func importVoiceTake(_ take: VoiceTake) async {
        preview.pause()
        let refs = await importMedia([take.url], move: true)
        guard var ref = refs.first else { return }
        ref.displayName = "Narração"
        var id: UUID?
        let at = recordingStart
        edit { id = $0.addAudio(ref, role: .voiceover, at: at) }
        if let id { selection = .audio(id) }
    }

    // MARK: Transform and keyframes

    /// Seconds since the selected visual item started, at the playhead.
    /// Nil when the playhead is outside the item (with a 1/60 s tolerance at both edges), so gestures
    /// and keyframes only act on what is visible.
    var selectedLocalTime: Double? {
        selection.flatMap { project.localTime(of: $0, at: time) }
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

    /// Easing of the keyframe at the playhead, when the selected item has one there.
    var keyframeEasingAtPlayhead: KeyframeEasing? {
        guard let local = selectedLocalTime else { return nil }
        return selectedKeyframes.first { abs($0.time - local) < 1.0 / 30 }?.effectiveEasing
    }

    func setKeyframeEasing(_ easing: KeyframeEasing) {
        guard let local = selectedLocalTime, let selection else { return }
        switch selection {
        case .clip(let id), .overlay(let id): edit { $0.setKeyframeEasing(id, at: local, to: easing) }
        default: break
        }
    }

    // MARK: Captions as SRT

    /// Writes the captions to a temporary `.srt` file; nil (with a toast) when there are none.
    func exportCaptionsSRT() -> URL? {
        let cues = project.captionCues
        guard !cues.isEmpty else {
            toast = String(localized: "Não há legendas para exportar.")
            return nil
        }
        let name = project.name.isEmpty ? "legendas" : project.name.replacingOccurrences(of: "/", with: "-")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = folder.appendingPathComponent("\(name).srt")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try SRT.format(cues).write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            toast = error.localizedDescription
            return nil
        }
    }

    /// Replaces the captions with those of an `.srt` file.
    func importCaptionsSRT(from url: URL) {
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            toast = String(localized: "Não foi possível ler o arquivo.")
            return
        }
        let cues = SRT.parse(text)
        guard !cues.isEmpty else {
            toast = String(localized: "Nenhuma legenda encontrada no arquivo.")
            return
        }
        edit { $0.importCaptions(cues) }
        toast = String(localized: "\(cues.count) legendas criadas.")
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

    // MARK: Compound clips

    /// What editing inside a compound clip needs to come back: the project as it was, the outer undo
    /// history (the group has its own while it is open) and the compound's id.
    struct CompoundSession {
        let outer: Project
        let clipID: UUID
        let undo: [Project]
        let redo: [Project]
    }

    var isEditingCompound: Bool { compoundSession != nil }

    /// The whole project: `project` itself, or the outer project with the open group's edits merged in.
    var fullProject: Project {
        guard let session = compoundSession else { return project }
        return session.outer.mergingCompoundEdit(project, clipID: session.clipID)
    }

    /// Whether the picked items are contiguous main clips that can be grouped.
    var canGroupPicked: Bool {
        guard !isEditingCompound, picked.count >= 2 else { return false }
        var copy = project
        return copy.group(pickedClipIDs) != nil
    }

    private var pickedClipIDs: [UUID] {
        picked.compactMap { if case .clip(let id) = $0 { id } else { nil } }
    }

    func groupPicked() {
        guard !isEditingCompound else {
            toast = String(localized: "Não é possível agrupar dentro de um grupo.")
            return
        }
        let ids = pickedClipIDs
        var made: UUID?
        if ids.count == picked.count { edit { made = $0.group(ids) } }
        guard let made else {
            toast = String(localized: "Selecione dois ou mais clipes seguidos da faixa principal.")
            return
        }
        setMultiSelect(false)
        selection = .clip(made)
    }

    func ungroupSelected() {
        guard case .clip(let id) = selection, selectedClip?.isCompound == true else { return }
        let hadLook = selectedClip?.hasOwnLook == true
        var ids: [UUID]?
        edit { ids = $0.ungroup(id) }
        guard ids != nil else { return }
        selection = nil
        if hadLook { toast = String(localized: "O visual do grupo foi descartado.") }
    }

    /// Opens the selected compound clip: the timeline then shows its clips, with their own undo history.
    func enterCompound() {
        guard compoundSession == nil, case .clip(let id) = selection, let view = project.compoundView(of: id) else { return }
        endDanglingInteraction()
        multiSelectOff()
        compoundSession = CompoundSession(outer: project, clipID: id, undo: undoStack, redo: redoStack)
        undoStack = []
        redoStack = []
        selection = nil
        project = view
        updateUndoFlags()
        preview.schedule(project, delay: .zero)
        seek(0)
    }

    /// Goes back to the project. The group's edits become one undo step.
    func exitCompound() {
        guard let session = compoundSession else { return }
        endDanglingInteraction()
        var merged = session.outer.mergingCompoundEdit(project, clipID: session.clipID)
        selection = nil
        compoundSession = nil
        undoStack = session.undo
        redoStack = session.redo
        var unchanged = merged
        unchanged.modified = session.outer.modified
        if unchanged != session.outer {
            undoStack.append(session.outer)
            if undoStack.count > 100 { undoStack.removeFirst() }
            redoStack.removeAll()
        } else {
            merged = session.outer
        }
        apply(merged)
        if project.clipIndex(session.clipID) != nil { selection = .clip(session.clipID) }
        seek(project.start(ofClip: session.clipID) ?? 0)
    }

    private func multiSelectOff() {
        if multiSelect { setMultiSelect(false) }
    }

    func showBusy(_ text: String?) {
        busy = text
    }

    /// Shows or hides the busy overlay with progress and a Cancel button (for work in other files).
    func setBusy(_ text: String?, progress: Double? = nil, cancellable: Bool = false) {
        busy = text
        busyProgress = progress
        busyCancellable = cancellable
    }

    func setBusyProgress(_ value: Double) {
        guard busy != nil else { return }
        busyProgress = value
    }
}

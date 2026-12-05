import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// What a media picker on the editor adds the result to.
enum PickPurpose: Equatable {
    case mainTrack, overlay, replace
}

/// What the file importer is open for.
enum FileImport: Equatable, Identifiable {
    case media, music

    var id: Self { self }
}

/// The editor: preview, transport, timeline, contextual tool bar and tool panels.
struct EditorView: View {
    @Bindable var model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var pickPurpose: PickPurpose?
    @State private var activePurpose: PickPurpose = .mainTrack
    @State private var fileImport: FileImport?
    @State private var renaming = false
    @State private var newName = ""
    #if DEBUG
    @State private var debugSeek = ""
    #endif

    private var layout: EditorLayout {
        EditorLayout(regularWidth: horizontalSizeClass == .regular, regularHeight: verticalSizeClass == .regular,
                     compactHeight: verticalSizeClass == .compact)
    }

    private var timeline: some View {
        EditorTimeline(model: model, onAddMedia: { open(.mainTrack) })
    }

    private var toolbar: some View {
        EditorToolbar(model: model, pick: { open($0) }, importFiles: { open(.media) }, importMusic: { open(.music) })
    }

    private var preview: some View {
        PreviewArea(model: model, onAddMedia: { open(.mainTrack) })
            .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private var content: some View {
        GeometryReader { geometry in
            arrangement(in: geometry.size)
        }
    }

    @ViewBuilder
    private func arrangement(in size: CGSize) -> some View {
        switch layout {
        case .stacked:
            VStack(spacing: 0) {
                topBar
                preview
                transportBar
                timeline.frame(height: EditorLayout.timelineHeight(totalHeight: size.height))
                toolbar
            }
        case .sidebar:
            Group {
                VStack(spacing: 0) {
                    topBar
                    HStack(spacing: 0) {
                        VStack(spacing: 0) {
                            preview
                            transportBar
                            timeline.frame(height: EditorLayout.timelineHeight(totalHeight: size.height))
                            toolbar
                        }
                        if let panel = model.panel {
                            Divider()
                            PanelView(panel: panel, model: model)
                                .id(panel)
                                .frame(width: EditorLayout.sidebarWidth)
                                .background(Theme.panel)
                        }
                    }
                }
            }
        case .landscape:
            Group {
                VStack(spacing: 0) {
                    topBar
                    HStack(spacing: 0) {
                        VStack(spacing: 0) {
                            preview
                            transportBar
                        }
                        .frame(width: EditorLayout.landscapePreviewWidth(totalWidth: size.width))
                        VStack(spacing: 0) {
                            timeline.frame(maxHeight: .infinity)
                            toolbar
                        }
                    }
                }
            }
        }
    }

    var body: some View {
        content
        .background(Theme.background.ignoresSafeArea())
        // The 0.7 s autosave may not have run when the system suspends or kills the app.
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                model.endDanglingInteraction()
                model.saveNow()
            }
        }
        .background { shortcuts }
        .dropDestination(for: URL.self) { urls, _ in
            // Files dragged in from Files or another app (iPad) go to the main track.
            let media = urls.filter { $0.isFileURL }
            guard !media.isEmpty else { return false }
            Task {
                let refs = await model.importMedia(media, move: false)
                model.addToMainTrack(refs)
            }
            return true
        }
        .environment(\.showToast, { model.toast = $0 })
        .sheet(item: sheetPanel) { panel in
            PanelView(panel: panel, model: model)
                .presentationDetents(panel.detents)
                .presentationBackground(Theme.panel)
                .presentationBackgroundInteraction(.enabled(upThrough: .height(340)))
                .presentationDragIndicator(.visible)
        }
        .photosPicker(isPresented: Binding(get: { pickPurpose != nil }, set: { if !$0 { pickPurpose = nil } }),
                      selection: $pickerItems,
                      maxSelectionCount: activePurpose == .mainTrack ? 50 : 1,
                      selectionBehavior: .ordered,
                      matching: .any(of: [.videos, .images]),
                      preferredItemEncoding: .current)
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            let purpose = activePurpose
            pickerItems = []
            pickPurpose = nil
            Task {
                model.showBusy("Importando…")
                let picked = await PickedFile.load(items)
                let refs = await model.importMedia(picked.urls, move: true)
                if let note = PickResult.skippedMessage(picked.failures) { model.toast = note }
                switch purpose {
                case .mainTrack: model.addToMainTrack(refs)
                case .overlay: if let first = refs.first { model.addOverlay(first) }
                case .replace: if let first = refs.first { model.replaceSelected(with: first) }
                }
            }
        }
        .sheet(item: $fileImport) { purpose in
            DocumentPicker(types: purpose == .music ? [.audio, .movie] : [.movie, .image], allowsMultiple: purpose == .media) { urls in
                fileImport = nil
                guard !urls.isEmpty else { return }
                Task {
                    let refs = await model.importMedia(urls, move: true)
                    switch purpose {
                    case .media:
                        model.addToMainTrack(refs)
                    case .music:
                        if var first = refs.first {
                            if first.kind == .video { first.kind = .audio }
                            model.addMusic(first)
                        }
                    }
                }
            }
            .ignoresSafeArea()
        }
        .alert("Nome do projeto", isPresented: $renaming) {
            TextField("Nome", text: $newName)
            Button("Cancelar", role: .cancel) {}
            Button("Salvar") { model.rename(newName) }
        }
        .overlay { busyOverlay }
        #if DEBUG
        .overlay(alignment: .topLeading) {
            // UI tests move the playhead exactly by typing a time in this nearly invisible field.
            if UITestSeed.scenario != nil {
                TextField("", text: $debugSeek)
                    .keyboardType(.decimalPad)
                    .frame(width: 70, height: 30)
                    .padding(.top, 62)
                    .foregroundStyle(.clear)
                    .accessibilityIdentifier("debug-seek")
                    .onSubmit {
                        if let seconds = Double(debugSeek) { model.seek(seconds) }
                        debugSeek = ""
                    }
            }
        }
        #endif
        .toast($model.toast)
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
    }

    /// The panel as a sheet; the sidebar layout shows panels itself.
    private var sheetPanel: Binding<Panel?> {
        Binding(get: { layout == .sidebar ? nil : model.panel }, set: { model.panel = $0 })
    }

    /// Keyboard shortcuts (iPad keyboards, hardware keyboards on iPhone). Invisible buttons own them.
    private var shortcuts: some View {
        ZStack {
            Button("", action: model.togglePlay).keyboardShortcut(.space, modifiers: [])
            Button("", action: model.undo).keyboardShortcut("z", modifiers: .command)
            Button("", action: model.redo).keyboardShortcut("z", modifiers: [.command, .shift])
            Button("", action: model.copySelected).keyboardShortcut("c", modifiers: .command)
            Button("", action: model.cutSelected).keyboardShortcut("x", modifiers: .command)
            Button("", action: model.paste).keyboardShortcut("v", modifiers: .command)
            Button("", action: model.duplicateSelected).keyboardShortcut("d", modifiers: .command)
            Button("", action: model.deleteSelected).keyboardShortcut(.delete, modifiers: [])
            Button("", action: model.splitSelected).keyboardShortcut("b", modifiers: .command)
            Button("") { model.trimToPlayhead(keep: .after) }.keyboardShortcut("[", modifiers: .command)
            Button("") { model.trimToPlayhead(keep: .before) }.keyboardShortcut("]", modifiers: .command)
            Button("", action: model.toggleMarker).keyboardShortcut("m", modifiers: .command)
            Button("") { model.stepFrame(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("") { model.stepFrame(1) }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("") { model.jumpToMarker(forward: false) }.keyboardShortcut(.leftArrow, modifiers: .command)
            Button("") { model.jumpToMarker(forward: true) }.keyboardShortcut(.rightArrow, modifiers: .command)
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    /// Remembers what a picker is for before showing it (the purpose outlives the presentation).
    private func open(_ purpose: PickPurpose) {
        activePurpose = purpose
        pickPurpose = purpose
    }

    private func open(_ purpose: FileImport) {
        fileImport = purpose
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: 14) {
            Button {
                model.close()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Theme.raised))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(-4) // 44 pt to hit, 36 pt of layout
            .accessibilityLabel("Fechar")
            .accessibilityIdentifier("close")

            Button {
                newName = model.project.name
                renaming = true
            } label: {
                Text(model.project.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("project-name")

            Spacer()

            Menu {
                Picker("Resolução", selection: Binding(get: { model.project.export.resolution },
                                                      set: { value in model.edit { $0.export.resolution = value } })) {
                    ForEach(ExportResolution.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                Picker("Quadros por segundo", selection: Binding(get: { model.project.export.frameRate },
                                                                set: { value in model.edit { $0.export.frameRate = value } })) {
                    ForEach(ExportSettings.frameRates, id: \.self) { Text("\($0) fps").tag($0) }
                }
            } label: {
                Text("\(model.project.export.resolution.label) · \(model.project.export.frameRate)")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Theme.raised))
            }

            Button {
                model.preview.pause()
                model.panel = .export
            } label: {
                Text("Exportar")
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(Theme.accent))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .disabled(model.project.isEmpty)
            .accessibilityIdentifier("export")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    // MARK: Transport

    private var transportBar: some View {
        HStack(spacing: 18) {
            Text("\(timecode(model.preview.currentTime)) / \(timecode(model.duration))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 110, alignment: .leading)
                .accessibilityIdentifier("time-label")
            Spacer()
            Button(action: model.togglePlay) {
                Image(systemName: model.preview.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title2)
                    .frame(width: 44, height: 36)
            }
            .buttonStyle(.plain)
            .disabled(model.project.isEmpty)
            .accessibilityIdentifier("play")
            Spacer()
            HStack(spacing: 0) {
                Button(action: model.toggleKeyframe) {
                    Image(systemName: model.hasKeyframeAtPlayhead ? "diamond.fill" : "diamond")
                        .foregroundStyle(model.hasKeyframeAtPlayhead ? Theme.accent : .white)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .disabled(model.selectedLocalTime == nil)
                .accessibilityLabel("Quadro-chave")
                .accessibilityIdentifier("keyframe")
                Button(action: model.undo) {
                    Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .disabled(!model.canUndo)
                .accessibilityLabel("Desfazer")
                .accessibilityIdentifier("undo")
                Button(action: model.redo) {
                    Image(systemName: "arrow.uturn.forward").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .disabled(!model.canRedo)
                .accessibilityLabel("Refazer")
                .accessibilityIdentifier("redo")
            }
            .font(.title3)
            .buttonStyle(.plain)
            // The buttons are 44 pt tall to hit; the row keeps its height.
            .padding(.vertical, -4)
            .frame(minWidth: 110, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var busyOverlay: some View {
        if let busy = model.busy {
            ZStack {
                Color.black.opacity(0.45).ignoresSafeArea()
                VStack(spacing: 12) {
                    if let progress = model.busyProgress {
                        ProgressView(value: progress)
                            .frame(width: 180)
                    } else {
                        ProgressView()
                    }
                    Text(LocalizedStringKey(busy)).font(.footnote)
                    if model.busyCancellable {
                        Button("Cancelar") { model.cancelBusy() }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("busy-cancel")
                    }
                }
                .padding(24)
                .background(RoundedRectangle(cornerRadius: 16).fill(Theme.panel))
            }
        }
    }
}

extension Panel {
    var detents: Set<PresentationDetent> {
        switch self {
        case .text, .export, .adjust, .effects, .assistant: [.height(340), .large]
        case .transform, .crop, .blend, .chromaKey, .mask, .volume, .speed: [.height(300), .height(340), .large]
        case .stickers: [.height(340), .medium]
        default: [.height(300), .height(340)]
        }
    }
}

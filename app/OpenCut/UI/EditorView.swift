import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// What a media picker on the editor adds the result to.
enum PickPurpose: Equatable {
    case mainTrack, overlay, replace
}

/// What the file importer is open for.
enum FileImport: Equatable {
    case media, music
}

/// The editor: preview, transport, timeline, contextual tool bar and tool panels.
struct EditorView: View {
    @Bindable var model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var pickPurpose: PickPurpose?
    @State private var activePurpose: PickPurpose = .mainTrack
    @State private var fileImport: FileImport?
    @State private var activeFileImport: FileImport = .media
    @State private var renaming = false
    @State private var newName = ""

    var body: some View {
        VStack(spacing: 0) {
            topBar
            PreviewArea(model: model)
                .frame(maxHeight: .infinity)
            transportBar
            EditorTimeline(model: model, onAddMedia: { open(.mainTrack) })
                .frame(height: 236)
            EditorToolbar(model: model, pick: { open($0) }, importFiles: { open(.media) }, importMusic: { open(.music) })
        }
        .background(Theme.background.ignoresSafeArea())
        .sheet(item: $model.panel) { panel in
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
                let urls = await PickedFile.load(items)
                let refs = await model.importMedia(urls, move: true)
                switch purpose {
                case .mainTrack: model.addToMainTrack(refs)
                case .overlay: if let first = refs.first { model.addOverlay(first) }
                case .replace: if let first = refs.first { model.replaceSelected(with: first) }
                }
            }
        }
        // One file importer only: SwiftUI honours a single `.fileImporter` per view.
        .fileImporter(isPresented: Binding(get: { fileImport != nil }, set: { if !$0 { fileImport = nil } }),
                      allowedContentTypes: activeFileImport == .music ? [.audio, .movie] : [.movie, .image],
                      allowsMultipleSelection: activeFileImport == .media) { result in
            guard case .success(let urls) = result else { return }
            let purpose = activeFileImport
            Task {
                let refs = await model.importMedia(urls, move: false)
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
        .alert("Nome do projeto", isPresented: $renaming) {
            TextField("Nome", text: $newName)
            Button("Cancelar", role: .cancel) {}
            Button("Salvar") { model.rename(newName) }
        }
        .overlay { busyOverlay }
        .toast($model.toast)
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
    }

    /// Remembers what a picker is for before showing it (the purpose outlives the presentation).
    private func open(_ purpose: PickPurpose) {
        activePurpose = purpose
        pickPurpose = purpose
    }

    private func open(_ purpose: FileImport) {
        activeFileImport = purpose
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
            }
            .buttonStyle(.plain)

            Button {
                newName = model.project.name
                renaming = true
            } label: {
                Text(model.project.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .buttonStyle(.plain)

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
            Spacer()
            Button(action: model.togglePlay) {
                Image(systemName: model.preview.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title2)
                    .frame(width: 44, height: 36)
            }
            .buttonStyle(.plain)
            .disabled(model.project.isEmpty)
            Spacer()
            HStack(spacing: 16) {
                Button(action: model.toggleKeyframe) {
                    Image(systemName: model.hasKeyframeAtPlayhead ? "diamond.fill" : "diamond")
                        .foregroundStyle(model.hasKeyframeAtPlayhead ? Theme.accent : .white)
                }
                .disabled(model.selectedLocalTime == nil)
                Button(action: model.undo) { Image(systemName: "arrow.uturn.backward") }
                    .disabled(!model.canUndo)
                Button(action: model.redo) { Image(systemName: "arrow.uturn.forward") }
                    .disabled(!model.canRedo)
            }
            .font(.title3)
            .buttonStyle(.plain)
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
                    Text(busy).font(.footnote)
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
        case .text, .export, .adjust, .effects: [.height(340), .large]
        case .stickers: [.height(340), .medium]
        default: [.height(300), .height(340)]
        }
    }
}

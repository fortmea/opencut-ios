import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// A file received from the photo picker, copied to the temporary folder.
struct PickedFile: Transferable, Sendable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in try copy(received.file) }
        FileRepresentation(importedContentType: .image) { received in try copy(received.file) }
    }

    private static func copy(_ file: URL) throws -> PickedFile {
        let ext = file.pathExtension.isEmpty ? "dat" : file.pathExtension
        let target = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(ext)")
        try FileManager.default.copyItem(at: file, to: target)
        return PickedFile(url: target)
    }

    /// Loads picked items in order; items that fail are skipped and counted.
    static func load(_ items: [PhotosPickerItem]) async -> PickResult {
        await PickResult.load(items) { item in
            try? await item.loadTransferable(type: PickedFile.self)?.url
        }
    }
}

/// What came out of loading picked items: the files, and how many items could not be loaded.
struct PickResult: Sendable, Equatable {
    var urls: [URL] = []
    var failures = 0

    /// Loads `items` in order with `loader` (nil means it failed).
    static func load<Item>(_ items: [Item], using loader: (Item) async -> URL?) async -> PickResult {
        var result = PickResult()
        for item in items {
            if let url = await loader(item) { result.urls.append(url) } else { result.failures += 1 }
        }
        return result
    }

    /// The message for items that were skipped, nil when none were.
    static func skippedMessage(_ count: Int) -> String? {
        count > 0 ? String(localized: "\(count) arquivo(s) não puderam ser importados.") : nil
    }
}

/// The system share sheet for a file or folder.
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    /// Called when the sheet closes, whatever the user chose.
    var onFinish: () -> Void = {}

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in onFinish() }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// The first screen: create a project from the gallery, open, rename, duplicate or delete one.
struct ProjectsView: View {
    @Environment(ProjectStore.self) private var store
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showPicker = false
    @State private var editor: EditorModel?
    @State private var renaming: ProjectSummary?
    @State private var newName = ""
    @State private var deleting: ProjectSummary?
    @State private var preparing = false
    @State private var message: String?
    @State private var showProjectImporter = false
    @State private var sharedPackage: SharedPackage?
    @State private var showHelp = false
    @State private var showSettings = false
    @State private var showTour = false
    @State private var deletingUnreadable: UnreadableProject?

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 240), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    newProjectButton
                    templatesRow
                    if let last = store.summaries.max(by: { $0.modified < $1.modified }) {
                        Button { open(last.id) } label: {
                            Label("Continuar: \(last.name)", systemImage: "play.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.raised))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("resume-project")
                    }
                    if store.summaries.isEmpty {
                        emptyState
                    } else {
                        Text("Projetos")
                            .font(.title3.weight(.semibold))
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(store.summaries) { summary in
                                ProjectCard(summary: summary, store: store)
                                    .onTapGesture { open(summary.id) }
                                    .contextMenu { menu(for: summary) }
                                    .accessibilityElement(children: .combine)
                                    .accessibilityIdentifier("project-card-\(summary.name)")
                                    .accessibilityAddTraits(.isButton)
                            }
                        }
                    }
                    if let error = store.loadError {
                        Label(LocalizedStringKey(error), systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                    ForEach(store.unreadable) { item in
                        UnreadableRow(item: item, recover: { recover(item) }, delete: { deletingUnreadable = item })
                    }
                }
                .padding(20)
            }
            .background(Theme.background)
            .sheet(isPresented: $showHelp) { HelpView(showTour: { showTour = true }) }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .fullScreenCover(isPresented: $showTour, onDismiss: { UserDefaults.standard.set(true, forKey: Tour.seenKey) }) { TourView() }
            .task { if Tour.shouldShowAtLaunch { showTour = true } }
            .photosPicker(isPresented: $showPicker, selection: $pickerItems, maxSelectionCount: 50,
                          selectionBehavior: .ordered, matching: .any(of: [.videos, .images]),
                          preferredItemEncoding: .current)
            .onChange(of: pickerItems) { _, items in
                guard !items.isEmpty else { return }
                pickerItems = []
                Task { await createProject(with: items) }
            }
            .fullScreenCover(item: $editor, onDismiss: { store.reload() }) { model in
                EditorView(model: model)
            }
            .alert("Renomear projeto", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Nome", text: $newName)
                Button("Cancelar", role: .cancel) {}
                Button("Salvar") {
                    if let renaming {
                        do { try store.rename(renaming.id, to: newName) } catch {
                            message = String(localized: "Não foi possível renomear: \(error.localizedDescription)")
                        }
                    }
                }
            }
            .confirmationDialog("Excluir este projeto?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button("Excluir", role: .destructive) {
                    if let deleting {
                        do { try store.delete(deleting.id) } catch {
                            message = String(localized: "Não foi possível excluir: \(error.localizedDescription)")
                        }
                    }
                }
            } message: {
                Text("O projeto e as mídias copiadas para ele serão apagados. Os originais na galeria não mudam.")
            }
            .confirmationDialog("Excluir este projeto danificado?", isPresented: Binding(get: { deletingUnreadable != nil }, set: { if !$0 { deletingUnreadable = nil } }),
                                titleVisibility: .visible) {
                Button("Excluir", role: .destructive) {
                    if let item = deletingUnreadable {
                        do { try store.deleteUnreadable(item) } catch {
                            message = String(localized: "Não foi possível excluir: \(error.localizedDescription)")
                        }
                    }
                }
            } message: {
                Text("A pasta do projeto e as mídias dela serão apagadas. Isso não pode ser desfeito.")
            }
            .overlay {
                if preparing {
                    ZStack {
                        Color.black.opacity(0.5).ignoresSafeArea()
                        ProgressView("Importando mídia…")
                            .padding(24)
                            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.panel))
                    }
                }
            }
            .fileImporter(isPresented: $showProjectImporter, allowedContentTypes: [.package, .folder]) { result in
                switch result {
                case .success(let url):
                    do {
                        let project = try store.importPackage(url)
                        message = String(localized: "Projeto “\(project.name)” importado.")
                    } catch {
                        message = error.localizedDescription
                    }
                case .failure(let error):
                    message = error.localizedDescription
                }
            }
            .sheet(item: $sharedPackage, onDismiss: { ProjectStore.cleanTemporaryFiles() }) { package in
                ShareSheet(url: package.url, onFinish: { ProjectStore.discardExport(package.url) })
            }
            .toast($message)
            #if DEBUG
            .task {
                guard let scenario = UITestSeed.scenario else { return }
                preparing = true
                let id = await UITestSeed.run(scenario, in: store)
                preparing = false
                if let id { open(id) }
            }
            #endif
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("OpenCut")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
            Label("Edição 100% no seu dispositivo", systemImage: "lock.shield")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 4) {
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape")
                        .font(.title2)
                        .padding(6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ajustes")
                .accessibilityIdentifier("settings")
                Button { showHelp = true } label: {
                    Image(systemName: "questionmark.circle")
                        .font(.title2)
                        .padding(6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ajuda")
                .accessibilityIdentifier("help")
            }
        }
    }

    private var newProjectButton: some View {
        HStack(spacing: 12) {
            Button {
                showPicker = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "plus")
                        .font(.title2.weight(.bold))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Novo projeto").font(.headline)
                        Text("Escolha vídeos e fotos").font(.caption).opacity(0.85)
                    }
                    Spacer()
                }
                .padding(18)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 18).fill(Theme.gradient))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("new-project")

            Button {
                Task { await createProject(with: []) }
            } label: {
                VStack(spacing: 6) {
                    Image(systemName: "doc.badge.plus").font(.title2)
                    Text("Vazio").font(.caption)
                }
                .frame(width: 76, height: 76)
                .background(RoundedRectangle(cornerRadius: 18).fill(Theme.raised))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("empty-project")

            Button {
                showProjectImporter = true
            } label: {
                VStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.down").font(.title2)
                    Text("Importar").font(.caption)
                }
                .frame(width: 76, height: 76)
                .background(RoundedRectangle(cornerRadius: 18).fill(Theme.raised))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("import-project")
        }
    }

    /// Projects saved as templates: tap to start a new project from one, long-press to delete it.
    @ViewBuilder
    private var templatesRow: some View {
        if !store.templates.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Modelos").font(.subheadline.weight(.semibold))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(store.templates) { template in
                            Button {
                                do {
                                    let project = try store.createFromTemplate(template.id)
                                    open(project.id)
                                } catch {
                                    message = error.localizedDescription
                                }
                            } label: {
                                Label(template.name, systemImage: "doc.on.doc")
                                    .font(.footnote.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(Capsule().fill(Theme.raised))
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(role: .destructive) { store.deleteTemplate(template.id) } label: {
                                    Label("Excluir modelo", systemImage: "trash")
                                }
                            }
                            .accessibilityIdentifier("template-\(template.name)")
                        }
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "film.stack")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("Nenhum projeto ainda")
                .font(.headline)
            Text("Toque em Novo projeto para começar. Nada sai do seu aparelho: importação, edição, legendas e exportação acontecem aqui.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    @ViewBuilder
    private func menu(for summary: ProjectSummary) -> some View {
        Button {
            newName = summary.name
            renaming = summary
        } label: {
            Label("Renomear", systemImage: "pencil")
        }
        Button {
            do {
                try store.duplicate(summary.id)
            } catch {
                message = error.localizedDescription
            }
        } label: {
            Label("Duplicar", systemImage: "plus.square.on.square")
        }
        Button {
            do {
                try store.saveAsTemplate(summary.id)
                message = String(localized: "Modelo “\(summary.name)” salvo.")
            } catch {
                message = error.localizedDescription
            }
        } label: {
            Label("Salvar como modelo", systemImage: "doc.badge.gearshape")
        }
        Button {
            do {
                let export = try store.exportPackageReport(summary.id)
                if !export.missing.isEmpty {
                    message = String(localized: "\(export.missing.count) arquivo(s) de mídia não foram encontrados e ficaram fora do pacote.")
                }
                sharedPackage = SharedPackage(url: export.url)
            } catch {
                message = error.localizedDescription
            }
        } label: {
            Label("Exportar projeto", systemImage: "square.and.arrow.up")
        }
        Button(role: .destructive) {
            deleting = summary
        } label: {
            Label("Excluir", systemImage: "trash")
        }
    }

    private func open(_ id: UUID) {
        do {
            editor = EditorModel(project: try store.load(id), store: store)
        } catch {
            message = String(localized: "Não foi possível abrir: \(error.localizedDescription)")
        }
    }

    private func recover(_ item: UnreadableProject) {
        Task {
            preparing = true
            defer { preparing = false }
            do {
                let project = try await store.recover(item)
                message = String(localized: "Projeto “\(project.name)” recuperado a partir das mídias.")
            } catch {
                message = String(localized: "Não foi possível recuperar: \(error.localizedDescription)")
            }
        }
    }

    private func createProject(with items: [PhotosPickerItem]) async {
        var skipped = 0
        var urls: [URL] = []
        if !items.isEmpty {
            preparing = true
            let picked = await PickedFile.load(items)
            urls = picked.urls
            skipped = picked.failures
            // Nothing could be read: no project is made, and the user is told why.
            if urls.isEmpty {
                preparing = false
                message = PickResult.skippedMessage(skipped)
                return
            }
        }
        do {
            let project = try store.create()
            let model = EditorModel(project: project, store: store)
            if !urls.isEmpty {
                let refs = await model.importMedia(urls, move: true)
                if refs.isEmpty {
                    // Every file was of a kind the app cannot use: do not leave an empty project behind.
                    model.close()
                    try? store.delete(project.id)
                    preparing = false
                    message = model.toast ?? PickResult.skippedMessage(urls.count)
                    return
                }
                skipped += urls.count - refs.count
                model.addToMainTrack(refs)
                model.selection = nil
                preparing = false
            }
            if let note = PickResult.skippedMessage(skipped) { model.toast = note }
            editor = model
        } catch {
            preparing = false
            message = error.localizedDescription
        }
    }
}

/// A project folder that cannot be opened, with what can be done about it.
private struct UnreadableRow: View {
    let item: UnreadableProject
    let recover: () -> Void
    let delete: () -> Void

    private var reason: LocalizedStringKey {
        switch item.reason {
        case .damaged: "O arquivo do projeto está danificado."
        case .missingFile: "O arquivo do projeto sumiu; só restaram as mídias."
        case .newer: "Criado por uma versão mais nova do OpenCut. Atualize o app para abri-lo."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Projeto que não abre", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)
            Text(reason).font(.footnote).foregroundStyle(.secondary)
            HStack {
                if item.canRecover {
                    Button("Recuperar", action: recover)
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("unreadable-recover")
                }
                Button("Excluir", role: .destructive, action: delete)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("unreadable-delete")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.raised))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("unreadable-\(item.folderName)")
    }
}

struct SharedPackage: Identifiable {
    let id = UUID()
    let url: URL
}

extension EditorModel: Identifiable {
    nonisolated var id: ObjectIdentifier { ObjectIdentifier(self) }
}

private struct ProjectCard: View {
    let summary: ProjectSummary
    let store: ProjectStore
    @State private var cover: SendableImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(Theme.raised)
                if let cover {
                    Image(decorative: cover.image, scale: 1)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "film")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(alignment: .bottomTrailing) {
                Text(timecode(summary.duration, fraction: false))
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(.black.opacity(0.6)))
                    .padding(8)
            }
            Text(summary.name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Text(summary.modified.formatted(date: .abbreviated, time: .shortened))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .task(id: summary.cover?.fileName) {
            guard let media = summary.cover else { return }
            let url = store.mediaURL(project: summary.id, fileName: media.fileName)
            if media.kind == .photo {
                cover = MediaTools.thumbnail(ofPhoto: url, maxPixels: 400)
            } else {
                cover = await MediaTools.frames(of: url, from: 0, duration: min(1, media.duration), count: 1, height: 300).first
            }
        }
    }
}

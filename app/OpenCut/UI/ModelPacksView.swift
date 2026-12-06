import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// A model pack folder (`<Name>.opencutmodel`), declared in Info.plist as a package.
    static let openCutModelPack = UTType(exportedAs: "io.github.fortmea.opencut.modelpack", conformingTo: .package)
}

/// App settings, reachable from the library. For now: the model packs.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        ModelPacksView()
                    } label: {
                        Label("Modelos de IA", systemImage: "cpu")
                    }
                    .accessibilityIdentifier("settings-models")
                } footer: {
                    Text("Pacotes opcionais que você importa do app Arquivos, como o RIFE para câmera lenta suave. O app funciona sem eles.")
                }
            }
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: { dismiss() }) { Image(systemName: "xmark") }
                        .accessibilityLabel("Fechar")
                        .accessibilityIdentifier("settings-close")
                }
            }
        }
    }
}

/// One installed pack in the list, with its size on disk.
struct ModelPackRow: Identifiable {
    let model: InstalledModel
    let size: Int64

    var id: String { model.manifest.id }
}

/// "Modelos de IA": installed model packs (name, version, kind, size, licence), import and removal.
struct ModelPacksView: View {
    var store: ModelPackStore = .shared
    @State private var rows: [ModelPackRow] = []
    @State private var showImporter = false
    @State private var installing = false
    @State private var licence: ModelPackRow?
    @State private var removing: ModelPackRow?
    @State private var message: String?

    var body: some View {
        List {
            Section {
                Button {
                    showImporter = true
                } label: {
                    Label("Importar pacote", systemImage: "square.and.arrow.down")
                }
                .disabled(installing)
                .accessibilityIdentifier("import-model-pack")
            } footer: {
                Text("Baixe o pacote (por exemplo RIFE.opencutmodel.zip) na página Releases do repositório do OpenCut e importe o arquivo .zip como veio, ou a pasta .opencutmodel. O modelo roda só no aparelho.")
            }
            Section("Instalados") {
                if rows.isEmpty {
                    Text("Nenhum pacote instalado.")
                        .foregroundStyle(.secondary)
                }
                ForEach(rows) { row in
                    rowView(row)
                }
            }
        }
        .navigationTitle("Modelos de IA")
        .navigationBarTitleDisplayMode(.inline)
        .task { reload() }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.zip, .openCutModelPack, .package, .folder]) { result in
            switch result {
            case .success(let url): install(url)
            case .failure(let error): message = error.localizedDescription
            }
        }
        .sheet(item: $licence) { row in
            LicenceView(model: row.model)
        }
        .confirmationDialog("Remover este pacote?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible) {
            Button("Remover", role: .destructive) {
                if let removing { remove(removing) }
            }
        } message: {
            Text("O modelo é apagado do aparelho. Os clipes já criados com ele não mudam.")
        }
        .overlay {
            if installing {
                ZStack {
                    Color.black.opacity(0.5).ignoresSafeArea()
                    ProgressView("Instalando pacote…")
                        .padding(24)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.panel))
                }
            }
        }
        .toast($message)
    }

    private func rowView(_ row: ModelPackRow) -> some View {
        let manifest = row.model.manifest
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(verbatim: manifest.name).font(.headline)
                Spacer()
                Text(verbatim: manifest.version)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Text(verbatim: "\(manifest.kind.title) · \(row.size.formatted(.byteCount(style: .file)))")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Button {
                    licence = row
                } label: {
                    Label("Licença: \(manifest.licence)", systemImage: "doc.text")
                }
                .accessibilityIdentifier("model-pack-licence-\(manifest.id)")
                Spacer()
                Button(role: .destructive) {
                    removing = row
                } label: {
                    Label("Remover", systemImage: "trash")
                }
                .accessibilityIdentifier("model-pack-remove-\(manifest.id)")
            }
            .buttonStyle(.borderless)
            .font(.caption)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("model-pack-\(manifest.id)")
    }

    private func reload() {
        rows = store.installed().map { ModelPackRow(model: $0, size: ModelPackStore.size(of: $0.folder)) }
    }

    private func install(_ url: URL) {
        installing = true
        Task {
            do {
                let model = try await store.install(importing: url)
                message = String(localized: "Pacote “\(model.manifest.name)” instalado.")
            } catch {
                message = error.localizedDescription
            }
            installing = false
            reload()
        }
    }

    private func remove(_ row: ModelPackRow) {
        do {
            try store.remove(id: row.id)
        } catch {
            message = String(localized: "Não foi possível remover: \(error.localizedDescription)")
        }
        reload()
    }
}

/// The pack's licence, shown in full.
private struct LicenceView: View {
    @Environment(\.dismiss) private var dismiss
    let model: InstalledModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(verbatim: "\(model.manifest.name) \(model.manifest.version)")
                        .font(.headline)
                    Text("Licença: \(model.manifest.licence)")
                        .font(.subheadline)
                    // Plain text: the source is shown, never opened (the app has no network code).
                    Text(verbatim: String(localized: "Origem: \(model.manifest.source)"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    Divider()
                    Text(verbatim: model.licenceText)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("Licença")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: { dismiss() }) { Image(systemName: "xmark") }
                        .accessibilityLabel("Fechar")
                        .accessibilityIdentifier("licence-close")
                }
            }
        }
    }
}

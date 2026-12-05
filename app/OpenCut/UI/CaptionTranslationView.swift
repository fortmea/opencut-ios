import Observation
import SwiftUI
import Translation

/// One caption translation request at a time: what was asked and what came back.
@MainActor
@Observable
final class CaptionTranslationJob {
    enum Mode: Sendable {
        case replace, exportSRT
    }

    let model: EditorModel
    var target: String
    /// Drives `.translationTask`: a new value (or a new version) runs the task.
    private(set) var configuration: TranslationSession.Configuration?
    /// The request in progress; nil when idle.
    private(set) var mode: Mode?
    var message: String?
    var srtURL: URL?
    /// Set when the captions were replaced (the sheet then closes).
    private(set) var replaced = false

    init(model: EditorModel) {
        self.model = model
        // English for Portuguese speakers, Portuguese for everyone else.
        target = Locale.current.identifier.hasPrefix("pt") ? "en" : "pt-BR"
    }

    func start(_ mode: Mode) {
        guard self.mode == nil else { return }
        message = nil
        self.mode = mode
        let language = Locale.Language(identifier: target)
        if configuration?.target == language {
            // Same languages: a new version runs the task again.
            configuration?.invalidate()
        } else {
            configuration = TranslationSession.Configuration(source: nil, target: language)
        }
    }

    /// The captions to translate as (caption id, text); nil when nothing was asked or there is
    /// nothing to translate.
    func pendingTexts() -> [(id: String, text: String)]? {
        guard mode != nil else { return nil }
        let sources = CaptionTranslation.sources(in: model.project)
        guard !sources.isEmpty else {
            mode = nil
            message = String(localized: "Não há legendas para traduzir.")
            return nil
        }
        return sources.map { (id: $0.id.uuidString, text: $0.text) }
    }

    func finish(_ translations: [(id: String?, text: String)]) {
        guard let mode else { return }
        self.mode = nil
        let texts = CaptionTranslation.texts(from: translations)
        switch mode {
        case .replace:
            model.applyCaptionTranslation(texts)
            replaced = true
        case .exportSRT:
            srtURL = model.exportTranslatedSRT(texts, language: target)
        }
    }

    func fail(_ text: String) {
        mode = nil
        message = text
    }

    /// A clear message for the framework's errors; never a server fallback.
    nonisolated static func message(for error: any Error) -> String {
        if error is CancellationError {
            return String(localized: "Tradução cancelada.")
        }
        if TranslationError.unsupportedLanguagePairing ~= error
            || TranslationError.unsupportedSourceLanguage ~= error
            || TranslationError.unsupportedTargetLanguage ~= error {
            return String(localized: "Este par de idiomas não pode ser traduzido no aparelho.")
        }
        if TranslationError.unableToIdentifyLanguage ~= error {
            return String(localized: "Não foi possível reconhecer o idioma das legendas.")
        }
        if TranslationError.notInstalled ~= error {
            return String(localized: "Os idiomas não estão instalados. Permita o download quando o sistema pedir e tente de novo.")
        }
        return error.localizedDescription
    }
}

/// Translates the captions with Apple's on-device Translation framework. `.translationTask` is
/// the entry point: it hands over a session that may ask the system to install the languages
/// (the system downloads them; the app has no networking code). Translations either replace the
/// captions (one undo step) or go to a translated `.srt` file, keeping the captions as they are.
struct CaptionTranslationView: View {
    @State private var job: CaptionTranslationJob
    @Environment(\.dismiss) private var dismiss

    init(model: EditorModel) {
        _job = State(initialValue: CaptionTranslationJob(model: model))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("A tradução roda no aparelho. Se faltar um idioma, o sistema pede para baixá-lo.", systemImage: "lock.shield")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Picker("Traduzir para", selection: $job.target) {
                        ForEach(CaptionTranslation.languages) { language in
                            Text(verbatim: language.name).tag(language.id)
                        }
                    }
                    .accessibilityIdentifier("translate-target")
                }
                Section {
                    Button("Substituir as legendas") { job.start(.replace) }
                        .accessibilityIdentifier("translate-replace")
                    Button("Exportar SRT traduzido") { job.start(.exportSRT) }
                        .accessibilityIdentifier("translate-export-srt")
                } footer: {
                    Text("Substituir troca o texto de cada legenda e mantém os tempos e o estilo; Desfazer volta ao original. Exportar SRT traduzido não muda o projeto.")
                }
                .disabled(job.mode != nil)
                if job.mode != nil {
                    HStack {
                        ProgressView()
                        Text("Traduzindo…")
                    }
                }
                if let message = job.message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }
            .navigationTitle("Traduzir legendas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar") { dismiss() }
                }
            }
        }
        .translationTask(job.configuration) { @Sendable [job] session in
            // Runs off the main actor with the session it was given; only strings cross back.
            guard let pending = await job.pendingTexts() else { return }
            let requests = pending.map { TranslationSession.Request(sourceText: $0.text, clientIdentifier: $0.id) }
            do {
                let responses = try await session.translations(from: requests)
                let translations = responses.map { (id: $0.clientIdentifier, text: $0.targetText) }
                await job.finish(translations)
            } catch {
                let text = CaptionTranslationJob.message(for: error)
                await job.fail(text)
            }
        }
        .onChange(of: job.replaced) { _, replaced in
            if replaced { dismiss() }
        }
        .sheet(isPresented: Binding(get: { job.srtURL != nil }, set: { if !$0 { job.srtURL = nil } })) {
            if let url = job.srtURL { ShareSheet(url: url) }
        }
    }
}

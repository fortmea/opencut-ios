import SwiftUI

/// Which speech engine captions will use for the chosen language, with a button that asks the
/// system to install the new transcriber's model when it can (the system downloads it; the app
/// has no networking code).
struct SpeechModelStatusView: View {
    let language: String
    @State private var support: SpeechSupport?
    @State private var installing = false
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let support {
                Label(summary(support), systemImage: support.engine == nil ? "exclamationmark.triangle" : "waveform")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("speech-engine-status")
                if support.canInstall {
                    Button {
                        install()
                    } label: {
                        HStack(spacing: 6) {
                            if installing { ProgressView() }
                            Text("Instalar modelo de fala do sistema")
                        }
                    }
                    .font(.footnote)
                    .disabled(installing)
                    .accessibilityIdentifier("speech-install-model")
                }
            } else {
                ProgressView().controlSize(.small)
            }
            if let failure {
                Text(failure)
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
        .task(id: language) {
            support = nil
            failure = nil
            support = await SpeechTranscription.support(for: Locale(identifier: language))
        }
    }

    private func summary(_ support: SpeechSupport) -> String {
        switch (support.engine, support.canInstall) {
        case (.analyzer, _):
            String(localized: "Modelo de fala novo do aparelho: tempos de palavra mais precisos.")
        case (.recognizer, true):
            String(localized: "Usando o reconhecimento de fala antigo. O sistema pode instalar o modelo novo para este idioma.")
        case (.recognizer, false):
            String(localized: "Usando o reconhecimento de fala do aparelho.")
        case (.none, true):
            String(localized: "Este idioma precisa do modelo de fala do sistema. Instale-o para gerar legendas.")
        case (.none, false):
            String(localized: "Este idioma não tem reconhecimento de fala no aparelho.")
        }
    }

    private func install() {
        installing = true
        failure = nil
        Task {
            defer { installing = false }
            do {
                try await SpeechTranscription.installModel(for: Locale(identifier: language))
                support = await SpeechTranscription.support(for: Locale(identifier: language))
            } catch {
                failure = String(localized: "Não foi possível instalar o modelo: \(error.localizedDescription)")
            }
        }
    }
}

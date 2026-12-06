import SwiftUI

/// "Separar voz" (056): splits the selected clip's or audio item's sound into voice and music with the installed Demucs
/// model pack. Without the pack the button is off and the text says where to install it.
struct VoiceSeparationPanel: View {
    let model: EditorModel
    @State private var mode: VoiceSeparationMode = .both
    @State private var hasPack = false

    var body: some View {
        PanelContainer(title: "Separar voz", model: model, scrub: false) {
            VStack(alignment: .leading, spacing: 14) {
                Label("Separa a voz da música no próprio aparelho com o modelo Demucs. O original é silenciado e as partes viram áudios novos.",
                      systemImage: "lock.shield")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Picker("Separar", selection: $mode) {
                    ForEach(VoiceSeparationMode.allCases) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(!hasPack)
                .accessibilityIdentifier("separation-mode")
                Button {
                    model.separateVoice(mode: mode)
                } label: {
                    Label("Separar", systemImage: "person.wave.2")
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .disabled(!hasPack || model.separationSource == nil || model.busy != nil)
                .accessibilityIdentifier("separation-run")
                if !hasPack {
                    Text("Instale o pacote Demucs em Ajustes → Modelos de IA, na tela de projetos.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("separation-no-pack")
                } else if model.separationSource == nil {
                    Text("Selecione um clipe com som ou um áudio.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Em sons longos pode levar alguns minutos.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .task { hasPack = model.separationModel != nil }
    }
}

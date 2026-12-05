import SwiftUI

// Panels of the automatic-editing features (cycle 2026-12-07, squad L).

/// "Destaques": a reel of the best moments of the main track's videos.
struct HighlightsPanel: View {
    let model: EditorModel
    @State private var target: Double = 30
    @State private var snapToBeats = true

    var body: some View {
        PanelContainer(title: "Destaques", model: model) {
            VStack(alignment: .leading, spacing: 16) {
                Label("A análise das imagens roda no próprio aparelho.", systemImage: "lock.shield")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Picker("Duração", selection: $target) {
                    ForEach(Highlights.targets, id: \.self) { value in
                        Text("\(Int(value)) s").tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("highlights-target")
                let beats = model.highlightBeatsSource
                Toggle("Cortar nas batidas da música", isOn: $snapToBeats)
                    .disabled(beats == nil)
                    .accessibilityIdentifier("highlights-beats")
                if beats == nil {
                    Text("Para cortar no ritmo, marque as batidas de uma música (Batidas, com a música selecionada).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button {
                    model.createHighlights(target: target, snapToBeats: snapToBeats && beats != nil)
                } label: {
                    Label("Criar destaques", systemImage: "star.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.project.highlightSourceClips.isEmpty)
                .accessibilityIdentifier("highlights-create")
                Text("Os melhores momentos dos vídeos da trilha principal (cenas, rostos, nitidez e movimento) substituem a trilha principal. Textos, sobreposições e áudio ficam onde estão. Desfazer volta ao original.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// "Sons": markers where laughter, applause, music or speech is heard.
struct SoundsPanel: View {
    let model: EditorModel
    @State private var chosen: Set<SoundGroup> = [.laughter, .applause]

    private func title(_ group: SoundGroup) -> LocalizedStringKey {
        switch group {
        case .laughter: "Risadas"
        case .applause: "Aplausos"
        case .music: "Música"
        case .speech: "Fala"
        }
    }

    var body: some View {
        PanelContainer(title: "Sons", model: model) {
            VStack(alignment: .leading, spacing: 14) {
                Label("A classificação de sons roda no próprio aparelho.", systemImage: "lock.shield")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                ForEach(SoundGroup.allCases, id: \.self) { group in
                    Toggle(title(group), isOn: Binding(
                        get: { chosen.contains(group) },
                        set: { on in
                            if on { chosen.insert(group) } else { chosen.remove(group) }
                        }))
                        .accessibilityIdentifier("sounds-\(group.rawValue)")
                }
                Button {
                    model.markSounds(SoundGroup.allCases.filter { chosen.contains($0) })
                } label: {
                    Label("Marcar sons", systemImage: "flag")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(chosen.isEmpty || model.project.isEmpty)
                .accessibilityIdentifier("sounds-mark")
                if model.project.markerLabels?.isEmpty == false {
                    Button("Apagar marcadores de sons", role: .destructive) { model.removeSoundMarkers() }
                        .font(.footnote)
                        .accessibilityIdentifier("sounds-clear")
                }
                Text("Cada som encontrado ganha um marcador com o nome dele na régua. Use os botões de marcador para pular entre eles.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// The "Auto" button of the adjust panel.
struct AutoColorButton: View {
    let model: EditorModel

    var body: some View {
        Button {
            model.autoColorSelected()
        } label: {
            Label("Auto", systemImage: "wand.and.stars")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .disabled(!model.canAutoColorSelection)
        .accessibilityIdentifier("adjust-auto")
    }
}

/// "Abaixar sob" of a music item: Narração, Fala (detected in clips) or Todo o som.
struct DuckChoicePicker: View {
    let model: EditorModel
    let ducking: AudioDucking

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Abaixar sob", selection: Binding(
                get: { ducking.choice },
                set: { value in model.setDuckChoice(value) })) {
                Text("Narração").tag(DuckChoice.voice)
                Text("Fala").tag(DuckChoice.speech)
                Text("Todo o som").tag(DuckChoice.allSound)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("ducking-trigger")
            if ducking.choice == .speech {
                let missing = model.project.filesWithoutSpeechAnalysis
                HStack {
                    Text(missing.isEmpty ? LocalizedStringKey("Abaixa onde há fala nos clipes e nas narrações.")
                                         : LocalizedStringKey("Há clipes novos sem análise de fala."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(missing.isEmpty ? LocalizedStringKey("Analisar de novo") : LocalizedStringKey("Analisar")) {
                        model.analyseSpeech(files: missing.isEmpty ? model.project.speechCandidateFiles : missing, thenDuck: nil)
                    }
                    .font(.caption)
                    .accessibilityIdentifier("ducking-analyse")
                }
            }
        }
    }
}

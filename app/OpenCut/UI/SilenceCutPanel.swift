import SwiftUI

/// Remove silences and filler words: analyse the main track, review every stretch, then cut the
/// ticked ones in one undo step.
struct SilenceCutPanel: View {
    let model: EditorModel
    @State private var findSilences = true
    @State private var threshold = SilenceSettings().threshold
    @State private var minimumSilence = SilenceSettings().minimumSilence
    @State private var padding = SilenceSettings().padding
    @State private var findFillers = false
    @State private var language = Locale.current.identifier.hasPrefix("pt") ? "pt-BR" : "en-US"
    @State private var fillerList = ""
    @State private var analysis: CutAnalysis?
    @State private var working = false

    private var settings: SilenceSettings {
        SilenceSettings(threshold: threshold, minimumSilence: minimumSilence, padding: padding)
    }

    var body: some View {
        PanelContainer(title: "Cortar silêncios", model: model, scrub: false) {
            VStack(alignment: .leading, spacing: 14) {
                Label("Analisa o som dos clipes da trilha principal no aparelho. Nada é cortado antes de você revisar.", systemImage: "lock.shield")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let analysis {
                    review(analysis)
                } else {
                    options
                }
            }
        }
        .onAppear { if fillerList.isEmpty { fillerList = defaultList(language) } }
        .onChange(of: language) { _, new in fillerList = defaultList(new) }
    }

    @ViewBuilder
    private var options: some View {
        Toggle("Silêncios", isOn: $findSilences)
            .accessibilityIdentifier("silence-toggle")
        if findSilences {
            slider("Abaixo de", value: $threshold, range: -60 ... -20, step: 1, text: String(format: "%.0f dB", threshold))
            slider("Silêncio mínimo", value: $minimumSilence, range: 0.3 ... 2, step: 0.1, text: String(format: "%.1f s", minimumSilence))
            slider("Margem", value: $padding, range: 0 ... 0.5, step: 0.05, text: String(format: "%.2f s", padding))
        }
        Toggle("Palavras de preenchimento", isOn: $findFillers)
            .accessibilityIdentifier("filler-toggle")
        if findFillers {
            Picker("Idioma falado", selection: $language) {
                ForEach(Captioner.languages, id: \.id) { Text($0.name).tag($0.id) }
            }
            TextField("Palavras, separadas por vírgula", text: $fillerList)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("filler-list")
            Text("Usa o reconhecimento de fala do aparelho. Palavras que também têm sentido (como “tipo” ou “like”) chegam desmarcadas.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        Button {
            Task { await analyze() }
        } label: {
            Label("Analisar", systemImage: "waveform.badge.magnifyingglass")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .disabled(working || model.silenceCutSpans.isEmpty || (!findSilences && !findFillers))
        .accessibilityIdentifier("silence-analyze")
        if model.silenceCutSpans.isEmpty {
            Text("Nenhum clipe de vídeo com som na trilha principal.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func review(_ current: CutAnalysis) -> some View {
        let ticked = current.cuts.filter(\.enabled)
        let total = ticked.reduce(0) { $0 + $1.duration }
        Text("\(ticked.count) de \(current.cuts.count) trechos marcados (\(String(format: "%.1f", total)) s).")
            .font(.footnote.weight(.semibold))
        HStack {
            Button("Marcar todos") { setAll(true) }
            Spacer()
            Button("Desmarcar todos") { setAll(false) }
        }
        .font(.footnote)
        VStack(spacing: 0) {
            ForEach(current.cuts) { cut in
                row(cut)
                Divider()
            }
        }
        HStack {
            Button("Voltar") { analysis = nil }
            Spacer()
            Button {
                model.applyCuts(current)
                analysis = nil
            } label: {
                Label("Cortar \(ticked.count)", systemImage: "scissors")
            }
            .buttonStyle(.borderedProminent)
            .disabled(ticked.isEmpty)
            .accessibilityIdentifier("silence-apply")
        }
    }

    private func row(_ cut: ProposedCut) -> some View {
        HStack(spacing: 10) {
            Button {
                toggle(cut)
            } label: {
                Image(systemName: cut.enabled ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(cut.enabled ? Theme.accent : .secondary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(cut.enabled ? Text("Desmarcar") : Text("Marcar"))
            Button {
                model.seek(cut.start)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    if cut.reason == .silence {
                        Text("Silêncio").font(.subheadline)
                    } else {
                        Text(verbatim: "“\(cut.text ?? "")”").font(.subheadline)
                    }
                    Text(verbatim: "\(timecode(cut.start)) – \(timecode(cut.end)) · \(String(format: "%.1f", cut.duration)) s")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .accessibilityIdentifier("silence-cut-row")
    }

    private func slider(_ title: LocalizedStringKey, value: Binding<Double>, range: ClosedRange<Double>, step: Double, text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.footnote).foregroundStyle(.secondary)
                Spacer()
                Text(text).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: step)
                .accessibilityLabel(title)
        }
    }

    private func defaultList(_ language: String) -> String {
        SilenceCut.defaultFillers(language: language).joined(separator: ", ")
    }

    private func analyze() async {
        working = true
        defer { working = false }
        let fillers = findFillers ? SilenceCut.fillers(fromList: fillerList) : []
        let result = await model.analyzeCuts(silence: findSilences ? settings : nil, fillers: fillers, language: language)
        analysis = result?.cuts.isEmpty == false ? result : nil
    }

    private func toggle(_ cut: ProposedCut) {
        guard var current = analysis, let index = current.cuts.firstIndex(where: { $0.id == cut.id }) else { return }
        current.cuts[index].enabled.toggle()
        analysis = current
    }

    private func setAll(_ enabled: Bool) {
        guard var current = analysis else { return }
        for index in current.cuts.indices { current.cuts[index].enabled = enabled }
        analysis = current
    }
}

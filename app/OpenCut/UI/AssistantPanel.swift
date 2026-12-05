import SwiftUI
import UIKit

/// The on-device assistant (spec 051): commands in plain words, and title, caption clean-up and
/// highlights from the captions. Every result is shown for review before anything changes.
struct AssistantPanel: View {
    let model: EditorModel

    private enum Job {
        case commands(String)
        case publishing
        case cleanup
        case highlights(Int)
    }

    @State private var request = ""
    @State private var target = 30
    @State private var work: Task<Void, Never>?
    @State private var working: String?
    @State private var problem: String?
    @State private var commands: [AssistantCommand]?
    @State private var publishing: PublishingSuggestion?
    @State private var fixes: [CaptionFix]?
    @State private var plan: TranscriptCut?

    private static let targets = [15, 30, 60, 90]

    var body: some View {
        PanelContainer(title: "Assistente", model: model, scrub: false) {
            VStack(alignment: .leading, spacing: 16) {
                Label("O assistente usa o modelo de linguagem do próprio aparelho (Apple Intelligence); nada é enviado.", systemImage: "lock.shield")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let message = model.assistantAvailability.message {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .accessibilityIdentifier("assistant-unavailable")
                } else if model.isEditingCompound {
                    Text("Saia do grupo para usar o assistente.")
                        .font(.callout)
                } else if let working {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text(working).font(.callout)
                        Spacer()
                        Button("Cancelar") { cancel() }
                            .accessibilityIdentifier("assistant-cancel")
                    }
                } else {
                    if let problem {
                        Text(problem)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .accessibilityIdentifier("assistant-problem")
                    }
                    commandSection
                    Divider()
                    captionSection
                }
            }
        }
        .onDisappear { work?.cancel() }
    }

    // MARK: Commands

    @ViewBuilder
    private var commandSection: some View {
        Text("Peça uma edição").font(.subheadline.weight(.semibold))
        if let commands {
            VStack(alignment: .leading, spacing: 6) {
                Text("O assistente vai fazer:").font(.footnote).foregroundStyle(.secondary)
                ForEach(Array(commands.enumerated()), id: \.offset) { item in
                    Label(item.element.summary, systemImage: "checkmark.circle")
                        .font(.callout)
                }
            }
            .accessibilityIdentifier("assistant-command-review")
            HStack {
                Button("Descartar") { self.commands = nil }
                Spacer()
                Button("Aplicar") {
                    model.applyAssistantCommands(commands)
                    self.commands = nil
                    request = ""
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("assistant-command-apply")
            }
        } else {
            TextField("Ex.: deixa tudo mais rápido", text: $request, axis: .vertical)
                .lineLimit(1 ... 3)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("assistant-request")
            Button {
                start(.commands(request))
            } label: {
                Label("Entender o pedido", systemImage: "wand.and.sparkles")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("assistant-command-run")
            Text("Sabe mudar a velocidade, silenciar, o volume, a cor das legendas, o formato, o filtro e pôr um marcador.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: From the captions

    @ViewBuilder
    private var captionSection: some View {
        Text("A partir das legendas").font(.subheadline.weight(.semibold))
        if model.assistantLines.isEmpty {
            Text("Gere as legendas primeiro: o assistente lê o que é falado nas legendas.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Abrir Legendas") { model.panel = .captions }
                .disabled(model.project.isEmpty)
                .accessibilityIdentifier("assistant-open-captions")
        } else if let publishing {
            publishingResult(publishing)
        } else if let fixes {
            fixesResult(fixes)
        } else if let plan {
            planResult(plan)
        } else {
            Button {
                start(.publishing)
            } label: {
                Label("Título, descrição e hashtags", systemImage: "text.badge.star")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("assistant-publishing")
            Button {
                start(.cleanup)
            } label: {
                Label("Revisar pontuação das legendas", systemImage: "text.badge.checkmark")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("assistant-cleanup")
            VStack(alignment: .leading, spacing: 8) {
                Picker("Duração", selection: $target) {
                    ForEach(Self.targets, id: \.self) { Text("\($0) s").tag($0) }
                }
                .pickerStyle(.segmented)
                Button {
                    start(.highlights(target))
                } label: {
                    Label("Escolher os melhores momentos", systemImage: "star.square.on.square")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(model.project.clips.isEmpty)
                .accessibilityIdentifier("assistant-highlights")
            }
        }
    }

    @ViewBuilder
    private func publishingResult(_ suggestion: PublishingSuggestion) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(suggestion.title).font(.headline).textSelection(.enabled)
            Text(suggestion.summary).font(.callout).textSelection(.enabled)
            Text(suggestion.hashtags.joined(separator: " ")).font(.callout).foregroundStyle(Theme.accent).textSelection(.enabled)
        }
        .accessibilityIdentifier("assistant-publishing-result")
        HStack {
            Button("Fechar") { publishing = nil }
            Spacer()
            Button("Copiar título") { copy(suggestion.title) }
            Button("Copiar tudo") { copy(suggestion.combined) }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("assistant-copy-all")
        }
    }

    @ViewBuilder
    private func fixesResult(_ fixes: [CaptionFix]) -> some View {
        if fixes.isEmpty {
            Text("As legendas já parecem corretas.").font(.callout)
            Button("Fechar") { self.fixes = nil }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(fixes) { fix in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fix.original).font(.caption).foregroundStyle(.secondary).strikethrough()
                        Text(fix.fixed).font(.callout)
                    }
                }
            }
            .accessibilityIdentifier("assistant-fixes")
            HStack {
                Button("Descartar") { self.fixes = nil }
                Spacer()
                Button("Aplicar \(fixes.count) correções") {
                    model.applyCaptionFixes(fixes)
                    self.fixes = nil
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("assistant-fixes-apply")
            }
        }
    }

    @ViewBuilder
    private func planResult(_ plan: TranscriptCut) -> some View {
        let length = String(format: "%.1f", plan.duration)
        let total = String(format: "%.1f", Timeline.mainDuration(of: model.project.clips))
        Text("\(plan.spans.count) trechos, \(length) s de \(total) s").font(.callout.weight(.semibold))
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(plan.lines.enumerated()), id: \.offset) { item in
                Text(item.element.text).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("assistant-plan")
        Text("O resto da trilha principal é removido, e as legendas desses trechos também. Dá para desfazer.")
            .font(.caption)
            .foregroundStyle(.secondary)
        HStack {
            Button("Descartar") { self.plan = nil }
            Spacer()
            Button("Cortar o vídeo") {
                model.applyHighlights(plan)
                self.plan = nil
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("assistant-plan-apply")
        }
    }

    // MARK: Work

    private func copy(_ text: String) {
        UIPasteboard.general.string = text
        model.toast = String(localized: "Copiado.")
    }

    private func cancel() {
        work?.cancel()
        work = nil
        working = nil
    }

    private func start(_ job: Job) {
        work?.cancel()
        problem = nil
        working = String(localized: "O assistente está pensando…")
        work = Task { await perform(job) }
    }

    private func perform(_ job: Job) async {
        do {
            switch job {
            case .commands(let text):
                let result = try await model.assistantCommands(for: text)
                guard !Task.isCancelled else { return }
                commands = result
            case .publishing:
                let result = try await model.assistantPublishing()
                guard !Task.isCancelled else { return }
                publishing = result
            case .cleanup:
                let result = try await model.assistantCaptionFixes()
                guard !Task.isCancelled else { return }
                fixes = result
            case .highlights(let seconds):
                let result = try await model.assistantHighlights(target: seconds)
                guard !Task.isCancelled else { return }
                plan = result
            }
            working = nil
            work = nil
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            problem = error.localizedDescription
            working = nil
            work = nil
        }
    }
}

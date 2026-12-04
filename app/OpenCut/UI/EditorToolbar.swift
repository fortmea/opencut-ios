import SwiftUI

/// The bottom tool bar. Its tools follow the selection, as in CapCut.
struct EditorToolbar: View {
    let model: EditorModel
    let pick: (PickPurpose) -> Void
    let importFiles: () -> Void
    let importMusic: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            if model.selection != nil {
                Button {
                    model.selection = nil
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.headline)
                        .frame(width: 44, height: 56)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Desmarcar")
                .accessibilityIdentifier("deselect")
                Divider().frame(height: 36)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    tools
                }
                .padding(.horizontal, 6)
            }
            .accessibilityIdentifier("toolbar")
        }
        .frame(height: 68)
        .background(Theme.background)
        .animation(.easeInOut(duration: 0.15), value: model.selection)
    }

    @ViewBuilder
    private var tools: some View {
        if model.multiSelect {
            multiTools
        } else {
            singleTools
        }
    }

    @ViewBuilder
    private var singleTools: some View {
        switch model.selection {
        case nil:
            projectTools
        case .clip, .overlay:
            if model.selectedText != nil {
                textTools
            } else {
                clipTools
            }
        case .audio:
            audioTools
        case .transition:
            ToolButton(title: "Transição", symbol: "rectangle.split.2x1") { model.panel = .transition }
            ToolButton(title: "Remover", symbol: "trash") { model.deleteSelected() }
        }
    }

    @ViewBuilder
    private var multiTools: some View {
        let none = model.picked.isEmpty
        ToolButton(title: "Concluir", symbol: "checkmark.circle") { model.setMultiSelect(false) }
        Text("\(model.picked.count) selecionado(s)")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .fixedSize()
            .padding(.horizontal, 8)
        Menu {
            ForEach([0.5, 1, 1.5, 2, 3], id: \.self) { speed in
                Button("\(speed.formatted())x") { model.setSpeedPicked(speed) }
            }
        } label: {
            ToolLabel(title: "Velocidade", symbol: "speedometer")
        }
        .disabled(none)
        ToolButton(title: "Silenciar", symbol: "speaker.slash", isEnabled: !none) { model.mutePicked(true) }
        ToolButton(title: "Som", symbol: "speaker.wave.2", isEnabled: !none) { model.mutePicked(false) }
        ToolButton(title: "Copiar visual", symbol: "paintbrush", isEnabled: model.picked.count > 1) { model.shareLookPicked() }
        ToolButton(title: "Duplicar", symbol: "plus.square.on.square", isEnabled: !none) { model.duplicatePicked() }
        ToolButton(title: "Excluir", symbol: "trash", isEnabled: !none) { model.deletePicked() }
    }

    @ViewBuilder
    private var projectTools: some View {
        let hasClips = !model.project.clips.isEmpty
        ToolButton(title: "Selecionar", symbol: "checkmark.circle.badge.plus", isEnabled: !model.project.isEmpty) { model.setMultiSelect(true) }
        ToolButton(title: "Editar", symbol: "scissors", isEnabled: hasClips) { model.selectClipAtPlayhead() }
        ToolButton(title: "Colar", symbol: "doc.on.clipboard", isEnabled: model.canPaste) { model.paste() }
        ToolButton(title: "Ímã", symbol: "magnet", isOn: model.snapEnabled) { model.snapEnabled.toggle() }
        ToolButton(title: "Marcador", symbol: "flag", isOn: model.project.hasMarker(near: model.time), isEnabled: !model.project.isEmpty) { model.toggleMarker() }
        if !model.project.sortedMarkers.isEmpty {
            ToolButton(title: "Marcador anterior", symbol: "chevron.left.to.line") { model.jumpToMarker(forward: false) }
            ToolButton(title: "Próximo marcador", symbol: "chevron.right.to.line") { model.jumpToMarker(forward: true) }
        }
        Menu {
            Button { importMusic() } label: { Label("Música ou som dos Arquivos", systemImage: "music.note") }
            Button { model.panel = .voiceover } label: { Label("Gravar narração", systemImage: "mic") }
            Button { model.panel = .speech } label: { Label("Texto para fala", systemImage: "text.bubble") }
        } label: {
            ToolLabel(title: "Áudio", symbol: "music.note")
        }
        ToolButton(title: "Inserir vazio", symbol: "rectangle.dashed", isEnabled: hasClips) { model.insertGap() }
        ToolButton(title: "Texto", symbol: "textformat") { model.addText() }
        ToolButton(title: "Legendas", symbol: "captions.bubble", isEnabled: !model.project.isEmpty) { model.panel = .captions }
        ToolButton(title: "Stickers", symbol: "face.smiling") { model.panel = .stickers }
        ToolButton(title: "Sobrepor", symbol: "square.on.square") { pick(.overlay) }
        ToolButton(title: "Filtros", symbol: "camera.filters", isEnabled: hasClips) { openForClipAtPlayhead(.filters) }
        ToolButton(title: "Efeitos", symbol: "sparkles", isEnabled: hasClips) { openForClipAtPlayhead(.effects) }
        ToolButton(title: "Ajustar", symbol: "slider.horizontal.3", isEnabled: hasClips) { openForClipAtPlayhead(.adjust) }
        ToolButton(title: "Formato", symbol: "aspectratio") { model.panel = .canvas }
        ToolButton(title: "Fundo", symbol: "square.fill.on.square.fill") { model.panel = .background }
        ToolButton(title: "Arquivos", symbol: "folder") { importFiles() }
    }

    @ViewBuilder
    private var clipTools: some View {
        let clip = model.selectedClip
        let isVideo = clip?.media.kind == .video
        let isMain = model.selectedClipIsMain
        ToolButton(title: "Dividir", symbol: "scissors") { model.splitSelected() }
        ToolButton(title: "Cortar início", symbol: "align.horizontal.left") { model.trimToPlayhead(keep: .after) }
        ToolButton(title: "Cortar fim", symbol: "align.horizontal.right") { model.trimToPlayhead(keep: .before) }
        ToolButton(title: "Velocidade", symbol: "speedometer") { model.panel = .speed }
        ToolButton(title: "Volume", symbol: "speaker.wave.2", isEnabled: clip?.media.hasAudio == true) { model.panel = .volume }
        ToolButton(title: "Animação", symbol: "sparkles.rectangle.stack") { model.panel = .animation }
        ToolButton(title: "Filtros", symbol: "camera.filters", isOn: clip?.filter != nil) { model.panel = .filters }
        ToolButton(title: "Ajustar", symbol: "slider.horizontal.3", isOn: clip?.adjust.isNeutral == false) { model.panel = .adjust }
        ToolButton(title: "Efeitos", symbol: "sparkles", isOn: clip?.effects.isEmpty == false) { model.panel = .effects }
        ToolButton(title: "Transformar", symbol: "arrow.up.and.down.and.arrow.left.and.right") { model.panel = .transform }
        ToolButton(title: "Recortar", symbol: "crop", isOn: clip?.crop.isFull == false) { model.panel = .crop }
        if !isMain {
            ToolButton(title: "Mistura", symbol: "square.stack.3d.down.forward", isOn: clip?.blend != .normal) { model.panel = .blend }
        }
        ToolButton(title: "Máscara", symbol: "circle.dashed.inset.filled", isOn: clip?.mask != nil) { model.panel = .mask }
        ToolButton(title: "Chroma key", symbol: "person.crop.rectangle", isOn: clip?.chromaKey != nil) { model.panel = .chromaKey }
        ToolButton(title: "Remover fundo", symbol: "person.and.background.dotted", isOn: clip?.removeBackground == true) {
            model.updateSelectedClip { $0.removeBackground.toggle() }
        }
        ToolButton(title: "Estabilizar", symbol: "gyroscope", isOn: clip?.stabilization != nil, isEnabled: isVideo) {
            Task { await model.toggleStabilization() }
        }
        ToolButton(title: "Congelar", symbol: "snowflake", isEnabled: isVideo) { Task { await model.freezeFrame() } }
        ToolButton(title: "Inverter", symbol: "backward.end.alt", isEnabled: isVideo) { Task { await model.reverseSelected() } }
        ToolButton(title: "Extrair áudio", symbol: "waveform.badge.minus", isEnabled: clip?.media.hasAudio == true) { model.extractAudio() }
        ToolButton(title: "Substituir", symbol: "arrow.triangle.2.circlepath") { pick(.replace) }
        if !isMain {
            ToolButton(title: "Camada acima", symbol: "square.3.layers.3d.top.filled") { model.moveSelectedLayer(by: 1) }
            ToolButton(title: "Camada abaixo", symbol: "square.3.layers.3d.bottom.filled") { model.moveSelectedLayer(by: -1) }
        }
        if isMain {
            ToolButton(title: "Para trás", symbol: "arrow.left.to.line") { model.moveSelected(by: -1) }
            ToolButton(title: "Para frente", symbol: "arrow.right.to.line") { model.moveSelected(by: 1) }
        }
        if !isMain {
            ToolButton(title: "Ímã", symbol: "magnet", isOn: model.snapEnabled) { model.snapEnabled.toggle() }
        }
        ToolButton(title: "Copiar", symbol: "doc.on.doc") { model.copySelected() }
        ToolButton(title: "Duplicar", symbol: "plus.square.on.square") { model.duplicateSelected() }
        ToolButton(title: "Excluir", symbol: "trash") { model.deleteSelected() }
        if isMain {
            ToolButton(title: "Excluir e fechar espaço", symbol: "arrow.left.and.right.square") { model.rippleDeleteSelected() }
        }
    }

    @ViewBuilder
    private var textTools: some View {
        let isSticker = model.selectedText?.isSticker == true
        if !isSticker {
            ToolButton(title: "Editar", symbol: "character.cursor.ibeam") { model.panel = .text }
        }
        ToolButton(title: "Animação", symbol: "sparkles.rectangle.stack") { model.panel = .animation }
        ToolButton(title: "Transformar", symbol: "arrow.up.and.down.and.arrow.left.and.right") { model.panel = .transform }
        ToolButton(title: "Camada acima", symbol: "square.3.layers.3d.top.filled") { model.moveSelectedLayer(by: 1) }
        ToolButton(title: "Camada abaixo", symbol: "square.3.layers.3d.bottom.filled") { model.moveSelectedLayer(by: -1) }
        ToolButton(title: "Dividir", symbol: "scissors") { model.splitSelected() }
        ToolButton(title: "Cortar início", symbol: "align.horizontal.left") { model.trimToPlayhead(keep: .after) }
        ToolButton(title: "Cortar fim", symbol: "align.horizontal.right") { model.trimToPlayhead(keep: .before) }
        ToolButton(title: "Ímã", symbol: "magnet", isOn: model.snapEnabled) { model.snapEnabled.toggle() }
        ToolButton(title: "Copiar", symbol: "doc.on.doc") { model.copySelected() }
        ToolButton(title: "Duplicar", symbol: "plus.square.on.square") { model.duplicateSelected() }
        ToolButton(title: "Excluir", symbol: "trash") { model.deleteSelected() }
    }

    @ViewBuilder
    private var audioTools: some View {
        ToolButton(title: "Volume", symbol: "speaker.wave.2") { model.panel = .volume }
        ToolButton(title: "Velocidade", symbol: "speedometer") { model.panel = .speed }
        ToolButton(title: "Voz", symbol: "waveform.badge.mic") { model.panel = .voiceEffects }
        ToolButton(title: "Batidas", symbol: "metronome", isOn: model.selectedAudio?.beats != nil) { model.panel = .beats }
        ToolButton(title: "Dividir", symbol: "scissors") { model.splitSelected() }
        ToolButton(title: "Cortar início", symbol: "align.horizontal.left") { model.trimToPlayhead(keep: .after) }
        ToolButton(title: "Cortar fim", symbol: "align.horizontal.right") { model.trimToPlayhead(keep: .before) }
        ToolButton(title: "Ímã", symbol: "magnet", isOn: model.snapEnabled) { model.snapEnabled.toggle() }
        ToolButton(title: "Copiar", symbol: "doc.on.doc") { model.copySelected() }
        ToolButton(title: "Duplicar", symbol: "plus.square.on.square") { model.duplicateSelected() }
        ToolButton(title: "Excluir", symbol: "trash") { model.deleteSelected() }
    }

    private func openForClipAtPlayhead(_ panel: Panel) {
        model.selectClipAtPlayhead()
        if model.selection != nil { model.panel = panel }
    }
}

/// The look of a tool button, for menus.
struct ToolLabel: View {
    let title: String
    let symbol: String

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 19))
                .frame(height: 24)
            Text(LocalizedStringKey(title))
                .font(.system(size: 10.5, weight: .medium))
                .fixedSize()
        }
        .foregroundStyle(.white)
        .frame(minWidth: 54)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tool-\(title)")
    }
}

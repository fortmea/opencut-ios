import SwiftUI

/// Which sides of the tool bar have more tools to scroll to.
struct ScrollEdges: Equatable {
    var leading = false
    var trailing = false
}

/// A thin separator between groups of tools.
struct ToolGroupDivider: View {
    var body: some View {
        Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1, height: 30).padding(.horizontal, 4)
            .accessibilityHidden(true)
    }
}

/// The bottom tool bar. Its tools follow the selection, as in CapCut.
struct EditorToolbar: View {
    let model: EditorModel
    let pick: (PickPurpose) -> Void
    let importFiles: () -> Void
    let importMusic: () -> Void

    @ScaledMetric(relativeTo: .caption2) private var barHeight = 68
    @State private var edges = ScrollEdges()

    var body: some View {
        HStack(spacing: 0) {
            if model.isEditingCompound {
                ToolButton(title: "Sair do grupo", symbol: "arrow.uturn.backward.circle") { model.exitCompound() }
                    .padding(.horizontal, 4)
                Divider().frame(height: 36)
            }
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
            .onScrollGeometryChange(for: ScrollEdges.self) { geometry in
                ScrollEdges(leading: geometry.contentOffset.x > 1,
                            trailing: geometry.contentOffset.x + geometry.containerSize.width < geometry.contentSize.width - 1)
            } action: { _, new in
                edges = new
            }
            .mask { fade }
            .accessibilityIdentifier("toolbar")
            pinned
        }
        .frame(height: barHeight)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .background(Theme.background)
        .animation(.easeInOut(duration: 0.15), value: model.selection)
    }

    /// Fades the tools out at an edge that has more to scroll to.
    private var fade: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [edges.leading ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: 18)
            Rectangle().fill(.black)
            LinearGradient(colors: [.black, edges.trailing ? .clear : .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: 18)
        }
    }

    /// Tools that never scroll away: layer order (overlays and texts) and delete.
    @ViewBuilder
    private var pinned: some View {
        if model.multiSelect {
            let none = model.picked.isEmpty
            HStack(spacing: 0) {
                Divider().frame(height: 36)
                ToolButton(title: "Excluir", symbol: "trash", isEnabled: !none, reason: String(localized: "Selecione itens primeiro.")) { model.deletePicked() }
                    .padding(.horizontal, 4)
            }
            .fixedSize()
            .layoutPriority(1)
        } else if let selection = model.selection {
            HStack(spacing: 0) {
                Divider().frame(height: 36)
                HStack(spacing: 2) {
                    if case .overlay = selection {
                        Menu {
                            Button { model.moveSelectedLayer(by: 1) } label: { Label("Camada acima", systemImage: "square.3.layers.3d.top.filled") }
                                .accessibilityIdentifier("tool-Camada acima")
                            Button { model.moveSelectedLayer(by: -1) } label: { Label("Camada abaixo", systemImage: "square.3.layers.3d.bottom.filled") }
                                .accessibilityIdentifier("tool-Camada abaixo")
                        } label: {
                            ToolLabel(title: "Camada", symbol: "square.3.layers.3d")
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("tool-Camada")
                        }
                    }
                    ToolButton(title: "Excluir", symbol: "trash") { model.deleteSelected() }
                }
                .padding(.horizontal, 4)
            }
            .fixedSize()
            .layoutPriority(1)
        }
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
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("tool-Velocidade")
        }
        .disabled(none)
        ToolButton(title: "Silenciar", symbol: "speaker.slash", isEnabled: !none, reason: pickFirst) { model.mutePicked(true) }
        ToolButton(title: "Som", symbol: "speaker.wave.2", isEnabled: !none, reason: pickFirst) { model.mutePicked(false) }
        ToolButton(title: "Copiar visual", symbol: "paintbrush", isEnabled: model.picked.count > 1, reason: String(localized: "Selecione dois ou mais itens.")) { model.shareLookPicked() }
        ToolButton(title: "Duplicar", symbol: "plus.square.on.square", isEnabled: !none, reason: pickFirst) { model.duplicatePicked() }
        ToolButton(title: "Agrupar", symbol: "rectangle.3.group", isEnabled: model.canGroupPicked,
                   reason: String(localized: "Selecione dois ou mais clipes seguidos da faixa principal.")) { model.groupPicked() }
    }

    @ViewBuilder
    private var projectTools: some View {
        let hasClips = !model.project.clips.isEmpty
        ToolButton(title: "Selecionar", symbol: "checkmark.circle.badge.plus", isEnabled: !model.project.isEmpty, reason: addFirst) { model.setMultiSelect(true) }
        ToolButton(title: "Editar", symbol: "scissors", isEnabled: hasClips, reason: addFirst) { model.selectClipAtPlayhead() }
        ToolButton(title: "Colar", symbol: "doc.on.clipboard", isEnabled: model.canPaste, reason: String(localized: "Nada copiado.")) { model.paste() }
        ToolButton(title: "Ímã", symbol: "magnet", isOn: model.snapEnabled) { model.snapEnabled.toggle() }
        ToolButton(title: "Marcador", symbol: "flag", isOn: model.project.hasMarker(near: model.time), isEnabled: !model.project.isEmpty, reason: addFirst) { model.toggleMarker() }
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
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("tool-Áudio")
        }
        ToolButton(title: "Inserir vazio", symbol: "rectangle.dashed", isEnabled: hasClips) { model.insertGap() }
        ToolButton(title: "Silêncios", symbol: "waveform.slash", isEnabled: hasClips, reason: addFirst) { model.panel = .silenceCut }
        ToolGroupDivider()
        ToolButton(title: "Texto", symbol: "textformat") { model.addText() }
        ToolButton(title: "Legendas", symbol: "captions.bubble", isEnabled: !model.project.isEmpty, reason: addFirst) { model.panel = .captions }
        ToolButton(title: "Destaques", symbol: "star.circle", isEnabled: hasClips, reason: addFirst) { model.panel = .highlights }
        ToolButton(title: "Sons", symbol: "ear", isEnabled: !model.project.isEmpty, reason: addFirst) { model.panel = .sounds }
        ToolButton(title: "Stickers", symbol: "face.smiling") { model.panel = .stickers }
        ToolButton(title: "Assistente", symbol: "wand.and.sparkles") { model.panel = .assistant }
        ToolButton(title: "Sobrepor", symbol: "square.on.square") { pick(.overlay) }
        ToolGroupDivider()
        ToolButton(title: "Filtros", symbol: "camera.filters", isEnabled: hasClips, reason: addFirst) { openForClipAtPlayhead(.filters) }
        ToolButton(title: "Efeitos", symbol: "sparkles", isEnabled: hasClips, reason: addFirst) { openForClipAtPlayhead(.effects) }
        ToolButton(title: "Ajustar", symbol: "slider.horizontal.3", isEnabled: hasClips, reason: addFirst) { openForClipAtPlayhead(.adjust) }
        ToolGroupDivider()
        ToolButton(title: "Formato", symbol: "aspectratio") { model.panel = .canvas }
        ToolButton(title: "Fundo", symbol: "square.fill.on.square.fill") { model.panel = .background }
        ToolButton(title: "Arquivos", symbol: "folder") { importFiles() }
    }

    @ViewBuilder
    private var clipTools: some View {
        let clip = model.selectedClip
        let isVideo = clip?.media.kind == .video
        let isMain = model.selectedClipIsMain
        let isGroup = clip?.isCompound == true
        let openGroup = String(localized: "Abra o grupo para editar os clipes dentro dele.")
        if isGroup {
            ToolButton(title: "Abrir grupo", symbol: "rectangle.3.group.fill") { model.enterCompound() }
            ToolButton(title: "Desagrupar", symbol: "rectangle.3.group.bubble") { model.ungroupSelected() }
            ToolGroupDivider()
        }
        ToolButton(title: "Dividir", symbol: "scissors", isEnabled: !isGroup, reason: openGroup) { model.splitSelected() }
        ToolButton(title: "Cortar início", symbol: "align.horizontal.left", isEnabled: !isGroup, reason: openGroup) { model.trimToPlayhead(keep: .after) }
        ToolButton(title: "Cortar fim", symbol: "align.horizontal.right", isEnabled: !isGroup, reason: openGroup) { model.trimToPlayhead(keep: .before) }
        ToolGroupDivider()
        ToolButton(title: "Velocidade", symbol: "speedometer", isEnabled: !isGroup, reason: openGroup) { model.panel = .speed }
        ToolButton(title: "Volume", symbol: "speaker.wave.2", isEnabled: clip?.media.hasAudio == true, reason: noAudio) { model.panel = .volume }
        ToolButton(title: "Animação", symbol: "sparkles.rectangle.stack") { model.panel = .animation }
        ToolButton(title: "Filtros", symbol: "camera.filters", isOn: clip?.filter != nil) { model.panel = .filters }
        ToolButton(title: "Ajustar", symbol: "slider.horizontal.3", isOn: clip?.adjust.isNeutral == false) { model.panel = .adjust }
        ToolButton(title: "Efeitos", symbol: "sparkles", isOn: clip?.effects.isEmpty == false) { model.panel = .effects }
        ToolGroupDivider()
        ToolButton(title: "Transformar", symbol: "arrow.up.and.down.and.arrow.left.and.right") { model.panel = .transform }
        ToolButton(title: "Recortar", symbol: "crop", isOn: clip?.crop.isFull == false) { model.panel = .crop }
        if !isMain {
            ToolButton(title: "Mistura", symbol: "square.stack.3d.down.forward", isOn: clip?.blend != .normal) { model.panel = .blend }
        }
        ToolButton(title: "Máscara", symbol: "circle.dashed.inset.filled", isOn: clip?.mask != nil) { model.panel = .mask }
        ToolButton(title: "Chroma key", symbol: "person.crop.rectangle", isOn: clip?.chromaKey != nil) { model.panel = .chromaKey }
        ToolGroupDivider()
        ToolButton(title: "Remover fundo", symbol: "person.and.background.dotted", isOn: clip?.removeBackground == true) {
            model.updateSelectedClip { $0.removeBackground.toggle() }
        }
        ToolButton(title: "Isolar", symbol: "lasso", isOn: clip?.cutsOutObjects == true, isEnabled: !isGroup, reason: openGroup) {
            model.panel = .cutout
        }
        ToolButton(title: "Rostos", symbol: "face.dashed", isOn: clip?.faceBlur != nil, isEnabled: isVideo, reason: videoOnly) {
            model.panel = .faceBlur
        }
        if isMain {
            ToolButton(title: "Reenquadrar", symbol: "viewfinder", isEnabled: isVideo, reason: videoOnly) { model.autoReframeSelected() }
        }
        ToolButton(title: "Estabilizar", symbol: "gyroscope", isOn: clip?.stabilization != nil, isEnabled: isVideo, reason: videoOnly) {
            Task { await model.toggleStabilization() }
        }
        ToolButton(title: "Congelar", symbol: "snowflake", isEnabled: isVideo, reason: videoOnly) { Task { await model.freezeFrame() } }
        ToolButton(title: "Inverter", symbol: "backward.end.alt", isEnabled: isVideo, reason: videoOnly) { Task { await model.reverseSelected() } }
        ToolButton(title: "Extrair áudio", symbol: "waveform.badge.minus", isEnabled: clip?.media.hasAudio == true && !isGroup, reason: isGroup ? openGroup : noAudio) { model.extractAudio() }
        ToolButton(title: "Separar voz", symbol: "person.wave.2", isEnabled: isVideo && clip?.media.hasAudio == true && !isGroup,
                   reason: isGroup ? openGroup : noAudio) { model.panel = .voiceSeparation }
        ToolButton(title: "Substituir", symbol: "arrow.triangle.2.circlepath", isEnabled: !isGroup, reason: openGroup) { pick(.replace) }
        ToolGroupDivider()
        if isMain {
            ToolButton(title: "Para trás", symbol: "arrow.left.to.line") { model.moveSelected(by: -1) }
            ToolButton(title: "Para frente", symbol: "arrow.right.to.line") { model.moveSelected(by: 1) }
        }
        if !isMain {
            ToolButton(title: "Ímã", symbol: "magnet", isOn: model.snapEnabled) { model.snapEnabled.toggle() }
        }
        ToolGroupDivider()
        ToolButton(title: "Copiar", symbol: "doc.on.doc") { model.copySelected() }
        ToolButton(title: "Duplicar", symbol: "plus.square.on.square") { model.duplicateSelected() }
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
        ToolButton(title: "Dividir", symbol: "scissors") { model.splitSelected() }
        ToolButton(title: "Cortar início", symbol: "align.horizontal.left") { model.trimToPlayhead(keep: .after) }
        ToolButton(title: "Cortar fim", symbol: "align.horizontal.right") { model.trimToPlayhead(keep: .before) }
        ToolButton(title: "Ímã", symbol: "magnet", isOn: model.snapEnabled) { model.snapEnabled.toggle() }
        ToolGroupDivider()
        ToolButton(title: "Copiar", symbol: "doc.on.doc") { model.copySelected() }
        ToolButton(title: "Duplicar", symbol: "plus.square.on.square") { model.duplicateSelected() }
    }

    @ViewBuilder
    private var audioTools: some View {
        ToolButton(title: "Volume", symbol: "speaker.wave.2") { model.panel = .volume }
        ToolButton(title: "Velocidade", symbol: "speedometer") { model.panel = .speed }
        ToolButton(title: "Voz", symbol: "waveform.badge.mic") { model.panel = .voiceEffects }
        ToolButton(title: "Separar voz", symbol: "person.wave.2") { model.panel = .voiceSeparation }
        ToolButton(title: "Batidas", symbol: "metronome", isOn: model.selectedAudio?.beats != nil) { model.panel = .beats }
        ToolButton(title: "Dividir", symbol: "scissors") { model.splitSelected() }
        ToolButton(title: "Cortar início", symbol: "align.horizontal.left") { model.trimToPlayhead(keep: .after) }
        ToolButton(title: "Cortar fim", symbol: "align.horizontal.right") { model.trimToPlayhead(keep: .before) }
        ToolButton(title: "Ímã", symbol: "magnet", isOn: model.snapEnabled) { model.snapEnabled.toggle() }
        ToolGroupDivider()
        ToolButton(title: "Copiar", symbol: "doc.on.doc") { model.copySelected() }
        ToolButton(title: "Duplicar", symbol: "plus.square.on.square") { model.duplicateSelected() }
    }

    private var addFirst: String { String(localized: "Adicione mídia primeiro.") }
    private var pickFirst: String { String(localized: "Selecione itens primeiro.") }
    private var noAudio: String { String(localized: "Este clipe não tem áudio.") }
    private var videoOnly: String { String(localized: "Selecione um clipe de vídeo.") }

    private func openForClipAtPlayhead(_ panel: Panel) {
        model.selectClipAtPlayhead()
        if model.selection != nil { model.panel = panel }
    }
}

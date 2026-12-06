import SwiftUI
import UniformTypeIdentifiers

// MARK: - Bindings to the selection

extension EditorModel {
    func clipBinding<Value>(_ keyPath: WritableKeyPath<Clip, Value>, fallback: Value) -> Binding<Value> {
        Binding(get: { self.selectedClip?[keyPath: keyPath] ?? fallback },
                set: { value in self.updateSelectedClip { $0[keyPath: keyPath] = value } })
    }

    func textBinding<Value>(_ keyPath: WritableKeyPath<TextItem, Value>, fallback: Value) -> Binding<Value> {
        Binding(get: { self.selectedText?[keyPath: keyPath] ?? fallback },
                set: { value in self.updateSelectedText { $0[keyPath: keyPath] = value } })
    }

    func audioBinding<Value>(_ keyPath: WritableKeyPath<AudioItem, Value>, fallback: Value) -> Binding<Value> {
        Binding(get: { self.selectedAudio?[keyPath: keyPath] ?? fallback },
                set: { value in self.updateSelectedAudio { $0[keyPath: keyPath] = value } })
    }

    /// A binding to a property shared by clips and texts.
    func visualBinding<Value>(clip: WritableKeyPath<Clip, Value>, text: WritableKeyPath<TextItem, Value>, fallback: Value) -> Binding<Value> {
        Binding(get: { self.selectedClip?[keyPath: clip] ?? self.selectedText?[keyPath: text] ?? fallback },
                set: { value in
                    if self.selectedClip != nil {
                        self.updateSelectedClip { $0[keyPath: clip] = value }
                    } else {
                        self.updateSelectedText { $0[keyPath: text] = value }
                    }
                })
    }
}

/// Shows the panel for a tool.
struct PanelView: View {
    let panel: Panel
    let model: EditorModel

    var body: some View {
        switch panel {
        case .speed: SpeedPanel(model: model)
        case .volume: VolumePanel(model: model)
        case .animation: AnimationPanel(model: model)
        case .filters: FiltersPanel(model: model)
        case .adjust: AdjustPanel(model: model)
        case .effects: EffectsPanel(model: model)
        case .text: TextPanel(model: model)
        case .transition: TransitionPanel(model: model)
        case .canvas: CanvasPanel(model: model)
        case .background: BackgroundPanel(model: model)
        case .export: ExportPanel(model: model)
        case .captions: CaptionsPanel(model: model)
        case .stickers: StickersPanel(model: model)
        case .transform: TransformPanel(model: model)
        case .crop: CropPanel(model: model)
        case .chromaKey: ChromaKeyPanel(model: model)
        case .blend: BlendPanel(model: model)
        case .voiceover: VoiceoverPanel(model: model)
        case .mask: MaskPanel(model: model)
        case .speech: SpeechPanel(model: model)
        case .voiceEffects: VoiceEffectsPanel(model: model)
        case .beats: BeatsPanel(model: model)
        case .assistant: AssistantPanel(model: model)
        case .cutout: CutoutPanel(model: model)
        case .faceBlur: FaceBlurPanel(model: model)
        case .highlights: HighlightsPanel(model: model)
        case .sounds: SoundsPanel(model: model)
        case .silenceCut: SilenceCutPanel(model: model)
        case .voiceSeparation: VoiceSeparationPanel(model: model)
        }
    }
}

private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
private func seconds(_ value: Double) -> String { String(format: "%.1fs", value) }

// MARK: - Speed

private extension SpeedCurve {
    var label: String {
        switch self {
        case .montage: "Montagem"
        case .hero: "Herói"
        case .bullet: "Bala"
        case .flashIn: "Acelera"
        case .flashOut: "Desacelera"
        }
    }

    var symbol: String {
        switch self {
        case .montage: "waveform.path"
        case .hero: "figure.run"
        case .bullet: "scope"
        case .flashIn: "chevron.forward.2"
        case .flashOut: "chevron.backward.2"
        }
    }
}

private struct SpeedPanel: View {
    let model: EditorModel
    private let presets: [Double] = [0.25, 0.5, 0.75, 1, 1.5, 2, 3, 5, 10]

    private var speed: Double {
        model.selectedClip?.speed ?? model.selectedAudio?.speed ?? 1
    }

    var body: some View {
        PanelContainer(title: "Velocidade", model: model) {
            VStack(alignment: .leading, spacing: 18) {
                Text(String(format: "%.2gx", speed))
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .frame(maxWidth: .infinity)
                // Logarithmic slider: 0.1x ... 10x.
                Slider(value: Binding(get: { log10(speed) }, set: { model.setSpeed(pow(10, $0)) }), in: -1 ... 1,
                       onEditingChanged: { editing in editing ? model.beginInteraction() : model.endInteraction() })
                    .accessibilityIdentifier("slider-speed")
                    .accessibilityLabel("Velocidade")
                    .accessibilityValue(String(format: "%.2gx", speed))
                // A grid, not a row: nine buttons do not fit side by side on a 375 pt screen.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 62), spacing: 8)], spacing: 8) {
                    ForEach(presets, id: \.self) { value in
                        Button(String(format: "%.2gx", value)) { model.setSpeed(value) }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.bordered)
                            .tint(abs(value - speed) < 0.001 ? Theme.accent : .gray)
                            .frame(minHeight: 44)
                    }
                }
                if model.selectedClip?.media.kind == .video {
                    Text("Curvas").font(.footnote).foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ChoiceTile(title: "Nenhuma", symbol: "nosign", isSelected: model.selectedClip?.speedCurve == nil) {
                                model.updateSelectedClip { $0.speedCurve = nil }
                            }
                            ForEach(SpeedCurve.allCases, id: \.self) { curve in
                                ChoiceTile(title: curve.label, symbol: curve.symbol, isSelected: model.selectedClip?.speedCurve == curve) {
                                    model.updateSelectedClip { $0.speedCurve = curve }
                                }
                            }
                        }
                    }
                    Text("A curva muda a velocidade ao longo do clipe; a velocidade acima é a média e a duração não muda.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if model.selectedClip?.media.kind == .video, model.selectedClip?.isCompound == false {
                    SlowMotionSection(model: model)
                }
                Text("O som acompanha a velocidade sem mudar o tom.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Volume and fades

private struct VolumePanel: View {
    let model: EditorModel

    var body: some View {
        PanelContainer(title: "Volume", model: model) {
            VStack(alignment: .leading, spacing: 16) {
                if model.selectedAudio != nil {
                    ValueSlider(title: "Volume", value: model.audioBinding(\.volume, fallback: 1), range: 0 ... 2, format: percent, neutral: 1, model: model)
                    ValueSlider(title: "Aparecer gradualmente", value: model.audioBinding(\.fadeIn, fallback: 0), range: 0 ... 5, format: seconds, neutral: 0, model: model)
                    ValueSlider(title: "Sumir gradualmente", value: model.audioBinding(\.fadeOut, fallback: 0), range: 0 ... 5, format: seconds, neutral: 0, model: model)
                    if model.selectedAudio?.role == .music {
                        Toggle("Abaixar sob a voz", isOn: Binding(
                            get: { model.selectedAudio?.ducking != nil },
                            set: { on in model.updateSelectedAudio { $0.ducking = on ? AudioDucking() : nil } }))
                            .accessibilityIdentifier("ducking-toggle")
                        if let ducking = model.selectedAudio?.ducking {
                            DuckChoicePicker(model: model, ducking: ducking)
                            ValueSlider(title: "Quanto abaixar",
                                        value: Binding(get: { ducking.amount },
                                                       set: { value in model.updateSelectedAudio { $0.ducking?.amount = value } }),
                                        range: AudioDucking.range, format: percent, model: model)
                        }
                    }
                } else {
                    Toggle("Sem som", isOn: model.clipBinding(\.muted, fallback: false))
                    ValueSlider(title: "Volume", value: model.clipBinding(\.volume, fallback: 1), range: 0 ... 2, format: percent, neutral: 1, model: model)
                    ValueSlider(title: "Aparecer gradualmente", value: model.clipBinding(\.fadeIn, fallback: 0), range: 0 ... 5, format: seconds, neutral: 0, model: model)
                    ValueSlider(title: "Sumir gradualmente", value: model.clipBinding(\.fadeOut, fallback: 0), range: 0 ... 5, format: seconds, neutral: 0, model: model)
                }
            }
        }
    }
}

// MARK: - Animations

private struct AnimationPanel: View {
    let model: EditorModel
    @State private var isOut = false

    private var isText: Bool { model.selectedText != nil }

    private var kinds: [AnimationKind] {
        AnimationKind.allCases.filter { $0 != .typewriter || isText }
    }

    private var animation: Binding<ItemAnimation> {
        isOut
            ? model.visualBinding(clip: \.animationOut, text: \.animationOut, fallback: ItemAnimation())
            : model.visualBinding(clip: \.animationIn, text: \.animationIn, fallback: ItemAnimation())
    }

    var body: some View {
        PanelContainer(title: "Animação", model: model) {
            VStack(alignment: .leading, spacing: 16) {
                Picker("", selection: $isOut) {
                    Text("Entrada").tag(false)
                    Text("Saída").tag(true)
                }
                .pickerStyle(.segmented)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 70))], spacing: 12) {
                    ForEach(kinds, id: \.self) { kind in
                        ChoiceTile(title: kind.name, symbol: kind.symbol, isSelected: animation.wrappedValue.kind == kind) {
                            animation.wrappedValue.kind = kind
                        }
                    }
                }
                if animation.wrappedValue.kind != .none {
                    ValueSlider(title: "Duração", value: Binding(get: { animation.wrappedValue.duration }, set: { animation.wrappedValue.duration = $0 }),
                                range: 0.1 ... 3, format: seconds, model: model)
                }
            }
        }
    }
}

extension AnimationKind {
    var name: String {
        switch self {
        case .none: "Nenhuma"
        case .fade: "Esmaecer"
        case .zoomIn: "Aproximar"
        case .zoomOut: "Afastar"
        case .slideLeft: "Da direita"
        case .slideRight: "Da esquerda"
        case .slideUp: "De baixo"
        case .slideDown: "De cima"
        case .spin: "Girar"
        case .pop: "Pop"
        case .bounce: "Quicar"
        case .typewriter: "Digitar"
        }
    }

    var symbol: String {
        switch self {
        case .none: "nosign"
        case .fade: "circle.lefthalf.filled"
        case .zoomIn: "plus.magnifyingglass"
        case .zoomOut: "minus.magnifyingglass"
        case .slideLeft: "arrow.left"
        case .slideRight: "arrow.right"
        case .slideUp: "arrow.up"
        case .slideDown: "arrow.down"
        case .spin: "arrow.clockwise"
        case .pop: "burst"
        case .bounce: "figure.jumprope"
        case .typewriter: "keyboard"
        }
    }
}

// MARK: - Filters, adjustments, effects

private struct FiltersPanel: View {
    let model: EditorModel

    private var filter: FilterSetting? { model.selectedClip?.filter }
    @State private var showLUTImporter = false

    var body: some View {
        PanelContainer(title: "Filtros", model: model) {
            VStack(alignment: .leading, spacing: 16) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ChoiceTile(title: "Nenhum", symbol: "nosign", isSelected: filter == nil) {
                            model.updateSelectedClip { $0.filter = nil }
                        }
                        ForEach(FilterLibrary.filters) { preset in
                            ChoiceTile(title: preset.name, symbol: preset.symbol, isSelected: filter?.id == preset.id, preview: .filter(preset.id)) {
                                model.updateSelectedClip { $0.filter = FilterSetting(id: preset.id, intensity: $0.filter?.intensity ?? 1) }
                            }
                        }
                        ForEach(model.project.luts ?? []) { lut in
                            ChoiceTile(title: lut.name, symbol: "cube", isSelected: filter?.id == lut.filterID,
                                       preview: .lut(model.lutURL(lut.id))) {
                                model.updateSelectedClip { $0.filter = FilterSetting(id: lut.filterID, intensity: $0.filter?.intensity ?? 1) }
                            }
                            .contextMenu {
                                Button("Excluir look", role: .destructive) { model.deleteLUT(lut.id) }
                            }
                        }
                        ChoiceTile(title: "Importar .cube", symbol: "square.and.arrow.down", isSelected: false) {
                            showLUTImporter = true
                        }
                        .accessibilityIdentifier("import-lut")
                    }
                }
                if filter != nil {
                    ValueSlider(title: "Intensidade",
                                value: Binding(get: { filter?.intensity ?? 1 },
                                               set: { value in model.updateSelectedClip { $0.filter?.intensity = value } }),
                                range: 0 ... 1, format: percent, model: model)
                }
                Button("Aplicar a todos os clipes") {
                    let setting = filter
                    model.edit { project in
                        for index in project.clips.indices { project.clips[index].filter = setting }
                    }
                }
                .font(.footnote)
            }
        }
        .fileImporter(isPresented: $showLUTImporter,
                      allowedContentTypes: [UTType(filenameExtension: "cube"), .plainText, .data].compactMap { $0 }) { result in
            if case .success(let url) = result { model.importLUT(url) }
        }
    }
}

private struct AdjustPanel: View {
    let model: EditorModel

    private let items: [(String, WritableKeyPath<Adjustments, Double>)] = [
        ("Brilho", \.brightness), ("Contraste", \.contrast), ("Saturação", \.saturation), ("Exposição", \.exposure),
        ("Temperatura", \.warmth), ("Matiz", \.tint), ("Vibração", \.vibrance), ("Realces", \.highlights),
        ("Sombras", \.shadows), ("Nitidez", \.sharpen), ("Vinheta", \.vignette), ("Esmaecer", \.fade),
    ]

    var body: some View {
        PanelContainer(title: "Ajustar", model: model) {
            VStack(alignment: .leading, spacing: 12) {
                AutoColorButton(model: model)
                ForEach(items.indices, id: \.self) { index in
                    let (title, keyPath) = items[index]
                    let lower: Double = keyPath == \Adjustments.sharpen || keyPath == \Adjustments.fade ? 0 : -1
                    ValueSlider(title: title,
                                value: Binding(get: { model.selectedClip?.adjust[keyPath: keyPath] ?? 0 },
                                               set: { value in model.updateSelectedClip { $0.adjust[keyPath: keyPath] = value } }),
                                range: lower ... 1, neutral: 0, model: model)
                }
                HStack {
                    Button("Redefinir") { model.updateSelectedClip { $0.adjust = Adjustments() } }
                    Spacer()
                    Button("Aplicar a todos") {
                        let adjust = model.selectedClip?.adjust ?? Adjustments()
                        model.edit { project in
                            for index in project.clips.indices { project.clips[index].adjust = adjust }
                        }
                    }
                }
                .font(.footnote)
            }
        }
    }
}

private struct EffectsPanel: View {
    let model: EditorModel

    private var effects: [EffectSetting] { model.selectedClip?.effects ?? [] }

    var body: some View {
        PanelContainer(title: "Efeitos", model: model) {
            VStack(alignment: .leading, spacing: 16) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 70))], spacing: 12) {
                    ForEach(FilterLibrary.effects) { preset in
                        ChoiceTile(title: preset.name, symbol: preset.symbol, isSelected: effects.contains { $0.id == preset.id }, preview: .effect(preset.id)) {
                            model.updateSelectedClip { clip in
                                if let index = clip.effects.firstIndex(where: { $0.id == preset.id }) {
                                    clip.effects.remove(at: index)
                                } else {
                                    clip.effects.append(EffectSetting(id: preset.id))
                                }
                            }
                        }
                    }
                }
                ForEach(effects) { effect in
                    ValueSlider(title: FilterLibrary.name(ofEffect: effect.id),
                                value: Binding(get: { model.selectedClip?.effects.first { $0.id == effect.id }?.amount ?? 0.5 },
                                               set: { value in
                                                   model.updateSelectedClip { clip in
                                                       if let index = clip.effects.firstIndex(where: { $0.id == effect.id }) {
                                                           clip.effects[index].amount = value
                                                       }
                                                   }
                                               }),
                                range: 0 ... 1, format: percent, model: model)
                }
            }
        }
    }
}

// MARK: - Text

private struct TextPanel: View {
    let model: EditorModel
    @FocusState private var editing: Bool
    @State private var savingTemplate = false
    @State private var templateName = ""

    private struct Preset: Identifiable {
        let id: Int
        let name: String
        let apply: (inout TextStyle) -> Void
    }

    private let presets: [Preset] = [
        Preset(id: 0, name: "Contorno") { $0.color = .white; $0.strokeColor = .black; $0.backgroundColor = nil; $0.glowColor = nil; $0.shadow = false },
        Preset(id: 1, name: "Amarelo") { $0.color = .yellow; $0.strokeColor = .black; $0.backgroundColor = nil; $0.glowColor = nil },
        Preset(id: 2, name: "Caixa") { $0.color = .black; $0.strokeColor = nil; $0.backgroundColor = .white; $0.glowColor = nil; $0.shadow = false },
        Preset(id: 3, name: "Escuro") { $0.color = .white; $0.strokeColor = nil; $0.backgroundColor = RGBA(r: 0, g: 0, b: 0, a: 0.7); $0.glowColor = nil },
        Preset(id: 4, name: "Neon") { $0.color = .white; $0.strokeColor = nil; $0.backgroundColor = nil; $0.glowColor = .pink },
        Preset(id: 5, name: "Sombra") { $0.color = .white; $0.strokeColor = nil; $0.backgroundColor = nil; $0.glowColor = nil; $0.shadow = true },
        Preset(id: 6, name: "Simples") { $0.color = .white; $0.strokeColor = nil; $0.backgroundColor = nil; $0.glowColor = nil; $0.shadow = false },
    ]

    var body: some View {
        PanelContainer(title: "Texto", model: model) {
            VStack(alignment: .leading, spacing: 16) {
                TextField("Digite o texto", text: model.textBinding(\.text, fallback: ""), axis: .vertical)
                    .lineLimit(1 ... 4)
                    .focused($editing)
                    .accessibilityIdentifier("text-field")
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.raised))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(presets) { preset in
                            Button(LocalizedStringKey(preset.name)) { model.updateSelectedText { preset.apply(&$0.style) } }
                                .buttonStyle(.bordered)
                                .font(.caption.weight(.semibold))
                        }
                    }
                }
                Text("Modelos").font(.footnote).foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(TextTemplate.builtIn + model.store.textTemplates) { template in
                            Button {
                                model.applyTextTemplate(template)
                            } label: {
                                if template.isBuiltIn { Text(LocalizedStringKey(template.name)) } else { Text(verbatim: template.name) }
                            }
                            .buttonStyle(.bordered)
                            .font(.caption.weight(.semibold))
                            .contextMenu {
                                if !template.isBuiltIn {
                                    Button("Excluir modelo", role: .destructive) { model.store.deleteTextTemplate(template.id) }
                                }
                            }
                        }
                        Button { savingTemplate = true } label: { Label("Salvar estilo", systemImage: "plus") }
                            .buttonStyle(.bordered)
                            .font(.caption.weight(.semibold))
                            .accessibilityIdentifier("save-text-template")
                    }
                }
                if model.selectedText?.words != nil {
                    Toggle("Destaque palavra por palavra", isOn: Binding(
                        get: { model.selectedText?.karaoke != nil },
                        set: { on in model.updateSelectedText { $0.karaoke = on ? ($0.karaoke ?? .yellow) : nil } }))
                    if model.selectedText?.karaoke != nil {
                        ColorRow(color: Binding(get: { model.selectedText?.karaoke }, set: { value in
                            model.updateSelectedText { $0.karaoke = value ?? .yellow }
                        }), allowsNone: false)
                    }
                }
                Text("Fonte").font(.footnote).foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(TextRasterizer.fonts, id: \.postScript) { font in
                            let selected = model.selectedText?.style.fontName == font.postScript
                            Button {
                                model.updateSelectedText { $0.style.fontName = font.postScript }
                            } label: {
                                Text(font.name)
                                    .font(.custom(font.postScript, size: 16))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Theme.accent : Theme.raised))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Text("Cor").font(.footnote).foregroundStyle(.secondary)
                ColorRow(color: Binding(get: { model.selectedText?.style.color }, set: { value in
                    model.updateSelectedText { $0.style.color = value ?? .white }
                }), allowsNone: false)
                Text("Contorno").font(.footnote).foregroundStyle(.secondary)
                ColorRow(color: model.textBinding(\.style.strokeColor, fallback: nil))
                Text("Fundo").font(.footnote).foregroundStyle(.secondary)
                ColorRow(color: model.textBinding(\.style.backgroundColor, fallback: nil))
                Text("Brilho (neon)").font(.footnote).foregroundStyle(.secondary)
                ColorRow(color: model.textBinding(\.style.glowColor, fallback: nil))
                Toggle("Sombra", isOn: model.textBinding(\.style.shadow, fallback: false))
                Picker("Alinhamento", selection: model.textBinding(\.style.alignment, fallback: .center)) {
                    Image(systemName: "text.alignleft").tag(TextAlign.left)
                    Image(systemName: "text.aligncenter").tag(TextAlign.center)
                    Image(systemName: "text.alignright").tag(TextAlign.right)
                }
                .pickerStyle(.segmented)
                ValueSlider(title: "Tamanho", value: model.textBinding(\.style.size, fallback: 0.055), range: 0.02 ... 0.2,
                            format: { String(format: "%.0f", $0 * 1000) }, model: model)
                ValueSlider(title: "Espaçamento", value: model.textBinding(\.style.letterSpacing, fallback: 0), range: -0.1 ... 0.5,
                            neutral: 0, model: model)
                ValueSlider(title: "Espessura do contorno", value: model.textBinding(\.style.strokeWidth, fallback: 0.12), range: 0.02 ... 0.4,
                            model: model)
            }
        }
        .onAppear { if model.selectedText?.text == "Texto" { editing = true } }
        .alert("Salvar estilo", isPresented: $savingTemplate) {
            TextField("Nome", text: $templateName)
            Button("Cancelar", role: .cancel) {}
            Button("Salvar") {
                model.saveSelectedTextAsTemplate(named: templateName)
                templateName = ""
            }
        }
    }
}

// MARK: - Transitions

private struct TransitionPanel: View {
    let model: EditorModel

    private var index: Int? { model.selectedTransitionIndex }
    private var current: ClipTransition? { index.map { model.project.clips[$0].transitionOut } ?? nil }

    var body: some View {
        PanelContainer(title: "Transição", model: model) {
            VStack(alignment: .leading, spacing: 16) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 70))], spacing: 12) {
                    ChoiceTile(title: "Nenhuma", symbol: "nosign", isSelected: current == nil) { set(nil) }
                    ForEach(TransitionKind.allCases, id: \.self) { kind in
                        ChoiceTile(title: kind.name, symbol: kind.symbol, isSelected: current?.kind == kind, preview: .transition(kind)) {
                            set(ClipTransition(kind: kind, duration: current?.duration ?? 0.5))
                        }
                    }
                }
                if current != nil {
                    ValueSlider(title: "Duração",
                                value: Binding(get: { current?.duration ?? 0.5 },
                                               set: { value in set(current.map { ClipTransition(kind: $0.kind, duration: value) }) }),
                                range: 0.1 ... 2, format: seconds, model: model)
                    Button("Aplicar a todas as junções") {
                        let transition = current
                        model.edit { project in
                            for clip in project.clips.indices.dropLast() { project.clips[clip].transitionOut = transition }
                        }
                    }
                    .font(.footnote)
                }
            }
        }
    }

    private func set(_ transition: ClipTransition?) {
        guard let index else { return }
        model.edit { $0.clips[index].transitionOut = transition }
    }
}

// MARK: - Canvas

private struct CanvasPanel: View {
    let model: EditorModel

    var body: some View {
        PanelContainer(title: "Formato", model: model) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 70))], spacing: 12) {
                ForEach(AspectRatio.allCases, id: \.self) { aspect in
                    ChoiceTile(title: aspect.label, symbol: aspect.symbol, isSelected: model.project.canvas.aspect == aspect) {
                        model.setAspect(aspect)
                    }
                }
            }
        }
    }
}

extension AspectRatio {
    var symbol: String {
        switch self {
        case .original: "photo"
        case .r9x16: "rectangle.portrait"
        case .r16x9, .r21x9: "rectangle"
        case .r1x1: "square"
        case .r4x5, .r3x4: "rectangle.portrait"
        case .r4x3: "rectangle"
        }
    }
}

private struct BackgroundPanel: View {
    let model: EditorModel

    var body: some View {
        PanelContainer(title: "Fundo", model: model) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Desfoque do próprio vídeo").font(.footnote).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    ForEach([0.2, 0.5, 0.8, 1.0], id: \.self) { amount in
                        ChoiceTile(title: "\(Int(amount * 100))%", symbol: "drop.halffull",
                                   isSelected: model.project.canvas.background == .blur(amount)) {
                            model.setBackground(.blur(amount))
                        }
                    }
                }
                Text("Cor").font(.footnote).foregroundStyle(.secondary)
                ColorRow(color: Binding(get: {
                    if case .color(let color) = model.project.canvas.background { return color }
                    return nil
                }, set: { value in model.setBackground(value.map { .color($0) } ?? .blur(0.5)) }), allowsNone: false)
            }
        }
    }
}

// MARK: - Transform, crop, blend, chroma key

private struct TransformPanel: View {
    let model: EditorModel
    @Environment(\.dynamicTypeSize) private var typeSize

    private var state: MotionState { model.selectedMotion ?? MotionState(transform: .identity, opacity: 1) }

    private func binding(_ keyPath: WritableKeyPath<Transform, Double>) -> Binding<Double> {
        Binding(get: { state.transform[keyPath: keyPath] }, set: { value in
            var transform = state.transform
            transform[keyPath: keyPath] = value
            model.setSelectedMotion(transform: transform, opacity: state.opacity)
        })
    }

    var body: some View {
        PanelContainer(title: "Transformar", model: model) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Arraste, aperte e gire direto na prévia. Para animar, mova o cursor até o ponto e toque em ◇ antes de abrir este painel.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                // Two columns (one at accessibility text sizes) keep all five sliders in view.
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 8) {
                    ValueSlider(title: "Posição X", value: binding(\.x), range: -1 ... 1, neutral: 0, model: model)
                    ValueSlider(title: "Posição Y", value: binding(\.y), range: -1 ... 1, neutral: 0, model: model)
                    ValueSlider(title: "Escala", value: binding(\.scale), range: 0.05 ... 5, format: percent, neutral: 1, model: model)
                    ValueSlider(title: "Rotação", value: binding(\.rotation), range: -180 ... 180, format: { "\(Int($0))°" }, neutral: 0, model: model)
                    ValueSlider(title: "Opacidade", value: Binding(get: { state.opacity }, set: { value in
                        model.setSelectedMotion(transform: state.transform, opacity: value)
                    }), range: 0 ... 1, format: percent, neutral: 1, model: model)
                }
                HStack {
                    Button {
                        model.toggleKeyframe()
                    } label: {
                        Label(model.hasKeyframeAtPlayhead ? LocalizedStringKey("Remover keyframe") : LocalizedStringKey("Adicionar keyframe"),
                              systemImage: model.hasKeyframeAtPlayhead ? "diamond.fill" : "diamond")
                    }
                    if model.selectedClip?.media.kind == .video {
                        Button {
                            model.startPickingSubject()
                        } label: {
                            Label("Seguir objeto", systemImage: "scope")
                        }
                        .accessibilityIdentifier("follow-subject")
                    }
                    Spacer()
                    if !model.selectedKeyframes.isEmpty {
                        Button("Limpar keyframes", role: .destructive) {
                            if model.selectedClip != nil {
                                model.updateSelectedClip { $0.keyframes = [] }
                            } else {
                                model.updateSelectedText { $0.keyframes = [] }
                            }
                        }
                    }
                }
                .font(.footnote)
                if let easing = model.keyframeEasingAtPlayhead {
                    Picker("Suavização", selection: Binding(get: { easing }, set: { model.setKeyframeEasing($0) })) {
                        ForEach(KeyframeEasing.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .font(.footnote)
                    .accessibilityIdentifier("keyframe-easing")
                }
            }
        }
    }
}

extension KeyframeEasing {
    var label: LocalizedStringKey {
        switch self {
        case .easeInOut: "Suave"
        case .linear: "Linear"
        case .easeIn: "Acelera"
        case .easeOut: "Desacelera"
        case .hold: "Salto"
        }
    }
}

private struct CropPanel: View {
    let model: EditorModel

    private var crop: Crop { model.selectedClip?.crop ?? Crop() }

    private let ratios: [(String, Double?)] = [("Livre", nil), ("9:16", 9.0 / 16), ("1:1", 1), ("4:5", 0.8), ("16:9", 16.0 / 9)]

    var body: some View {
        PanelContainer(title: "Recortar", model: model) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    Button { model.updateSelectedClip { $0.rotationSteps = ($0.rotationSteps + 1) % 4 } } label: {
                        Label("Girar 90°", systemImage: "rotate.right")
                    }
                    Button { model.updateSelectedClip { $0.flipH.toggle() } } label: {
                        Label("Espelhar", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                    }
                    Button { model.updateSelectedClip { $0.flipV.toggle() } } label: {
                        Label("Virar", systemImage: "arrow.up.and.down.righttriangle.up.righttriangle.down")
                    }
                }
                .font(.footnote)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(ratios.indices, id: \.self) { index in
                            Button(LocalizedStringKey(ratios[index].0)) { applyRatio(ratios[index].1) }
                                .buttonStyle(.bordered)
                                .font(.caption)
                        }
                    }
                }
                ValueSlider(title: "Esquerda", value: edge(\.x), range: 0 ... 0.9, format: percent, neutral: 0, model: model)
                ValueSlider(title: "Topo", value: edge(\.y), range: 0 ... 0.9, format: percent, neutral: 0, model: model)
                ValueSlider(title: "Largura", value: size(\.width, origin: \.x), range: 0.1 ... 1, format: percent, neutral: 1, model: model)
                ValueSlider(title: "Altura", value: size(\.height, origin: \.y), range: 0.1 ... 1, format: percent, neutral: 1, model: model)
                Button("Redefinir") { model.updateSelectedClip { $0.crop = Crop() } }
                    .font(.footnote)
            }
        }
    }

    private func edge(_ keyPath: WritableKeyPath<Crop, Double>) -> Binding<Double> {
        Binding(get: { crop[keyPath: keyPath] }, set: { value in
            model.updateSelectedClip { clip in
                clip.crop[keyPath: keyPath] = value
                clip.crop.width = min(clip.crop.width, 1 - clip.crop.x)
                clip.crop.height = min(clip.crop.height, 1 - clip.crop.y)
            }
        })
    }

    private func size(_ keyPath: WritableKeyPath<Crop, Double>, origin: KeyPath<Crop, Double>) -> Binding<Double> {
        Binding(get: { crop[keyPath: keyPath] }, set: { value in
            model.updateSelectedClip { clip in
                clip.crop[keyPath: keyPath] = min(value, 1 - clip.crop[keyPath: origin])
            }
        })
    }

    /// Largest centred crop with this width/height ratio.
    private func applyRatio(_ ratio: Double?) {
        guard let clip = model.selectedClip else { return }
        guard let ratio else {
            model.updateSelectedClip { $0.crop = Crop() }
            return
        }
        let turned = clip.rotationSteps % 2 != 0
        let sourceAspect = turned ? clip.media.height / max(1, clip.media.width) : clip.media.aspect
        var width = 1.0
        var height = 1.0
        if sourceAspect > ratio {
            width = ratio / sourceAspect
        } else {
            height = sourceAspect / ratio
        }
        model.updateSelectedClip { $0.crop = Crop(x: (1 - width) / 2, y: (1 - height) / 2, width: width, height: height) }
    }
}

private struct BlendPanel: View {
    let model: EditorModel

    var body: some View {
        PanelContainer(title: "Mistura", model: model) {
            VStack(alignment: .leading, spacing: 16) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90))], spacing: 8) {
                    ForEach(ItemBlend.allCases, id: \.self) { blend in
                        Button(LocalizedStringKey(blend.name)) { model.updateSelectedClip { $0.blend = blend } }
                            .buttonStyle(.bordered)
                            .tint(model.selectedClip?.blend == blend ? Theme.accent : .gray)
                            .font(.caption)
                    }
                }
                ValueSlider(title: "Opacidade", value: model.clipBinding(\.opacity, fallback: 1), range: 0 ... 1, format: percent, neutral: 1, model: model)
            }
        }
    }
}

extension ItemBlend {
    var name: String {
        switch self {
        case .normal: "Normal"
        case .multiply: "Multiplicar"
        case .screen: "Tela"
        case .overlay: "Sobrepor"
        case .darken: "Escurecer"
        case .lighten: "Clarear"
        case .colorDodge: "Subexpor"
        case .colorBurn: "Superexpor"
        case .softLight: "Luz suave"
        case .hardLight: "Luz forte"
        case .difference: "Diferença"
        case .add: "Somar"
        }
    }
}

private struct ChromaKeyPanel: View {
    let model: EditorModel

    private var key: ChromaKey? { model.selectedClip?.chromaKey }

    var body: some View {
        PanelContainer(title: "Chroma key", model: model) {
            VStack(alignment: .leading, spacing: 14) {
                Toggle("Remover cor", isOn: Binding(get: { key != nil }, set: { on in
                    model.updateSelectedClip { $0.chromaKey = on ? ChromaKey() : nil }
                }))
                if key != nil {
                    Text("Cor a remover").font(.footnote).foregroundStyle(.secondary)
                    ColorRow(color: Binding(get: { key?.color }, set: { value in
                        model.updateSelectedClip { $0.chromaKey?.color = value ?? .green }
                    }), allowsNone: false)
                    ValueSlider(title: "Intensidade", value: Binding(get: { key?.tolerance ?? 0.18 }, set: { value in
                        model.updateSelectedClip { $0.chromaKey?.tolerance = value }
                    }), range: 0.02 ... 0.6, format: percent, model: model)
                    ValueSlider(title: "Suavidade", value: Binding(get: { key?.softness ?? 0.08 }, set: { value in
                        model.updateSelectedClip { $0.chromaKey?.softness = value }
                    }), range: 0.01 ... 0.4, format: percent, model: model)
                }
                Text("Funciona melhor em sobreposições com fundo verde ou azul liso.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct MaskPanel: View {
    let model: EditorModel

    private var mask: ClipMask? { model.selectedClip?.mask }

    private static let kinds: [(MaskKind, String, String)] = [
        (.circle, "Círculo", "circle"), (.rectangle, "Retângulo", "rectangle"),
        (.linear, "Linear", "rectangle.lefthalf.filled"), (.mirror, "Espelho", "rectangle.center.inset.filled"),
    ]

    var body: some View {
        PanelContainer(title: "Máscara", model: model) {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ChoiceTile(title: "Nenhuma", symbol: "nosign", isSelected: mask == nil) {
                            model.updateSelectedClip { $0.mask = nil }
                        }
                        ForEach(Self.kinds, id: \.0) { kind, title, symbol in
                            ChoiceTile(title: title, symbol: symbol, isSelected: mask?.kind == kind) {
                                model.updateSelectedClip {
                                    if $0.mask == nil { $0.mask = ClipMask() }
                                    $0.mask?.kind = kind
                                }
                            }
                        }
                    }
                }
                if mask != nil {
                    slider("Posição horizontal", \.x, -0.5 ... 0.5)
                    slider("Posição vertical", \.y, -0.5 ... 0.5)
                    slider("Tamanho", \.size, 0.05 ... 1.5)
                    slider("Suavização", \.feather, 0 ... 1)
                    ValueSlider(title: "Rotação", value: binding(\.rotation), range: -180 ... 180, format: { "\(Int($0.rounded()))°" }, neutral: 0, model: model)
                    Toggle("Inverter", isOn: Binding(get: { mask?.invert ?? false }, set: { value in
                        model.updateSelectedClip { $0.mask?.invert = value }
                    }))
                }
            }
        }
    }

    private func binding(_ keyPath: WritableKeyPath<ClipMask, Double>) -> Binding<Double> {
        Binding(get: { mask?[keyPath: keyPath] ?? 0 }, set: { value in
            model.updateSelectedClip { $0.mask?[keyPath: keyPath] = value }
        })
    }

    private func slider(_ title: String, _ keyPath: WritableKeyPath<ClipMask, Double>, _ range: ClosedRange<Double>) -> some View {
        ValueSlider(title: title, value: binding(keyPath), range: range, format: percent, model: model)
    }
}

// MARK: - Captions, stickers, voice-over

private struct CaptionsPanel: View {
    let model: EditorModel
    @State private var language = Locale.current.identifier.hasPrefix("pt") ? "pt-BR" : "en-US"
    @State private var srtURL: URL?
    @State private var importing = false
    @State private var karaoke = true
    @State private var translating = false

    var body: some View {
        PanelContainer(title: "Legendas automáticas", model: model) {
            VStack(alignment: .leading, spacing: 16) {
                Label("O reconhecimento de fala roda no próprio aparelho; o áudio não é enviado a lugar nenhum.", systemImage: "lock.shield")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Picker("Idioma falado", selection: $language) {
                    ForEach(Captioner.languages, id: \.id) { Text($0.name).tag($0.id) }
                }
                SpeechModelStatusView(language: language)
                Toggle("Destaque palavra por palavra", isOn: $karaoke)
                Button {
                    model.panel = nil
                    Task { await model.generateCaptions(language: language, karaoke: karaoke) }
                } label: {
                    Label("Gerar legendas", systemImage: "captions.bubble")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                HStack {
                    Button("Importar SRT") { importing = true }
                        .accessibilityIdentifier("captions-import-srt")
                    Spacer()
                    if !model.project.captionCues.isEmpty {
                        Button("Exportar SRT") { srtURL = model.exportCaptionsSRT() }
                            .accessibilityIdentifier("captions-export-srt")
                    }
                }
                .font(.footnote)
                if !model.project.captionCues.isEmpty {
                    Button {
                        translating = true
                    } label: {
                        Label("Traduzir legendas", systemImage: "translate")
                    }
                    .font(.footnote)
                    .accessibilityIdentifier("captions-translate")
                }
                if model.project.overlays.contains(where: { $0.text?.isCaption == true }) {
                    Button("Apagar legendas", role: .destructive) {
                        model.edit { $0.overlays.removeAll { $0.text?.isCaption == true } }
                    }
                    .font(.footnote)
                }
            }
        }
        .sheet(isPresented: Binding(get: { srtURL != nil }, set: { if !$0 { srtURL = nil } })) {
            if let srtURL { ShareSheet(url: srtURL) }
        }
        .sheet(isPresented: $translating) {
            CaptionTranslationView(model: model)
        }
        .sheet(isPresented: $importing) {
            DocumentPicker(types: [UTType(filenameExtension: "srt") ?? .plainText, .plainText]) { urls in
                importing = false
                if let url = urls.first { model.importCaptionsSRT(from: url) }
            }
        }
    }
}

private struct SpeechPanel: View {
    let model: EditorModel
    @State private var text = ""
    @State private var voiceID = TextToSpeech.defaultVoiceID
    @State private var rate = 0.5

    var body: some View {
        PanelContainer(title: "Texto para fala", model: model) {
            VStack(alignment: .leading, spacing: 14) {
                Label("A voz é gerada no aparelho, sem rede.", systemImage: "lock.shield")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                TextField("O que deve ser falado", text: $text, axis: .vertical)
                    .lineLimit(3 ... 6)
                    .textFieldStyle(.roundedBorder)
                Picker("Voz", selection: $voiceID) {
                    ForEach(TextToSpeech.voices, id: \.identifier) { voice in
                        Text("\(voice.name) (\(voice.language))").tag(Optional(voice.identifier))
                    }
                }
                ValueSlider(title: "Velocidade", value: $rate, range: 0.2 ... 0.7, format: { String(format: "%.1fx", $0 / 0.5) }, neutral: 0.5, model: model)
                Button {
                    Task { await model.addSpeech(text, voiceID: voiceID, rate: Float(rate)) }
                } label: {
                    Label("Adicionar no cursor", systemImage: "waveform")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
}

private struct VoiceEffectsPanel: View {
    let model: EditorModel

    var body: some View {
        PanelContainer(title: "Voz e ruído", model: model) {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(VoiceEffect.allCases) { effect in
                            ChoiceTile(title: effect.label, symbol: effect.symbol, isSelected: false) {
                                Task { await model.applyVoiceEffect(effect) }
                            }
                        }
                    }
                }
                Text("O efeito é aplicado ao áudio selecionado, no aparelho. Use Desfazer para voltar ao original.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct BeatsPanel: View {
    let model: EditorModel

    private var beats: [Double] { model.selectedAudio?.timelineBeats ?? [] }

    var body: some View {
        PanelContainer(title: "Batidas", model: model) {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    Task { await model.findBeats() }
                } label: {
                    Label(beats.isEmpty ? LocalizedStringKey("Marcar batidas") : LocalizedStringKey("Marcar de novo"), systemImage: "metronome")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                if !beats.isEmpty {
                    Text("\(beats.count) batidas na faixa. Elas aparecem como marcas no áudio.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button {
                        model.snapCutsToBeats()
                    } label: {
                        Label("Encaixar cortes nas batidas", systemImage: "scissors")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    Button("Apagar marcas", role: .destructive) { model.clearBeats() }
                        .font(.footnote)
                }
                Text("Encaixar ajusta o fim de cada clipe da faixa principal para a batida mais próxima; o último clipe não muda.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct StickersPanel: View {
    let model: EditorModel

    private let emojis = Array("😀😂🥹😍🤩😎🥳😭😡🤯🤔🙄😴🤖👻💀👀👍👎👏🙌🙏💪🔥✨⭐️🌟💥💯❤️🧡💛💚💙💜🖤🤍💔✅❌⚠️❓❗️🎉🎊🎁🎂🍕🍔🍟🍿☕️🍺🥂⚽️🏀🎮🎧🎤🎬📸📍🚀✈️🚗🏝️🌈☀️🌙⚡️❄️🌊🌸🌹🍀🐶🐱🦊🐼🦄🐸".map { String($0) })

    var body: some View {
        PanelContainer(title: "Stickers", model: model) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 52))], spacing: 10) {
                ForEach(Array(emojis.enumerated()), id: \.offset) { index, emoji in
                    Button {
                        model.addSticker(emoji)
                        model.panel = nil
                    } label: {
                        Text(emoji).font(.system(size: 34))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("sticker-\(index)")
                }
            }
        }
    }
}

private struct VoiceoverPanel: View {
    let model: EditorModel

    var body: some View {
        PanelContainer(title: "Narração", model: model) {
            VStack(spacing: 18) {
                Text(model.recorder.isRecording ? LocalizedStringKey("Gravando a partir de \(timecode(model.time))") : LocalizedStringKey("A gravação começa no cursor e a linha do tempo toca junto. Use fones para não captar o som do vídeo."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button {
                    Task { await model.toggleRecording() }
                } label: {
                    ZStack {
                        Circle().stroke(Color.white, lineWidth: 4).frame(width: 78, height: 78)
                        if model.recorder.isRecording {
                            RoundedRectangle(cornerRadius: 6).fill(Theme.accent).frame(width: 30, height: 30)
                        } else {
                            Circle().fill(Theme.accent).frame(width: 62, height: 62)
                        }
                    }
                }
                .buttonStyle(.plain)
                if model.recorder.isRecording {
                    Text(timecode(model.recorder.elapsed)).font(.title3.monospacedDigit())
                    ProgressView(value: Double(model.recorder.level)).tint(Theme.accent)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Export

private struct ExportPanel: View {
    let model: EditorModel
    @State private var frameURL: URL?
    @State private var savingFrame = false

    private var exporter: Exporter { model.exporter }

    var body: some View {
        PanelContainer(title: "Exportar", model: model) {
            VStack(alignment: .leading, spacing: 16) {
                switch exporter.phase {
                case .idle, .failed:
                    settings
                    if case .failed(let error) = exporter.phase {
                        Label(LocalizedStringKey(error), systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
                    }
                    Button {
                        model.saveNow()
                        exporter.start(model.project)
                    } label: {
                        Label("Exportar vídeo", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    Button {
                        model.saveNow()
                        exporter.start(model.project, audioOnly: true)
                    } label: {
                        Label("Exportar só o áudio", systemImage: "waveform")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.project.clips.isEmpty && model.project.audio.isEmpty)
                    .accessibilityIdentifier("export-audio")
                    Button {
                        model.saveNow()
                        exporter.startGIF(model.project)
                    } label: {
                        Label("Exportar GIF", systemImage: "photo.on.rectangle.angled")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.project.isEmpty)
                    .accessibilityIdentifier("export-gif")
                    Text("O GIF tem 480 px, 12 quadros por segundo e no máximo 15 s do início.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    frameButton
                case .preparing:
                    ProgressView("Preparando…").frame(maxWidth: .infinity)
                case .exporting(let progress):
                    VStack(spacing: 10) {
                        ProgressView(value: progress)
                        Text("\(Int(progress * 100))%").font(.title3.monospacedDigit())
                        Text("Mantenha o OpenCut aberto até terminar.").font(.caption).foregroundStyle(.secondary)
                        Button("Cancelar", role: .destructive) { exporter.cancel() }
                    }
                    .frame(maxWidth: .infinity)
                case .finished(let url):
                    VStack(spacing: 14) {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(.green)
                        Text(url.pathExtension == "m4a" ? LocalizedStringKey("Áudio pronto")
                             : url.pathExtension == "gif" ? LocalizedStringKey("GIF pronto") : LocalizedStringKey("Vídeo pronto")).font(.headline)
                        Text("Salvo também em Arquivos > No Meu iPhone > OpenCut > Exports.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        ShareLink(item: url) {
                            Label(url.pathExtension == "m4a" ? LocalizedStringKey("Compartilhar") : LocalizedStringKey("Salvar na galeria ou compartilhar"),
                                  systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("export-share")
                        if url.pathExtension == "mp4" {
                            Text("Na folha que abrir, escolha “Salvar Vídeo” para colocar na galeria.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        Button("Exportar de novo") { exporter.reset() }
                            .font(.footnote)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    @ViewBuilder
    private var frameButton: some View {
        if let frameURL {
            ShareLink(item: frameURL) {
                Label("Compartilhar o quadro", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("frame-share")
            Text("Na folha que abrir, escolha “Salvar Imagem” para colocar na galeria.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        Button {
            savingFrame = true
            frameURL = nil
            model.saveNow()
            Task {
                defer { savingFrame = false }
                do {
                    frameURL = try await exporter.frame(of: model.project, at: model.time)
                } catch {
                    model.toast = error.localizedDescription
                }
            }
        } label: {
            Label(savingFrame ? "Gerando…" : "Salvar quadro atual", systemImage: "camera")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.bordered)
        .disabled(savingFrame || model.project.isEmpty)
        .accessibilityIdentifier("export-frame")
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ExportPreset.allCases) { preset in
                        let selected = ExportPreset.matching(model.project.export) == preset
                        Button { model.edit { $0.export = preset.settings } } label: {
                            Text(LocalizedStringKey(preset.title))
                                .font(.footnote.weight(.medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(selected ? Theme.accent : Theme.raised))
                                .foregroundStyle(selected ? Color.black : Color.white)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("preset-\(preset.rawValue)")
                    }
                }
            }
            Picker("Resolução", selection: Binding(get: { model.project.export.resolution },
                                                  set: { value in model.edit { $0.export.resolution = value } })) {
                ForEach(ExportResolution.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Quadros por segundo", selection: Binding(get: { model.project.export.frameRate },
                                                            set: { value in model.edit { $0.export.frameRate = value } })) {
                ForEach(ExportSettings.frameRates, id: \.self) { Text("\($0)").tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Codec", selection: Binding(get: { model.project.export.codec },
                                              set: { value in model.edit { $0.export.codec = value } })) {
                ForEach(VideoCodec.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            let size = model.project.renderSize(shortSide: model.project.export.resolution.rawValue)
            Text("\(Int(size.width)) × \(Int(size.height)) · \(timecode(model.duration)) · MP4")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

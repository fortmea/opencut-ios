import SwiftUI

enum Theme {
    static let accent = Color(red: 1, green: 0.36, blue: 0.56)
    static let background = Color(red: 0.06, green: 0.06, blue: 0.07)
    static let panel = Color(red: 0.11, green: 0.11, blue: 0.13)
    static let raised = Color(red: 0.17, green: 0.17, blue: 0.2)
    static let mainClip = Color(red: 0.2, green: 0.22, blue: 0.3)
    static let overlayClip = Color(red: 0.36, green: 0.24, blue: 0.5)
    static let text = Color(red: 0.62, green: 0.43, blue: 0.15)
    static let sticker = Color(red: 0.2, green: 0.45, blue: 0.4)
    static let caption = Color(red: 0.25, green: 0.4, blue: 0.62)
    static let audio = Color(red: 0.12, green: 0.42, blue: 0.3)
    static let voice = Color(red: 0.5, green: 0.3, blue: 0.18)
    static var gradient: LinearGradient {
        LinearGradient(colors: [Color(red: 0.55, green: 0.15, blue: 0.6), accent], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension RGBA {
    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
}

/// "1:05.3" style time.
func timecode(_ seconds: Double, fraction: Bool = true) -> String {
    let value = max(0, seconds)
    let minutes = Int(value) / 60
    let secs = value - Double(minutes * 60)
    if fraction {
        return String(format: "%d:%04.1f", minutes, secs)
    }
    return String(format: "%d:%02d", minutes, Int(secs))
}

/// Shows a short message (the reason a tool is unavailable, for instance); set by the editor.
private struct ShowToastKey: EnvironmentKey {
    static let defaultValue: @MainActor (String) -> Void = { _ in }
}

extension EnvironmentValues {
    var showToast: @MainActor (String) -> Void {
        get { self[ShowToastKey.self] }
        set { self[ShowToastKey.self] = newValue }
    }
}

/// Short labels for tools whose full name is too long for a tool bar tile (English mostly). The full name
/// stays the accessibility label, the menu text and the test identifier.
enum ToolTitle {
    /// Widest a label may be, in points, at the base type size (tiles are 54 pt wide and grow with the text).
    static let maximumLabelWidth: Double = 70
    static let labelFontSize: Double = 10.5

    private static let short: [String: String] = [
        "Cortar início": "Cortar início·curto",
        "Cortar fim": "Cortar fim·curto",
        "Excluir e fechar espaço": "Excluir e fechar espaço·curto",
        "Remover fundo": "Remover fundo·curto",
        "Marcador anterior": "Marcador anterior·curto",
        "Próximo marcador": "Próximo marcador·curto",
        "Extrair áudio": "Extrair áudio·curto"
    ]

    /// The localisation key of the label drawn in the tile for the tool called `title`.
    static func labelKey(for title: String) -> String { short[title] ?? title }
}

/// The look of a tool button: icon over a short label. Sizes follow Dynamic Type.
struct ToolLabel: View {
    let title: String
    let symbol: String
    var tint: Color = .white
    @ScaledMetric(relativeTo: .caption2) private var iconSize = 19
    @ScaledMetric(relativeTo: .caption2) private var iconHeight = 24
    @ScaledMetric(relativeTo: .caption2) private var labelSize = 10.5
    @ScaledMetric(relativeTo: .caption2) private var minWidth = 54

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: iconSize))
                .frame(height: iconHeight)
            Text(LocalizedStringKey(ToolTitle.labelKey(for: title)))
                .font(.system(size: labelSize, weight: .medium))
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundStyle(tint)
        .frame(minWidth: minWidth)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

/// A button in the bottom tool bar. A disabled tool with a `reason` stays inert for VoiceOver and
/// tests (it is disabled) but a tap on it explains why in a toast.
struct ToolButton: View {
    let title: String
    let symbol: String
    var isOn = false
    var isEnabled = true
    var reason: String?
    let action: () -> Void
    @Environment(\.showToast) private var showToast

    var body: some View {
        Button(action: action) {
            ToolLabel(title: title, symbol: symbol,
                      tint: isOn ? Theme.accent : (isEnabled ? Color.white : Color.white.opacity(0.3)))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .overlay {
            if !isEnabled, let reason {
                Color.clear.contentShape(Rectangle()).onTapGesture { showToast(reason) }.accessibilityHidden(true)
            }
        }
        .accessibilityLabel(Text(LocalizedStringKey(title)))
        .accessibilityIdentifier("tool-\(title)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A labelled slider; a drag is one undo step.
struct ValueSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var format: (Double) -> String = { String(format: "%.0f", $0 * 100) }
    var neutral: Double?
    var identifier: String?
    let model: EditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(LocalizedStringKey(title)).font(.footnote).foregroundStyle(.secondary)
                Spacer()
                Text(format(value)).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                if let neutral, abs(value - neutral) > 0.0001 {
                    Button {
                        value = neutral
                    } label: {
                        Image(systemName: "arrow.uturn.backward.circle")
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, -14)
                    .fixedSize()
                    .accessibilityLabel("Redefinir")
                    .accessibilityIdentifier("slider-reset")
                }
            }
            Slider(value: $value, in: range, onEditingChanged: { editing in
                editing ? model.beginInteraction() : model.endInteraction()
            })
            .accessibilityIdentifier(identifier ?? "slider-\(title)")
            .accessibilityLabel(LocalizedStringKey(title))
            .machineState(String(format: "%.4f", value), human: format(value))
        }
    }
}

/// A row of colour swatches, with an optional "none".
struct ColorRow: View {
    @Binding var color: RGBA?
    var allowsNone = true

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                if allowsNone {
                    Button {
                        color = nil
                    } label: {
                        Image(systemName: "nosign")
                            .font(.system(size: 16))
                            .frame(width: 30, height: 30)
                            .background(Circle().stroke(color == nil ? Theme.accent : Color.white.opacity(0.3), lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                }
                ForEach(RGBA.palette, id: \.self) { swatch in
                    Button {
                        color = swatch
                    } label: {
                        Circle()
                            .fill(swatch.color)
                            .frame(width: 30, height: 30)
                            .overlay(Circle().stroke(color == swatch ? Theme.accent : Color.white.opacity(0.25), lineWidth: color == swatch ? 3 : 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 2)
        }
    }
}

/// A selectable tile with an icon and a name.
struct ChoiceTile: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    var preview: LookPreview?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                tileImage
                    .frame(width: 58, height: 58)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.raised))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(isSelected ? Theme.accent : .clear, lineWidth: 2.5))
                Text(LocalizedStringKey(title))
                    .font(.caption2)
                    .lineLimit(1)
                    .foregroundStyle(isSelected ? Theme.accent : Color.white)
            }
            .frame(width: 70)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tile-\(title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var tileImage: some View {
        if let preview, let image = LookThumbnails.image(for: preview) {
            Image(decorative: image, scale: 2).resizable().scaledToFill()
        } else {
            Image(systemName: symbol).font(.system(size: 20))
        }
    }
}

/// A thin playhead scrubber inside a tool panel, so the picture can be checked at another moment
/// without closing the panel (the timeline is hidden behind a tall panel).
struct MiniScrubBar: View {
    let model: EditorModel

    var body: some View {
        HStack(spacing: 10) {
            Text(timecode(model.time))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 40, alignment: .leading)
            Slider(value: Binding(get: { min(model.time, max(model.duration, 0.01)) }, set: { model.seek($0) }),
                   in: 0 ... max(model.duration, 0.01))
                .accessibilityIdentifier("panel-scrub")
                .accessibilityLabel("Cursor")
                .accessibilityValue(timecode(model.time))
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }
}

/// Common chrome for a tool panel.
struct PanelContainer<Content: View>: View {
    let title: String
    let model: EditorModel
    /// Shows the playhead scrub bar under the title (only for panels that edit the selected item).
    var scrub = true
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(LocalizedStringKey(title)).font(.headline)
                    .accessibilityIdentifier("panel-title")
                Spacer()
                Button {
                    model.panel = nil
                } label: {
                    Image(systemName: "checkmark")
                        .font(.headline)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Theme.raised))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("panel-done")
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 8)
            if scrub, model.panel?.follows(model.selectionKind) == true, !model.project.isEmpty { MiniScrubBar(model: model) }
            ScrollView {
                content
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
            }
        }
        .background(Theme.panel)
    }
}

extension View {
    /// A short message at the top that disappears by itself.
    func toast(_ message: Binding<String?>) -> some View {
        overlay(alignment: .top) {
            if let text = message.wrappedValue {
                Text(LocalizedStringKey(text))
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(.black.opacity(0.85)))
                    .overlay(Capsule().stroke(Color.white.opacity(0.15)))
                    .padding(.top, 8)
                    .accessibilityAddTraits(.updatesFrequently)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: text) {
                        AccessibilityNotification.Announcement(String(localized: String.LocalizationValue(text))).post()
                        try? await Task.sleep(for: .seconds(2.6))
                        if message.wrappedValue == text { message.wrappedValue = nil }
                    }
            }
        }
        .animation(.spring(duration: 0.3), value: message.wrappedValue)
    }
}

// MARK: - Accessibility summaries (read by the UI tests)

extension View {
    /// Machine-readable state for the UI tests (`key=value;` pairs). It is attached as the
    /// accessibility value only when the app runs under a UI test (debug builds with a
    /// `-UITestScenario`); otherwise VoiceOver gets `human` (or nothing), never the raw string.
    @ViewBuilder
    func machineState(_ state: @autoclosure () -> String, human: @autoclosure () -> String? = nil) -> some View {
        #if DEBUG
        if UITestSeed.scenario != nil {
            accessibilityValue(state())
        } else if let value = human() {
            accessibilityValue(value)
        } else {
            self
        }
        #else
        if let value = human() { accessibilityValue(value) } else { self }
        #endif
    }
}

extension Clip {
    /// Everything about the clip a user can change, as `key=value;` pairs.
    var accessibilitySummary: String {
        [
            "filter=\(filter?.id ?? "")", "fx=\(effects.count)", "adj=\(adjust.isNeutral ? 0 : 1)",
            "mask=\(mask?.kind.rawValue ?? "")", "crop=\(crop.isFull ? 0 : 1)", "turn=\(rotationSteps)",
            "flip=\(flipH ? "h" : "")\(flipV ? "v" : "")", "kf=\(keyframes.count)", "bg=\(removeBackground ? 1 : 0)",
            "key=\(chromaKey == nil ? 0 : 1)", "curve=\(speedCurve?.rawValue ?? "")", "muted=\(muted ? 1 : 0)",
            "vol=\(String(format: "%.2f", volume))", "blend=\(blend.rawValue)", "animIn=\(animationIn.kind.rawValue)",
            "animOut=\(animationOut.kind.rawValue)", "stab=\(stabilization == nil ? 0 : 1)",
            "transition=\(transitionOut?.kind.rawValue ?? "")", "fadeIn=\(String(format: "%.1f", fadeIn))",
            "group=\(compound?.clips.count ?? 0)",
            "cutout=\(cutoutSubject?.rawValue ?? "")", "picks=\(cutoutPicks?.count ?? 0)", "faces=\(faceBlur?.faces.count ?? -1)",
        ].joined(separator: ";")
    }
}

extension TextItem {
    var accessibilitySummary: String {
        [
            "text=\(text.replacingOccurrences(of: ";", with: ","))", "sticker=\(isSticker ? 1 : 0)", "caption=\(isCaption ? 1 : 0)",
            "kf=\(keyframes.count)", "animIn=\(animationIn.kind.rawValue)", "animOut=\(animationOut.kind.rawValue)",
            "size=\(String(format: "%.3f", style.size))", "outline=\(style.strokeColor == nil ? 0 : 1)", "bgfill=\(style.backgroundColor == nil ? 0 : 1)",
            "shadow=\(style.shadow ? 1 : 0)", "glow=\(style.glowColor == nil ? 0 : 1)", "align=\(style.alignment.rawValue)",
        ].joined(separator: ";")
    }
}

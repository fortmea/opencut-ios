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

/// A button in the bottom tool bar: icon over a short label.
struct ToolButton: View {
    let title: String
    let symbol: String
    var isOn = false
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .regular))
                    .frame(height: 24)
                Text(LocalizedStringKey(title))
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(isOn ? Theme.accent : (isEnabled ? Color.white : Color.white.opacity(0.3)))
            .frame(minWidth: 54)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }
}

/// A labelled slider; a drag is one undo step.
struct ValueSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var format: (Double) -> String = { String(format: "%.0f", $0 * 100) }
    var neutral: Double?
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
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }
            Slider(value: $value, in: range, onEditingChanged: { editing in
                editing ? model.beginInteraction() : model.endInteraction()
            })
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
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 20))
                    .frame(width: 58, height: 58)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.raised))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(isSelected ? Theme.accent : .clear, lineWidth: 2.5))
                Text(LocalizedStringKey(title))
                    .font(.caption2)
                    .lineLimit(1)
                    .foregroundStyle(isSelected ? Theme.accent : Color.white)
            }
            .frame(width: 70)
        }
        .buttonStyle(.plain)
    }
}

/// Common chrome for a tool panel.
struct PanelContainer<Content: View>: View {
    let title: String
    let model: EditorModel
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(LocalizedStringKey(title)).font(.headline)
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
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 8)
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
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: text) {
                        try? await Task.sleep(for: .seconds(2.6))
                        if message.wrappedValue == text { message.wrappedValue = nil }
                    }
            }
        }
        .animation(.spring(duration: 0.3), value: message.wrappedValue)
    }
}

import SwiftUI

/// "Câmera lenta suave" in the speed panel (053): slows a video clip 2×, 4× or 8× with frames made by the
/// installed RIFE model pack. Without the pack the buttons are off and the text says where to install it.
struct SlowMotionSection: View {
    let model: EditorModel
    @State private var hasPack = false

    private var speed: Double { model.selectedClip?.speed ?? 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Câmera lenta suave").font(.footnote).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(InterpolationPlan.factors, id: \.self) { factor in
                    Button {
                        model.smoothSlowMotion(factor: factor)
                    } label: {
                        Text(verbatim: InterpolationPlan.speedLabel(factor: factor))
                            .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                    .tint(Theme.accent)
                    .disabled(!hasPack || !InterpolationPlan.canSlow(speed: speed, factor: factor))
                    .accessibilityLabel(Text("Câmera lenta suave, \(InterpolationPlan.speedLabel(factor: factor))"))
                    .accessibilityIdentifier("slowmo-\(factor)")
                }
            }
            if hasPack {
                Text("Cria quadros intermediários no dispositivo com o modelo RIFE: o movimento fica fluido em vez de travado.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Instale o pacote RIFE em Ajustes → Modelos de IA, na tela de projetos.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("slowmo-no-pack")
            }
        }
        .task { hasPack = model.interpolationModel != nil }
    }
}

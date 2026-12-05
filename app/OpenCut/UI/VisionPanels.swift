import SwiftUI

private func percentText(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }

/// "Isolar": background removal of people or of any object, and which objects to keep.
struct CutoutPanel: View {
    let model: EditorModel

    private var clip: Clip? { model.selectedClip }
    private var pickCount: Int { clip?.cutoutPicks?.count ?? 0 }

    var body: some View {
        PanelContainer(title: "Remover fundo", model: model) {
            VStack(alignment: .leading, spacing: 14) {
                Toggle("Remover fundo", isOn: Binding(get: { clip?.removeBackground == true }, set: { on in
                    model.updateSelectedClip { $0.removeBackground = on }
                }))
                .accessibilityIdentifier("cutout-toggle")
                Picker("Manter", selection: Binding(get: { clip?.cutoutSubject ?? .people }, set: { model.setCutoutSubject($0) })) {
                    Text("Pessoas").tag(CutoutSubject.people)
                    Text("Objeto").tag(CutoutSubject.object)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("cutout-subject")
                if clip?.cutoutSubject == .object {
                    if pickCount == 0 {
                        Text("Todos os objetos em destaque ficam.").font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Text("\(pickCount) objeto(s) escolhido(s).").font(.footnote).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button {
                            model.startPickingCutout()
                        } label: {
                            Label("Escolher na imagem", systemImage: "hand.tap")
                        }
                        .accessibilityIdentifier("cutout-pick")
                        Spacer()
                        if pickCount > 0 {
                            Button("Todos") { model.clearCutoutPicks() }
                                .accessibilityIdentifier("cutout-all")
                        }
                    }
                    .font(.footnote)
                }
                Text("Pessoas recorta quem aparece no vídeo. Objeto recorta qualquer objeto em destaque, como um animal ou uma coisa; toque na imagem para escolher quais ficam.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// "Rostos": find the faces of a clip and hide them with a blur or pixels that follow them.
struct FaceBlurPanel: View {
    let model: EditorModel

    private var blur: FaceBlur? { model.selectedClip?.faceBlur }

    var body: some View {
        PanelContainer(title: "Desfocar rostos", model: model) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button {
                        model.detectFaces()
                    } label: {
                        Label(blur == nil ? LocalizedStringKey("Procurar rostos") : LocalizedStringKey("Procurar de novo"),
                              systemImage: "faceid")
                    }
                    .accessibilityIdentifier("faces-detect")
                    Spacer()
                    if blur != nil {
                        Button("Remover", role: .destructive) { model.removeFaceBlur() }
                            .accessibilityIdentifier("faces-remove")
                    }
                }
                .font(.footnote)
                if let blur {
                    Picker("Estilo", selection: Binding(get: { blur.style }, set: { value in
                        model.updateSelectedClip { $0.faceBlur?.style = value }
                    })) {
                        Text("Desfoque").tag(FaceBlurStyle.blur)
                        Text("Pixels").tag(FaceBlurStyle.pixelate)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("faces-style")
                    ValueSlider(title: "Intensidade", value: Binding(get: { blur.strength }, set: { value in
                        model.updateSelectedClip { $0.faceBlur?.strength = value }
                    }), range: 0 ... 1, format: percentText, identifier: "faces-strength", model: model)
                    ForEach(Array(blur.faces.enumerated()), id: \.element.id) { index, face in
                        HStack {
                            Toggle(isOn: Binding(get: { face.isOn }, set: { model.setFace(face.id, on: $0) })) {
                                Text("Rosto \(index + 1)").font(.footnote)
                            }
                            .accessibilityIdentifier("face-\(index)")
                            Button {
                                model.seekToFace(face.id)
                            } label: {
                                Image(systemName: "arrow.right.to.line")
                                    .frame(width: 44, height: 32)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Ir até o rosto")
                        }
                    }
                }
                Text("Os rostos são encontrados e seguidos no aparelho. Desligue um rosto para deixá-lo à mostra.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Shown over the preview while the user taps the objects to keep.
struct CutoutPickHint: View {
    let model: EditorModel

    var body: some View {
        if model.cutoutPicking {
            HStack(spacing: 10) {
                Text("Toque nos objetos que ficam").font(.footnote.weight(.semibold))
                Button("Concluir") { model.finishPickingCutout() }
                    .font(.footnote)
                    .accessibilityIdentifier("cutout-done")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Capsule().fill(.black.opacity(0.65)))
            .foregroundStyle(.white)
            .padding(.top, 8)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("cutout-hint")
        }
    }
}

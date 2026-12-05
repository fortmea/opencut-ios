import AVFoundation
import SwiftUI
import UIKit

/// The video preview. With a visual item selected it shows its frame and lets the user move it
/// (drag), resize it (pinch) and turn it (rotate) directly on the picture.
struct PreviewArea: View {
    let model: EditorModel
    /// Opens the media picker (the empty-project button).
    var onAddMedia: () -> Void = {}
    @State private var gestureBase: MotionState?
    @State private var lastTap: (point: CGPoint, date: Date)?
    @State private var guides: (vertical: Bool, horizontal: Bool) = (false, false)

    var body: some View {
        GeometryReader { geometry in
            let canvas = fittedSize(in: geometry.size)
            ZStack {
                if model.project.isEmpty {
                    emptyPlaceholder
                } else {
                    PlayerLayerView(player: model.preview.player)
                        .frame(width: canvas.width, height: canvas.height)
                        .overlay { selectionFrame(canvas: canvas) }
                        .overlay { guideLines(canvas: canvas) }
                        .overlay(alignment: .top) { subjectHint }
                        .overlay(alignment: .top) { CutoutPickHint(model: model) }
                        .contentShape(Rectangle())
                        .onTapGesture { location in tap(at: location, canvas: canvas) }
                        .gesture(manipulation(canvas: canvas), isEnabled: model.selectedMotion != nil)
                        // A gesture that lost its item (selection or playhead moved) never reports its end.
                        .onChange(of: model.selectedMotion == nil) { _, _ in resetGesture() }
                        .onChange(of: model.selection) { _, _ in resetGesture() }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("preview")
            .machineState(previewSummary)
        }
        .padding(.vertical, 6)
        .clipped()
    }

    @ViewBuilder
    private var subjectHint: some View {
        if model.subjectPicking {
            HStack(spacing: 10) {
                Text("Toque no objeto").font(.footnote.weight(.semibold))
                Button("Cancelar") { model.cancelPickingSubject() }
                    .font(.footnote)
                    .accessibilityIdentifier("subject-cancel")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Capsule().fill(.black.opacity(0.65)))
            .foregroundStyle(.white)
            .padding(.top, 8)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("subject-hint")
        }
    }

    private var previewSummary: String {
        guard let state = model.selectedMotion else { return "sel=none" }
        return String(format: "sel=item;x=%.4f;y=%.4f;scale=%.4f;rot=%.2f;opacity=%.3f", state.transform.x, state.transform.y,
                      state.transform.scale, state.transform.rotation, state.opacity)
    }

    private func fittedSize(in available: CGSize) -> CGSize {
        let aspect = model.project.canvasAspect
        guard available.width > 0, available.height > 0 else { return .zero }
        if available.width / available.height > aspect {
            return CGSize(width: available.height * aspect, height: available.height)
        }
        return CGSize(width: available.width, height: available.width / aspect)
    }

    private var emptyPlaceholder: some View {
        VStack(spacing: 10) {
            Image(systemName: "plus.rectangle.on.rectangle")
                .font(.system(size: 40))
            Text("Adicione vídeos ou fotos pela linha do tempo")
                .font(.footnote)
                .multilineTextAlignment(.center)
            Button(action: onAddMedia) {
                Label("Adicionar mídia", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Theme.accent))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("empty-add-media")
        }
        .foregroundStyle(.secondary)
    }

    // MARK: Geometry of items

    /// Centre, size and rotation of a visual item in preview points.
    private func frame(of selection: Selection, state: MotionState, canvas: CGSize) -> (center: CGPoint, size: CGSize, rotation: Angle)? {
        var size: CGSize
        switch selection {
        case .clip(let id), .overlay(let id):
            if let clip = model.project.clip(id) {
                var width = clip.media.width * clip.crop.width
                var height = clip.media.height * clip.crop.height
                if clip.rotationSteps % 2 != 0 { swap(&width, &height) }
                guard width > 0, height > 0 else { return nil }
                let fit = min(canvas.width / width, canvas.height / height)
                size = CGSize(width: width * fit, height: height * fit)
            } else if let index = model.project.overlayIndex(id), let text = model.project.overlays[index].text {
                size = TextRasterizer.size(of: text, canvasHeight: canvas.height)
            } else {
                return nil
            }
        default:
            return nil
        }
        size.width *= state.transform.scale
        size.height *= state.transform.scale
        let center = CGPoint(x: canvas.width / 2 + state.transform.x * canvas.width,
                             y: canvas.height / 2 + state.transform.y * canvas.height)
        return (center, size, .degrees(state.transform.rotation))
    }

    @ViewBuilder
    private func selectionFrame(canvas: CGSize) -> some View {
        if let selection = model.selection, let state = model.selectedMotion,
           let frame = frame(of: selection, state: state, canvas: canvas) {
            Rectangle()
                .stroke(Color.white, lineWidth: 1.5)
                .shadow(color: .black.opacity(0.6), radius: 1)
                .frame(width: frame.size.width, height: frame.size.height)
                .rotationEffect(frame.rotation)
                .position(frame.center)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func guideLines(canvas: CGSize) -> some View {
        ZStack {
            if guides.vertical {
                Rectangle().fill(Theme.accent).frame(width: 1, height: canvas.height)
            }
            if guides.horizontal {
                Rectangle().fill(Theme.accent).frame(width: canvas.width, height: 1)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: Interaction

    /// Taps select the item under the finger (the selected one stays selected; tapping the same
    /// spot again moves to the item behind); elsewhere they clear the selection or play.
    private func tap(at location: CGPoint, canvas: CGSize) {
        if model.subjectPicking {
            model.pickSubject(atCanvas: CGPoint(x: location.x / max(1, canvas.width), y: location.y / max(1, canvas.height)))
            return
        }
        if model.cutoutPicking {
            model.pickCutout(atCanvas: CGPoint(x: location.x / max(1, canvas.width), y: location.y / max(1, canvas.height)))
            return
        }
        let time = model.time
        var hits: [Selection] = []
        for item in model.project.overlaysBackToFront().reversed() where item.start <= time && time < item.end {
            let selection = Selection.overlay(item.id)
            let state = Motion.keyframed(item.visual, at: time - item.start)
            if hit(location, selection: selection, state: state, canvas: canvas, slop: 12) { hits.append(selection) }
        }
        if let clip = model.clipAtPlayhead,
           hit(location, selection: .clip(clip.id), state: Motion.keyframed(clip, at: time - (model.project.start(ofClip: clip.id) ?? 0)),
               canvas: canvas, slop: 0) {
            hits.append(.clip(clip.id))
        }
        let repeated = lastTap.map { abs($0.point.x - location.x) < 8 && abs($0.point.y - location.y) < 8 && Date().timeIntervalSince($0.date) < 2 } ?? false
        lastTap = (location, Date())
        if let target = PreviewHit.pick(among: hits, current: model.selection, repeated: repeated) {
            if model.selection != target { model.selection = target }
        } else if model.selection != nil {
            model.selection = nil
        } else {
            model.togglePlay()
        }
    }

    private func hit(_ point: CGPoint, selection: Selection, state: MotionState, canvas: CGSize, slop: CGFloat) -> Bool {
        guard let frame = frame(of: selection, state: state, canvas: canvas) else { return false }
        return PreviewHit.contains(point, center: frame.center, size: frame.size, degrees: frame.rotation.degrees, slop: slop)
    }

    private func resetGesture() {
        guard gestureBase != nil else { return }
        gestureBase = nil
        guides = (false, false)
        model.endDanglingInteraction()
    }

    private func manipulation(canvas: CGSize) -> some Gesture {
        SimultaneousGesture(DragGesture(minimumDistance: 1), SimultaneousGesture(MagnifyGesture(), RotateGesture()))
            .onChanged { value in
                if gestureBase == nil {
                    gestureBase = model.selectedMotion
                    model.preview.pause()
                    model.beginInteraction()
                }
                guard let base = gestureBase, canvas.width > 0, canvas.height > 0 else { return }
                var transform = base.transform
                if let drag = value.first {
                    transform.x += drag.translation.width / canvas.width
                    transform.y += drag.translation.height / canvas.height
                }
                if let magnify = value.second?.first {
                    transform.scale = max(0.05, base.transform.scale * magnify.magnification)
                }
                if let rotate = value.second?.second {
                    transform.rotation = base.transform.rotation + rotate.rotation.degrees
                }
                // Snap to the centre lines and to right angles.
                let snapX = abs(transform.x) < 0.012
                let snapY = abs(transform.y) < 0.012
                if snapX { transform.x = 0 }
                if snapY { transform.y = 0 }
                let nearest = (transform.rotation / 90).rounded() * 90
                if abs(transform.rotation - nearest) < 3 { transform.rotation = nearest }
                guides = (snapX && value.first != nil, snapY && value.first != nil)
                model.setSelectedMotion(transform: transform, opacity: base.opacity)
            }
            .onEnded { _ in
                gestureBase = nil
                guides = (false, false)
                model.endInteraction()
            }
    }
}

/// Shows an `AVPlayer` with no controls.
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.backgroundColor = .black
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: PlayerUIView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }
}

final class PlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        // The layer class is fixed above.
        layer as? AVPlayerLayer ?? AVPlayerLayer()
    }
}

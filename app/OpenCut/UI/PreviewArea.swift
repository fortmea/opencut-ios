import AVFoundation
import SwiftUI
import UIKit

/// The video preview. With a visual item selected it shows its frame and lets the user move it
/// (drag), resize it (pinch) and turn it (rotate) directly on the picture.
struct PreviewArea: View {
    let model: EditorModel
    @State private var gestureBase: MotionState?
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
            .accessibilityValue(previewSummary)
        }
        .padding(.vertical, 6)
        .clipped()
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

    /// Taps select the top item under the finger; elsewhere they clear the selection or play.
    private func tap(at location: CGPoint, canvas: CGSize) {
        let time = model.time
        let candidates = model.project.overlaysBackToFront().reversed()
        for item in candidates where item.start <= time && time < item.end {
            let selection = Selection.overlay(item.id)
            let state = Motion.keyframed(item.visual, at: time - item.start)
            if let frame = frame(of: selection, state: state, canvas: canvas) {
                let rect = CGRect(x: frame.center.x - frame.size.width / 2, y: frame.center.y - frame.size.height / 2,
                                  width: frame.size.width, height: frame.size.height)
                if rect.insetBy(dx: -12, dy: -12).contains(location) {
                    model.selection = selection
                    return
                }
            }
        }
        if let clip = model.clipAtPlayhead, model.selection != .clip(clip.id),
           let frame = frame(of: .clip(clip.id), state: Motion.keyframed(clip, at: time - (model.project.start(ofClip: clip.id) ?? 0)), canvas: canvas),
           CGRect(x: frame.center.x - frame.size.width / 2, y: frame.center.y - frame.size.height / 2,
                  width: frame.size.width, height: frame.size.height).contains(location) {
            model.selection = .clip(clip.id)
        } else if model.selection != nil {
            model.selection = nil
        } else {
            model.togglePlay()
        }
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

import CoreImage
import Foundation

extension TransitionKind {
    var name: String {
        switch self {
        case .dissolve: "Dissolver"
        case .fadeBlack: "Preto"
        case .fadeWhite: "Branco"
        case .wipeLeft: "Limpar ←"
        case .wipeRight: "Limpar →"
        case .wipeUp: "Limpar ↑"
        case .wipeDown: "Limpar ↓"
        case .slideLeft: "Deslizar ←"
        case .slideRight: "Deslizar →"
        case .slideUp: "Deslizar ↑"
        case .slideDown: "Deslizar ↓"
        case .zoomIn: "Zoom in"
        case .zoomOut: "Zoom out"
        case .spin: "Girar"
        case .blur: "Desfoque"
        case .flash: "Flash"
        case .bars: "Barras"
        case .copyMachine: "Copiadora"
        case .mod: "Círculos"
        case .glitch: "Glitch"
        }
    }

    var symbol: String {
        switch self {
        case .dissolve: "circle.lefthalf.filled"
        case .fadeBlack: "moon.fill"
        case .fadeWhite: "sun.max.fill"
        case .wipeLeft: "arrow.left.to.line"
        case .wipeRight: "arrow.right.to.line"
        case .wipeUp: "arrow.up.to.line"
        case .wipeDown: "arrow.down.to.line"
        case .slideLeft: "arrow.left.square"
        case .slideRight: "arrow.right.square"
        case .slideUp: "arrow.up.square"
        case .slideDown: "arrow.down.square"
        case .zoomIn: "plus.magnifyingglass"
        case .zoomOut: "minus.magnifyingglass"
        case .spin: "arrow.triangle.2.circlepath"
        case .blur: "drop.halffull"
        case .flash: "bolt.fill"
        case .bars: "line.3.horizontal"
        case .copyMachine: "printer"
        case .mod: "circle.hexagongrid"
        case .glitch: "square.3.layers.3d"
        }
    }
}

/// Transitions between two full canvas frames.
enum Transitions {
    static func render(_ kind: TransitionKind, from a: CIImage, to b: CIImage, progress p: Double, in rect: CGRect) -> CIImage {
        let e = Motion.easeInOut(p)
        let w = rect.width
        let h = rect.height
        let unit = max(0.25, h / 1080)
        let result: CIImage
        switch kind {
        case .dissolve:
            result = FilterLibrary.dissolve(a, b, p)
        case .fadeBlack, .fadeWhite:
            let color: CIColor = kind == .fadeBlack ? .black : .white
            let middle = CIImage(color: color).cropped(to: rect)
            result = p < 0.5 ? FilterLibrary.dissolve(a, middle, p * 2) : FilterLibrary.dissolve(middle, b, p * 2 - 1)
        case .wipeLeft:
            let x = w * (1 - e)
            result = b.cropped(to: CGRect(x: x, y: 0, width: w - x, height: h)).composited(over: a)
        case .wipeRight:
            result = b.cropped(to: CGRect(x: 0, y: 0, width: w * e, height: h)).composited(over: a)
        case .wipeUp:
            result = b.cropped(to: CGRect(x: 0, y: 0, width: w, height: h * e)).composited(over: a)
        case .wipeDown:
            let y = h * (1 - e)
            result = b.cropped(to: CGRect(x: 0, y: y, width: w, height: h - y)).composited(over: a)
        case .slideLeft:
            result = shifted(b, w * (1 - e), 0).composited(over: shifted(a, -w * e, 0))
        case .slideRight:
            result = shifted(b, -w * (1 - e), 0).composited(over: shifted(a, w * e, 0))
        case .slideUp:
            result = shifted(b, 0, -h * (1 - e)).composited(over: shifted(a, 0, h * e))
        case .slideDown:
            result = shifted(b, 0, h * (1 - e)).composited(over: shifted(a, 0, -h * e))
        case .zoomIn:
            result = FilterLibrary.dissolve(scaled(a, 1 + e * 0.6, rect), b, p)
        case .zoomOut:
            result = FilterLibrary.dissolve(a, scaled(b, 1.6 - e * 0.6, rect), p)
        case .spin:
            let turned = scaled(a, 1 - e * 0.6, rect, rotation: e * .pi)
            result = FilterLibrary.dissolve(turned.composited(over: CIImage(color: .black).cropped(to: rect)), b, p)
        case .blur:
            let sigma = sin(p * .pi) * 40 * unit
            result = FilterLibrary.dissolve(a, b, p).clampedToExtent().applyingGaussianBlur(sigma: sigma)
        case .flash:
            let white = CIImage(color: CIColor(red: 1, green: 1, blue: 1, alpha: sin(p * .pi))).cropped(to: rect)
            result = white.composited(over: FilterLibrary.dissolve(a, b, p))
        case .bars:
            result = a.applyingFilter("CIBarsSwipeTransition", parameters: [
                "inputTargetImage": b,
                "inputAngle": Double.pi,
                "inputWidth": 40 * unit,
                "inputBarOffset": 10,
                "inputTime": p,
            ])
        case .copyMachine:
            result = a.applyingFilter("CICopyMachineTransition", parameters: [
                "inputTargetImage": b,
                "inputExtent": CIVector(cgRect: rect),
                "inputColor": CIColor(red: 0.6, green: 1, blue: 0.8),
                "inputTime": p,
                "inputAngle": 0,
                "inputWidth": 200 * unit,
                "inputOpacity": 1.3,
            ])
        case .mod:
            result = a.applyingFilter("CIModTransition", parameters: [
                "inputTargetImage": b,
                "inputCenter": CIVector(x: rect.midX, y: rect.midY),
                "inputTime": p,
                "inputAngle": 2,
                "inputRadius": 150 * unit,
                "inputCompression": 300,
            ])
        case .glitch:
            let strength = sin(p * .pi)
            result = FilterLibrary.rgbSplit(FilterLibrary.dissolve(a, b, p < 0.5 ? 0 : 1), offset: strength * 50 * unit)
        }
        return result.cropped(to: rect)
    }

    private static func shifted(_ image: CIImage, _ dx: CGFloat, _ dy: CGFloat) -> CIImage {
        image.transformed(by: CGAffineTransform(translationX: dx, y: dy))
    }

    private static func scaled(_ image: CIImage, _ scale: CGFloat, _ rect: CGRect, rotation: CGFloat = 0) -> CIImage {
        let t = CGAffineTransform(translationX: -rect.midX, y: -rect.midY)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(rotationAngle: rotation))
            .concatenating(CGAffineTransform(translationX: rect.midX, y: rect.midY))
        return image.transformed(by: t)
    }
}

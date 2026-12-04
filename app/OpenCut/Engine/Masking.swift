import CoreImage
import Foundation

/// Masks a picture with a shape: everything outside the shape (or inside, when inverted)
/// becomes transparent.
enum Masker {
    static func apply(_ mask: ClipMask, to image: CIImage) -> CIImage {
        let extent = image.extent
        guard extent.width > 0, extent.height > 0 else { return image }
        var shape = shapeImage(mask, extent: extent)
        if mask.invert { shape = shape.applyingFilter("CIColorInvert") }
        return image.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: extent),
            kCIInputMaskImageKey: shape,
        ])
    }

    /// White where the picture stays, black where it goes, opaque, over `extent`.
    static func shapeImage(_ mask: ClipMask, extent: CGRect) -> CIImage {
        let w = extent.width
        let h = extent.height
        let short = min(w, h)
        let centre = CGPoint(x: extent.midX + mask.x * w, y: extent.midY - mask.y * h)
        let feather = max(0.5, mask.feather * short * 0.25)
        let angle = mask.rotation * .pi / 180
        // Unit vector across the shape, in Core Image coordinates (y up).
        let across = CGPoint(x: cos(angle), y: -sin(angle))
        let black = CIImage(color: .black).cropped(to: extent)

        switch mask.kind {
        case .circle:
            let radius = max(1, mask.size * short / 2)
            return radial(centre: centre, inner: max(0, radius - feather), outer: radius + feather).cropped(to: extent)
        case .rectangle:
            let rect = CGRect(x: -mask.size * w / 2, y: -mask.size * h / 2, width: mask.size * w, height: mask.size * h)
            let white = CIImage(color: .white).cropped(to: rect)
                .transformed(by: CGAffineTransform(rotationAngle: -angle))
                .transformed(by: CGAffineTransform(translationX: centre.x, y: centre.y))
            let flat = white.composited(over: black).cropped(to: extent)
            return flat.clampedToExtent().applyingGaussianBlur(sigma: feather / 2).cropped(to: extent)
        case .linear:
            return halfPlane(centre: centre, direction: across, feather: feather).cropped(to: extent)
        case .mirror:
            let half = max(1, mask.size * short / 2)
            let near = CGPoint(x: centre.x - across.x * half, y: centre.y - across.y * half)
            let far = CGPoint(x: centre.x + across.x * half, y: centre.y + across.y * half)
            let a = halfPlane(centre: far, direction: across, feather: feather)
            let b = halfPlane(centre: near, direction: CGPoint(x: -across.x, y: -across.y), feather: feather)
            return a.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: b]).cropped(to: extent)
        }
    }

    /// White on the negative side of `direction` through `centre`, fading to black over `feather`.
    private static func halfPlane(centre: CGPoint, direction: CGPoint, feather: Double) -> CIImage {
        let filter = CIFilter(name: "CILinearGradient")!
        filter.setValue(CIVector(x: centre.x - direction.x * feather, y: centre.y - direction.y * feather), forKey: "inputPoint0")
        filter.setValue(CIVector(x: centre.x + direction.x * feather, y: centre.y + direction.y * feather), forKey: "inputPoint1")
        filter.setValue(CIColor.white, forKey: "inputColor0")
        filter.setValue(CIColor.black, forKey: "inputColor1")
        return filter.outputImage!
    }

    private static func radial(centre: CGPoint, inner: Double, outer: Double) -> CIImage {
        let filter = CIFilter(name: "CIRadialGradient")!
        filter.setValue(CIVector(x: centre.x, y: centre.y), forKey: "inputCenter")
        filter.setValue(inner, forKey: "inputRadius0")
        filter.setValue(outer, forKey: "inputRadius1")
        filter.setValue(CIColor.white, forKey: "inputColor0")
        filter.setValue(CIColor.black, forKey: "inputColor1")
        return filter.outputImage!
    }
}

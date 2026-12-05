import CoreImage
import Foundation

/// Hides the faces of a clip with a blur or big pixels, in an oval that follows each face.
enum FaceBlurRenderer {
    /// `image` is the clip's upright source frame (before crop and turns) at `sourceTime` seconds of the file.
    static func apply(_ faceBlur: FaceBlur, to image: CIImage, sourceTime: Double) -> CIImage {
        let extent = image.extent
        guard extent.width >= 2, extent.height >= 2 else { return image }
        var result = image
        for face in faceBlur.faces where face.isOn {
            guard let rect = face.rect(at: sourceTime) else { continue }
            let region = FaceBlurGeometry.region(of: rect, in: extent)
            guard region.width >= 2, region.height >= 2 else { continue }
            let size = Double(min(region.width, region.height))
            let hidden: CIImage
            switch faceBlur.style {
            case .blur:
                hidden = result.clampedToExtent()
                    .applyingGaussianBlur(sigma: FaceBlurGeometry.blurRadius(size: size, strength: faceBlur.strength))
                    .cropped(to: region)
            case .pixelate:
                hidden = result.clampedToExtent()
                    .applyingFilter("CIPixellate", parameters: [
                        kCIInputScaleKey: FaceBlurGeometry.pixelSize(size: size, strength: faceBlur.strength),
                        kCIInputCenterKey: CIVector(x: region.midX, y: region.midY),
                    ])
                    .cropped(to: region)
            }
            guard let mask = oval(in: region) else {
                result = hidden.composited(over: result)
                continue
            }
            result = hidden.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: result,
                kCIInputMaskImageKey: mask,
            ]).cropped(to: extent)
        }
        return result
    }

    /// A white oval filling `region` with a soft edge, black around it.
    private static func oval(in region: CGRect) -> CIImage? {
        let radius = region.height / 2
        guard radius > 0, let gradient = CIFilter(name: "CIRadialGradient", parameters: [
            "inputCenter": CIVector(x: 0, y: 0),
            "inputRadius0": radius * 0.8,
            "inputRadius1": radius,
            "inputColor0": CIColor(red: 1, green: 1, blue: 1, alpha: 1),
            "inputColor1": CIColor(red: 0, green: 0, blue: 0, alpha: 1),
        ])?.outputImage else { return nil }
        // A circle around the origin, stretched to the region's width and moved to its centre.
        return gradient
            .transformed(by: CGAffineTransform(scaleX: region.width / region.height, y: 1)
                .concatenating(CGAffineTransform(translationX: region.midX, y: region.midY)))
            .cropped(to: region)
    }
}

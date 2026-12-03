import CoreImage
import Foundation
import Vision

/// Chroma key with a colour cube: colours close in hue to the key colour become transparent.
enum ChromaKeyer {
    static let cubeSize = 32

    static func apply(_ key: ChromaKey, to image: CIImage, cube: Data) -> CIImage {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return image }
        return image.applyingFilter("CIColorCubeWithColorSpace", parameters: [
            "inputCubeDimension": cubeSize,
            "inputCubeData": cube,
            "inputColorSpace": colorSpace,
        ])
    }

    /// Premultiplied RGBA float cube; red varies fastest, then green, then blue.
    static func cubeData(for key: ChromaKey) -> Data {
        let n = cubeSize
        let keyHue = hsv(key.color.r, key.color.g, key.color.b).h
        let tolerance = max(0.001, key.tolerance)
        let softness = max(0.001, key.softness)
        var values = [Float](repeating: 0, count: n * n * n * 4)
        var index = 0
        for b in 0 ..< n {
            for g in 0 ..< n {
                for r in 0 ..< n {
                    let red = Double(r) / Double(n - 1)
                    let green = Double(g) / Double(n - 1)
                    let blue = Double(b) / Double(n - 1)
                    let alpha = Float(alphaFor(red, green, blue, keyHue: keyHue, tolerance: tolerance, softness: softness))
                    values[index] = Float(red) * alpha
                    values[index + 1] = Float(green) * alpha
                    values[index + 2] = Float(blue) * alpha
                    values[index + 3] = alpha
                    index += 4
                }
            }
        }
        return values.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    /// 0 for the key colour, 1 for colours far from it; greys and dark colours are kept.
    static func alphaFor(_ r: Double, _ g: Double, _ b: Double, keyHue: Double, tolerance: Double, softness: Double) -> Double {
        let color = hsv(r, g, b)
        if color.s < 0.18 || color.v < 0.12 { return 1 }
        var distance = abs(color.h - keyHue)
        distance = min(distance, 1 - distance) * 2
        if distance <= tolerance { return 0 }
        if distance >= tolerance + softness { return 1 }
        let t = (distance - tolerance) / softness
        return t * t * (3 - 2 * t)
    }

    /// Hue, saturation and value, each 0...1.
    static func hsv(_ r: Double, _ g: Double, _ b: Double) -> (h: Double, s: Double, v: Double) {
        let maximum = max(r, g, b)
        let minimum = min(r, g, b)
        let delta = maximum - minimum
        var hue = 0.0
        if delta > 0 {
            if maximum == r {
                hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
            } else if maximum == g {
                hue = (b - r) / delta + 2
            } else {
                hue = (r - g) / delta + 4
            }
            hue /= 6
            if hue < 0 { hue += 1 }
        }
        return (hue, maximum > 0 ? delta / maximum : 0, maximum)
    }
}

/// Removes the background behind people with Vision's person segmentation, on the device.
final class Segmenter: @unchecked Sendable {
    private let lock = NSLock()
    private let request: VNGeneratePersonSegmentationRequest = {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .balanced
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        return request
    }()

    func cutOut(_ image: CIImage) -> CIImage {
        lock.lock()
        defer { lock.unlock() }
        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return image
        }
        guard let buffer = request.results?.first?.pixelBuffer else { return image }
        var mask = CIImage(cvPixelBuffer: buffer)
        mask = mask.transformed(by: CGAffineTransform(
            scaleX: image.extent.width / mask.extent.width,
            y: image.extent.height / mask.extent.height
        ))
        mask = mask.transformed(by: CGAffineTransform(translationX: image.extent.minX - mask.extent.minX, y: image.extent.minY - mask.extent.minY))
        return image.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: CIImage.empty(),
            kCIInputMaskImageKey: mask,
        ])
    }
}

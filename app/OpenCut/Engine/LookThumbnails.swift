import CoreImage
import Foundation

/// What a tile previews.
enum LookPreview: Hashable, Sendable {
    case filter(String)
    case effect(String)
    case transition(TransitionKind)
    /// An imported `.cube` look (its file in the project's media folder).
    case lut(URL)
}

/// Small pictures of filters, effects and transitions drawn on a built-in test card, so the tiles
/// show what each one does instead of a symbol.
@MainActor
enum LookThumbnails {
    private static var cache: [LookPreview: CGImage] = [:]
    private static let context = CIContext(options: [.useSoftwareRenderer: false])
    static let side: CGFloat = 116

    static func image(for preview: LookPreview) -> CGImage? {
        if let cached = cache[preview] { return cached }
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        let output: CIImage
        switch preview {
        case .filter(let id):
            output = FilterLibrary.apply(FilterSetting(id: id, intensity: 1), to: card(rect, flipped: false))
        case .effect(let id):
            output = FilterLibrary.apply(EffectSetting(id: id), to: card(rect, flipped: false), time: 0.3)
        case .lut(let url):
            guard let text = try? String(contentsOf: url, encoding: .utf8), let table = try? CubeLUT.parse(text) else { return nil }
            output = card(rect, flipped: false).applyingFilter("CIColorCubeWithColorSpace", parameters: [
                "inputCubeDimension": table.cubeSize,
                "inputCubeData": table.cubeData(),
                "inputColorSpace": CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            ])
        case .transition(let kind):
            output = Transitions.render(kind, from: card(rect, flipped: false), to: card(rect, flipped: true), progress: 0.5, in: rect)
        }
        guard let image = context.createCGImage(output.cropped(to: rect), from: rect) else { return nil }
        cache[preview] = image
        return image
    }

    /// A gradient with a disc, a bar and a checker strip: enough detail for blurs, edges, colour and motion.
    static func card(_ rect: CGRect, flipped: Bool) -> CIImage {
        let colors = flipped ? (CIColor(red: 0.95, green: 0.55, blue: 0.1), CIColor(red: 0.15, green: 0.1, blue: 0.5))
                             : (CIColor(red: 0.1, green: 0.5, blue: 0.9), CIColor(red: 0.95, green: 0.8, blue: 0.3))
        var image = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: rect.height), "inputPoint1": CIVector(x: rect.width, y: 0),
            "inputColor0": colors.0, "inputColor1": colors.1,
        ])?.outputImage ?? CIImage(color: .gray)
        image = image.cropped(to: rect)
        let disc = CIFilter(name: "CIRadialGradient", parameters: [
            "inputCenter": CIVector(x: rect.width * (flipped ? 0.65 : 0.35), y: rect.height * 0.6),
            "inputRadius0": rect.width * 0.2, "inputRadius1": rect.width * 0.205,
            "inputColor0": CIColor.white, "inputColor1": CIColor(red: 1, green: 1, blue: 1, alpha: 0),
        ])?.outputImage
        let checker = CIFilter(name: "CICheckerboardGenerator", parameters: [
            "inputCenter": CIVector(x: 0, y: 0), "inputWidth": 10,
            "inputColor0": CIColor.black, "inputColor1": CIColor.white,
        ])?.outputImage?.cropped(to: CGRect(x: 0, y: 0, width: rect.width, height: rect.height * 0.22))
        if let disc { image = disc.composited(over: image).cropped(to: rect) }
        if let checker { image = checker.composited(over: image).cropped(to: rect) }
        return image
    }
}

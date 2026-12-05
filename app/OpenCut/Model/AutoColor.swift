import Foundation

/// The parameters of one filter Core Image suggested for a frame (`CIImage.autoAdjustmentFilters`),
/// read into plain values so the mapping below stays pure and testable.
struct AutoFilterReading: Sendable, Equatable {
    var name: String
    /// Number inputs (`inputAmount`, `inputEV`...).
    var scalars: [String: Double] = [:]
    /// Vector inputs (`inputPoint0`, `inputNeutral`...), as their components.
    var vectors: [String: [Double]] = [:]
}

/// What "Auto" changes: only the adjustments Core Image had an opinion about; nil leaves the user's value.
struct AutoColorSuggestion: Sendable, Equatable {
    var brightness: Double?
    var contrast: Double?
    var saturation: Double?
    var exposure: Double?
    var warmth: Double?
    var tint: Double?
    var vibrance: Double?
    var highlights: Double?
    var shadows: Double?

    var isEmpty: Bool { self == AutoColorSuggestion() }

    static var fields: [WritableKeyPath<AutoColorSuggestion, Double?>] {
        [\.brightness, \.contrast, \.saturation, \.exposure, \.warmth, \.tint, \.vibrance, \.highlights, \.shadows]
    }

    /// The adjustment each of `fields` sets, in the same order.
    static var targets: [WritableKeyPath<Adjustments, Double>] {
        [\.brightness, \.contrast, \.saturation, \.exposure, \.warmth, \.tint, \.vibrance, \.highlights, \.shadows]
    }
}

/// One-tap colour: maps Core Image's automatic enhancement filters onto the clip's own adjustments
/// (feature 011), using the inverse of how `FilterLibrary.apply(_:to:)` renders each adjustment, so the
/// result stays editable with the usual sliders.
enum AutoColor {
    /// Changes smaller than this are noise and are left out.
    static let deadZone = 0.02

    /// The suggestion for one frame.
    static func suggestion(from filters: [AutoFilterReading]) -> AutoColorSuggestion {
        var result = AutoColorSuggestion()
        func set(_ path: WritableKeyPath<AutoColorSuggestion, Double?>, _ value: Double, in range: ClosedRange<Double> = -1 ... 1) {
            let clamped = min(range.upperBound, max(range.lowerBound, value))
            guard abs(clamped) >= deadZone else { return }
            result[keyPath: path] = clamped
        }
        for filter in filters {
            switch filter.name {
            case "CIExposureAdjust":
                // Rendered as inputEV = exposure * 1.5.
                if let ev = filter.scalars["inputEV"] { set(\.exposure, ev / 1.5) }
            case "CIVibrance":
                if let amount = filter.scalars["inputAmount"] { set(\.vibrance, amount) }
            case "CIHighlightShadowAdjust":
                // Rendered as inputHighlightAmount = 1 + min(0, highlights), inputShadowAmount = shadows.
                if let amount = filter.scalars["inputHighlightAmount"] { set(\.highlights, amount - 1, in: -1 ... 0) }
                if let amount = filter.scalars["inputShadowAmount"] { set(\.shadows, amount) }
            case "CIColorControls":
                // Rendered as brightness * 0.25, 1 + contrast * 0.5, 1 + saturation.
                if let value = filter.scalars["inputBrightness"] { set(\.brightness, value / 0.25) }
                if let value = filter.scalars["inputContrast"] { set(\.contrast, (value - 1) / 0.5) }
                if let value = filter.scalars["inputSaturation"] { set(\.saturation, value - 1) }
            case "CIToneCurve":
                toneCurve(filter, into: set)
            case "CITemperatureAndTint":
                // Rendered as inputNeutral = (6500 + warmth * 2500, tint * -60) towards (6500, 0).
                if let neutral = filter.vectors["inputNeutral"], neutral.count >= 2 {
                    let target = filter.vectors["inputTargetNeutral"] ?? [6500, 0]
                    let targetX = target.first ?? 6500
                    let targetY = target.count > 1 ? target[1] : 0
                    set(\.warmth, (neutral[0] - targetX) / 2500)
                    set(\.tint, (neutral[1] - targetY) / -60)
                }
            case "CIFaceBalance":
                faceBalance(filter, into: set)
            default:
                // Red-eye and filters this app has no slider for are left out.
                break
            }
        }
        return result
    }

    /// The tone curve's middle point moving up is brightness; its slope through the quarter points is contrast.
    private static func toneCurve(_ filter: AutoFilterReading,
                                  into set: (WritableKeyPath<AutoColorSuggestion, Double?>, Double, ClosedRange<Double>) -> Void) {
        func point(_ index: Int) -> (x: Double, y: Double)? {
            guard let vector = filter.vectors["inputPoint\(index)"], vector.count >= 2 else { return nil }
            return (vector[0], vector[1])
        }
        if let middle = point(2) {
            set(\.brightness, (middle.y - middle.x) / 0.25, -1 ... 1)
        }
        if let low = point(1), let high = point(3), high.x - low.x > 0.01 {
            let slope = (high.y - low.y) / (high.x - low.x)
            set(\.contrast, (slope - 1) / 0.5, -1 ... 1)
        }
    }

    /// Skin tone balance: `inputOrigI`/`inputOrigQ` are the measured skin chroma (YIQ). Skin bluer than a
    /// typical skin tone is warmed, skin more magenta is pushed to green. Kept small (at most ±0.3): it is
    /// a hint, not a grade.
    static let skinI = 0.12
    static let skinQ = 0.03

    private static func faceBalance(_ filter: AutoFilterReading,
                                    into set: (WritableKeyPath<AutoColorSuggestion, Double?>, Double, ClosedRange<Double>) -> Void) {
        let strength = min(1, max(0, filter.scalars["inputStrength"] ?? 1))
        if let i = filter.scalars["inputOrigI"] {
            set(\.warmth, (skinI - i) * 2 * strength, -0.3 ... 0.3)
        }
        if let q = filter.scalars["inputOrigQ"] {
            set(\.tint, (skinQ - q) * 2 * strength, -0.3 ... 0.3)
        }
    }

    /// One suggestion for several frames of a clip: each value is the mean over the frames (a frame
    /// without an opinion counts as 0), and kept only when it is still past the dead zone.
    static func average(_ suggestions: [AutoColorSuggestion]) -> AutoColorSuggestion {
        guard !suggestions.isEmpty else { return AutoColorSuggestion() }
        var result = AutoColorSuggestion()
        for path in AutoColorSuggestion.fields {
            let values = suggestions.map { $0[keyPath: path] }
            guard values.contains(where: { $0 != nil }) else { continue }
            let mean = values.reduce(0) { $0 + ($1 ?? 0) } / Double(values.count)
            if abs(mean) >= deadZone { result[keyPath: path] = mean }
        }
        return result
    }

    /// The clip's adjustments with the suggested values put in. Values Auto did not touch (and sharpen,
    /// vignette and fade, which are creative choices) stay as the user left them. Running Auto twice on
    /// the same picture gives the same result.
    static func apply(_ suggestion: AutoColorSuggestion, to adjust: Adjustments) -> Adjustments {
        var result = adjust
        for (field, target) in zip(AutoColorSuggestion.fields, AutoColorSuggestion.targets) {
            if let value = suggestion[keyPath: field] { result[keyPath: target] = value }
        }
        return result
    }

    /// Source times (seconds) of the frames to look at: three frames spread over the clip's range, or the
    /// photo itself.
    static func sampleTimes(sourceStart: Double, sourceDuration: Double, isPhoto: Bool) -> [Double] {
        guard !isPhoto, sourceDuration > 0 else { return [sourceStart] }
        return [0.2, 0.5, 0.8].map { sourceStart + sourceDuration * $0 }
    }
}

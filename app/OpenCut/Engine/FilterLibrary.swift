import CoreImage
import Foundation

/// A named look or effect offered to the user.
struct LookPreset: Identifiable, Sendable, Hashable {
    let id: String
    let name: String
    let symbol: String
}

/// Filters (looks), adjustments and effects, all Core Image built-ins.
enum FilterLibrary {
    static let filters: [LookPreset] = [
        LookPreset(id: "vivid", name: "Vivo", symbol: "sun.max"),
        LookPreset(id: "warm", name: "Quente", symbol: "flame"),
        LookPreset(id: "cool", name: "Frio", symbol: "snowflake"),
        LookPreset(id: "golden", name: "Dourado", symbol: "sunset"),
        LookPreset(id: "cinema", name: "Cinema", symbol: "film"),
        LookPreset(id: "dramatic", name: "Dramático", symbol: "theatermasks"),
        LookPreset(id: "pastel", name: "Pastel", symbol: "paintpalette"),
        LookPreset(id: "retro", name: "Retrô", symbol: "camera.filters"),
        LookPreset(id: "night", name: "Noite", symbol: "moon.stars"),
        LookPreset(id: "chrome", name: "Cromo", symbol: "circle.lefthalf.filled"),
        LookPreset(id: "instant", name: "Instantâneo", symbol: "camera"),
        LookPreset(id: "process", name: "Processo", symbol: "drop"),
        LookPreset(id: "transfer", name: "Transferência", symbol: "photo"),
        LookPreset(id: "fade", name: "Desbotado", symbol: "aqi.low"),
        LookPreset(id: "sepia", name: "Sépia", symbol: "cup.and.saucer"),
        LookPreset(id: "mono", name: "Mono", symbol: "circle.grid.cross"),
        LookPreset(id: "noir", name: "Noir", symbol: "eye"),
        LookPreset(id: "tonal", name: "Tonal", symbol: "circle.dotted"),
        LookPreset(id: "bwContrast", name: "P&B forte", symbol: "circle.righthalf.filled"),
    ]

    static let effects: [LookPreset] = [
        LookPreset(id: "blur", name: "Desfoque", symbol: "drop.halffull"),
        LookPreset(id: "zoomBlur", name: "Zoom blur", symbol: "scope"),
        LookPreset(id: "shake", name: "Tremor", symbol: "waveform.path"),
        LookPreset(id: "zoomPulse", name: "Pulsar", symbol: "dot.radiowaves.left.and.right"),
        LookPreset(id: "flash", name: "Flash", symbol: "bolt"),
        LookPreset(id: "rgbSplit", name: "Glitch RGB", symbol: "square.3.layers.3d"),
        LookPreset(id: "vhs", name: "VHS", symbol: "tv"),
        LookPreset(id: "pixelate", name: "Pixelado", symbol: "square.grid.3x3"),
        LookPreset(id: "crystallize", name: "Cristal", symbol: "hexagon"),
        LookPreset(id: "comic", name: "Quadrinhos", symbol: "book"),
        LookPreset(id: "edges", name: "Contornos", symbol: "scribble"),
        LookPreset(id: "bloom", name: "Brilho", symbol: "sparkles"),
        LookPreset(id: "posterize", name: "Pôster", symbol: "square.stack.3d.up"),
        LookPreset(id: "kaleidoscope", name: "Caleidoscópio", symbol: "asterisk"),
        LookPreset(id: "mirror", name: "Espelho", symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right"),
        LookPreset(id: "twirl", name: "Redemoinho", symbol: "tornado"),
        LookPreset(id: "bump", name: "Lente", symbol: "circle.circle"),
        LookPreset(id: "thermal", name: "Térmico", symbol: "thermometer.sun"),
        LookPreset(id: "xray", name: "Raio X", symbol: "bolt.heart"),
        LookPreset(id: "invert", name: "Inverter", symbol: "circle.lefthalf.striped.horizontal.inverse"),
    ]

    static func name(ofFilter id: String) -> String {
        filters.first { $0.id == id }?.name ?? id
    }

    static func name(ofEffect id: String) -> String {
        effects.first { $0.id == id }?.name ?? id
    }

    // MARK: Filters

    static func apply(_ setting: FilterSetting, to image: CIImage) -> CIImage {
        let filtered = look(setting.id, image).cropped(to: image.extent)
        let intensity = Motion.clamp(setting.intensity)
        guard intensity < 0.999 else { return filtered }
        return image.applyingFilter("CIDissolveTransition", parameters: [
            "inputTargetImage": filtered,
            "inputTime": intensity,
        ])
    }

    private static func look(_ id: String, _ image: CIImage) -> CIImage {
        switch id {
        case "mono": return image.applyingFilter("CIPhotoEffectMono")
        case "noir": return image.applyingFilter("CIPhotoEffectNoir")
        case "tonal": return image.applyingFilter("CIPhotoEffectTonal")
        case "chrome": return image.applyingFilter("CIPhotoEffectChrome")
        case "fade": return image.applyingFilter("CIPhotoEffectFade")
        case "instant": return image.applyingFilter("CIPhotoEffectInstant")
        case "process": return image.applyingFilter("CIPhotoEffectProcess")
        case "transfer": return image.applyingFilter("CIPhotoEffectTransfer")
        case "sepia": return image.applyingFilter("CISepiaTone", parameters: ["inputIntensity": 0.85])
        case "warm": return temperature(image, warmth: 0.6)
        case "cool": return temperature(image, warmth: -0.6)
        case "vivid":
            return colorControls(image, contrast: 1.08, saturation: 1.45)
                .applyingFilter("CIVibrance", parameters: ["inputAmount": 0.4])
        case "golden":
            return colorControls(temperature(image, warmth: 0.5), brightness: 0.03, saturation: 1.15)
        case "cinema":
            return vignette(colorControls(temperature(image, warmth: 0.15), contrast: 1.18, saturation: 0.85), 0.8)
        case "dramatic":
            return vignette(colorControls(image, contrast: 1.35, saturation: 0.75), 1)
        case "pastel":
            return lift(colorControls(image, brightness: 0.05, contrast: 0.9, saturation: 0.6), 0.1)
        case "retro":
            return vignette(lift(image.applyingFilter("CISepiaTone", parameters: ["inputIntensity": 0.4]), 0.08), 0.9)
        case "night":
            return colorControls(temperature(image, warmth: -0.5), contrast: 1.1)
                .applyingFilter("CIExposureAdjust", parameters: ["inputEV": -0.5])
        case "bwContrast":
            return colorControls(image.applyingFilter("CIPhotoEffectMono"), contrast: 1.45)
        default: return image
        }
    }

    // MARK: Adjustments

    static func apply(_ adjust: Adjustments, to image: CIImage) -> CIImage {
        let extent = image.extent
        var out = image
        if adjust.brightness != 0 || adjust.contrast != 0 || adjust.saturation != 0 {
            out = colorControls(out, brightness: adjust.brightness * 0.25, contrast: 1 + adjust.contrast * 0.5, saturation: 1 + adjust.saturation)
        }
        if adjust.exposure != 0 {
            out = out.applyingFilter("CIExposureAdjust", parameters: ["inputEV": adjust.exposure * 1.5])
        }
        if adjust.warmth != 0 || adjust.tint != 0 {
            out = temperature(out, warmth: adjust.warmth, tint: adjust.tint)
        }
        if adjust.vibrance != 0 {
            out = out.applyingFilter("CIVibrance", parameters: ["inputAmount": adjust.vibrance])
        }
        if adjust.highlights != 0 || adjust.shadows != 0 {
            out = out.applyingFilter("CIHighlightShadowAdjust", parameters: [
                "inputHighlightAmount": 1 + min(0, adjust.highlights),
                "inputShadowAmount": adjust.shadows,
            ])
        }
        if adjust.sharpen > 0 {
            out = out.applyingFilter("CISharpenLuminance", parameters: ["inputSharpness": adjust.sharpen * 1.5])
        }
        if adjust.vignette != 0 {
            out = vignette(out, adjust.vignette * 1.5)
        }
        if adjust.fade > 0 {
            out = lift(out, adjust.fade * 0.2)
        }
        return out.cropped(to: extent)
    }

    // MARK: Effects

    static func apply(_ effect: EffectSetting, to image: CIImage, time: Double) -> CIImage {
        let extent = image.extent
        let amount = Motion.clamp(effect.amount)
        let unit = max(0.25, extent.height / 1080)
        let centre = CIVector(x: extent.midX, y: extent.midY)
        let result: CIImage
        switch effect.id {
        case "blur":
            result = image.clampedToExtent().applyingGaussianBlur(sigma: amount * 30 * unit)
        case "zoomBlur":
            result = image.clampedToExtent().applyingFilter("CIZoomBlur", parameters: ["inputCenter": centre, "inputAmount": amount * 40 * unit])
        case "shake":
            let dx = sin(time * 41) * amount * 0.03 * extent.width
            let dy = cos(time * 33) * amount * 0.03 * extent.height
            result = image.clampedToExtent().transformed(by: CGAffineTransform(translationX: dx, y: dy))
        case "zoomPulse":
            let scale = 1 + amount * 0.15 * abs(sin(time * .pi * 2))
            let t = CGAffineTransform(translationX: -extent.midX, y: -extent.midY)
                .concatenating(CGAffineTransform(scaleX: scale, y: scale))
                .concatenating(CGAffineTransform(translationX: extent.midX, y: extent.midY))
            result = image.clampedToExtent().transformed(by: t)
        case "flash":
            let pulse = max(0, sin(time * .pi * 4))
            result = colorControls(image, brightness: amount * 0.6 * pulse)
        case "rgbSplit":
            let jitter = 0.6 + 0.4 * abs(sin(time * 17))
            result = rgbSplit(image, offset: amount * 24 * unit * jitter)
        case "vhs":
            let split = rgbSplit(colorControls(image, contrast: 1.05, saturation: 0.75), offset: 4 * unit)
            let stripes = CIFilter(name: "CIStripesGenerator", parameters: [
                "inputCenter": CIVector(x: 0, y: 0),
                "inputColor0": CIColor(red: 0, green: 0, blue: 0, alpha: 0.35 * amount),
                "inputColor1": CIColor(red: 0, green: 0, blue: 0, alpha: 0),
                "inputWidth": 2 * unit,
                "inputSharpness": 0.5,
            ])?.outputImage ?? CIImage.empty()
            let lines = stripes
                .transformed(by: CGAffineTransform(rotationAngle: .pi / 2))
                .cropped(to: extent)
            result = lines.composited(over: split)
        case "pixelate":
            result = image.applyingFilter("CIPixellate", parameters: ["inputCenter": centre, "inputScale": max(1, amount * 60 * unit)])
        case "crystallize":
            result = image.clampedToExtent().applyingFilter("CICrystallize", parameters: ["inputCenter": centre, "inputRadius": max(1, amount * 60 * unit)])
        case "comic":
            result = dissolve(image, image.applyingFilter("CIComicEffect"), amount)
        case "edges":
            result = image.applyingFilter("CIEdges", parameters: ["inputIntensity": 1 + amount * 9])
        case "bloom":
            result = image.clampedToExtent().applyingFilter("CIBloom", parameters: ["inputRadius": 10 * unit, "inputIntensity": amount * 2])
        case "posterize":
            result = image.applyingFilter("CIColorPosterize", parameters: ["inputLevels": 2 + (1 - amount) * 14])
        case "kaleidoscope":
            result = image.clampedToExtent().applyingFilter("CIKaleidoscope", parameters: [
                "inputCount": 6,
                "inputCenter": centre,
                "inputAngle": time * 0.4 * amount,
            ])
        case "mirror":
            let half = CGRect(x: extent.minX, y: extent.minY, width: extent.width / 2, height: extent.height)
            let left = image.cropped(to: half)
            let flipped = left.transformed(by: CGAffineTransform(scaleX: -1, y: 1))
                .transformed(by: CGAffineTransform(translationX: extent.minX * 2 + extent.width, y: 0))
            result = flipped.composited(over: image)
        case "twirl":
            result = image.clampedToExtent().applyingFilter("CITwirlDistortion", parameters: [
                "inputCenter": centre,
                "inputRadius": min(extent.width, extent.height) * 0.5,
                "inputAngle": amount * .pi * 2,
            ])
        case "bump":
            result = image.clampedToExtent().applyingFilter("CIBumpDistortion", parameters: [
                "inputCenter": centre,
                "inputRadius": min(extent.width, extent.height) * 0.5,
                "inputScale": amount,
            ])
        case "thermal":
            result = dissolve(image, image.applyingFilter("CIThermal"), amount)
        case "xray":
            result = dissolve(image, image.applyingFilter("CIXRay"), amount)
        case "invert":
            result = dissolve(image, image.applyingFilter("CIColorInvert"), amount)
        default:
            result = image
        }
        return result.cropped(to: extent)
    }

    // MARK: Building blocks

    static func colorControls(_ image: CIImage, brightness: Double = 0, contrast: Double = 1, saturation: Double = 1) -> CIImage {
        image.applyingFilter("CIColorControls", parameters: [
            "inputBrightness": brightness,
            "inputContrast": contrast,
            "inputSaturation": saturation,
        ])
    }

    /// Warmer for positive `warmth`, magenta for positive `tint`.
    static func temperature(_ image: CIImage, warmth: Double, tint: Double = 0) -> CIImage {
        image.applyingFilter("CITemperatureAndTint", parameters: [
            "inputNeutral": CIVector(x: 6500 + warmth * 2500, y: tint * -60),
            "inputTargetNeutral": CIVector(x: 6500, y: 0),
        ])
    }

    static func vignette(_ image: CIImage, _ intensity: Double) -> CIImage {
        image.applyingFilter("CIVignette", parameters: ["inputIntensity": intensity, "inputRadius": 1.6])
    }

    /// Raises the blacks and lowers the whites, for a washed-out look.
    static func lift(_ image: CIImage, _ amount: Double) -> CIImage {
        let scale = 1 - amount
        return image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: scale, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: scale, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: scale, w: 0),
            "inputBiasVector": CIVector(x: amount, y: amount, z: amount, w: 0),
        ])
    }

    static func dissolve(_ from: CIImage, _ to: CIImage, _ amount: Double) -> CIImage {
        from.applyingFilter("CIDissolveTransition", parameters: ["inputTargetImage": to, "inputTime": Motion.clamp(amount)])
    }

    /// Separates red and blue sideways, a "glitch" look.
    static func rgbSplit(_ image: CIImage, offset: CGFloat) -> CIImage {
        func channel(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CIImage {
            image.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: r, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: g, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            ])
        }
        let red = channel(1, 0, 0).transformed(by: CGAffineTransform(translationX: offset, y: 0))
        let green = channel(0, 1, 0)
        let blue = channel(0, 0, 1).transformed(by: CGAffineTransform(translationX: -offset, y: 0))
        return red
            .applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: green])
            .applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: blue])
            .cropped(to: image.extent)
    }
}

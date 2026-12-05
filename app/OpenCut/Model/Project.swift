import CoreGraphics
import Foundation

// MARK: - Basic values

/// A colour with components in 0...1 (sRGB).
struct RGBA: Codable, Sendable, Hashable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double = 1

    static let white = RGBA(r: 1, g: 1, b: 1)
    static let black = RGBA(r: 0, g: 0, b: 0)
    static let clear = RGBA(r: 0, g: 0, b: 0, a: 0)
    static let yellow = RGBA(r: 1, g: 0.86, b: 0.1)
    static let red = RGBA(r: 0.95, g: 0.2, b: 0.25)
    static let green = RGBA(r: 0, g: 0.85, b: 0.2)
    static let blue = RGBA(r: 0.15, g: 0.45, b: 1)
    static let pink = RGBA(r: 1, g: 0.35, b: 0.65)
    static let cyan = RGBA(r: 0.1, g: 0.9, b: 0.95)

    /// The palette offered in colour pickers.
    static let palette: [RGBA] = [
        .white, .black, .yellow, .red, .pink, .blue, .cyan, .green,
        RGBA(r: 1, g: 0.55, b: 0.1), RGBA(r: 0.6, g: 0.3, b: 0.95), RGBA(r: 0.5, g: 0.5, b: 0.5),
    ]

    var cgColor: CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }
}

/// Position, size and rotation of a visual item on the canvas.
/// `x` and `y` move the item's centre by a fraction of the canvas width/height
/// (+x right, +y down); `scale` multiplies the item's fitted size; `rotation` is in
/// degrees, clockwise.
struct Transform: Codable, Sendable, Hashable {
    var x: Double = 0
    var y: Double = 0
    var scale: Double = 1
    var rotation: Double = 0

    static let identity = Transform()
}

/// A crop rectangle in normalised coordinates of the oriented source, top-left origin.
struct Crop: Codable, Sendable, Hashable {
    var x: Double = 0
    var y: Double = 0
    var width: Double = 1
    var height: Double = 1

    var isFull: Bool { x == 0 && y == 0 && width == 1 && height == 1 }
}

/// A transform and opacity pinned to a time, relative to the item's start on the timeline.
struct Keyframe: Codable, Sendable, Hashable, Identifiable {
    var id = UUID()
    var time: Double
    var transform: Transform
    var opacity: Double
    /// How the item moves from this keyframe to the next one. Nil (projects saved before easing
    /// existed) means `.easeInOut`.
    var easing: KeyframeEasing?

    var effectiveEasing: KeyframeEasing { easing ?? .easeInOut }
}

/// The curve of the segment that starts at a keyframe.
enum KeyframeEasing: String, Codable, Sendable, CaseIterable {
    case easeInOut, linear, easeIn, easeOut, hold
}

enum AnimationKind: String, Codable, Sendable, CaseIterable {
    case none, fade, zoomIn, zoomOut, slideLeft, slideRight, slideUp, slideDown, spin, pop, bounce, typewriter
}

struct ItemAnimation: Codable, Sendable, Hashable {
    var kind: AnimationKind = .none
    var duration: Double = 0.5
}

enum ItemBlend: String, Codable, Sendable, CaseIterable {
    case normal, multiply, screen, overlay, darken, lighten, colorDodge, colorBurn, softLight, hardLight, difference, add
}

/// Colour adjustments. Every value is 0 when neutral; most range over -1...1.
struct Adjustments: Codable, Sendable, Hashable {
    var brightness: Double = 0
    var contrast: Double = 0
    var saturation: Double = 0
    var exposure: Double = 0
    var warmth: Double = 0
    var tint: Double = 0
    var vibrance: Double = 0
    var highlights: Double = 0
    var shadows: Double = 0
    var sharpen: Double = 0
    var vignette: Double = 0
    var fade: Double = 0

    var isNeutral: Bool { self == Adjustments() }
}

struct FilterSetting: Codable, Sendable, Hashable {
    var id: String
    var intensity: Double = 1
}

struct EffectSetting: Codable, Sendable, Hashable, Identifiable {
    var id: String
    var amount: Double = 0.5
}

struct ChromaKey: Codable, Sendable, Hashable {
    var color: RGBA = .green
    var tolerance: Double = 0.18
    var softness: Double = 0.08
}

enum MaskKind: String, Codable, Sendable, CaseIterable {
    case circle, rectangle, linear, mirror
}

/// A shape that hides part of a clip. `x`/`y` move its centre (fractions of the picture),
/// `size` is its size (a fraction of the picture), `feather` softens the edge, `rotation` is in degrees.
struct ClipMask: Codable, Sendable, Hashable {
    var kind: MaskKind = .circle
    var x: Double = 0
    var y: Double = 0
    var size: Double = 0.6
    var feather: Double = 0.2
    var rotation: Double = 0
    var invert = false
}

/// A speed shape over a clip's source range (as in "montage" or "hero" in other editors). The
/// clip's `speed` stays its average speed, so its length on the timeline does not change.
enum SpeedCurve: String, Codable, Sendable, CaseIterable {
    case montage, hero, bullet, flashIn, flashOut

    static let steps = 16

    /// Relative speed in each of `steps` equal parts of the source (only the ratios matter).
    var multipliers: [Double] {
        (0 ..< Self.steps).map { index in
            let u = (Double(index) + 0.5) / Double(Self.steps)
            switch self {
            case .montage: return 0.5 + 2.5 * sin(.pi * u)
            case .hero: return 1.5 - 1.2 * exp(-pow((u - 0.5) / 0.12, 2))
            case .bullet: return 3 - 2.8 * exp(-pow((u - 0.5) / 0.18, 2))
            case .flashIn: return 0.3 + 2.7 * u * u
            case .flashOut: return 3 - 2.7 * u * u
            }
        }
    }
}

/// How much to move a frame to steady it, in fractions of its size (x right, y up).
struct Correction: Codable, Sendable, Hashable {
    var x: Float
    var y: Float
}

/// Measured corrections for a clip's source video, one every `1 / rate` seconds from `start`.
struct ClipStabilization: Codable, Sendable, Hashable {
    var start: Double
    var rate: Double
    var zoom: Double
    var corrections: [Correction]

    /// The correction at a time in the source, interpolated; the ends repeat outside the measured range.
    func correction(at sourceTime: Double) -> (x: Double, y: Double) {
        guard let first = corrections.first else { return (0, 0) }
        let position = (sourceTime - start) * rate
        if position <= 0 { return (Double(first.x), Double(first.y)) }
        let index = Int(position)
        guard index + 1 < corrections.count else {
            let last = corrections[corrections.count - 1]
            return (Double(last.x), Double(last.y))
        }
        let t = Float(position - Double(index))
        let a = corrections[index]
        let b = corrections[index + 1]
        return (Double(a.x + (b.x - a.x) * t), Double(a.y + (b.y - a.y) * t))
    }
}

enum TransitionKind: String, Codable, Sendable, CaseIterable {
    case dissolve, fadeBlack, fadeWhite, wipeLeft, wipeRight, wipeUp, wipeDown
    case slideLeft, slideRight, slideUp, slideDown, zoomIn, zoomOut, spin, blur, flash, bars, copyMachine, mod, glitch
}

struct ClipTransition: Codable, Sendable, Hashable {
    var kind: TransitionKind
    var duration: Double = 0.5
}

// MARK: - Media

enum MediaKind: String, Codable, Sendable {
    case video, photo, audio
}

/// A file copied into the project's media folder, with what the app needs to know about it.
struct MediaRef: Codable, Sendable, Hashable {
    /// File name inside the project's `Media` folder.
    var fileName: String
    var kind: MediaKind
    /// Display size (after the source's own orientation), in pixels. 0 for audio.
    var width: Double
    var height: Double
    /// Duration in seconds; 0 for photos.
    var duration: Double
    var hasAudio: Bool
    /// `CGImagePropertyOrientation` raw value that turns the stored pixels upright.
    var orientation: UInt32 = 1
    /// Name shown to the user (the original file name, when known).
    var displayName: String = ""

    var aspect: Double { height > 0 ? width / height : 1 }
}

// MARK: - Items

/// The visual properties every picture on the canvas shares.
protocol VisualItem {
    var transform: Transform { get set }
    var opacity: Double { get set }
    var keyframes: [Keyframe] { get set }
    var animationIn: ItemAnimation { get set }
    var animationOut: ItemAnimation { get set }
    var duration: Double { get }
}

/// A piece of a video or a photo placed on the main track or as an overlay.
struct Clip: Codable, Sendable, Hashable, Identifiable, VisualItem {
    var id = UUID()
    var media: MediaRef
    /// Seconds into the source (always 0 for photos).
    var sourceStart: Double = 0
    /// Seconds of source used (for photos, the time on screen at speed 1).
    var sourceDuration: Double
    var speed: Double = 1
    var speedCurve: SpeedCurve?
    var volume: Double = 1
    var muted = false
    var fadeIn: Double = 0
    var fadeOut: Double = 0

    var crop = Crop()
    /// Quarter turns clockwise.
    var rotationSteps = 0
    var flipH = false
    var flipV = false

    var transform = Transform()
    var opacity: Double = 1
    var blend: ItemBlend = .normal
    var filter: FilterSetting?
    var adjust = Adjustments()
    var effects: [EffectSetting] = []
    var chromaKey: ChromaKey?
    var mask: ClipMask?
    var stabilization: ClipStabilization?
    var removeBackground = false
    /// What "Remover fundo" keeps; nil (and projects saved before the choice existed) means people.
    var cutoutSubject: CutoutSubject?
    /// Points that pick the objects to keep when cutting out objects; nil or empty keeps every object.
    var cutoutPicks: [CutoutPoint]?
    /// Faces hidden by a blur that follows them; nil when off.
    var faceBlur: FaceBlur?
    var animationIn = ItemAnimation()
    var animationOut = ItemAnimation()
    var keyframes: [Keyframe] = []
    /// ClipTransition into the next clip on the main track.
    var transitionOut: ClipTransition?
    /// A gap on the main track: empty time that shows the canvas background. Nil on ordinary clips
    /// (and in projects saved before gaps existed).
    var isGap: Bool?
    /// The clips of a compound clip (a group of main-track clips shown as one). Nil on ordinary
    /// clips and in projects saved before compound clips existed.
    var compound: CompoundContent?

    /// Time on the timeline.
    var duration: Double { sourceDuration / speed }

    var isPhoto: Bool { media.kind == .photo }

    var isGapClip: Bool { isGap == true }

    var isCompound: Bool { compound != nil }

    /// An empty stretch of `duration` seconds for the main track. It has no media file.
    static func gap(duration: Double) -> Clip {
        var clip = Clip(media: MediaRef(fileName: "", kind: .photo, width: 0, height: 0, duration: 0, hasAudio: false),
                        sourceDuration: max(Timeline.minimumDuration, duration))
        clip.isGap = true
        return clip
    }

    /// The source range cut into parts that each play at one speed. Without a curve, one part.
    var speedSlices: [(length: Double, speed: Double)] {
        guard let curve = speedCurve, !isPhoto else { return [(sourceDuration, speed)] }
        let multipliers = curve.multipliers
        let normal = Double(multipliers.count) / multipliers.reduce(0) { $0 + 1 / $1 }
        return multipliers.map { (sourceDuration / Double(multipliers.count), speed * $0 / normal) }
    }

    /// Seconds into the source range reached `local` seconds into the clip on the timeline.
    func sourceOffset(atLocal local: Double) -> Double {
        var remaining = max(0, local)
        var offset = 0.0
        for slice in speedSlices {
            let time = slice.length / slice.speed
            if remaining <= time { return offset + remaining * slice.speed }
            remaining -= time
            offset += slice.length
        }
        return sourceDuration
    }

    var hasAudibleSound: Bool { media.hasAudio && !muted && volume > 0 }

    init(media: MediaRef, sourceStart: Double = 0, sourceDuration: Double) {
        self.media = media
        self.sourceStart = sourceStart
        self.sourceDuration = sourceDuration
    }
}

/// What a compound clip holds: its own main track, played one clip after another.
struct CompoundContent: Codable, Sendable, Hashable {
    var clips: [Clip]
}

enum TextAlign: String, Codable, Sendable, CaseIterable {
    case left, center, right
}

struct TextStyle: Codable, Sendable, Hashable {
    var fontName = "HelveticaNeue-Bold"
    /// Font size as a fraction of the canvas height.
    var size: Double = 0.055
    var color: RGBA = .white
    var strokeColor: RGBA?
    /// Stroke width as a fraction of the font size.
    var strokeWidth: Double = 0.12
    var backgroundColor: RGBA?
    var shadow = false
    var glowColor: RGBA?
    var alignment: TextAlign = .center
    /// Extra spacing between letters, as a fraction of the font size.
    var letterSpacing: Double = 0
}

/// Text, a caption or an emoji sticker.
struct TextItem: Codable, Sendable, Hashable, VisualItem {
    var text: String
    var style = TextStyle()
    var isSticker = false
    var isCaption = false
    var duration: Double = 3
    var transform = Transform()
    var opacity: Double = 1
    var animationIn = ItemAnimation()
    var animationOut = ItemAnimation()
    var keyframes: [Keyframe] = []
    /// Caption words with their times, for karaoke highlighting; nil for ordinary texts.
    var words: [TimedWord]?
    /// Highlight colour of the karaoke effect; nil when it is off.
    var karaoke: RGBA?
}

enum OverlayContent: Codable, Sendable, Hashable {
    case clip(Clip)
    case text(TextItem)
}

/// Something placed freely over the main track: a picture-in-picture clip, text or a sticker.
struct OverlayItem: Codable, Sendable, Hashable, Identifiable {
    var id = UUID()
    /// Start on the timeline, seconds.
    var start: Double
    var content: OverlayContent
    /// Row on the timeline; higher draws on top. Nil in projects saved before layers existed.
    var layer: Int?

    var duration: Double {
        switch content {
        case .clip(let clip): clip.duration
        case .text(let text): text.duration
        }
    }

    var end: Double { start + duration }

    var clip: Clip? {
        get { if case .clip(let c) = content { c } else { nil } }
        set { if let newValue { content = .clip(newValue) } }
    }

    var text: TextItem? {
        get { if case .text(let t) = content { t } else { nil } }
        set { if let newValue { content = .text(newValue) } }
    }

    var visual: any VisualItem {
        switch content {
        case .clip(let c): c
        case .text(let t): t
        }
    }
}

enum AudioRole: String, Codable, Sendable {
    case music, voiceover, extracted, sound
}

/// Sound on its own track: music, a voice-over or audio extracted from a clip.
struct AudioItem: Codable, Sendable, Hashable, Identifiable {
    var id = UUID()
    var media: MediaRef
    var role: AudioRole
    var start: Double
    var sourceStart: Double = 0
    var sourceDuration: Double
    var speed: Double = 1
    var volume: Double = 1
    var fadeIn: Double = 0
    var fadeOut: Double = 0
    /// Lowers this item (music) under other sound; nil is off.
    var ducking: AudioDucking?
    /// Beat times in seconds of the source file, once analysed.
    var beats: [Double]?

    var duration: Double { sourceDuration / speed }
    var end: Double { start + duration }

    /// Beats that fall inside the item, as times on the timeline.
    var timelineBeats: [Double] {
        (beats ?? []).filter { $0 >= sourceStart && $0 <= sourceStart + sourceDuration }
            .map { start + ($0 - sourceStart) / speed }
    }
}

// MARK: - Canvas and export

enum AspectRatio: String, Codable, Sendable, CaseIterable {
    case original, r9x16, r16x9, r1x1, r4x5, r3x4, r4x3, r21x9

    /// width / height, or nil for "original".
    var value: Double? {
        switch self {
        case .original: nil
        case .r9x16: 9.0 / 16
        case .r16x9: 16.0 / 9
        case .r1x1: 1
        case .r4x5: 4.0 / 5
        case .r3x4: 3.0 / 4
        case .r4x3: 4.0 / 3
        case .r21x9: 21.0 / 9
        }
    }

    var label: String {
        switch self {
        case .original: "Original"
        case .r9x16: "9:16"
        case .r16x9: "16:9"
        case .r1x1: "1:1"
        case .r4x5: "4:5"
        case .r3x4: "3:4"
        case .r4x3: "4:3"
        case .r21x9: "21:9"
        }
    }
}

enum CanvasBackground: Codable, Sendable, Hashable {
    case color(RGBA)
    /// The current main clip, scaled to fill and blurred by `amount` (0...1).
    case blur(Double)
}

struct CanvasSettings: Codable, Sendable, Hashable {
    var aspect: AspectRatio = .original
    var background: CanvasBackground = .blur(0.5)
}

enum ExportResolution: Int, Codable, Sendable, CaseIterable {
    case p480 = 480, p720 = 720, p1080 = 1080, p1440 = 1440, p2160 = 2160

    var label: String { self == .p2160 ? "4K" : "\(rawValue)p" }
}

enum VideoCodec: String, Codable, Sendable, CaseIterable {
    case h264, hevc

    var label: String { self == .h264 ? "H.264" : "HEVC (H.265)" }
}

struct ExportSettings: Codable, Sendable, Hashable {
    var resolution: ExportResolution = .p1080
    var frameRate = 30
    var codec: VideoCodec = .h264

    static let frameRates = [24, 25, 30, 50, 60]
}

// MARK: - Project

struct Project: Codable, Sendable, Hashable, Identifiable {
    static let currentVersion = 1

    var version = Project.currentVersion
    var id = UUID()
    var name: String
    var created = Date()
    var modified = Date()
    var canvas = CanvasSettings()
    /// The main track, played one after another.
    var clips: [Clip] = []
    /// Picture-in-picture clips, texts, captions and stickers.
    var overlays: [OverlayItem] = []
    var audio: [AudioItem] = []
    var export = ExportSettings()
    /// Ruler markers in seconds; nil when there are none (keeps old project files readable).
    var markers: [Double]?
    /// Looks imported from `.cube` files (stored in the media folder); nil when there are none.
    var luts: [ImportedLUT]?
    /// Texts of labelled markers (sound markers); nil when there are none.
    var markerLabels: [MarkerLabel]?
    /// Where speech was heard in the project's media files, for ducking under speech; nil until analysed.
    var detectedSpeech: [DetectedSpeech]?

    init(name: String) {
        self.name = name
    }

    /// A copy to start a new project from: new identity and dates, the given name, everything else as is.
    func copy(named name: String) -> Project {
        var result = self
        result.id = UUID()
        result.name = name
        result.created = Date()
        result.modified = Date()
        return result
    }

    var isEmpty: Bool { clips.isEmpty && overlays.isEmpty && audio.isEmpty }

    /// Aspect ratio of the canvas (width / height).
    var canvasAspect: Double {
        if let value = canvas.aspect.value { return value }
        if let first = clips.first, first.media.width > 0, first.media.height > 0 {
            let steps = ((first.rotationSteps % 4) + 4) % 4
            let w = first.media.width * first.crop.width
            let h = first.media.height * first.crop.height
            return steps % 2 == 0 ? w / h : h / w
        }
        return 9.0 / 16
    }

    /// Render size whose short side is `shortSide` pixels, both sides even.
    func renderSize(shortSide: Int) -> CGSize {
        let aspect = canvasAspect
        func even(_ v: Double) -> Double { max(2, (v / 2).rounded() * 2) }
        if aspect >= 1 {
            return CGSize(width: even(Double(shortSide) * aspect), height: Double(shortSide))
        } else {
            return CGSize(width: Double(shortSide), height: even(Double(shortSide) / aspect))
        }
    }
}

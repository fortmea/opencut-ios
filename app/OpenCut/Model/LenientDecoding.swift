import Foundation

// Decoding that survives a project file written by an older version: a key that is missing keeps the
// default declared on the property, instead of making the whole file unreadable. Encoding stays the
// synthesized one. Every stored property of a struct must be listed in its `init(from:)` below;
// `LenientDecodingTests` checks this against the properties the struct really has.

struct LenientKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }
    init(_ string: String) { stringValue = string }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

/// Collects the keys the decoders ask for (tests only; set through `userInfo`).
final class DecodedKeyLog: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Set<String> = []

    func record(_ key: String) {
        lock.lock()
        storage.insert(key)
        lock.unlock()
    }

    var keys: Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

extension CodingUserInfoKey {
    static let decodedKeyLog = CodingUserInfoKey(rawValue: "opencut.decodedKeyLog")!
}

/// The keyed container of one struct, with helpers that keep defaults for missing keys.
struct LenientFields<Root> {
    let container: KeyedDecodingContainer<LenientKey>
    let log: DecodedKeyLog?

    /// A value that must be present.
    func need<T: Decodable>(_ key: String, as type: T.Type = T.self) throws -> T {
        log?.record("\(Root.self).\(key)")
        return try container.decode(T.self, forKey: LenientKey(key))
    }

    /// Replaces the property only when the file has a value for it.
    func fill<T: Decodable>(_ root: inout Root, _ path: WritableKeyPath<Root, T>, _ key: String) throws {
        log?.record("\(Root.self).\(key)")
        if let value = try container.decodeIfPresent(T.self, forKey: LenientKey(key)) {
            root[keyPath: path] = value
        }
    }
}

extension Decoder {
    func lenient<Root>(_ root: Root.Type) throws -> LenientFields<Root> {
        LenientFields(container: try container(keyedBy: LenientKey.self),
                      log: userInfo[.decodedKeyLog] as? DecodedKeyLog)
    }
}

// MARK: - Values

extension RGBA {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(RGBA.self)
        self.init(r: 0, g: 0, b: 0)
        try f.fill(&self, \.r, "r")
        try f.fill(&self, \.g, "g")
        try f.fill(&self, \.b, "b")
        try f.fill(&self, \.a, "a")
    }
}

extension Transform {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(Transform.self)
        self.init()
        try f.fill(&self, \.x, "x")
        try f.fill(&self, \.y, "y")
        try f.fill(&self, \.scale, "scale")
        try f.fill(&self, \.rotation, "rotation")
    }
}

extension Crop {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(Crop.self)
        self.init()
        try f.fill(&self, \.x, "x")
        try f.fill(&self, \.y, "y")
        try f.fill(&self, \.width, "width")
        try f.fill(&self, \.height, "height")
    }
}

extension Keyframe {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(Keyframe.self)
        self.init(time: 0, transform: Transform(), opacity: 1)
        try f.fill(&self, \.id, "id")
        try f.fill(&self, \.time, "time")
        try f.fill(&self, \.transform, "transform")
        try f.fill(&self, \.opacity, "opacity")
        try f.fill(&self, \.easing, "easing")
    }
}

extension ItemAnimation {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(ItemAnimation.self)
        self.init()
        try f.fill(&self, \.kind, "kind")
        try f.fill(&self, \.duration, "duration")
    }
}

extension Adjustments {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(Adjustments.self)
        self.init()
        try f.fill(&self, \.brightness, "brightness")
        try f.fill(&self, \.contrast, "contrast")
        try f.fill(&self, \.saturation, "saturation")
        try f.fill(&self, \.exposure, "exposure")
        try f.fill(&self, \.warmth, "warmth")
        try f.fill(&self, \.tint, "tint")
        try f.fill(&self, \.vibrance, "vibrance")
        try f.fill(&self, \.highlights, "highlights")
        try f.fill(&self, \.shadows, "shadows")
        try f.fill(&self, \.sharpen, "sharpen")
        try f.fill(&self, \.vignette, "vignette")
        try f.fill(&self, \.fade, "fade")
    }
}

extension FilterSetting {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(FilterSetting.self)
        self.init(id: try f.need("id"))
        try f.fill(&self, \.intensity, "intensity")
    }
}

extension EffectSetting {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(EffectSetting.self)
        self.init(id: try f.need("id"))
        try f.fill(&self, \.amount, "amount")
    }
}

extension ChromaKey {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(ChromaKey.self)
        self.init()
        try f.fill(&self, \.color, "color")
        try f.fill(&self, \.tolerance, "tolerance")
        try f.fill(&self, \.softness, "softness")
    }
}

extension ClipMask {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(ClipMask.self)
        self.init()
        try f.fill(&self, \.kind, "kind")
        try f.fill(&self, \.x, "x")
        try f.fill(&self, \.y, "y")
        try f.fill(&self, \.size, "size")
        try f.fill(&self, \.feather, "feather")
        try f.fill(&self, \.rotation, "rotation")
        try f.fill(&self, \.invert, "invert")
    }
}

extension AudioDucking {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(AudioDucking.self)
        self.init()
        // A file without the choice was written when music ducked under all sound.
        trigger = .allSound
        try f.fill(&self, \.amount, "amount")
        try f.fill(&self, \.trigger, "trigger")
        try f.fill(&self, \.detectedSpeech, "detectedSpeech")
    }
}

extension SoundSpan {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(SoundSpan.self)
        self.init(start: 0, end: 0)
        try f.fill(&self, \.start, "start")
        try f.fill(&self, \.end, "end")
    }
}

extension DetectedSpeech {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(DetectedSpeech.self)
        self.init(fileName: try f.need("fileName"))
        try f.fill(&self, \.spans, "spans")
    }
}

extension MarkerLabel {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(MarkerLabel.self)
        self.init(time: try f.need("time"), text: "")
        try f.fill(&self, \.text, "text")
    }
}

extension Correction {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(Correction.self)
        self.init(x: 0, y: 0)
        try f.fill(&self, \.x, "x")
        try f.fill(&self, \.y, "y")
    }
}

extension ClipStabilization {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(ClipStabilization.self)
        self.init(start: 0, rate: 1, zoom: 1, corrections: [])
        try f.fill(&self, \.start, "start")
        try f.fill(&self, \.rate, "rate")
        try f.fill(&self, \.zoom, "zoom")
        try f.fill(&self, \.corrections, "corrections")
    }
}

extension ClipTransition {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(ClipTransition.self)
        self.init(kind: try f.need("kind"))
        try f.fill(&self, \.duration, "duration")
    }
}

extension MediaRef {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(MediaRef.self)
        self.init(fileName: try f.need("fileName"), kind: try f.need("kind"), width: 0, height: 0, duration: 0, hasAudio: false)
        try f.fill(&self, \.width, "width")
        try f.fill(&self, \.height, "height")
        try f.fill(&self, \.duration, "duration")
        try f.fill(&self, \.hasAudio, "hasAudio")
        try f.fill(&self, \.orientation, "orientation")
        try f.fill(&self, \.displayName, "displayName")
    }
}

// MARK: - Items

extension Clip {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(Clip.self)
        self.init(media: try f.need("media"), sourceDuration: try f.need("sourceDuration"))
        try f.fill(&self, \.id, "id")
        try f.fill(&self, \.sourceStart, "sourceStart")
        try f.fill(&self, \.speed, "speed")
        try f.fill(&self, \.speedCurve, "speedCurve")
        try f.fill(&self, \.volume, "volume")
        try f.fill(&self, \.muted, "muted")
        try f.fill(&self, \.fadeIn, "fadeIn")
        try f.fill(&self, \.isGap, "isGap")
        try f.fill(&self, \.compound, "compound")
        try f.fill(&self, \.fadeOut, "fadeOut")
        try f.fill(&self, \.crop, "crop")
        try f.fill(&self, \.rotationSteps, "rotationSteps")
        try f.fill(&self, \.flipH, "flipH")
        try f.fill(&self, \.flipV, "flipV")
        try f.fill(&self, \.transform, "transform")
        try f.fill(&self, \.opacity, "opacity")
        try f.fill(&self, \.blend, "blend")
        try f.fill(&self, \.filter, "filter")
        try f.fill(&self, \.adjust, "adjust")
        try f.fill(&self, \.effects, "effects")
        try f.fill(&self, \.chromaKey, "chromaKey")
        try f.fill(&self, \.mask, "mask")
        try f.fill(&self, \.stabilization, "stabilization")
        try f.fill(&self, \.removeBackground, "removeBackground")
        try f.fill(&self, \.cutoutSubject, "cutoutSubject")
        try f.fill(&self, \.cutoutPicks, "cutoutPicks")
        try f.fill(&self, \.faceBlur, "faceBlur")
        try f.fill(&self, \.animationIn, "animationIn")
        try f.fill(&self, \.animationOut, "animationOut")
        try f.fill(&self, \.keyframes, "keyframes")
        try f.fill(&self, \.transitionOut, "transitionOut")
    }
}

extension CompoundContent {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(CompoundContent.self)
        self.init(clips: try f.need("clips"))
    }
}

extension TextStyle {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(TextStyle.self)
        self.init()
        try f.fill(&self, \.fontName, "fontName")
        try f.fill(&self, \.size, "size")
        try f.fill(&self, \.color, "color")
        try f.fill(&self, \.strokeColor, "strokeColor")
        try f.fill(&self, \.strokeWidth, "strokeWidth")
        try f.fill(&self, \.backgroundColor, "backgroundColor")
        try f.fill(&self, \.shadow, "shadow")
        try f.fill(&self, \.glowColor, "glowColor")
        try f.fill(&self, \.alignment, "alignment")
        try f.fill(&self, \.letterSpacing, "letterSpacing")
    }
}

extension TextItem {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(TextItem.self)
        self.init(text: try f.need("text"))
        try f.fill(&self, \.style, "style")
        try f.fill(&self, \.isSticker, "isSticker")
        try f.fill(&self, \.isCaption, "isCaption")
        try f.fill(&self, \.duration, "duration")
        try f.fill(&self, \.transform, "transform")
        try f.fill(&self, \.opacity, "opacity")
        try f.fill(&self, \.animationIn, "animationIn")
        try f.fill(&self, \.animationOut, "animationOut")
        try f.fill(&self, \.keyframes, "keyframes")
        try f.fill(&self, \.words, "words")
        try f.fill(&self, \.karaoke, "karaoke")
    }
}

extension OverlayItem {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(OverlayItem.self)
        self.init(start: 0, content: try f.need("content"))
        try f.fill(&self, \.id, "id")
        try f.fill(&self, \.start, "start")
        try f.fill(&self, \.layer, "layer")
    }
}

extension AudioItem {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(AudioItem.self)
        self.init(media: try f.need("media"), role: try f.need("role"), start: 0, sourceDuration: try f.need("sourceDuration"))
        try f.fill(&self, \.id, "id")
        try f.fill(&self, \.start, "start")
        try f.fill(&self, \.sourceStart, "sourceStart")
        try f.fill(&self, \.speed, "speed")
        try f.fill(&self, \.volume, "volume")
        try f.fill(&self, \.fadeIn, "fadeIn")
        try f.fill(&self, \.fadeOut, "fadeOut")
        try f.fill(&self, \.beats, "beats")
        try f.fill(&self, \.ducking, "ducking")
    }
}

// MARK: - Canvas, export and project

extension CanvasSettings {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(CanvasSettings.self)
        self.init()
        try f.fill(&self, \.aspect, "aspect")
        try f.fill(&self, \.background, "background")
    }
}

extension ExportSettings {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(ExportSettings.self)
        self.init()
        try f.fill(&self, \.resolution, "resolution")
        try f.fill(&self, \.frameRate, "frameRate")
        try f.fill(&self, \.codec, "codec")
    }
}

extension Project {
    init(from decoder: Decoder) throws {
        let f = try decoder.lenient(Project.self)
        self.init(name: try f.need("name"))
        try f.fill(&self, \.version, "version")
        try f.fill(&self, \.id, "id")
        try f.fill(&self, \.created, "created")
        try f.fill(&self, \.modified, "modified")
        try f.fill(&self, \.canvas, "canvas")
        try f.fill(&self, \.clips, "clips")
        try f.fill(&self, \.overlays, "overlays")
        try f.fill(&self, \.audio, "audio")
        try f.fill(&self, \.export, "export")
        try f.fill(&self, \.markers, "markers")
        try f.fill(&self, \.luts, "luts")
        try f.fill(&self, \.markerLabels, "markerLabels")
        try f.fill(&self, \.detectedSpeech, "detectedSpeech")
    }
}

// MARK: - Schema migration

/// Steps that bring a project read from an older file up to `Project.currentVersion`. Step `n`
/// turns a version `n` project into version `n + 1`. When the file format changes in a way defaults
/// cannot cover, bump `currentVersion` and add the step here.
enum ProjectMigration {
    typealias Step = @Sendable (inout Project) -> Void

    /// No format change so far: version 1 is the only one.
    static let steps: [Int: Step] = [:]

    /// Runs every step from the project's version up to `target`; returns whether anything changed.
    @discardableResult
    static func migrate(_ project: inout Project, steps: [Int: Step] = ProjectMigration.steps,
                        to target: Int = Project.currentVersion) -> Bool {
        guard project.version < target else { return false }
        while project.version < target {
            steps[project.version]?(&project)
            project.version += 1
        }
        return true
    }
}

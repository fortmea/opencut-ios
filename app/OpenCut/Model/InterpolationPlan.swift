import Foundation

// Smooth slow motion (053): the pure parts. Which frames are made and when, the size the interpolation
// model works at, how frames are laid out as tensors, and how the result changes the clip.

/// A frame of the slowed file: an original (`timestep` 0) or one made between two originals (`timestep` in (0, 1)).
struct InterpolatedFrame: Equatable, Sendable {
    /// Seconds from the start of the file.
    var time: Double
    var timestep: Double

    var isOriginal: Bool { timestep == 0 }
}

enum InterpolationPlan {
    /// Frames per original frame: 2×, 4×, 8× (speeds 0.5x, 0.25x, 0.125x).
    static let factors = [2, 4, 8]
    /// The clip speed cannot go below this (the speed panel's minimum).
    static let minimumSpeed = 0.1
    /// Files above this frame rate are refused (an already slowed 240 fps file at 8× would be 1920 fps).
    static let maxOutputFrameRate = 1000.0

    /// The `factor - 1` frames made between originals at `t0` and `t1` (both excluded), evenly spaced.
    static func between(_ t0: Double, _ t1: Double, factor: Int) -> [InterpolatedFrame] {
        guard factor > 1, t1 > t0 else { return [] }
        return (1 ..< factor).map { step in
            let timestep = Double(step) / Double(factor)
            return InterpolatedFrame(time: t0 + (t1 - t0) * timestep, timestep: timestep)
        }
    }

    /// Every frame of the slowed file for originals at `frameTimes` (sorted): each original, then the frames
    /// between it and the next one. The last original has no frames after it.
    static func schedule(frameTimes: [Double], factor: Int) -> [InterpolatedFrame] {
        var frames: [InterpolatedFrame] = []
        for (index, time) in frameTimes.enumerated() {
            frames.append(InterpolatedFrame(time: time, timestep: 0))
            if index + 1 < frameTimes.count {
                frames += between(time, frameTimes[index + 1], factor: factor)
            }
        }
        return frames
    }

    /// Frames in the slowed file for `sourceFrames` originals.
    static func expectedFrameCount(sourceFrames: Int, factor: Int) -> Int {
        guard sourceFrames > 0 else { return 0 }
        return (sourceFrames - 1) * max(1, factor) + 1
    }

    /// Originals in `duration` seconds at `frameRate`.
    static func sourceFrameCount(frameRate: Double, duration: Double) -> Int {
        guard frameRate > 0, duration > 0 else { return 0 }
        return Int((frameRate * duration).rounded())
    }

    static func outputFrameRate(sourceFrameRate: Double, factor: Int) -> Double {
        sourceFrameRate * Double(factor)
    }

    /// The clip's speed after slowing: the file holds `factor` times more frames over the same span.
    static func slowedSpeed(_ speed: Double, factor: Int) -> Double {
        speed / Double(max(1, factor))
    }

    static func canSlow(speed: Double, factor: Int) -> Bool {
        slowedSpeed(speed, factor: factor) >= minimumSpeed - 1e-9
    }

    /// Short label of a factor's speed, e.g. "0.25x".
    static func speedLabel(factor: Int) -> String {
        String(format: "%gx", 1 / Double(max(1, factor)))
    }
}

/// Why the selected clip cannot be slowed smoothly.
enum SlowMotionProblem: Equatable, Sendable {
    case notVideo
    case noModel
    case tooSlow

    var message: String {
        switch self {
        case .notVideo: String(localized: "Selecione um clipe de vídeo.")
        case .noModel: String(localized: "Instale o pacote RIFE em Ajustes → Modelos de IA, na tela de projetos.")
        case .tooSlow: String(localized: "A velocidade mínima é 0,1x. Aumente a velocidade do clipe ou escolha menos quadros.")
        }
    }

    /// nil when `clip` can be slowed by `factor`.
    static func check(clip: Clip?, factor: Int, hasModel: Bool) -> SlowMotionProblem? {
        guard let clip, clip.media.kind == .video, !clip.isCompound, !clip.isGapClip else { return .notVideo }
        guard hasModel else { return .noModel }
        guard InterpolationPlan.canSlow(speed: clip.speed, factor: factor) else { return .tooSlow }
        return nil
    }
}

extension Project {
    /// Puts the slowed file in place of a clip's media. The file covers the clip's old source range from its
    /// time 0 with `factor` times more frames, so the clip plays it `factor` times slower; the sound follows the
    /// speed path (pitch kept). Keyframes stay on the same pictures (`setSpeed`), and the stabilisation and face
    /// tracks, stored in source seconds, move with the new time origin.
    mutating func applySlowMotion(_ id: UUID, media: MediaRef, factor: Int) {
        guard let old = clip(id), !old.isCompound else { return }
        let shift = old.sourceStart
        updateClip(id) { clip in
            clip.media = media
            clip.sourceStart = 0
            if media.duration > 0 { clip.sourceDuration = min(clip.sourceDuration, media.duration) }
            if var stabilization = clip.stabilization {
                stabilization.start -= shift
                clip.stabilization = stabilization
            }
            if var faceBlur = clip.faceBlur {
                faceBlur.faces = faceBlur.faces.map { face in
                    var face = face
                    face.samples = face.samples.map { sample in
                        var sample = sample
                        sample.time -= shift
                        return sample
                    }
                    return face
                }
                clip.faceBlur = faceBlur
            }
        }
        setSpeed(id, InterpolationPlan.slowedSpeed(old.speed, factor: factor))
    }
}

// MARK: - Model size

struct PixelSize: Equatable, Sendable {
    var width: Int
    var height: Int

    var area: Int { width * height }
}

/// The picture sizes an interpolation model accepts for `img0`/`img1` (H and W of `[1, 3, H, W]`).
enum InterpolationShape: Equatable, Sendable {
    /// Any width and height inside the ranges.
    case range(width: ClosedRange<Int>, height: ClosedRange<Int>)
    /// Only these sizes.
    case sizes([PixelSize])
}

/// How a video frame goes into the model: scaled down to `content` when the model cannot take it whole
/// (aspect kept), then padded right and bottom to `tensor`. The result is cropped back to `content`.
struct ProcessingLayout: Equatable, Sendable {
    let frame: PixelSize
    let content: PixelSize
    let tensor: PixelSize

    var needsScaling: Bool { content != frame }
}

enum InterpolationSizing {
    /// RIFE works on multiples of 64.
    static let multiple = 64
    /// Upper bound used when a model says "no limit".
    static let largest = 4096

    static func roundUp(_ value: Int, to multiple: Int = multiple) -> Int {
        guard value > 0 else { return multiple }
        return ((value + multiple - 1) / multiple) * multiple
    }

    static func roundDown(_ value: Int, to multiple: Int = multiple) -> Int {
        (max(0, value) / multiple) * multiple
    }

    /// The layout for a `frame` and what the model accepts; nil when the model accepts nothing usable.
    static func layout(frame: PixelSize, shape: InterpolationShape) -> ProcessingLayout? {
        guard frame.width > 0, frame.height > 0 else { return nil }
        switch shape {
        case .range(let widths, let heights):
            let minW = roundUp(max(1, widths.lowerBound))
            let maxW = roundDown(min(widths.upperBound, largest))
            let minH = roundUp(max(1, heights.lowerBound))
            let maxH = roundDown(min(heights.upperBound, largest))
            guard maxW >= minW, maxH >= minH else { return nil }
            let content = fitted(frame, into: PixelSize(width: maxW, height: maxH))
            let tensor = PixelSize(width: min(maxW, max(minW, roundUp(content.width))),
                                   height: min(maxH, max(minH, roundUp(content.height))))
            return ProcessingLayout(frame: frame, content: content, tensor: tensor)
        case .sizes(let sizes):
            var best: ProcessingLayout?
            for size in sizes where size.width > 0 && size.height > 0 {
                let candidate = ProcessingLayout(frame: frame, content: fitted(frame, into: size), tensor: size)
                guard let current = best else {
                    best = candidate
                    continue
                }
                // The least scaled-down picture first, then the least padding.
                if candidate.content.area > current.content.area
                    || (candidate.content.area == current.content.area && candidate.tensor.area < current.tensor.area) {
                    best = candidate
                }
            }
            return best
        }
    }

    /// `frame` scaled down (never up) to fit inside `box`, aspect kept.
    static func fitted(_ frame: PixelSize, into box: PixelSize) -> PixelSize {
        let scale = min(1, Double(box.width) / Double(frame.width), Double(box.height) / Double(frame.height))
        guard scale < 1 else { return frame }
        return PixelSize(width: min(box.width, max(1, Int((Double(frame.width) * scale).rounded(.down)))),
                         height: min(box.height, max(1, Int((Double(frame.height) * scale).rounded(.down)))))
    }
}

// MARK: - Tensors

/// Element strides of a `[1, 3, H, W]` tensor (the batch stride is not needed).
struct TensorStrides: Equatable, Sendable {
    var channel: Int
    var row: Int
    var column: Int

    /// Packed layout for `width` × `height`.
    static func contiguous(width: Int, height: Int) -> TensorStrides {
        TensorStrides(channel: width * height, row: width, column: 1)
    }
}

/// BGRA pixels to planar RGB floats (0...1) and back.
enum TensorPacking {
    /// Writes a `width` × `height` BGRA8 picture into a `tensor` sized tensor, RGB planes, values 0...1.
    /// The area right of and below the picture repeats its edge pixels (padding the model sees as picture).
    static func pack(bgra: UnsafeRawPointer, bytesPerRow: Int, width: Int, height: Int,
                     into destination: UnsafeMutablePointer<Float>, tensor: PixelSize, strides: TensorStrides) {
        guard width > 0, height > 0 else { return }
        let pixels = bgra.assumingMemoryBound(to: UInt8.self)
        let scale: Float = 1 / 255
        for y in 0 ..< tensor.height {
            let row = pixels + min(y, height - 1) * bytesPerRow
            let red = destination + y * strides.row
            let green = red + strides.channel
            let blue = green + strides.channel
            for x in 0 ..< tensor.width {
                let pixel = row + min(x, width - 1) * 4
                let column = x * strides.column
                blue[column] = Float(pixel[0]) * scale
                green[column] = Float(pixel[1]) * scale
                red[column] = Float(pixel[2]) * scale
            }
        }
    }

    /// Writes the top-left `width` × `height` of a Float32 RGB tensor into BGRA8 pixels (alpha 255).
    static func unpack(_ source: UnsafePointer<Float>, strides: TensorStrides,
                       into bgra: UnsafeMutableRawPointer, bytesPerRow: Int, width: Int, height: Int) {
        unpack(source, strides: strides, into: bgra, bytesPerRow: bytesPerRow, width: width, height: height) { $0 }
    }

    /// The same for a Float16 tensor (raw half-precision bits).
    static func unpack(halfBits source: UnsafePointer<UInt16>, strides: TensorStrides,
                       into bgra: UnsafeMutableRawPointer, bytesPerRow: Int, width: Int, height: Int) {
        unpack(source, strides: strides, into: bgra, bytesPerRow: bytesPerRow, width: width, height: height) {
            HalfFloat.float(fromBits: $0)
        }
    }

    private static func unpack<Element>(_ source: UnsafePointer<Element>, strides: TensorStrides,
                                        into bgra: UnsafeMutableRawPointer, bytesPerRow: Int, width: Int, height: Int,
                                        convert: (Element) -> Float) {
        let pixels = bgra.assumingMemoryBound(to: UInt8.self)
        for y in 0 ..< height {
            let row = pixels + y * bytesPerRow
            let red = source + y * strides.row
            let green = red + strides.channel
            let blue = green + strides.channel
            for x in 0 ..< width {
                let column = x * strides.column
                let pixel = row + x * 4
                pixel[0] = byte(convert(blue[column]))
                pixel[1] = byte(convert(green[column]))
                pixel[2] = byte(convert(red[column]))
                pixel[3] = 255
            }
        }
    }

    /// 0...1 to 0...255, clamped (NaN gives 0).
    static func byte(_ value: Float) -> UInt8 {
        guard value > 0 else { return 0 }
        guard value < 1 else { return 255 }
        return UInt8((value * 255).rounded())
    }
}

/// IEEE 754 half precision, decoded without the `Float16` type (not available on every simulator architecture).
enum HalfFloat {
    static func float(fromBits bits: UInt16) -> Float {
        let sign = UInt32(bits & 0x8000) << 16
        let exponent = UInt32((bits >> 10) & 0x1F)
        let mantissa = UInt32(bits & 0x03FF)
        if exponent == 0 {
            // Zero or subnormal: mantissa × 2^-24.
            let magnitude = Float(mantissa) * Float(bitPattern: 0x3380_0000)
            return sign == 0 ? magnitude : -magnitude
        }
        if exponent == 31 {
            return Float(bitPattern: sign | 0x7F80_0000 | (mantissa << 13))
        }
        return Float(bitPattern: sign | ((exponent + 112) << 23) | (mantissa << 13))
    }
}

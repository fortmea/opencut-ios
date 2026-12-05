import CoreImage
import CoreML
import CoreVideo
import Foundation

enum FrameInterpolationError: LocalizedError {
    case unsupportedModel
    case failed

    var errorDescription: String? {
        switch self {
        case .unsupportedModel: String(localized: "O pacote de modelo não é compatível com câmera lenta suave.")
        case .failed: String(localized: "Não foi possível criar os quadros intermediários.")
        }
    }
}

/// Makes the frames between two video frames with an installed `frameInterpolation` model pack
/// (I/O contract in `specs/pipeline/2026-12-08/00-charter.md`). The tensor layout and the size choice
/// are pure (`InterpolationPlan.swift`); this wrapper only talks to Core ML and Core Video.
/// One instance is used by one render at a time.
final class FrameInterpolator: @unchecked Sendable {
    let layout: ProcessingLayout
    private let model: MLModel
    private let context = CIContext(options: [.cacheIntermediates: false, .name: "OpenCut.FrameInterpolator"])

    /// Loads the compiled model and chooses the size it works at for `frame`-sized pictures.
    init(model installed: InstalledModel, frame: PixelSize) throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .all
        let loaded = try MLModel(contentsOf: installed.compiledURL, configuration: configuration)
        let inputs = loaded.modelDescription.inputDescriptionsByName
        guard let image = inputs["img0"]?.multiArrayConstraint, inputs["img1"] != nil, inputs["timestep"] != nil,
              loaded.modelDescription.outputDescriptionsByName["output"] != nil,
              let layout = InterpolationSizing.layout(frame: frame, shape: FrameInterpolator.shape(of: image))
        else { throw FrameInterpolationError.unsupportedModel }
        model = loaded
        self.layout = layout
    }

    /// What `img0` accepts, read from the model description.
    static func shape(of constraint: MLMultiArrayConstraint) -> InterpolationShape {
        let shapeConstraint = constraint.shapeConstraint
        switch shapeConstraint.type {
        case .range:
            let ranges = shapeConstraint.sizeRangeForDimension.map { $0.rangeValue }
            if ranges.count == 4 {
                return .range(width: bounds(ranges[3]), height: bounds(ranges[2]))
            }
        case .enumerated:
            let sizes = shapeConstraint.enumeratedShapes.compactMap { dims -> PixelSize? in
                guard dims.count == 4 else { return nil }
                return PixelSize(width: dims[3].intValue, height: dims[2].intValue)
            }
            if !sizes.isEmpty { return .sizes(sizes) }
        case .unspecified:
            break
        @unknown default:
            break
        }
        let dims = constraint.shape.map { $0.intValue }
        if dims.count == 4, dims[2] > 0, dims[3] > 0 {
            return .sizes([PixelSize(width: dims[3], height: dims[2])])
        }
        return .range(width: 64 ... 2048, height: 64 ... 2048)
    }

    /// An `NSRange` of sizes as a closed range; a huge length means "no limit".
    private static func bounds(_ range: NSRange) -> ClosedRange<Int> {
        let lower = max(1, range.location)
        let upper = range.length >= InterpolationSizing.largest ? InterpolationSizing.largest
            : max(lower, range.location + range.length)
        return lower ... upper
    }

    /// The frames between `first` and `second` at each timestep (0 < t < 1), as BGRA buffers from `pool`.
    func interpolate(_ first: CVPixelBuffer, _ second: CVPixelBuffer, timesteps: [Double],
                     pool: CVPixelBufferPool) throws -> [CVPixelBuffer] {
        guard !timesteps.isEmpty else { return [] }
        let img0 = try tensor(from: first)
        let img1 = try tensor(from: second)
        var frames: [CVPixelBuffer] = []
        for timestep in timesteps {
            try Task.checkCancellation()
            let time = try MLMultiArray(shape: [1], dataType: .float32)
            time[0] = NSNumber(value: Float(timestep))
            let input = try MLDictionaryFeatureProvider(dictionary: [
                "img0": MLFeatureValue(multiArray: img0),
                "img1": MLFeatureValue(multiArray: img1),
                "timestep": MLFeatureValue(multiArray: time),
            ])
            let result = try model.prediction(from: input)
            guard let output = result.featureValue(for: "output")?.multiArrayValue else { throw FrameInterpolationError.failed }
            let frame = try picture(from: output, pool: pool)
            frames.append(frame)
        }
        return frames
    }

    // MARK: Pictures and tensors

    private func tensor(from buffer: CVPixelBuffer) throws -> MLMultiArray {
        let source = try layout.needsScaling ? scaled(buffer, to: layout.content) : buffer
        let tensor = layout.tensor
        let array = try MLMultiArray(shape: [1, 3, NSNumber(value: tensor.height), NSNumber(value: tensor.width)],
                                     dataType: .float32)
        CVPixelBufferLockBaseAddress(source, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(source, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(source) else { throw FrameInterpolationError.failed }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(source)
        let width = min(CVPixelBufferGetWidth(source), layout.content.width)
        let height = min(CVPixelBufferGetHeight(source), layout.content.height)
        array.withUnsafeMutableBytes { bytes, strides in
            guard let destination = bytes.baseAddress?.assumingMemoryBound(to: Float.self), strides.count == 4 else { return }
            TensorPacking.pack(bgra: UnsafeRawPointer(base), bytesPerRow: bytesPerRow, width: width, height: height,
                               into: destination, tensor: tensor,
                               strides: TensorStrides(channel: strides[1], row: strides[2], column: strides[3]))
        }
        return array
    }

    private func picture(from output: MLMultiArray, pool: CVPixelBufferPool) throws -> CVPixelBuffer {
        let content = layout.content
        let target = try buffer(width: content.width, height: content.height, pool: layout.needsScaling ? nil : pool)
        CVPixelBufferLockBaseAddress(target, [])
        guard let base = CVPixelBufferGetBaseAddress(target) else {
            CVPixelBufferUnlockBaseAddress(target, [])
            throw FrameInterpolationError.failed
        }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(target)
        let width = min(CVPixelBufferGetWidth(target), content.width)
        let height = min(CVPixelBufferGetHeight(target), content.height)
        let dataType = output.dataType
        var written = false
        output.withUnsafeBytes { bytes in
            let strides = output.strides.map { $0.intValue }
            guard strides.count == 4, let raw = bytes.baseAddress else { return }
            let tensorStrides = TensorStrides(channel: strides[1], row: strides[2], column: strides[3])
            switch dataType {
            case .float32:
                TensorPacking.unpack(raw.assumingMemoryBound(to: Float.self), strides: tensorStrides,
                                     into: base, bytesPerRow: bytesPerRow, width: width, height: height)
                written = true
            case .float16:
                TensorPacking.unpack(halfBits: raw.assumingMemoryBound(to: UInt16.self), strides: tensorStrides,
                                     into: base, bytesPerRow: bytesPerRow, width: width, height: height)
                written = true
            default:
                break
            }
        }
        CVPixelBufferUnlockBaseAddress(target, [])
        guard written else { throw FrameInterpolationError.unsupportedModel }
        guard layout.needsScaling else { return target }
        let frame = try buffer(width: layout.frame.width, height: layout.frame.height, pool: pool)
        render(CIImage(cvPixelBuffer: target), into: frame, size: layout.frame)
        return frame
    }

    /// `buffer` scaled to `size` (BGRA).
    private func scaled(_ buffer: CVPixelBuffer, to size: PixelSize) throws -> CVPixelBuffer {
        let target = try self.buffer(width: size.width, height: size.height, pool: nil)
        render(CIImage(cvPixelBuffer: buffer), into: target, size: size)
        return target
    }

    private func render(_ image: CIImage, into target: CVPixelBuffer, size: PixelSize) {
        let extent = image.extent
        guard extent.width > 0, extent.height > 0 else { return }
        let scaled = image.transformed(by: CGAffineTransform(scaleX: CGFloat(size.width) / extent.width,
                                                             y: CGFloat(size.height) / extent.height))
        context.render(scaled, to: target)
    }

    private func buffer(width: Int, height: Int, pool: CVPixelBufferPool?) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        if let pool {
            CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer)
        } else {
            let attributes: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
            CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
                                attributes as CFDictionary, &buffer)
        }
        guard let buffer else { throw FrameInterpolationError.failed }
        return buffer
    }
}

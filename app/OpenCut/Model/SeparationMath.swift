import Foundation

/// The pure arithmetic of source separation, ported from demucs (`specs/055-separation-packs/spec.md`).
enum SeparationMath {
    /// Mean and unbiased standard deviation (`torch.std`, divisor n − 1) over all values, accumulated in Double.
    /// demucs uses them for the track normalisation (`separate.py`) and for the model inputs (`htdemucs.py`
    /// `forward`: `x.mean(...)`, `x.std(...)`). torch answers NaN for fewer than two values; this answers a std of 0
    /// (and a mean of 0 for no value), so the caller's `/ (1e-5 + std)` stays finite.
    static func meanStd(_ values: [Float]) -> (mean: Float, std: Float) {
        guard !values.isEmpty else { return (0, 0) }
        var sum = 0.0
        for value in values { sum += Double(value) }
        let mean = sum / Double(values.count)
        guard values.count > 1 else { return (Float(mean), 0) }
        var squares = 0.0
        for value in values {
            let delta = Double(value) - mean
            squares += delta * delta
        }
        return (Float(mean), Float((squares / Double(values.count - 1)).squareRoot()))
    }

    /// Chunk starts of demucs `apply_model` (`apply.py`): `stride = int((1 - overlap) * segment_length)`,
    /// `offsets = range(0, length, stride)`. Each chunk is `TensorChunk(mix, offset, segment_length)`, so the last
    /// one may run past the end (the caller zero-pads it to `segment` and crops the output).
    static func chunkStarts(length: Int, segment: Int, overlap: Double) -> [Int] {
        guard length > 0, segment > 0 else { return [] }
        // Python's int() truncates toward zero, as Int(_: Double) does.
        let stride = max(1, Int((1 - overlap) * Double(segment)))
        return Array(Swift.stride(from: 0, to: length, by: stride))
    }

    /// The chunk weights of demucs `apply_model` (`apply.py`):
    /// `weight = cat(arange(1, segment // 2 + 1), arange(segment - segment // 2, 0, -1))`,
    /// `weight = (weight / weight.max()) ** transition_power` with transition_power 1. The caller sums
    /// `weight * chunk` into the output and divides by the summed weights (`sum_weight`).
    static func weights(segment: Int) -> [Float] {
        guard segment > 0 else { return [] }
        let half = segment / 2
        let peak = Float(max(half, segment - half))
        var weights = [Float]()
        weights.reserveCapacity(segment)
        if half >= 1 {
            for value in 1...half { weights.append(Float(value) / peak) }
        }
        for value in stride(from: segment - half, to: 0, by: -1) { weights.append(Float(value) / peak) }
        return weights
    }
}

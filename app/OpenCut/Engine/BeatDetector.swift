import AVFoundation

/// Finds beats in a piece of music from the rise of its energy, on the device.
enum BeatDetector {
    /// Beat times in seconds from the start of the file.
    static func beats(in url: URL) async throws -> [Double] {
        try await Task.detached(priority: .userInitiated) {
            let decoded = FileManager.default.temporaryDirectory.appendingPathComponent("beats-\(UUID().uuidString).caf")
            defer { try? FileManager.default.removeItem(at: decoded) }
            try await AudioEffects.decode(url, to: decoded)
            let file = try AVAudioFile(forReading: decoded)
            let hop = 441 // 10 ms
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(hop)) else {
                throw MediaError.unreadable
            }
            var energy: [Float] = []
            while file.framePosition < file.length {
                try file.read(into: buffer, frameCount: AVAudioFrameCount(hop))
                guard buffer.frameLength > 0, let samples = buffer.floatChannelData?[0] else { break }
                var sum: Float = 0
                for index in 0 ..< Int(buffer.frameLength) { sum += samples[index] * samples[index] }
                energy.append((sum / Float(buffer.frameLength)).squareRoot())
            }
            return peaks(inEnergy: energy, hop: 0.01)
        }.value
    }

    /// Onsets: places where the energy jumps above its local average, at least 0.25 s apart.
    static func peaks(inEnergy energy: [Float], hop: Double) -> [Double] {
        guard energy.count > 8 else { return [] }
        // Positive change, so only rises count.
        var flux = [Float](repeating: 0, count: energy.count)
        for index in 1 ..< energy.count { flux[index] = max(0, energy[index] - energy[index - 1]) }
        let radius = 40 // 0.4 s each side
        var result: [Double] = []
        var last = -Double.infinity
        for index in 1 ..< flux.count - 1 where flux[index] >= flux[index - 1] && flux[index] > flux[index + 1] {
            let from = max(0, index - radius)
            let to = min(flux.count, index + radius)
            let window = flux[from ..< to]
            let mean = window.reduce(0, +) / Float(window.count)
            let time = Double(index) * hop
            if flux[index] > mean * 2.2, flux[index] > 0.003, time - last >= 0.25 {
                result.append(time)
                last = time
            }
        }
        return result
    }
}

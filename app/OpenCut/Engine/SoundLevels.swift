import AVFoundation

/// Reads how loud a sound file is over time, for finding silences.
enum SoundLevels {
    /// RMS level of every `window` seconds of an audio file (channels mixed), read in chunks so
    /// long timelines do not fill the memory. Runs off the main actor; stops when the task is
    /// cancelled.
    static func levels(in url: URL, window: Double) async throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let channelCount = Int(format.channelCount)
        let capacity: AVAudioFrameCount = 65_536
        guard channelCount > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return [] }
        var meter = LevelMeter(sampleRate: format.sampleRate, window: window)
        var mixed = [Float](repeating: 0, count: Int(capacity))
        while file.framePosition < file.length {
            try Task.checkCancellation()
            try file.read(into: buffer, frameCount: capacity)
            let count = Int(buffer.frameLength)
            guard count > 0, let channels = buffer.floatChannelData else { break }
            for frame in 0 ..< count {
                var sum: Float = 0
                for channel in 0 ..< channelCount { sum += channels[channel][frame] }
                mixed[frame] = sum / Float(channelCount)
            }
            meter.add(mixed[0 ..< count])
        }
        meter.finish()
        return meter.levels
    }
}

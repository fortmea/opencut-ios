import AVFoundation

enum VoiceEffect: String, CaseIterable, Identifiable, Sendable {
    case noiseReduction, chipmunk, deep, robot, echo, hall, telephone

    var id: String { rawValue }

    var label: String {
        switch self {
        case .noiseReduction: "Reduzir ruído"
        case .chipmunk: "Agudo"
        case .deep: "Grave"
        case .robot: "Robô"
        case .echo: "Eco"
        case .hall: "Salão"
        case .telephone: "Telefone"
        }
    }

    var symbol: String {
        switch self {
        case .noiseReduction: "waveform.badge.minus"
        case .chipmunk: "hare"
        case .deep: "tortoise"
        case .robot: "cpu"
        case .echo: "dot.radiowaves.left.and.right"
        case .hall: "building.columns"
        case .telephone: "phone"
        }
    }
}

/// Voice effects and noise reduction, rendered offline with `AVAudioEngine`. The result is a new
/// file with the same length as the source, so an item's source range stays valid.
enum AudioEffects {
    static let sampleRate = 44_100.0

    static func process(_ source: URL, effect: VoiceEffect, to target: URL) async throws {
        try await Task.detached(priority: .userInitiated) {
            let decoded = FileManager.default.temporaryDirectory.appendingPathComponent("decoded-\(UUID().uuidString).caf")
            defer { try? FileManager.default.removeItem(at: decoded) }
            try await decode(source, to: decoded)
            if effect == .noiseReduction {
                let gated = FileManager.default.temporaryDirectory.appendingPathComponent("gated-\(UUID().uuidString).caf")
                defer { try? FileManager.default.removeItem(at: gated) }
                try gate(decoded, to: gated)
                try render(gated, effect: effect, to: target)
            } else {
                try render(decoded, effect: effect, to: target)
            }
        }.value
    }

    // MARK: Decoding

    /// Reads the first audio track of any media file as 44.1 kHz stereo float PCM.
    static func decode(_ source: URL, to target: URL) async throws {
        let asset = AVURLAsset(url: source)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw MediaError.unreadable }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 2,
        ])
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? MediaError.unreadable }
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 2, interleaved: false) else {
            throw MediaError.unreadable
        }
        let file = try AVAudioFile(forWriting: target, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        while let sample = output.copyNextSampleBuffer() {
            let frames = AVAudioFrameCount(CMSampleBufferGetNumSamples(sample))
            guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { continue }
            buffer.frameLength = frames
            // The reader delivers interleaved samples; split them into the two channels.
            var block: CMBlockBuffer?
            var list = AudioBufferList()
            var size = 0
            let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
                sample, bufferListSizeNeededOut: &size, bufferListOut: &list, bufferListSize: MemoryLayout<AudioBufferList>.size,
                blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: &block)
            guard status == noErr, let data = list.mBuffers.mData?.assumingMemoryBound(to: Float.self),
                  let left = buffer.floatChannelData?[0], let right = buffer.floatChannelData?[1] else { continue }
            for index in 0 ..< Int(frames) {
                left[index] = data[index * 2]
                right[index] = data[index * 2 + 1]
            }
            try file.write(from: buffer)
        }
        if reader.status == .failed { throw reader.error ?? MediaError.unreadable }
    }

    // MARK: Noise gate

    /// Lowers the parts quieter than the noise floor (the quietest tenth of the file) by a lot,
    /// with smooth gain changes.
    static func gate(_ source: URL, to target: URL) throws {
        let input = try AVAudioFile(forReading: source)
        let format = input.processingFormat
        let window = Int(format.sampleRate * 0.02)
        var levels: [Float] = []
        let chunk = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(window))!
        while input.framePosition < input.length {
            try input.read(into: chunk, frameCount: AVAudioFrameCount(window))
            guard chunk.frameLength > 0 else { break }
            levels.append(rms(chunk))
        }
        guard !levels.isEmpty else { throw MediaError.unreadable }
        let floor = levels.sorted()[levels.count / 10]
        let threshold = max(floor * 2.5, 0.002)
        let output = try AVAudioFile(forWriting: target, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        input.framePosition = 0
        var gain: Float = 1
        for level in levels {
            try input.read(into: chunk, frameCount: AVAudioFrameCount(window))
            let wanted: Float = level < threshold ? 0.08 : 1
            // Open fast, close slowly.
            gain += (wanted - gain) * (wanted > gain ? 0.6 : 0.15)
            for channel in 0 ..< Int(format.channelCount) {
                guard let samples = chunk.floatChannelData?[channel] else { continue }
                for index in 0 ..< Int(chunk.frameLength) { samples[index] *= gain }
            }
            try output.write(from: chunk)
        }
    }

    private static func rms(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for index in 0 ..< Int(buffer.frameLength) { sum += samples[index] * samples[index] }
        return (sum / Float(buffer.frameLength)).squareRoot()
    }

    // MARK: Effects

    static func render(_ source: URL, effect: VoiceEffect, to target: URL) throws {
        let input = try AVAudioFile(forReading: source)
        let format = input.processingFormat
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        var chain: [AVAudioNode] = [player]
        for node in nodes(for: effect) {
            engine.attach(node)
            chain.append(node)
        }
        chain.append(engine.mainMixerNode)
        for index in 0 ..< chain.count - 1 {
            engine.connect(chain[index], to: chain[index + 1], format: format)
        }
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        try engine.start()
        player.scheduleFile(input, at: nil)
        player.play()
        let output = try AVAudioFile(forWriting: target, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: engine.manualRenderingMaximumFrameCount)!
        while engine.manualRenderingSampleTime < input.length {
            let remaining = input.length - engine.manualRenderingSampleTime
            let count = AVAudioFrameCount(min(Int64(buffer.frameCapacity), remaining))
            switch try engine.renderOffline(count, to: buffer) {
            case .success: try output.write(from: buffer)
            case .insufficientDataFromInputNode, .cannotDoInCurrentContext: continue
            case .error: throw MediaError.unreadable
            @unknown default: throw MediaError.unreadable
            }
        }
        player.stop()
        engine.stop()
    }

    private static func nodes(for effect: VoiceEffect) -> [AVAudioNode] {
        switch effect {
        case .noiseReduction:
            let eq = AVAudioUnitEQ(numberOfBands: 1)
            eq.bands[0].filterType = .highPass
            eq.bands[0].frequency = 90
            eq.bands[0].bypass = false
            return [eq]
        case .chipmunk:
            let pitch = AVAudioUnitTimePitch()
            pitch.pitch = 800
            return [pitch]
        case .deep:
            let pitch = AVAudioUnitTimePitch()
            pitch.pitch = -600
            return [pitch]
        case .robot:
            let delay = AVAudioUnitDelay()
            delay.delayTime = 0.012
            delay.feedback = 70
            delay.wetDryMix = 55
            let distortion = AVAudioUnitDistortion()
            distortion.loadFactoryPreset(.speechCosmicInterference)
            distortion.wetDryMix = 15
            return [delay, distortion]
        case .echo:
            let delay = AVAudioUnitDelay()
            delay.delayTime = 0.3
            delay.feedback = 35
            delay.wetDryMix = 40
            return [delay]
        case .hall:
            let reverb = AVAudioUnitReverb()
            reverb.loadFactoryPreset(.largeHall)
            reverb.wetDryMix = 45
            return [reverb]
        case .telephone:
            let eq = AVAudioUnitEQ(numberOfBands: 2)
            eq.bands[0].filterType = .highPass
            eq.bands[0].frequency = 400
            eq.bands[0].bypass = false
            eq.bands[1].filterType = .lowPass
            eq.bands[1].frequency = 3400
            eq.bands[1].bypass = false
            return [eq]
        }
    }
}

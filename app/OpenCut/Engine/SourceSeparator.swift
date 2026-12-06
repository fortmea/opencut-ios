import AVFoundation
import CoreML
import Foundation

enum SourceSeparationError: LocalizedError, Equatable {
    case unsupportedModel
    case noSound
    case tooLong
    case failed

    var errorDescription: String? {
        switch self {
        case .unsupportedModel: String(localized: "O pacote de modelo não é compatível com Separar voz.")
        case .noSound: String(localized: "Este item não tem som para separar.")
        case .tooLong: String(localized: "Separar voz aceita até 20 minutos de som por vez. Divida o item e separe as partes.")
        case .failed: String(localized: "Não foi possível separar a voz.")
        }
    }
}

/// The files "Separar voz" wrote (nil for the part the user did not ask for).
struct SeparatedFiles: Sendable, Equatable {
    var voice: MediaRef?
    var music: MediaRef?
}

/// Separates the voice of a sound from the rest with the installed `sourceSeparation` model pack (Demucs, 056; I/O
/// contract in `specs/pipeline/2026-12-09/00-charter.md`). The STFT and every normalisation run here in fp32
/// (`DemucsSpectrogram`, `SeparationMath`); the model only maps normalised chunks to normalised stems. Only the vocals
/// stem is kept: voice = vocals, music = mix − vocals.
///
/// Memory stays constant whatever the length: a first pass decodes the source range only to measure the track
/// normalisation (mean and std of the mid signal); the second pass decodes it again and keeps just the samples the next
/// chunk's window needs (a short last chunk's window reaches up to half a segment back, as demucs pads it with the
/// neighbouring samples) plus the overlap-add sums of the vocals, writing finished samples to the AAC files as it goes.
/// One instance is used by one job at a time.
final class SourceSeparator: @unchecked Sendable {
    let parameters: SeparationParameters
    private let model: MLModel
    private let spectrogram: DemucsSpectrogram

    init(model installed: InstalledModel) throws {
        guard installed.manifest.kind == .sourceSeparation, let parameters = installed.manifest.separation,
              parameters.stems.contains("vocals"), parameters.segment > 0, parameters.nfft > 0, parameters.hop > 0
        else { throw SourceSeparationError.unsupportedModel }
        let configuration = MLModelConfiguration()
        // The transformer in the middle of HTDemucs maps badly to the Neural Engine and its fp16 overflows there.
        configuration.computeUnits = .cpuAndGPU
        let loaded = try MLModel(contentsOf: installed.compiledURL, configuration: configuration)
        let inputs = loaded.modelDescription.inputDescriptionsByName
        let outputs = loaded.modelDescription.outputDescriptionsByName
        guard inputs["spec"] != nil, inputs["wave"] != nil, outputs["spec_out"] != nil, outputs["wave_out"] != nil else {
            throw SourceSeparationError.unsupportedModel
        }
        model = loaded
        self.parameters = parameters
        spectrogram = DemucsSpectrogram(nfft: parameters.nfft, hop: parameters.hop)
    }

    // MARK: One chunk

    /// The vocals stem of one chunk. `left` and `right` hold `segment` track-normalised samples (zero-padded at the
    /// end of the track); the result is in the same domain, `segment` samples per channel.
    func vocals(left: [Float], right: [Float]) throws -> (left: [Float], right: [Float]) {
        let bins = parameters.bins
        let frames = parameters.frames
        let segment = parameters.segment
        guard left.count == segment, right.count == segment else { throw SourceSeparationError.failed }
        let leftSpec = spectrogram.forward(left)
        let rightSpec = spectrogram.forward(right)
        let planes = [leftSpec.re, leftSpec.im, rightSpec.re, rightSpec.im]
        guard planes.allSatisfy({ $0.count == bins * frames }) else { throw SourceSeparationError.unsupportedModel }

        // Normalisations of HTDemucs.forward, done here in fp32.
        let specStats = SeparationMath.meanStd(planes.flatMap { $0 })
        let waveStats = SeparationMath.meanStd(left + right)
        let spec = try MLMultiArray(shape: [1, 4, NSNumber(value: bins), NSNumber(value: frames)], dataType: .float32)
        let specScale = 1 / (1e-5 + specStats.std)
        spec.withUnsafeMutableBytes { bytes, strides in
            guard strides.count == 4, let destination = bytes.baseAddress?.assumingMemoryBound(to: Float.self) else { return }
            for (channel, plane) in planes.enumerated() {
                for bin in 0 ..< bins {
                    let row = destination + channel * strides[1] + bin * strides[2]
                    for frame in 0 ..< frames {
                        row[frame * strides[3]] = (plane[bin * frames + frame] - specStats.mean) * specScale
                    }
                }
            }
        }
        let wave = try MLMultiArray(shape: [1, 2, NSNumber(value: segment)], dataType: .float32)
        let waveScale = 1 / (1e-5 + waveStats.std)
        wave.withUnsafeMutableBytes { bytes, strides in
            guard strides.count == 3, let destination = bytes.baseAddress?.assumingMemoryBound(to: Float.self) else { return }
            for (channel, samples) in [left, right].enumerated() {
                let row = destination + channel * strides[1]
                for index in 0 ..< segment {
                    row[index * strides[2]] = (samples[index] - waveStats.mean) * waveScale
                }
            }
        }

        let input = try MLDictionaryFeatureProvider(dictionary: [
            "spec": MLFeatureValue(multiArray: spec),
            "wave": MLFeatureValue(multiArray: wave),
        ])
        let result = try model.prediction(from: input)
        guard let specOut = result.featureValue(for: "spec_out")?.multiArrayValue,
              let waveOut = result.featureValue(for: "wave_out")?.multiArrayValue else { throw SourceSeparationError.failed }

        let stem = parameters.vocalsIndex
        let specShape = specOut.shape.map { $0.intValue }
        let waveShape = waveOut.shape.map { $0.intValue }
        guard specShape.count == 4, specShape[1] >= 4 * (stem + 1), specShape[2] == bins, specShape[3] == frames,
              waveShape.count == 3, waveShape[1] >= 2 * (stem + 1), waveShape[2] == segment
        else { throw SourceSeparationError.unsupportedModel }

        func spectral(_ offset: Int) throws -> [Float] {
            try SeparationMixing.denormalise(Self.channel(specOut, 4 * stem + offset), mean: specStats.mean, std: specStats.std)
        }
        func temporal(_ offset: Int) throws -> [Float] {
            try SeparationMixing.denormalise(Self.channel(waveOut, 2 * stem + offset), mean: waveStats.mean, std: waveStats.std)
        }
        let leftSpectral = try spectrogram.inverse(re: spectral(0), im: spectral(1), length: segment)
        let rightSpectral = try spectrogram.inverse(re: spectral(2), im: spectral(3), length: segment)
        let leftTemporal = try temporal(0)
        let rightTemporal = try temporal(1)
        guard leftSpectral.count == segment, rightSpectral.count == segment else { throw SourceSeparationError.failed }
        return (zip(leftSpectral, leftTemporal).map { $0 + $1 }, zip(rightSpectral, rightTemporal).map { $0 + $1 })
    }

    /// One channel of a Float32 or Float16 output, honouring its strides.
    private static func channel(_ array: MLMultiArray, _ index: Int) throws -> [Float] {
        let shape = array.shape.map { $0.intValue }
        let strides = array.strides.map { $0.intValue }
        let dataType = array.dataType
        var values: [Float]?
        array.withUnsafeBytes { bytes in
            guard let raw = bytes.baseAddress else { return }
            switch dataType {
            case .float32:
                values = SeparationTensors.gather(raw.assumingMemoryBound(to: Float.self), shape: shape, strides: strides,
                                                  channel: index) { $0 }
            case .float16:
                values = SeparationTensors.gather(raw.assumingMemoryBound(to: UInt16.self), shape: shape, strides: strides,
                                                  channel: index) { HalfFloat.float(fromBits: $0) }
            default:
                break
            }
        }
        guard let values else { throw SourceSeparationError.unsupportedModel }
        return values
    }

    // MARK: Whole job

    /// Separates the sound of `url` between `start` and `start + duration` (source seconds) and writes the parts `mode`
    /// asks for as AAC `.m4a` files (the manifest's sample rate, stereo) in `folder`. The files cover the range from
    /// their time 0 at speed 1. `progress` gets 0...1; cancelling the task stops it and leaves no file behind.
    static func separate(_ url: URL, start: Double, duration: Double, mode: VoiceSeparationMode,
                         model installed: InstalledModel, into folder: URL,
                         progress: @Sendable (Double) -> Void) async throws -> SeparatedFiles {
        try Task.checkCancellation()
        guard duration <= SeparationSource.maximumDuration + 1 else { throw SourceSeparationError.tooLong }
        let separator = try SourceSeparator(model: installed)
        let parameters = separator.parameters
        let sampleRate = parameters.sampleRate
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw SourceSeparationError.noSound }
        let descriptions = try await track.load(.formatDescriptions)
        let sourceChannels = descriptions.first
            .flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee.mChannelsPerFrame } ?? 2
        let mono = sourceChannels == 1
        let expected = max(1, SeparationSource.frameCount(seconds: duration, sampleRate: sampleRate))

        // Pass 1: length and track normalisation (demucs `separate`: ref = mean of the channels).
        var stats = RunningStats()
        var length = 0
        let measuring = try StereoReader(asset: asset, track: track, start: start, duration: duration,
                                         sampleRate: sampleRate, mono: mono)
        while let block = try measuring.next() {
            try Task.checkCancellation()
            for index in block.left.indices { stats.add((block.left[index] + block.right[index]) / 2) }
            length += block.left.count
            progress(0.05 * min(1, Double(length) / Double(expected)))
        }
        guard length > 0 else { throw SourceSeparationError.noSound }
        let trackMean = stats.mean
        let trackStd = stats.std

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = UUID().uuidString
        let voiceURL = folder.appendingPathComponent("\(name)-voz.m4a")
        let musicURL = folder.appendingPathComponent("\(name)-musica.m4a")
        do {
            var voiceWriter: StemWriter?
            var musicWriter: StemWriter?
            if mode.writesVoice { voiceWriter = try StemWriter(url: voiceURL, sampleRate: sampleRate) }
            if mode.writesMusic { musicWriter = try StemWriter(url: musicURL, sampleRate: sampleRate) }

            // Pass 2: chunks, model, overlap-add, files.
            let starts = SeparationMath.chunkStarts(length: length, segment: parameters.segment, overlap: parameters.overlap)
            let weights = SeparationMath.weights(segment: parameters.segment)
            guard !starts.isEmpty, weights.count == parameters.segment else { throw SourceSeparationError.unsupportedModel }
            let reader = try StereoReader(asset: asset, track: track, start: start, duration: duration,
                                          sampleRate: sampleRate, mono: mono)
            var window = SeparationWindow()
            var accumulator = SeparationAccumulator()
            var readerDone = false
            for (index, chunkStart) in starts.enumerated() {
                try Task.checkCancellation()
                // demucs `TensorChunk.padded`: a short chunk's window is centred on it, filled with neighbouring samples.
                let chunk = SeparationChunk(start: chunkStart, segment: parameters.segment, trackLength: length)
                let needed = min(chunk.windowStart + parameters.segment, length)
                while window.end < needed, !readerDone {
                    if let block = try reader.next() {
                        let room = max(0, length - window.end)
                        window.append(left: Array(block.left.prefix(room)), right: Array(block.right.prefix(room)))
                    } else {
                        readerDone = true
                    }
                }
                let raw = window.chunk(at: chunk.windowStart, segment: parameters.segment)
                let chunkLeft = normalisedChunk(raw.left, valid: chunk.validWindow, mean: trackMean, std: trackStd)
                let chunkRight = normalisedChunk(raw.right, valid: chunk.validWindow, mean: trackMean, std: trackStd)
                let vocals = try separator.vocals(left: chunkLeft, right: chunkRight)
                accumulator.add(left: Array(vocals.left[chunk.outputRange]), right: Array(vocals.right[chunk.outputRange]),
                                at: chunkStart, weights: weights, length: length)

                let from = accumulator.base
                let finished = SeparationMixing.finishedFrame(afterChunk: index, chunkStarts: starts, length: length)
                let normalisedVoice = accumulator.takeFinished(upTo: finished)
                let voiceLeft = SeparationMixing.denormalise(normalisedVoice.left, mean: trackMean, std: trackStd)
                let voiceRight = SeparationMixing.denormalise(normalisedVoice.right, mean: trackMean, std: trackStd)
                try voiceWriter?.write(left: voiceLeft, right: voiceRight)
                if musicWriter != nil {
                    let mix = window.samples(from: from, to: finished)
                    try musicWriter?.write(left: SeparationMixing.music(mix: padded(mix.left, to: voiceLeft.count), voice: voiceLeft),
                                           right: SeparationMixing.music(mix: padded(mix.right, to: voiceRight.count), voice: voiceRight))
                }
                window.drop(before: SeparationMixing.keepFrom(afterChunk: index, chunkStarts: starts,
                                                              segment: parameters.segment, length: length))
                progress(0.05 + 0.95 * Double(index + 1) / Double(starts.count))
            }
            // Releasing the files finishes them (AVAudioFile writes the AAC trailer when it goes away).
            voiceWriter = nil
            musicWriter = nil
            try Task.checkCancellation()

            var files = SeparatedFiles()
            if mode.writesVoice {
                var ref = try await MediaImporter.probe(voiceURL, kind: .audio)
                ref.displayName = String(localized: "Voz")
                files.voice = ref
            }
            if mode.writesMusic {
                var ref = try await MediaImporter.probe(musicURL, kind: .audio)
                ref.displayName = String(localized: "Música")
                files.music = ref
            }
            progress(1)
            return files
        } catch {
            try? FileManager.default.removeItem(at: voiceURL)
            try? FileManager.default.removeItem(at: musicURL)
            if Task.isCancelled { throw CancellationError() }
            throw error
        }
    }

    /// Track-normalised window: the frames in `valid` (track samples) normalised, the others (outside the track) zero.
    private static func normalisedChunk(_ samples: [Float], valid: Range<Int>, mean: Float, std: Float) -> [Float] {
        var result = [Float](repeating: 0, count: samples.count)
        let scale: Float = std > 0 ? 1 / std : 1
        for index in valid where index < samples.count { result[index] = (samples[index] - mean) * scale }
        return result
    }

    private static func padded(_ values: [Float], to count: Int) -> [Float] {
        values.count >= count ? Array(values.prefix(count)) : values + [Float](repeating: 0, count: count - values.count)
    }
}

// MARK: - Decoding and writing

/// Decodes the audio of a source range as Float32 at `sampleRate`, block by block, as two channels (mono duplicated).
private final class StereoReader {
    private let reader: AVAssetReader
    private let output: AVAssetReaderTrackOutput
    private let channels: Int

    init(asset: AVAsset, track: AVAssetTrack, start: Double, duration: Double, sampleRate: Int, mono: Bool) throws {
        channels = mono ? 1 : 2
        reader = try AVAssetReader(asset: asset)
        let timescale = CMTimeScale(max(1, sampleRate))
        reader.timeRange = CMTimeRange(start: CMTime(seconds: max(0, start), preferredTimescale: timescale),
                                       duration: CMTime(seconds: max(0, duration), preferredTimescale: timescale))
        output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: Double(sampleRate),
            AVNumberOfChannelsKey: channels,
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? MediaError.unreadable }
    }

    deinit {
        if reader.status == .reading { reader.cancelReading() }
    }

    /// The next block of samples, or nil at the end.
    func next() throws -> (left: [Float], right: [Float])? {
        while true {
            guard let sample = output.copyNextSampleBuffer() else {
                if reader.status == .failed { throw reader.error ?? MediaError.unreadable }
                return nil
            }
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            let bytes = CMBlockBufferGetDataLength(block)
            let count = bytes / MemoryLayout<Float>.size
            guard count >= channels else { continue }
            var data = [Float](repeating: 0, count: count)
            data.withUnsafeMutableBytes { pointer in
                if let base = pointer.baseAddress {
                    CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * MemoryLayout<Float>.size, destination: base)
                }
            }
            if channels == 1 { return (data, data) }
            let frames = count / 2
            var left = [Float](repeating: 0, count: frames)
            var right = [Float](repeating: 0, count: frames)
            for frame in 0 ..< frames {
                left[frame] = data[frame * 2]
                right[frame] = data[frame * 2 + 1]
            }
            return (left, right)
        }
    }
}

/// Writes one stem as an AAC `.m4a` file, stereo, block by block.
private final class StemWriter {
    private let file: AVAudioFile
    private let format: AVAudioFormat

    init(url: URL, sampleRate: Int) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: Double(sampleRate),
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 192_000,
        ]
        file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        format = file.processingFormat
        guard format.channelCount == 2 else { throw SourceSeparationError.failed }
    }

    func write(left: [Float], right: [Float]) throws {
        let frames = min(left.count, right.count)
        guard frames > 0 else { return }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let channels = buffer.floatChannelData else { throw SourceSeparationError.failed }
        buffer.frameLength = AVAudioFrameCount(frames)
        let leftOut = channels[0]
        let rightOut = channels[1]
        for index in 0 ..< frames {
            leftOut[index] = left[index]
            rightOut[index] = right[index]
        }
        try file.write(from: buffer)
    }
}

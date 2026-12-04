import AVFoundation

enum SpeechError: LocalizedError {
    case empty, silent

    var errorDescription: String? {
        switch self {
        case .empty: "Escreva o texto a ser falado."
        case .silent: "O aparelho não gerou áudio para esta voz. Baixe a voz em Ajustes > Acessibilidade > Conteúdo Falado."
        }
    }
}

/// Text to speech with the system voices, rendered to a file on the device.
enum TextToSpeech {
    /// Installed voices, grouped by the language shown in the picker.
    static var voices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().sorted { ($0.language, $0.name) < ($1.language, $1.name) }
    }

    /// The voice to start with: the device language's default.
    static var defaultVoiceID: String? {
        AVSpeechSynthesisVoice(language: Locale.current.identifier.replacingOccurrences(of: "_", with: "-"))?.identifier
            ?? AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())?.identifier
    }

    /// Renders `text` to a `.caf` file in the temporary folder. `rate` is 0...1 (0.5 is normal).
    @MainActor
    static func render(_ text: String, voiceID: String?, rate: Float) async throws -> URL {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SpeechError.empty }
        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = voiceID.flatMap { AVSpeechSynthesisVoice(identifier: $0) }
        utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, rate))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("speech-\(UUID().uuidString).caf")
        let job = Job(url: url)
        return try await withCheckedThrowingContinuation { continuation in
            job.finish = { result in continuation.resume(with: result) }
            job.synthesizer.write(utterance) { buffer in job.receive(buffer) }
        }
    }

    /// Collects the buffers the synthesizer produces; an empty buffer marks the end.
    private final class Job: @unchecked Sendable {
        let synthesizer = AVSpeechSynthesizer()
        let url: URL
        var finish: (@Sendable (Result<URL, Error>) -> Void)?
        private let lock = NSLock()
        private var file: AVAudioFile?
        private var failure: Error?
        private var done = false

        init(url: URL) { self.url = url }

        func receive(_ buffer: AVAudioBuffer) {
            lock.lock()
            defer { lock.unlock() }
            guard !done, let pcm = buffer as? AVAudioPCMBuffer else { return }
            if pcm.frameLength == 0 {
                done = true
                let wrote = file != nil
                file = nil
                if let failure {
                    finish?(.failure(failure))
                } else {
                    finish?(wrote ? .success(url) : .failure(SpeechError.silent))
                }
                return
            }
            do {
                if file == nil { file = try AVAudioFile(forWriting: url, settings: pcm.format.settings) }
                try file?.write(from: pcm)
            } catch {
                failure = error
            }
        }
    }
}

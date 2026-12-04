import AVFoundation
import Speech

/// A word heard in the timeline's sound.
struct HeardWord: Sendable, Equatable {
    let text: String
    let start: Double
    let duration: Double
}

/// One caption line made from heard words.
struct CaptionLine: Sendable, Equatable {
    let text: String
    let start: Double
    let end: Double
    /// The words of the line, for karaoke; not part of equality.
    var words: [HeardWord] = []

    static func == (a: CaptionLine, b: CaptionLine) -> Bool {
        a.text == b.text && a.start == b.start && a.end == b.end
    }
}

enum CaptionError: LocalizedError {
    case denied
    case unavailable
    case noSpeech

    var errorDescription: String? {
        switch self {
        case .denied: "Sem permissão para reconhecimento de fala. Ative em Ajustes > OpenCut."
        case .unavailable: "O reconhecimento de fala no dispositivo não está disponível para este idioma."
        case .noSpeech: "Nenhuma fala encontrada."
        }
    }
}

/// Automatic captions with on-device speech recognition only (no audio leaves the device).
enum Captioner {
    struct Language: Hashable, Sendable {
        let id: String
        let name: String
    }

    static let languages: [Language] = [
        Language(id: "pt-BR", name: "Português (Brasil)"),
        Language(id: "pt-PT", name: "Português (Portugal)"),
        Language(id: "en-US", name: "English (US)"),
        Language(id: "es-ES", name: "Español"),
        Language(id: "it-IT", name: "Italiano"),
        Language(id: "fr-FR", name: "Français"),
        Language(id: "de-DE", name: "Deutsch"),
    ]

    static func authorize() async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    /// Recognises the words in an audio file, with their times.
    static func words(in url: URL, locale: Locale) async throws -> [HeardWord] {
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            throw CaptionError.unavailable
        }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        let once = Once()
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[HeardWord], Error>) in
            recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    let words = result.bestTranscription.segments.map {
                        HeardWord(text: $0.substring, start: $0.timestamp, duration: $0.duration)
                    }
                    if once.claim() { continuation.resume(returning: words) }
                } else if let error {
                    if once.claim() { continuation.resume(throwing: error) }
                }
            }
        }
    }

    /// Groups words into short lines: at most `maxWords` words or `maxDuration` seconds, broken at
    /// pauses and after sentence punctuation.
    static func lines(from words: [HeardWord], maxWords: Int = 6, maxDuration: Double = 2.8, pause: Double = 0.6) -> [CaptionLine] {
        var lines: [CaptionLine] = []
        var current: [HeardWord] = []
        func flush() {
            guard let first = current.first, let last = current.last else { return }
            lines.append(CaptionLine(text: current.map(\.text).joined(separator: " "), start: first.start, end: last.start + last.duration, words: current))
            current.removeAll()
        }
        for word in words where !word.text.trimmingCharacters(in: .whitespaces).isEmpty {
            if let first = current.first, let last = current.last {
                let gap = word.start - (last.start + last.duration)
                let tooLong = word.start + word.duration - first.start > maxDuration
                let sentenceEnd = last.text.last.map { ".!?".contains($0) } ?? false
                if current.count >= maxWords || gap > pause || tooLong || sentenceEnd {
                    flush()
                }
            }
            current.append(word)
        }
        flush()
        // Keep every line on screen at least briefly and never overlapping the next.
        for index in lines.indices {
            let minimumEnd = lines[index].start + 0.5
            var end = max(lines[index].end, minimumEnd)
            if index + 1 < lines.count { end = min(end, lines[index + 1].start) }
            lines[index] = CaptionLine(text: lines[index].text, start: lines[index].start, end: max(end, lines[index].start + 0.1), words: lines[index].words)
        }
        return lines
    }

    /// Writes the sound of a built timeline to an .m4a file.
    @MainActor
    static func exportSound(of built: BuiltTimeline, to url: URL) async throws {
        try? FileManager.default.removeItem(at: url)
        guard let session = AVAssetExportSession(asset: built.composition, presetName: AVAssetExportPresetAppleM4A) else {
            throw CaptionError.unavailable
        }
        session.audioMix = built.audioMix
        try await session.export(to: url, as: .m4a)
    }
}

/// Lets a callback resume a continuation only once.
final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}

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
    case timedOut

    var errorDescription: String? {
        switch self {
        case .denied: "Sem permissão para reconhecimento de fala. Ative em Ajustes > OpenCut."
        case .unavailable: "O reconhecimento de fala no dispositivo não está disponível para este idioma."
        case .noSpeech: "Nenhuma fala encontrada."
        case .timedOut: "O reconhecimento de fala demorou demais e foi interrompido. Tente de novo ou com um trecho menor."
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
    static func words(in url: URL, locale: Locale, audioSeconds: Double = 0) async throws -> [HeardWord] {
        guard let found = SFSpeechRecognizer(locale: locale), found.isAvailable, found.supportsOnDeviceRecognition else {
            throw CaptionError.unavailable
        }
        let made = SFSpeechURLRecognitionRequest(url: url)
        made.requiresOnDeviceRecognition = true
        made.shouldReportPartialResults = false
        made.addsPunctuation = true
        // Used once, by the one `start` call below.
        nonisolated(unsafe) let recognizer = found
        nonisolated(unsafe) let request = made
        return try await recognize(timeout: timeout(forAudioSeconds: audioSeconds)) { deliver in
            nonisolated(unsafe) let task = recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    deliver(.finished(result.bestTranscription.segments.map {
                        HeardWord(text: $0.substring, start: $0.timestamp, duration: $0.duration)
                    }))
                } else if let error {
                    deliver(.failed(error))
                }
                // Neither a final result nor an error (a cancelled or empty run): nothing to deliver;
                // the timeout ends the wait.
            }
            return RecognitionHandle { task.cancel() }
        }
    }

    /// How long to wait for the recogniser: generous (it can be slower than real time on an old
    /// device) but finite, so a silent failure cannot leave the busy overlay up for good.
    static func timeout(forAudioSeconds seconds: Double) -> Duration {
        .seconds(max(30, seconds * 2 + 30))
    }

    enum RecognitionEvent: Sendable {
        case finished([HeardWord])
        case failed(any Error)
    }

    /// Something that can stop a recognition in progress.
    final class RecognitionHandle: @unchecked Sendable {
        private let onCancel: @Sendable () -> Void
        init(_ onCancel: @escaping @Sendable () -> Void) { self.onCancel = onCancel }
        func cancel() { onCancel() }
    }

    /// Waits for the first event of a recognition. Cancelling the calling task cancels the recognition
    /// and throws `CancellationError`; when nothing arrives within `timeout` it is cancelled and
    /// `CaptionError.timedOut` is thrown. `start` begins the recognition and returns its handle; the
    /// recogniser may call `deliver` from any thread, any number of times (only the first counts).
    static func recognize(timeout: Duration,
                          start: @Sendable (@escaping @Sendable (RecognitionEvent) -> Void) throws -> RecognitionHandle) async throws -> [HeardWord] {
        let waiter = RecognitionWaiter()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[HeardWord], Error>) in
                waiter.install(continuation)
                let timer = Task {
                    try? await Task.sleep(for: timeout)
                    waiter.finish(.failure(CaptionError.timedOut))
                }
                waiter.onFinish { timer.cancel() }
                do {
                    let handle = try start { event in
                        switch event {
                        case .finished(let words): waiter.finish(.success(words))
                        case .failed(let error): waiter.finish(.failure(error))
                        }
                    }
                    waiter.attach(handle)
                } catch {
                    waiter.finish(.failure(error))
                }
            }
        } onCancel: {
            waiter.finish(.failure(CancellationError()))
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

/// Resumes one continuation exactly once, whichever of the result, the timeout or a cancellation
/// comes first, even when one of them happens before the continuation is installed.
final class RecognitionWaiter: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<[HeardWord], Error>?
    private var outcome: Result<[HeardWord], Error>?
    private var handle: Captioner.RecognitionHandle?
    private var finishers: [@Sendable () -> Void] = []

    func install(_ continuation: CheckedContinuation<[HeardWord], Error>) {
        lock.lock()
        if let outcome {
            lock.unlock()
            continuation.resume(with: outcome)
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    func attach(_ handle: Captioner.RecognitionHandle) {
        lock.lock()
        if outcome != nil {
            lock.unlock()
            handle.cancel()
            return
        }
        self.handle = handle
        lock.unlock()
    }

    func onFinish(_ body: @escaping @Sendable () -> Void) {
        lock.lock()
        if outcome != nil {
            lock.unlock()
            body()
            return
        }
        finishers.append(body)
        lock.unlock()
    }

    func finish(_ result: Result<[HeardWord], Error>) {
        lock.lock()
        guard outcome == nil else {
            lock.unlock()
            return
        }
        outcome = result
        let continuation = continuation
        self.continuation = nil
        let handle = handle
        self.handle = nil
        let finishers = finishers
        self.finishers = []
        lock.unlock()
        // A normal finish needs no cancel, but cancelling a finished task is harmless.
        handle?.cancel()
        finishers.forEach { $0() }
        continuation?.resume(with: result)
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

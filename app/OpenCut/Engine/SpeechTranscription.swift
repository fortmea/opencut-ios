import AVFoundation
import CoreMedia
import Foundation
import Speech

/// What the device offers for transcribing one language, on the device only.
struct SpeechSupport: Sendable, Equatable {
    enum Analyzer: Sendable, Equatable {
        /// `SpeechTranscriber` supports the language and its model is on the device.
        case installed
        /// `SpeechTranscriber` supports the language; the system can install its model.
        case installable
        /// No `SpeechTranscriber` for this language (or this device).
        case unsupported
    }

    enum Engine: Sendable, Equatable {
        case analyzer, recognizer
    }

    var analyzer: Analyzer
    /// Whether the older `SFSpeechRecognizer` can recognise the language on the device.
    var recognizer: Bool

    /// The engine captions use: the new analyser when its model is installed, otherwise the older
    /// on-device recogniser, otherwise none (the app says so; it never falls back to a server).
    var engine: Engine? {
        if analyzer == .installed { return .analyzer }
        return recognizer ? .recognizer : nil
    }

    /// Whether to offer installing the analyser's model (done by the system, not by the app).
    var canInstall: Bool { analyzer == .installable }
}

/// Speech to timed words with `SpeechAnalyzer` + `SpeechTranscriber` (iOS 26), falling back to
/// the older on-device `SFSpeechRecognizer` (`Captioner`) when the new transcriber cannot do the
/// language. Everything runs on the device; model installation is requested from the system.
enum SpeechTranscription {
    static func makeTranscriber(_ locale: Locale) -> SpeechTranscriber {
        SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
    }

    /// The transcriber's locale for `locale`, or nil when the new transcriber cannot do it.
    static func analyzerLocale(for locale: Locale) async -> Locale? {
        guard SpeechTranscriber.isAvailable else { return nil }
        return await SpeechTranscriber.supportedLocale(equivalentTo: locale)
    }

    static func support(for locale: Locale) async -> SpeechSupport {
        var analyzer = SpeechSupport.Analyzer.unsupported
        if let supported = await analyzerLocale(for: locale) {
            let status = await AssetInventory.status(forModules: [makeTranscriber(supported)])
            if status == .installed {
                analyzer = .installed
            } else if status != .unsupported {
                analyzer = .installable
            }
        }
        return SpeechSupport(analyzer: analyzer, recognizer: recognizerAvailable(for: locale))
    }

    static func recognizerAvailable(for locale: Locale) -> Bool {
        guard let recognizer = SFSpeechRecognizer(locale: locale) else { return false }
        return recognizer.supportsOnDeviceRecognition
    }

    /// Asks the system to install the transcriber's model for `locale`. The download is done by
    /// the system (the app has no networking code); it may show its own progress or prompt.
    static func installModel(for locale: Locale) async throws {
        guard let supported = await analyzerLocale(for: locale) else { throw CaptionError.unavailable }
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [makeTranscriber(supported)]) {
            try await request.downloadAndInstall()
        }
    }

    /// The words in an audio file with their times: with the new transcriber when its model is
    /// installed, otherwise (or when it fails) with the older on-device recogniser.
    static func words(in url: URL, locale: Locale, audioSeconds: Double) async throws -> [HeardWord] {
        let found = await support(for: locale)
        if found.engine == .analyzer, let supported = await analyzerLocale(for: locale) {
            do {
                return try await analyzerWords(in: url, locale: supported)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                guard found.recognizer, !Task.isCancelled else { throw error }
            }
        }
        guard found.recognizer else { throw CaptionError.unavailable }
        return try await Captioner.words(in: url, locale: locale, audioSeconds: audioSeconds)
    }

    /// Transcribes a whole file with `SpeechAnalyzer`. Cancelling the calling task stops the analysis.
    static func analyzerWords(in url: URL, locale: Locale) async throws -> [HeardWord] {
        let transcriber = makeTranscriber(locale)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        return try await withTaskCancellationHandler {
            async let collected = finalResults(of: transcriber)
            do {
                let file = try AVAudioFile(forReading: url)
                if let last = try await analyzer.analyzeSequence(from: file) {
                    try await analyzer.finalizeAndFinish(through: last)
                } else {
                    await analyzer.cancelAndFinishNow()
                }
            } catch {
                await analyzer.cancelAndFinishNow()
                throw error
            }
            let runs = try await collected
            try Task.checkCancellation()
            return TranscriptWords.words(from: runs)
        } onCancel: {
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    /// The pieces of every final result, each with its time when the transcriber gave one.
    private static func finalResults(of transcriber: SpeechTranscriber) async throws -> [[TranscriptRun]] {
        var results: [[TranscriptRun]] = []
        for try await result in transcriber.results where result.isFinal {
            let text = result.text
            results.append(text.runs.map { run in
                let piece = String(text[run.range].characters)
                guard let range = run[AttributeScopes.SpeechAttributes.TimeRangeAttribute.self],
                      range.start.seconds.isFinite, range.duration.seconds.isFinite else {
                    return TranscriptRun(text: piece, start: nil, duration: 0)
                }
                return TranscriptRun(text: piece, start: range.start.seconds, duration: max(0, range.duration.seconds))
            })
        }
        return results
    }
}

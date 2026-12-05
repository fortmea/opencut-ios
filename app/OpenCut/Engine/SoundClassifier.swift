import AVFoundation
import SoundAnalysis

/// Classifies sound with Apple's built-in classifier (`SNClassifySoundRequest`, version 1), on the
/// device: laughter, applause, music, speech and about 300 other classes, per window of about a second.
enum SoundClassifier {
    /// Windows of the sound of a media file (or an exported mix). Times are seconds from its start.
    static func windows(in url: URL) async throws -> [SoundWindow] {
        try await Task.detached(priority: .userInitiated) {
            // Decoding first makes any container (movie files too) readable by the analyser.
            let decoded = FileManager.default.temporaryDirectory.appendingPathComponent("sounds-\(UUID().uuidString).caf")
            defer { try? FileManager.default.removeItem(at: decoded) }
            try await AudioEffects.decode(url, to: decoded)
            return try classify(decoded)
        }.value
    }

    /// Runs the classifier over a decoded file, synchronously (kept out of async code so the blocking
    /// `analyze()` is the one called).
    private static func classify(_ url: URL) throws -> [SoundWindow] {
        let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
        request.overlapFactor = 0.5
        let analyzer = try SNAudioFileAnalyzer(url: url)
        let collector = SoundWindowCollector()
        try analyzer.add(request, withObserver: collector)
        analyzer.analyze()
        if let error = collector.error { throw error }
        return collector.windows.sorted { $0.start < $1.start }
    }
}

/// Receives the classifier's results (on the analyser's own thread) and keeps them as plain values.
final class SoundWindowCollector: NSObject, SNResultsObserving, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [SoundWindow] = []
    private var failure: Error?

    var windows: [SoundWindow] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    var error: Error? {
        lock.lock()
        defer { lock.unlock() }
        return failure
    }

    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let result = result as? SNClassificationResult else { return }
        let range = result.timeRange
        var confidences: [String: Double] = [:]
        for classification in result.classifications where classification.confidence >= 0.05 {
            confidences[classification.identifier] = classification.confidence
        }
        let window = SoundWindow(start: range.start.seconds, end: range.start.seconds + range.duration.seconds, confidences: confidences)
        lock.lock()
        storage.append(window)
        lock.unlock()
    }

    func request(_ request: SNRequest, didFailWithError error: Error) {
        lock.lock()
        failure = error
        lock.unlock()
    }
}

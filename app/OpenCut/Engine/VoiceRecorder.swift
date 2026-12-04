import AVFoundation
import Observation

/// A finished recording.
struct VoiceTake: Sendable, Equatable {
    let url: URL
    let duration: Double
}

/// What the recorder needs from the audio hardware. The real one uses `AVAudioRecorder`; tests use a fake.
@MainActor
protocol AudioCaptureBackend: AnyObject {
    func begin(to url: URL) throws
    var currentTime: Double { get }
    /// Input level, 0...1.
    func level() -> Float
    /// Stops recording and hands the audio session back to playback.
    func end()
}

@MainActor
final class SystemAudioCapture: AudioCaptureBackend {
    private var recorder: AVAudioRecorder?

    func begin(to url: URL) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try session.setActive(true)
        let recorder = try AVAudioRecorder(url: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ])
        recorder.isMeteringEnabled = true
        guard recorder.record() else { throw MediaError.unreadable }
        self.recorder = recorder
    }

    var currentTime: Double { recorder?.currentTime ?? 0 }

    func level() -> Float {
        guard let recorder else { return 0 }
        recorder.updateMeters()
        return max(0, min(1, (recorder.averagePower(forChannel: 0) + 50) / 50))
    }

    func end() {
        recorder?.stop()
        recorder = nil
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .moviePlayback)
        } catch {
            // Do not stay on the record route (earpiece) when the switch fails.
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}

/// Records a voice-over with the microphone while the timeline plays. When the system interrupts the
/// recording (a call, Siri, an alarm) the take so far is ended and handed to `onInterrupted`.
@MainActor
@Observable
final class VoiceRecorder {
    private(set) var isRecording = false
    private(set) var level: Float = 0
    private(set) var elapsed: Double = 0
    /// Called with the recording made so far when the system interrupts it.
    @ObservationIgnored var onInterrupted: ((VoiceTake) -> Void)?
    @ObservationIgnored private let backend: any AudioCaptureBackend
    @ObservationIgnored private let observesSystem: Bool
    @ObservationIgnored private var meterTask: Task<Void, Never>?
    @ObservationIgnored private var url: URL?
    @ObservationIgnored private var interruptionObserver: (any NSObjectProtocol)?

    /// Shortest recording worth keeping, seconds.
    static let minimumDuration = 0.2

    init(backend: any AudioCaptureBackend = SystemAudioCapture(), observesSystem: Bool = true) {
        self.backend = backend
        self.observesSystem = observesSystem
    }

    func start() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString).m4a")
        try backend.begin(to: url)
        self.url = url
        isRecording = true
        elapsed = 0
        if observesSystem {
            interruptionObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
            ) { [weak self] notification in
                let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                let began = raw.flatMap(AVAudioSession.InterruptionType.init(rawValue:)) == .began
                guard began else { return }
                Task { @MainActor in self?.handleInterruption() }
            }
        }
        meterTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, self.isRecording else { return }
                self.level = self.backend.level()
                self.elapsed = self.backend.currentTime
            }
        }
    }

    /// The system took the microphone away: ends the take and passes it on.
    func handleInterruption() {
        guard isRecording else { return }
        if let take = stop() { onInterrupted?(take) }
    }

    /// Stops and returns the recorded file and its length (nil when it is too short to keep).
    func stop() -> VoiceTake? {
        meterTask?.cancel()
        meterTask = nil
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        interruptionObserver = nil
        guard isRecording, let url else { return nil }
        let duration = backend.currentTime
        backend.end()
        self.url = nil
        isRecording = false
        level = 0
        if duration > Self.minimumDuration { return VoiceTake(url: url, duration: duration) }
        try? FileManager.default.removeItem(at: url)
        return nil
    }
}

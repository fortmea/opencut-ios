import AVFoundation
import Speech

/// Where a system permission stands, as far as the editor cares.
enum PermissionStatus: Sendable, Equatable {
    case undetermined, granted, denied
}

/// Reads and requests the permissions the editor needs. The editor reads the status first so it
/// never shows a prompt that cannot work (denied) and can save before one that might end the
/// process (undetermined). Tests inject a fake.
@MainActor
protocol PermissionProvider {
    func microphoneStatus() -> PermissionStatus
    func requestMicrophone() async -> Bool
    func speechStatus() -> PermissionStatus
    func requestSpeech() async -> Bool
}

struct LivePermissions: PermissionProvider {
    func microphoneStatus() -> PermissionStatus {
        switch AVAudioApplication.shared.recordPermission {
        case .undetermined: .undetermined
        case .granted: .granted
        default: .denied
        }
    }

    func requestMicrophone() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    func speechStatus() -> PermissionStatus {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .notDetermined: .undetermined
        case .authorized: .granted
        default: .denied
        }
    }

    func requestSpeech() async -> Bool {
        await Captioner.authorize()
    }
}

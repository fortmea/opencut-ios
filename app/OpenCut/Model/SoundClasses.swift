import Foundation

/// One analysis window of the system sound classifier: its time range and the confidence (0...1) of
/// each class identifier it reported.
struct SoundWindow: Sendable, Equatable {
    var start: Double
    var end: Double
    var confidences: [String: Double]
}

/// A stretch of time, seconds. Stored in projects for detected speech (source time of a media file).
struct SoundSpan: Codable, Sendable, Hashable {
    var start: Double
    var end: Double

    var duration: Double { end - start }
}

/// Where speech was heard in one media file (source seconds). An entry with no spans means the file was
/// analysed and holds no speech.
struct DetectedSpeech: Codable, Sendable, Hashable {
    var fileName: String
    var spans: [SoundSpan] = []
}

/// A text shown next to a ruler marker (sound markers say what was heard).
struct MarkerLabel: Codable, Sendable, Hashable {
    var time: Double
    var text: String
}

/// The kinds of sound the app reacts to. Each groups several identifiers of Apple's built-in classifier
/// (`SNClassifierIdentifier.version1`); identifiers it does not know are ignored.
enum SoundGroup: String, Sendable, CaseIterable {
    case laughter, applause, music, speech

    var identifiers: Set<String> {
        switch self {
        case .laughter: ["laughter", "baby_laughter", "belly_laugh", "chuckle_chortle", "giggling", "snicker"]
        case .applause: ["applause", "clapping", "cheering"]
        case .music: ["music", "singing"]
        case .speech: ["speech", "shout", "yell", "whispering"]
        }
    }

    /// Lowest confidence that counts as a detection.
    var threshold: Double {
        switch self {
        case .laughter, .applause: 0.5
        case .music: 0.6
        case .speech: 0.5
        }
    }

    /// Shortest detection that becomes a marker.
    var minimumDuration: Double {
        switch self {
        case .speech, .music: 1.5
        case .laughter, .applause: 0.5
        }
    }

    /// The marker's text, in the user's language.
    var label: String {
        switch self {
        case .laughter: String(localized: "Risadas")
        case .applause: String(localized: "Aplausos")
        case .music: String(localized: "Música")
        case .speech: String(localized: "Fala")
        }
    }

    /// The group's confidence in a window: its most confident identifier.
    func confidence(in window: SoundWindow) -> Double {
        window.confidences.reduce(0) { identifiers.contains($1.key) ? max($0, $1.value) : $0 }
    }
}

/// From classifier windows to spans and markers. Pure.
enum SoundDetection {
    /// Windows closer than this are one detection.
    static let mergeGap = 0.75
    /// Sound markers are kept at least this far from each other and from existing markers.
    static let markerSpacing = 1.0
    static let maximumMarkers = 60

    /// Where a group was heard: the windows at or above its threshold, merged when they overlap or the
    /// gap between them is at most `gap`, sorted.
    static func spans(of group: SoundGroup, in windows: [SoundWindow], gap: Double = mergeGap) -> [SoundSpan] {
        let hits = windows.filter { group.confidence(in: $0) >= group.threshold && $0.end > $0.start }
            .sorted { $0.start < $1.start }
        var merged: [SoundSpan] = []
        for window in hits {
            if let last = merged.last, window.start - last.end <= gap {
                merged[merged.count - 1].end = max(last.end, window.end)
            } else {
                merged.append(SoundSpan(start: window.start, end: window.end))
            }
        }
        return merged
    }

    /// Markers for the chosen groups: one at the start of each detection that lasts at least the group's
    /// minimum, labelled with the group's name, sorted, never closer than `markerSpacing` to each other or
    /// to `existing` markers, at most `maximumMarkers`.
    static func markers(for groups: [SoundGroup], in windows: [SoundWindow], existing: [Double] = []) -> [MarkerLabel] {
        var found: [MarkerLabel] = []
        for group in groups {
            for span in spans(of: group, in: windows) where span.duration >= group.minimumDuration - 1e-9 {
                found.append(MarkerLabel(time: max(0, span.start), text: group.label))
            }
        }
        found.sort { $0.time < $1.time }
        var kept: [MarkerLabel] = []
        var taken = existing
        for marker in found where kept.count < maximumMarkers {
            guard !taken.contains(where: { abs($0 - marker.time) < markerSpacing }) else { continue }
            kept.append(marker)
            taken.append(marker.time)
        }
        return kept
    }

    /// Detected speech of a media file, for ducking.
    static func speech(fileName: String, windows: [SoundWindow]) -> DetectedSpeech {
        DetectedSpeech(fileName: fileName, spans: spans(of: .speech, in: windows))
    }

    /// Source-time spans of a piece of media placed on the timeline, as timeline spans: clipped to the
    /// used source range and mapped through the piece's speed (or speed curve) slices.
    static func timelineSpans(_ spans: [SoundSpan], start: Double, sourceStart: Double, sourceDuration: Double,
                              slices: [(length: Double, speed: Double)]) -> [(start: Double, end: Double)] {
        let sourceEnd = sourceStart + sourceDuration
        return spans.compactMap { span -> (start: Double, end: Double)? in
            let s = max(sourceStart, span.start)
            let e = min(sourceEnd, span.end)
            guard e - s > 0.01 else { return nil }
            return (start + Tracking.localTime(ofSourceOffset: s - sourceStart, slices: slices),
                    start + Tracking.localTime(ofSourceOffset: e - sourceStart, slices: slices))
        }
    }
}

// MARK: - Project: detected speech and marker labels

extension Project {
    /// Detected speech by media file name.
    var speechByFile: [String: [SoundSpan]] {
        var result: [String: [SoundSpan]] = [:]
        for entry in detectedSpeech ?? [] { result[entry.fileName] = entry.spans }
        return result
    }

    /// Files whose sound can trigger speech ducking: clips (also inside groups) and overlay clips with
    /// audio, and audio items that are not music.
    var speechCandidateFiles: [String] {
        var names: [String] = []
        func add(_ media: MediaRef) {
            guard media.hasAudio, !media.fileName.isEmpty, media.kind != .photo, !names.contains(media.fileName) else { return }
            names.append(media.fileName)
        }
        clips.flatMap(\.mediaRefs).forEach(add)
        overlays.compactMap { $0.clip?.media }.forEach(add)
        audio.filter { $0.role != .music }.map(\.media).forEach(add)
        return names
    }

    /// Candidate files not analysed yet.
    var filesWithoutSpeechAnalysis: [String] {
        let known = Set((detectedSpeech ?? []).map(\.fileName))
        return speechCandidateFiles.filter { !known.contains($0) }
    }

    /// Stores new analyses (replacing older ones of the same files) and drops entries of files the
    /// project no longer uses.
    mutating func storeDetectedSpeech(_ entries: [DetectedSpeech]) {
        let used = Set(speechCandidateFiles)
        var list = (detectedSpeech ?? []).filter { entry in used.contains(entry.fileName) && !entries.contains { $0.fileName == entry.fileName } }
        list += entries.filter { used.contains($0.fileName) }
        list.sort { $0.fileName < $1.fileName }
        detectedSpeech = list.isEmpty ? nil : list
    }

    /// The label of the marker at `time`, if it has one.
    func markerLabel(near time: Double) -> String? {
        (markerLabels ?? []).first { abs($0.time - time) < Self.markerTolerance }?.text
    }

    /// Adds labelled markers (one undoable change with the caller's `edit`). Returns how many were added.
    @discardableResult
    mutating func addLabelledMarkers(_ list: [MarkerLabel]) -> Int {
        var times = markers ?? []
        var labels = markerLabels ?? []
        var added = 0
        for marker in list where !times.contains(where: { abs($0 - marker.time) < Self.markerTolerance }) {
            times.append(max(0, marker.time))
            labels.append(MarkerLabel(time: max(0, marker.time), text: marker.text))
            added += 1
        }
        markers = times.isEmpty ? nil : times.sorted()
        markerLabels = labels.isEmpty ? nil : labels.sorted { $0.time < $1.time }
        return added
    }

    /// Removes every marker that has a label (the sound markers). Returns how many were removed.
    @discardableResult
    mutating func removeLabelledMarkers() -> Int {
        let labels = markerLabels ?? []
        let before = markers?.count ?? 0
        let kept = (markers ?? []).filter { time in !labels.contains { abs($0.time - time) < Self.markerTolerance } }
        markers = kept.isEmpty ? nil : kept
        markerLabels = nil
        return before - kept.count
    }

    /// Drops labels whose marker is gone.
    mutating func pruneMarkerLabels() {
        guard let labels = markerLabels else { return }
        let times = markers ?? []
        let kept = labels.filter { label in times.contains { abs($0 - label.time) < Self.markerTolerance } }
        markerLabels = kept.isEmpty ? nil : kept
    }
}

// MARK: - Ducking under detected speech

/// The three choices of "Abaixar sob" in the volume panel.
enum DuckChoice: String, Sendable, CaseIterable {
    /// Voice-overs and text to speech.
    case voice
    /// Voice-overs plus speech detected in clips and other sound.
    case speech
    /// Every sound.
    case allSound
}

extension AudioDucking {
    var choice: DuckChoice {
        if detectedSpeech == true { return .speech }
        return trigger == .voice ? .voice : .allSound
    }

    /// Sets the choice. Speech is stored as the voice trigger plus a flag, so an app version that does not
    /// know it still reads the file (and ducks under voice-overs).
    mutating func setChoice(_ choice: DuckChoice) {
        switch choice {
        case .voice:
            trigger = .voice
            detectedSpeech = nil
        case .speech:
            trigger = .voice
            detectedSpeech = true
        case .allSound:
            trigger = .allSound
            detectedSpeech = nil
        }
    }

    /// What the item ducks under: `speech` are the timeline spans of detected speech.
    func triggerSpans(voice: [(start: Double, end: Double)], allSound: [(start: Double, end: Double)],
                      speech: [(start: Double, end: Double)]) -> [(start: Double, end: Double)] {
        detectedSpeech == true ? voice + speech : trigger.spans(voice: voice, allSound: allSound)
    }
}

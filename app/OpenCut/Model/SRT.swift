import Foundation

/// SubRip (.srt) subtitles: reading, writing and the project's captions as cues.
enum SRT {
    struct Cue: Sendable, Equatable {
        var start: Double
        var end: Double
        var text: String
    }

    /// `HH:MM:SS,mmm`.
    static func timestamp(_ seconds: Double) -> String {
        let total = Int((max(0, seconds) * 1000).rounded())
        return String(format: "%02d:%02d:%02d,%03d", total / 3_600_000, total / 60_000 % 60, total / 1000 % 60, total % 1000)
    }

    static func format(_ cues: [Cue]) -> String {
        cues.enumerated().map { index, cue in
            "\(index + 1)\n\(timestamp(cue.start)) --> \(timestamp(cue.end))\n\(cue.text)\n"
        }.joined(separator: "\n")
    }

    /// Reads SRT text. Tolerates a byte-order mark, CRLF line ends, a missing index line, `.` instead
    /// of `,` in times and blocks without text (skipped).
    static func parse(_ source: String) -> [Cue] {
        let normalized = source.replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var cues: [Cue] = []
        for block in normalized.components(separatedBy: "\n\n") {
            let lines = block.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            guard let timeIndex = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let parts = lines[timeIndex].components(separatedBy: "-->")
            guard parts.count == 2, let start = seconds(parts[0]), let end = seconds(parts[1]), end > start else { continue }
            let text = lines[(timeIndex + 1)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            cues.append(Cue(start: start, end: end, text: text))
        }
        return cues.sorted { $0.start < $1.start }
    }

    private static func seconds(_ text: String) -> Double? {
        // "00:01:02,500", possibly followed by position data ("X1:..."), which is ignored.
        let first = text.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
        let parts = first.replacingOccurrences(of: ",", with: ".").split(separator: ":").map(String.init)
        guard parts.count == 3, let h = Double(parts[0]), let m = Double(parts[1]), let s = Double(parts[2]) else { return nil }
        return h * 3600 + m * 60 + s
    }
}

extension Project {
    /// The caption texts, in time order.
    var captionCues: [SRT.Cue] {
        overlays.compactMap { item in
            guard let text = item.text, text.isCaption else { return nil }
            return SRT.Cue(start: item.start, end: item.end, text: text.text)
        }.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }

    /// Replaces the captions with `cues`, styled like generated captions. Returns how many were added.
    @discardableResult
    mutating func importCaptions(_ cues: [SRT.Cue]) -> Int {
        guard !cues.isEmpty else { return 0 }
        overlays.removeAll { $0.text?.isCaption == true }
        for cue in cues {
            var item = TextItem(text: cue.text, style: TextStyle(size: 0.042, strokeColor: .black), isCaption: true,
                                duration: cue.end - cue.start)
            item.transform.y = 0.3
            addOverlay(.text(item), at: cue.start)
        }
        return cues.count
    }
}

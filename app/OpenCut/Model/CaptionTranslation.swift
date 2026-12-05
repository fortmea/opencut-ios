import Foundation

/// Translating captions: which captions to send, and putting the translations back. The
/// translation itself (Apple's on-device Translation framework) happens in the UI layer, which is
/// the only place that can get a `TranslationSession` with permission to install languages.
enum CaptionTranslation {
    struct Language: Hashable, Sendable, Identifiable {
        /// BCP 47 code, as `Locale.Language(identifier:)` takes it.
        let id: String
        /// The language's own name.
        let name: String
    }

    /// Target languages offered in the panel (the system decides which pairs it can do).
    static let languages: [Language] = [
        Language(id: "pt-BR", name: "Português (Brasil)"),
        Language(id: "en", name: "English"),
        Language(id: "es", name: "Español"),
        Language(id: "fr", name: "Français"),
        Language(id: "de", name: "Deutsch"),
        Language(id: "it", name: "Italiano"),
        Language(id: "nl", name: "Nederlands"),
        Language(id: "pl", name: "Polski"),
        Language(id: "tr", name: "Türkçe"),
        Language(id: "ru", name: "Русский"),
        Language(id: "uk", name: "Українська"),
        Language(id: "ar", name: "العربية"),
        Language(id: "hi", name: "हिन्दी"),
        Language(id: "id", name: "Bahasa Indonesia"),
        Language(id: "th", name: "ไทย"),
        Language(id: "vi", name: "Tiếng Việt"),
        Language(id: "ja", name: "日本語"),
        Language(id: "ko", name: "한국어"),
        Language(id: "zh-Hans", name: "中文（简体）"),
        Language(id: "zh-Hant", name: "中文（繁體）"),
    ]

    /// One caption to translate.
    struct Source: Sendable, Equatable {
        let id: UUID
        let text: String
    }

    /// The captions of the project, in time order.
    static func sources(in project: Project) -> [Source] {
        project.overlays
            .filter { $0.text?.isCaption == true }
            .sorted { ($0.start, $0.end) < ($1.start, $1.end) }
            .compactMap { item in item.text.map { Source(id: item.id, text: $0.text) } }
    }

    /// Matches translations to captions. `translations` pairs a client identifier (the caption id
    /// as text) with the translated text, as the framework returns them; unknown ids and empty
    /// texts are ignored.
    static func texts(from translations: [(id: String?, text: String)]) -> [UUID: String] {
        var result: [UUID: String] = [:]
        for entry in translations {
            guard let id = entry.id.flatMap(UUID.init(uuidString:)) else { continue }
            let text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { result[id] = text }
        }
        return result
    }

    /// Karaoke words for a translated line: the original word times no longer apply, so the line's
    /// time is shared out by the letters of each word (a fair guess for the highlight).
    static func timedWords(for text: String, duration: Double) -> [TimedWord] {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        let length = max(0.1, duration)
        let total = Double(words.reduce(0) { $0 + $1.count })
        var time = 0.0
        return words.map { word in
            let share = total > 0 ? length * Double(word.count) / total : length / Double(words.count)
            let start = time
            time = min(length, time + share)
            return TimedWord(text: word, start: start, end: time)
        }
    }
}

extension Project {
    /// Replaces the text of the captions found in `texts` (by overlay id), keeping their times,
    /// style and position. A caption with karaoke gets new word times so the highlight keeps
    /// working. Returns how many captions changed.
    @discardableResult
    mutating func replaceCaptionTexts(_ texts: [UUID: String]) -> Int {
        var count = 0
        for index in overlays.indices {
            guard var item = overlays[index].text, item.isCaption, let new = texts[overlays[index].id] else { continue }
            let trimmed = new.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if item.words != nil {
                let words = CaptionTranslation.timedWords(for: trimmed, duration: item.duration)
                item.words = words
                item.text = words.map(\.text).joined(separator: " ")
            } else {
                item.text = trimmed
            }
            overlays[index].text = item
            count += 1
        }
        return count
    }

    /// The captions as SRT cues with the translated text where there is one (the project is not
    /// changed): for exporting a translated `.srt` while keeping the original captions.
    func translatedCaptionCues(_ texts: [UUID: String]) -> [SRT.Cue] {
        overlays.compactMap { item in
            guard let text = item.text, text.isCaption else { return nil }
            return SRT.Cue(start: item.start, end: item.end, text: texts[item.id] ?? text.text)
        }.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }
}

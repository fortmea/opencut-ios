import Foundation

/// A piece of a transcript as the speech analyser reports it: some text and, when the analyser
/// gave one, its time in the audio. A piece can be a whole word, part of a word, punctuation or
/// several words, with or without the spaces around it.
struct TranscriptRun: Sendable, Equatable {
    let text: String
    /// Seconds from the start of the audio; nil when the piece has no time of its own.
    let start: Double?
    let duration: Double

    init(text: String, start: Double?, duration: Double) {
        self.text = text
        self.start = start
        self.duration = duration
    }
}

/// Turns transcript pieces into the timed words that captions and karaoke use.
enum TranscriptWords {
    /// Words of the transcript, in order. `results` holds the pieces of each final result; a result
    /// always starts a new word. Pieces with no space before them continue the current word (a
    /// suffix or punctuation); a piece with spaces inside is split into words, its time shared out
    /// by their letters; pieces without a time join the word next to them.
    static func words(from results: [[TranscriptRun]]) -> [HeardWord] {
        var words: [HeardWord] = []
        var text = ""
        var start = 0.0
        var end = 0.0

        func flush() {
            if !text.isEmpty {
                words.append(HeardWord(text: text, start: start, duration: max(0, end - start)))
            }
            text = ""
        }

        for result in results {
            flush()
            for run in result {
                for piece in pieces(of: run) {
                    let trimmed = piece.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    let spaceBefore = piece.text.first?.isWhitespace ?? false
                    let spaceAfter = piece.text.last?.isWhitespace ?? false
                    if trimmed.isEmpty {
                        if spaceBefore || spaceAfter { flush() }
                        continue
                    }
                    if let pieceStart = piece.start {
                        if spaceBefore || text.isEmpty {
                            flush()
                            text = trimmed
                            start = pieceStart
                            end = pieceStart + piece.duration
                        } else {
                            text += trimmed
                            end = max(end, pieceStart + piece.duration)
                        }
                    } else if !text.isEmpty {
                        if spaceBefore {
                            // An untimed word of its own: it takes no time, right after the last one.
                            flush()
                            text = trimmed
                            start = end
                        } else {
                            text += trimmed
                        }
                    } else if let last = words.popLast() {
                        // Untimed text with no word in progress (punctuation after a finished word).
                        text = last.text + (spaceBefore ? " " : "") + trimmed
                        start = last.start
                        end = last.start + last.duration
                    }
                    if spaceAfter { flush() }
                }
            }
        }
        flush()
        return words
    }

    /// Splits a piece with spaces inside into one piece per word (each keeps the spaces before it),
    /// sharing the time out by the number of letters.
    static func pieces(of run: TranscriptRun) -> [TranscriptRun] {
        var parts: [String] = []
        var current = ""
        var seenLetter = false
        for character in run.text {
            if character.isWhitespace, seenLetter {
                parts.append(current)
                current = ""
                seenLetter = false
            }
            current.append(character)
            if !character.isWhitespace { seenLetter = true }
        }
        if !current.isEmpty {
            if seenLetter || parts.isEmpty {
                parts.append(current)
            } else {
                parts[parts.count - 1] += current
            }
        }
        guard parts.count > 1, let runStart = run.start else {
            return parts.count > 1 ? parts.map { TranscriptRun(text: $0, start: nil, duration: 0) } : [run]
        }
        let letters = parts.map { Double($0.filter { !$0.isWhitespace }.count) }
        let total = max(1, letters.reduce(0, +))
        var time = runStart
        return zip(parts, letters).map { part, count in
            let length = run.duration * count / total
            defer { time += length }
            return TranscriptRun(text: part, start: time, duration: length)
        }
    }
}

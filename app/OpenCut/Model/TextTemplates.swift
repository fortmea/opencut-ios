import Foundation

/// A word with its time on a text item, in seconds after the item's start.
struct TimedWord: Codable, Sendable, Hashable {
    var text: String
    var start: Double
    var end: Double
}

/// Word-by-word highlighting of captions.
enum Karaoke {
    /// How many characters of `item.text` are highlighted `local` seconds after the item started:
    /// every word that has begun, spoken or being spoken. Zero when karaoke is off or the text no
    /// longer matches the words (it was edited).
    static func highlightedCharacters(_ item: TextItem, at local: Double) -> Int {
        guard item.karaoke != nil, let words = item.words, !words.isEmpty,
              words.map(\.text).joined(separator: " ") == item.text
        else { return 0 }
        var count = 0
        var total = 0
        for (index, word) in words.enumerated() {
            total += word.text.count + (index > 0 ? 1 : 0)
            if word.start <= local { count = total }
        }
        return count
    }

    /// Words of a caption line as timed words relative to the line's start.
    static func timedWords(_ words: [HeardWord], lineStart: Double, lineEnd: Double) -> [TimedWord] {
        let length = max(0.1, lineEnd - lineStart)
        return words.map { word in
            let start = Motion.clamp(word.start - lineStart, 0, length)
            return TimedWord(text: word.text, start: start, end: Motion.clamp(word.start + word.duration - lineStart, start, length))
        }
    }
}

/// A saved look for texts: style and animations. Applying one keeps the text itself.
struct TextTemplate: Codable, Sendable, Hashable, Identifiable {
    var id: String
    var name: String
    var style: TextStyle
    var animationIn = ItemAnimation()
    var animationOut = ItemAnimation()

    var isBuiltIn: Bool { id.hasPrefix("builtin.") }

    func apply(to item: inout TextItem) {
        item.style = style
        item.animationIn = animationIn
        item.animationOut = animationOut
    }

    /// A template made from how an item looks now.
    static func capturing(_ item: TextItem, name: String) -> TextTemplate {
        TextTemplate(id: UUID().uuidString, name: name, style: item.style,
                     animationIn: item.animationIn, animationOut: item.animationOut)
    }

    static let builtIn: [TextTemplate] = [
        TextTemplate(id: "builtin.title", name: "Título",
                     style: TextStyle(fontName: "AvenirNext-Heavy", size: 0.08, strokeColor: .black),
                     animationIn: ItemAnimation(kind: .pop, duration: 0.5)),
        TextTemplate(id: "builtin.neon", name: "Neon",
                     style: TextStyle(fontName: "Futura-Bold", size: 0.07, glowColor: .pink),
                     animationIn: ItemAnimation(kind: .fade, duration: 0.6), animationOut: ItemAnimation(kind: .fade, duration: 0.4)),
        TextTemplate(id: "builtin.typewriter", name: "Máquina de escrever",
                     style: TextStyle(fontName: "AmericanTypewriter-Bold", size: 0.05, backgroundColor: RGBA(r: 0, g: 0, b: 0, a: 0.7)),
                     animationIn: ItemAnimation(kind: .typewriter, duration: 1.2)),
        TextTemplate(id: "builtin.lower", name: "Faixa inferior",
                     style: TextStyle(size: 0.04, color: .black, backgroundColor: .white, alignment: .left),
                     animationIn: ItemAnimation(kind: .slideLeft, duration: 0.4), animationOut: ItemAnimation(kind: .slideLeft, duration: 0.3)),
        TextTemplate(id: "builtin.impact", name: "Impacto",
                     style: TextStyle(fontName: "HelveticaNeue-CondensedBlack", size: 0.11, color: .yellow, strokeColor: .black, shadow: true),
                     animationIn: ItemAnimation(kind: .zoomIn, duration: 0.35)),
        TextTemplate(id: "builtin.bounce", name: "Saltitante",
                     style: TextStyle(fontName: "MarkerFelt-Wide", size: 0.07, color: .cyan, strokeColor: .black),
                     animationIn: ItemAnimation(kind: .bounce, duration: 0.7)),
    ]
}

/// The user's saved text templates, kept in one JSON file.
enum TextTemplateFile {
    static func decode(_ data: Data) -> [TextTemplate] {
        (try? JSONDecoder().decode([TextTemplate].self, from: data)) ?? []
    }

    static func encode(_ templates: [TextTemplate]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(templates)
    }
}

import Foundation

// The pure half of the on-device assistant (spec 051). The language model itself lives in
// `Engine/Assistant.swift`; everything it returns comes here as plain values, is validated and
// becomes ordinary edits of the project, so all of this is tested without the model.

// MARK: - Availability

/// Whether Apple's on-device language model can be used, and if not, why.
enum AssistantAvailability: Equatable, Sendable {
    case available
    case deviceNotEligible
    case appleIntelligenceOff
    case modelNotReady
    case unavailable

    /// What to tell the user; nil when the model is ready.
    var message: String? {
        switch self {
        case .available: nil
        case .deviceNotEligible: String(localized: "Este aparelho não é compatível com o Apple Intelligence, que o assistente usa.")
        case .appleIntelligenceOff: String(localized: "Ative o Apple Intelligence em Ajustes > Apple Intelligence e Siri para usar o assistente.")
        case .modelNotReady: String(localized: "O modelo do Apple Intelligence ainda está sendo baixado ou preparado pelo sistema. Tente mais tarde.")
        case .unavailable: String(localized: "O modelo de linguagem do aparelho não está disponível agora.")
        }
    }
}

/// Why an assistant action stopped before it had something to show.
enum AssistantError: LocalizedError, Equatable {
    case unavailable(AssistantAvailability)
    case noCaptions
    case noMainTrack
    case unusableAnswer
    case nothingUnderstood

    var errorDescription: String? {
        switch self {
        case .unavailable(let reason): reason.message ?? String(localized: "O modelo de linguagem do aparelho não está disponível agora.")
        case .noCaptions: String(localized: "Gere as legendas primeiro: o assistente lê o que é falado nas legendas.")
        case .noMainTrack: String(localized: "Adicione clipes à trilha principal primeiro.")
        case .unusableAnswer: String(localized: "A resposta do assistente não pôde ser usada. Tente de novo.")
        case .nothingUnderstood: String(localized: "O assistente não entendeu um comando que saiba fazer. Tente com outras palavras.")
        }
    }
}

// MARK: - Transcript

/// The project's captions as numbered lines, the text the model reads.
enum AssistantTranscript {
    struct Line: Sendable, Equatable {
        /// Position in time order, the number the model sees.
        let index: Int
        /// The caption overlay.
        let id: UUID
        let start: Double
        let end: Double
        let text: String
    }

    /// Most characters of transcript sent in one request; the on-device model has a small context
    /// window (instructions, schema and answer share it).
    static let characterBudget = 5000

    /// The captions in time order (the same order as `Project.captionCues`).
    static func lines(of project: Project) -> [Line] {
        let captions = project.overlays.compactMap { item -> (id: UUID, start: Double, end: Double, text: String)? in
            guard let text = item.text, text.isCaption else { return nil }
            let tidy = CaptionCleanup.tidy(text.text)
            guard !tidy.isEmpty else { return nil }
            return (item.id, item.start, item.end, tidy)
        }.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        return captions.enumerated().map { Line(index: $0.offset, id: $0.element.id, start: $0.element.start, end: $0.element.end, text: $0.element.text) }
    }

    /// Lines as `[index] text`, one per line, as many whole lines as fit in `budget` characters.
    /// `count` is how many lines were included (fewer than given means the transcript was cut).
    /// With `durations`, each line also says how long it lasts (`[3] (2.4 s) text`).
    static func numbered(_ lines: [Line], budget: Int = characterBudget, durations: Bool = false) -> (text: String, count: Int) {
        var result: [String] = []
        var used = 0
        for line in lines {
            let length = String(format: "%.1f", max(0, line.end - line.start))
            let entry = durations ? "[\(line.index)] (\(length) s) \(line.text)" : "[\(line.index)] \(line.text)"
            if used + entry.count + 1 > budget, !result.isEmpty { break }
            result.append(entry)
            used += entry.count + 1
        }
        return (result.joined(separator: "\n"), result.count)
    }

    /// Plain running text of the lines, cut at a word boundary to fit in `budget` characters.
    static func plain(_ lines: [Line], budget: Int = characterBudget) -> String {
        let text = lines.map(\.text).joined(separator: " ")
        guard text.count > budget else { return text }
        let cut = String(text.prefix(budget))
        if let space = cut.lastIndex(of: " ") { return String(cut[..<space]) }
        return cut
    }
}

// MARK: - Title, description and hashtags

struct PublishingSuggestion: Sendable, Equatable {
    var title: String
    var summary: String
    var hashtags: [String]

    /// Cleans what the model wrote: single-line title, hashtags with one `#`, no spaces, no
    /// duplicates, at most ten.
    static func cleaned(title: String, summary: String, hashtags: [String]) -> PublishingSuggestion {
        var seen = Set<String>()
        var tags: [String] = []
        for raw in hashtags {
            let word = raw.components(separatedBy: .whitespacesAndNewlines).joined()
                .trimmingCharacters(in: CharacterSet(charactersIn: "#,.;"))
            guard !word.isEmpty else { continue }
            let tag = "#" + word
            guard seen.insert(tag.lowercased()).inserted else { continue }
            tags.append(tag)
            if tags.count == 10 { break }
        }
        return PublishingSuggestion(title: CaptionCleanup.tidy(title).trimmingCharacters(in: CharacterSet(charactersIn: "\"“”")),
                                    summary: summary.trimmingCharacters(in: .whitespacesAndNewlines),
                                    hashtags: tags)
    }

    /// Everything as one text, for the clipboard.
    var combined: String {
        [title, summary, hashtags.joined(separator: " ")].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

// MARK: - Caption clean-up

/// A caption whose text the assistant proposes to correct (timings never change).
struct CaptionFix: Sendable, Equatable, Identifiable {
    /// The caption overlay.
    let id: UUID
    let original: String
    let fixed: String
}

/// Punctuation and capitalisation fixes. The model may only change punctuation, letter case and
/// accents: the words themselves (compared without case, accents and punctuation) must stay the
/// same, so a fix never rewrites what was said and never breaks the caption's timing.
enum CaptionCleanup {
    /// Longest caption a fix may produce, in characters.
    static let maximumLength = 84
    /// Lines per request.
    static let chunkSize = 25

    /// One line, single spaces.
    static func tidy(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// The words of a text without case, accents or punctuation.
    static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    /// Whether `fixed` is an acceptable correction of `original`.
    static func isAcceptable(original: String, fixed: String) -> Bool {
        guard !fixed.isEmpty, fixed != original else { return false }
        guard fixed.count <= max(maximumLength, original.count) else { return false }
        return words(original) == words(fixed)
    }

    static func chunks(_ lines: [AssistantTranscript.Line], size: Int = chunkSize) -> [[AssistantTranscript.Line]] {
        stride(from: 0, to: lines.count, by: max(1, size)).map { Array(lines[$0 ..< min(lines.count, $0 + max(1, size))]) }
    }

    /// The acceptable fixes among the model's proposals (`index` refers to `lines`). Unknown or
    /// repeated indices, unchanged texts and rewrites are dropped.
    static func fixes(lines: [AssistantTranscript.Line], proposals: [(index: Int, text: String)]) -> [CaptionFix] {
        var byIndex: [Int: AssistantTranscript.Line] = [:]
        for line in lines { byIndex[line.index] = line }
        var used = Set<Int>()
        var result: [CaptionFix] = []
        for proposal in proposals {
            guard let line = byIndex[proposal.index], used.insert(proposal.index).inserted else { continue }
            let fixed = tidy(proposal.text)
            guard isAcceptable(original: line.text, fixed: fixed) else { continue }
            result.append(CaptionFix(id: line.id, original: line.text, fixed: fixed))
        }
        return result.sorted { a, b in
            (lines.firstIndex { $0.id == a.id } ?? 0) < (lines.firstIndex { $0.id == b.id } ?? 0)
        }
    }
}

extension Project {
    /// Writes the fixed texts into their captions. Word-by-word highlighting keeps working: its words
    /// take the new spelling when the word count matches, and are dropped otherwise. Returns how many
    /// captions changed.
    @discardableResult
    mutating func applyCaptionFixes(_ fixes: [CaptionFix]) -> Int {
        var changed = 0
        for fix in fixes {
            guard let index = overlayIndex(fix.id), let text = overlays[index].text, text.isCaption, text.text != fix.fixed else { continue }
            updateText(fix.id) { item in
                item.text = fix.fixed
                if let words = item.words {
                    let tokens = fix.fixed.split(separator: " ").map(String.init)
                    if tokens.count == words.count {
                        item.words = zip(words, tokens).map { TimedWord(text: $1, start: $0.start, end: $0.end) }
                    } else {
                        item.words = nil
                    }
                }
            }
            changed += 1
        }
        return changed
    }
}

// MARK: - TranscriptHighlights from the transcript

/// A run of caption lines the model wants to keep, `first` through `last` (inclusive).
struct TranscriptPick: Sendable, Equatable {
    var first: Int
    var last: Int
}

/// A stretch of the timeline, in seconds.
struct KeptSpan: Sendable, Equatable {
    var start: Double
    var end: Double

    var length: Double { end - start }
}

/// What a highlight cut keeps: the spans of the main track, in order, and the lines they come from.
struct TranscriptCut: Sendable, Equatable {
    var spans: [KeptSpan]
    var lines: [AssistantTranscript.Line]

    var duration: Double { spans.reduce(0) { $0 + $1.length } }
}

enum TranscriptHighlights {
    enum Problem: Error, Equatable {
        case empty, outOfRange, reversed, overlapping
    }

    /// Extra time kept before and after each run of lines so words are not clipped.
    static let padding = 0.15

    /// Checks the model's picks strictly: every index inside `0..<lineCount`, `first <= last`, and no
    /// two picks sharing a line (exact repeats are dropped). Returns the picks in time order.
    static func validated(_ picks: [TranscriptPick], lineCount: Int) throws -> [TranscriptPick] {
        var unique: [TranscriptPick] = []
        for pick in picks where !unique.contains(pick) { unique.append(pick) }
        guard !unique.isEmpty else { throw Problem.empty }
        for pick in unique {
            guard pick.first >= 0, pick.last >= 0, pick.first < lineCount, pick.last < lineCount else { throw Problem.outOfRange }
            guard pick.first <= pick.last else { throw Problem.reversed }
        }
        let sorted = unique.sorted { $0.first < $1.first }
        for (a, b) in zip(sorted, sorted.dropFirst()) where b.first <= a.last { throw Problem.overlapping }
        return sorted
    }

    /// The spans to keep for validated picks: each run from its first line's start to its last
    /// line's end, padded, kept inside `0...limit` (the main track), merged where they touch, and
    /// dropped when shorter than the minimum clip length.
    static func plan(_ picks: [TranscriptPick], lines: [AssistantTranscript.Line], limit: Double) -> TranscriptCut {
        var spans: [KeptSpan] = []
        var kept: [AssistantTranscript.Line] = []
        for pick in picks {
            guard lines.indices.contains(pick.first), lines.indices.contains(pick.last) else { continue }
            let start = max(0, lines[pick.first].start - padding)
            let end = min(limit, lines[pick.last].end + padding)
            guard end - start >= Timeline.minimumDuration else { continue }
            kept.append(contentsOf: lines[pick.first ... pick.last])
            if let last = spans.last, start <= last.end + 1e-9 {
                spans[spans.count - 1].end = max(last.end, end)
            } else {
                spans.append(KeptSpan(start: start, end: end))
            }
        }
        return TranscriptCut(spans: spans, lines: kept)
    }
}

extension Project {
    /// Keeps only `spans` of the main track (sorted, not overlapping) and closes the gaps: each main
    /// clip is cut to the parts inside the spans (with the same split as the Split tool). Overlays,
    /// audio and markers that start inside a kept span move with it; captions and markers in removed
    /// time are deleted; other items that start in removed time move to the start of the next kept
    /// span. Returns false (and changes nothing) when no span touches the main track.
    @discardableResult
    mutating func keepOnlyMainTrack(_ spans: [KeptSpan]) -> Bool {
        let total = Timeline.mainDuration(of: clips)
        let spans = spans.map { KeptSpan(start: max(0, $0.start), end: min(total, $0.end)) }
            .filter { $0.length >= Timeline.minimumDuration }
            .sorted { $0.start < $1.start }
        guard !spans.isEmpty else { return false }
        let starts = Timeline.starts(of: clips)
        var result: [Clip] = []
        var usedIDs = Set<UUID>()
        for (index, clip) in clips.enumerated() {
            let begin = starts[index]
            let end = begin + clip.duration
            for span in spans where span.end > begin + 1e-9 && span.start < end - 1e-9 {
                let from = max(span.start, begin) - begin
                let to = min(span.end, end) - begin
                guard var piece = Self.mainTrackPiece(of: clip, from: from, to: to) else { continue }
                if !usedIDs.insert(piece.id).inserted {
                    piece.id = UUID()
                    piece.keyframes = piece.keyframes.map { var k = $0; k.id = UUID(); return k }
                    usedIDs.insert(piece.id)
                }
                // A transition stays only where the kept time runs on into the next clip.
                let runsOn = to >= clip.duration - 1e-9 && span.end > end + 1e-9
                piece.transitionOut = runsOn ? clip.transitionOut : nil
                result.append(piece)
            }
        }
        guard !result.isEmpty else { return false }
        result[result.count - 1].transitionOut = nil
        clips = result

        var offsets: [Double] = []
        var running = 0.0
        for span in spans {
            offsets.append(running)
            running += span.length
        }
        let newTotal = running
        func mapped(_ time: Double) -> Double? {
            for (index, span) in spans.enumerated() where time >= span.start - 1e-9 && time < span.end - 1e-9 {
                return offsets[index] + max(0, time - span.start)
            }
            return nil
        }
        func nextStart(_ time: Double) -> Double {
            for (index, span) in spans.enumerated() where span.start >= time - 1e-9 { return offsets[index] }
            return newTotal
        }
        overlays = overlays.compactMap { item in
            var item = item
            if let time = mapped(item.start) {
                item.start = time
            } else if item.text?.isCaption == true {
                return nil
            } else {
                item.start = nextStart(item.start)
            }
            return item
        }
        for index in audio.indices {
            audio[index].start = mapped(audio[index].start) ?? nextStart(audio[index].start)
        }
        if let list = markers {
            let kept = list.compactMap(mapped)
            markers = kept.isEmpty ? nil : kept.sorted()
        }
        return true
    }

    /// The part of `clip` from `from` to `to` seconds after its start (timeline time). A cut closer
    /// than the minimum length to an edge is not made. A compound clip cannot be cut: it is kept whole
    /// when at least half of it is inside, dropped otherwise.
    static func mainTrackPiece(of clip: Clip, from: Double, to: Double) -> Clip? {
        guard to - from >= Timeline.minimumDuration else { return nil }
        if clip.isCompound { return to - from >= clip.duration / 2 ? clip : nil }
        var part = clip
        var offset = 0.0
        if from >= Timeline.minimumDuration, let (_, right) = Self.split(part, atLocal: from) {
            part = right
            offset = from
        }
        let length = to - offset
        if part.duration - length >= Timeline.minimumDuration, let (left, _) = Self.split(part, atLocal: length) {
            part = left
        }
        return part
    }
}

// MARK: - Natural-language commands

/// A command as the model fills it in: plain strings and a number, decoded by `AssistantCommand.parse`.
struct AssistantRawCommand: Sendable, Equatable {
    var action: String
    var scope: String
    var number: Double
    var name: String
}

/// What a command acts on.
enum CommandScope: Sendable, Equatable {
    /// The selected clip or audio, or the main clip under the playhead when nothing is selected.
    case selection
    /// Every clip (main track and overlays).
    case all
}

/// The small, safe set of edits the assistant may make. Each maps to an existing operation.
enum AssistantCommand: Sendable, Equatable {
    case setSpeed(Double, CommandScope)
    case multiplySpeed(Double, CommandScope)
    case mute(Bool, CommandScope)
    /// Volume factor, 0...2 (1 is the original level).
    case volume(Double, CommandScope)
    case captionColor(RGBA)
    case addMarker
    case aspect(AspectRatio)
    /// A filter id from `FilterLibrary.filters`; nil removes the filter.
    case filter(String?, CommandScope)

    /// Most commands taken from one request.
    static let maximumCount = 5

    /// Decodes a command, or nil when the action is unknown or its parameter makes no sense.
    static func parse(_ raw: AssistantRawCommand) -> AssistantCommand? {
        let action = normalized(raw.action)
        let scope: CommandScope = ["all", "tudo", "todos", "todas", "every", "everything"].contains(normalized(raw.scope)) ? .all : .selection
        let number = raw.number.isFinite ? raw.number : 0
        switch action {
        case "faster":
            return .multiplySpeed(number > 1.05 && number <= 10 ? number : 1.5, scope)
        case "slower":
            if number > 0.1, number < 0.95 { return .multiplySpeed(number, scope) }
            if number > 1.05, number <= 10 { return .multiplySpeed(1 / number, scope) }
            return .multiplySpeed(1 / 1.5, scope)
        case "setspeed":
            guard number >= 0.1, number <= 10 else { return nil }
            return .setSpeed(number, scope)
        case "mute":
            return .mute(true, scope)
        case "unmute":
            return .mute(false, scope)
        case "volume":
            guard number >= 0, number <= 200 else { return nil }
            return .volume(number > 2 ? number / 100 : number, scope)
        case "captioncolor":
            return color(named: raw.name).map { AssistantCommand.captionColor($0) }
        case "addmarker":
            return .addMarker
        case "aspectratio":
            return aspect(named: raw.name).map { AssistantCommand.aspect($0) }
        case "filter":
            if ["none", "nenhum", "nenhuma", "sem filtro", "off"].contains(normalized(raw.name)) { return .filter(nil, scope) }
            return filterID(named: raw.name).map { AssistantCommand.filter($0, scope) }
        case "removefilter":
            return .filter(nil, scope)
        default:
            return nil
        }
    }

    /// The decoded commands of a request: unknown ones dropped, exact repeats dropped, at most `maximumCount`.
    static func parse(_ raws: [AssistantRawCommand]) -> [AssistantCommand] {
        var result: [AssistantCommand] = []
        for raw in raws {
            guard let command = parse(raw), !result.contains(command) else { continue }
            result.append(command)
            if result.count == maximumCount { break }
        }
        return result
    }

    static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    }

    static func color(named name: String) -> RGBA? {
        switch normalized(name) {
        case "branco", "branca", "white": RGBA.white
        case "preto", "preta", "black": RGBA.black
        case "amarelo", "amarela", "yellow": RGBA.yellow
        case "vermelho", "vermelha", "red": RGBA.red
        case "rosa", "pink": RGBA.pink
        case "azul", "blue": RGBA.blue
        case "ciano", "cyan", "azul claro": RGBA.cyan
        case "verde", "green": RGBA.green
        case "laranja", "orange": RGBA.palette[8]
        case "roxo", "roxa", "violeta", "lilas", "purple", "violet": RGBA.palette[9]
        case "cinza", "gray", "grey": RGBA.palette[10]
        default: nil
        }
    }

    static func aspect(named name: String) -> AspectRatio? {
        let key = normalized(name).replacingOccurrences(of: " ", with: "")
        if let ratio = AspectRatio.allCases.first(where: { $0.label.lowercased() == key }) { return ratio }
        switch key {
        case "vertical", "stories", "reels", "tiktok", "retrato", "portrait": return .r9x16
        case "horizontal", "paisagem", "landscape", "widescreen", "youtube": return .r16x9
        case "quadrado", "square": return .r1x1
        case "cinema", "cinemascope", "ultrawide": return .r21x9
        case "feed", "instagram": return .r4x5
        default: return nil
        }
    }

    static func filterID(named name: String) -> String? {
        let key = normalized(name)
        guard !key.isEmpty else { return nil }
        switch key {
        case "preto e branco", "pb", "p&b", "black and white", "bw", "b&w": return "mono"
        default: break
        }
        return FilterLibrary.filters.first { normalized($0.id) == key || normalized($0.name) == key }?.id
    }
}

/// Where the command runs: the selection and the playhead when it was confirmed.
struct AssistantContext: Sendable, Equatable {
    var selection: Selection?
    var time: Double
}

extension Project {
    /// What a command with this scope acts on: clips (main track as `.clip`, overlays as `.overlay`)
    /// and, for the selection, a selected audio item. Gaps are never included.
    func commandTargets(_ scope: CommandScope, context: AssistantContext) -> [Selection] {
        switch scope {
        case .all:
            let main = clips.filter { !$0.isGapClip }.map { Selection.clip($0.id) }
            let over = overlays.filter { $0.clip != nil }.map { Selection.overlay($0.id) }
            return main + over
        case .selection:
            switch context.selection {
            case .clip(let id):
                return clip(id).map { $0.isGapClip ? [] : [Selection.clip(id)] } ?? []
            case .overlay(let id):
                return overlayIndex(id).flatMap { overlays[$0].clip != nil ? [Selection.overlay(id)] : nil } ?? []
            case .audio(let id):
                return audioIndex(id) != nil ? [.audio(id)] : []
            case .transition, nil:
                guard let index = Timeline.clipIndex(at: context.time, in: clips), !clips[index].isGapClip else { return [] }
                return [.clip(clips[index].id)]
            }
        }
    }

    /// Applies one command with the editor's existing operations. Returns false when it had nothing
    /// to act on.
    @discardableResult
    mutating func applyAssistant(_ command: AssistantCommand, context: AssistantContext) -> Bool {
        let before = self
        switch command {
        case .setSpeed(let speed, let scope):
            setSpeed(speed, for: commandTargets(scope, context: context))
        case .multiplySpeed(let factor, let scope):
            for target in commandTargets(scope, context: context) {
                switch target {
                case .clip(let id), .overlay(let id):
                    if let current = clip(id)?.speed { setSpeed(id, current * factor) }
                case .audio(let id):
                    if let index = audioIndex(id) { setSpeed(id, audio[index].speed * factor) }
                case .transition:
                    break
                }
            }
        case .mute(let muted, let scope):
            setMuted(muted, for: commandTargets(scope, context: context))
        case .volume(let level, let scope):
            let clamped = Motion.clamp(level, 0, 2)
            for target in commandTargets(scope, context: context) {
                switch target {
                case .clip(let id), .overlay(let id):
                    updateClip(id) {
                        $0.volume = clamped
                        $0.muted = clamped == 0 ? $0.muted : false
                    }
                case .audio(let id):
                    updateAudio(id) { $0.volume = clamped }
                case .transition:
                    break
                }
            }
        case .captionColor(let color):
            for index in overlays.indices where overlays[index].text?.isCaption == true {
                if var text = overlays[index].text {
                    text.style.color = color
                    overlays[index].text = text
                }
            }
        case .addMarker:
            if !hasMarker(near: context.time) { toggleMarker(at: context.time) }
        case .aspect(let ratio):
            canvas.aspect = ratio
        case .filter(let id, let scope):
            for target in commandTargets(scope, context: context) {
                switch target {
                case .clip(let clipID), .overlay(let clipID):
                    updateClip(clipID) { $0.filter = id.map { FilterSetting(id: $0) } }
                case .audio, .transition:
                    break
                }
            }
        }
        return self != before
    }

    /// Applies commands in order; returns how many changed something.
    @discardableResult
    mutating func applyAssistantCommands(_ commands: [AssistantCommand], context: AssistantContext) -> Int {
        var changed = 0
        for command in commands {
            if applyAssistant(command, context: context) { changed += 1 }
        }
        return changed
    }
}

extension AssistantCommand {
    /// What the command will do, for the review list.
    var summary: String {
        switch self {
        case .setSpeed(let speed, let scope):
            let value = Self.speedText(speed)
            return String(localized: "Velocidade \(value): \(scope.label)")
        case .multiplySpeed(let factor, let scope):
            let value = Self.speedText(factor)
            return factor >= 1
                ? String(localized: "Mais rápido (×\(value)): \(scope.label)")
                : String(localized: "Mais lento (×\(value)): \(scope.label)")
        case .mute(let muted, let scope):
            return muted ? String(localized: "Silenciar: \(scope.label)") : String(localized: "Ativar o som: \(scope.label)")
        case .volume(let level, let scope):
            let value = "\(Int((level * 100).rounded()))%"
            return String(localized: "Volume \(value): \(scope.label)")
        case .captionColor(let color):
            let name = Self.colorName(color)
            return String(localized: "Cor das legendas: \(name)")
        case .addMarker:
            return String(localized: "Adicionar um marcador no cursor")
        case .aspect(let ratio):
            let label = ratio.label
            return String(localized: "Formato do vídeo: \(label)")
        case .filter(let id, let scope):
            guard let id else { return String(localized: "Tirar o filtro: \(scope.label)") }
            let name = FilterLibrary.name(ofFilter: id)
            return String(localized: "Filtro \(name): \(scope.label)")
        }
    }

    private static func speedText(_ value: Double) -> String {
        String(format: "%.2g", value)
    }

    private static func colorName(_ color: RGBA) -> String {
        switch color {
        case .white: String(localized: "branco")
        case .black: String(localized: "preto")
        case .yellow: String(localized: "amarelo")
        case .red: String(localized: "vermelho")
        case .pink: String(localized: "rosa")
        case .blue: String(localized: "azul")
        case .cyan: String(localized: "ciano")
        case .green: String(localized: "verde")
        case RGBA.palette[8]: String(localized: "laranja")
        case RGBA.palette[9]: String(localized: "roxo")
        default: String(localized: "cinza")
        }
    }
}

extension CommandScope {
    var label: String {
        switch self {
        case .selection: String(localized: "item selecionado ou clipe no cursor")
        case .all: String(localized: "todos os clipes")
        }
    }
}

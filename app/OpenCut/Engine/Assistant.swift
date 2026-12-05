import Foundation
import FoundationModels

// The only file that talks to Apple's on-device language model (Foundation Models, spec 051).
// Every answer is turned into plain values here and validated by `Model/AssistantEdits.swift`.
// No network: the model runs on the device and the system manages it (Apple Intelligence).

@Generable
struct GeneratedPublishing {
    @Guide(description: "A short, catchy title for the video, at most 60 characters, in the language of the transcript")
    var title: String
    @Guide(description: "A description of the video in two or three sentences, in the language of the transcript")
    var summary: String
    @Guide(description: "Five to eight relevant hashtags, each one word starting with #")
    var hashtags: [String]
}

@Generable
struct GeneratedCaptionLine {
    @Guide(description: "The number of the line, exactly as given in brackets")
    var index: Int
    @Guide(description: "The same line with corrected punctuation, capitalization and accents, and the same words")
    var text: String
}

@Generable
struct GeneratedCaptionFixes {
    @Guide(description: "One entry for each line that was given")
    var lines: [GeneratedCaptionLine]
}

@Generable
struct GeneratedRange {
    @Guide(description: "Number of the first line of the moment")
    var first: Int
    @Guide(description: "Number of the last line of the moment, not smaller than first")
    var last: Int
}

@Generable
struct GeneratedHighlights {
    @Guide(description: "The best moments, in time order, never sharing a line")
    var ranges: [GeneratedRange]
}

@Generable
struct GeneratedCommand {
    @Guide(description: "One of: faster, slower, setSpeed, mute, unmute, volume, captionColor, addMarker, aspectRatio, filter, removeFilter")
    var action: String
    @Guide(description: "all when the user means every clip or everything, otherwise selection")
    var scope: String
    @Guide(description: "For setSpeed, faster or slower: the speed factor such as 2 or 0.5. For volume: a percentage from 0 to 200. Otherwise 0")
    var number: Double
    @Guide(description: "For captionColor: a colour name. For aspectRatio: 9:16, 16:9, 1:1, 4:5, 3:4, 4:3, 21:9 or original. For filter: the filter name. Otherwise empty")
    var name: String
}

@Generable
struct GeneratedCommands {
    @Guide(description: "The edits the user asked for, at most five; empty when the request is not one of the known actions")
    var commands: [GeneratedCommand]
}

/// Calls to the on-device model. Each call uses a new session (no history), so requests stay
/// independent and inside the small context window.
enum Assistant {
    static var availability: AssistantAvailability {
        let state = SystemLanguageModel.default.availability
        if case .available = state { return .available }
        if case .unavailable(.deviceNotEligible) = state { return .deviceNotEligible }
        if case .unavailable(.appleIntelligenceNotEnabled) = state { return .appleIntelligenceOff }
        if case .unavailable(.modelNotReady) = state { return .modelNotReady }
        return .unavailable
    }

    static func publishing(transcript: String) async throws -> PublishingSuggestion {
        let session = LanguageModelSession(instructions: """
            You help a video creator publish a video. You read the transcript of what is said in the video and write \
            a title, a description and hashtags for social networks. Write in the same language as the transcript. \
            Do not invent facts that are not in the transcript.
            """)
        let prompt = "Transcript:\n\(transcript)"
        let response = try await session.respond(to: prompt, generating: GeneratedPublishing.self)
        let content = response.content
        return PublishingSuggestion.cleaned(title: content.title, summary: content.summary, hashtags: content.hashtags)
    }

    /// Proposed corrections for numbered caption lines (`[index] text`), as `(index, text)` pairs.
    static func captionFixes(numbered: String) async throws -> [(index: Int, text: String)] {
        let session = LanguageModelSession(instructions: """
            You correct automatic captions. For each numbered line, fix only punctuation, capitalization and accents. \
            Never add, remove, reorder or replace words, and never merge or split lines. Keep each line's number. \
            Keep the language of the captions.
            """)
        let prompt = "Lines:\n\(numbered)"
        let response = try await session.respond(to: prompt, generating: GeneratedCaptionFixes.self)
        return response.content.lines.map { (index: $0.index, text: $0.text) }
    }

    /// The best moments of numbered caption lines for a video of about `target` seconds.
    static func highlights(numbered: String, target: Int) async throws -> [TranscriptPick] {
        let session = LanguageModelSession(instructions: """
            You edit videos. You get the numbered caption lines of a video with how long each line lasts. \
            Pick the most interesting, complete moments (whole sentences) so that together they last about the \
            target duration. Each moment is a run of consecutive lines given by its first and last line number. \
            Moments must not overlap and must be in time order.
            """)
        let prompt = "Target duration: \(target) seconds.\nLines (number, duration, text):\n\(numbered)"
        let response = try await session.respond(to: prompt, generating: GeneratedHighlights.self)
        return response.content.ranges.map { TranscriptPick(first: $0.first, last: $0.last) }
    }

    /// The edits a request in natural language asks for, as raw commands.
    static func commands(for request: String) async throws -> [AssistantRawCommand] {
        let session = LanguageModelSession(instructions: """
            You turn a video editor user's request into edit commands. The user may write in Portuguese or English. \
            Known actions: faster (speed up), slower (slow down), setSpeed (an exact speed), mute, unmute, \
            volume (a percentage), captionColor (colour of the captions), addMarker (a marker at the playhead), \
            aspectRatio (the video format), filter (apply a filter by name), removeFilter. \
            Use only these actions. If the request asks for something else, return no commands.
            """)
        let response = try await session.respond(to: request, generating: GeneratedCommands.self)
        return response.content.commands.map {
            AssistantRawCommand(action: $0.action, scope: $0.scope, number: $0.number, name: $0.name)
        }
    }
}

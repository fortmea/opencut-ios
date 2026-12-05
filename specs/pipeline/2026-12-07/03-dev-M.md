# 03 Development, Squad M (Assistant), cycle 2026-12-07

Spec: `specs/051-on-device-assistant/spec.md`. **Not compiled** (Linux, no Swift toolchain): leadership compiles in CI.
New tests: `app/OpenCutTests/AssistantTests.swift` (5 suites, 26 tests), written against the pure code only; none
loads the model.

## Done

One **Assistente** tool (project tool bar, after Stickers) opening `Panel.assistant`:

1. **Title, description and hashtags** from the captions (plain transcript, 5 000-character budget), cleaned by
   `PublishingSuggestion.cleaned`; **Copiar título** / **Copiar tudo** (`UIPasteboard`). No captions: message +
   **Abrir Legendas**.
2. **Caption clean-up**: chunks of 25 numbered lines; `CaptionCleanup.fixes` accepts only fixes that keep the same
   words (case/accents/punctuation ignored), max `max(84, original)` chars, known index, first per index. Review list
   (original struck through → fixed), **Aplicar N correções** = one `edit` (`Project.applyCaptionFixes`): timings
   untouched; karaoke words re-spelled when the count matches, dropped otherwise.
3. **Highlights**: target 15/30/60/90 s; numbered lines with durations; `TranscriptHighlights.validated` (strict: empty,
   out of range, reversed, overlapping → whole answer rejected; exact repeats dropped) → `TranscriptHighlights.plan`
   (padding 0.15 s, clamp to main track, merge) → review (count, length vs total, kept lines) → **Cortar o vídeo** =
   one `edit` (`Project.keepOnlyMainTrack`, built on `Project.split`). Overlays/audio/markers in kept spans move with
   them; captions/markers in removed time are deleted; other items starting in removed time go to the next kept span.
4. **Commands**: text field → `@Generable` list `{action, scope, number, name}` → `AssistantCommand.parse` (safe set:
   faster/slower/setSpeed, mute/unmute, volume, captionColor, addMarker, aspectRatio, filter/removeFilter; max 5, repeats
   dropped) → review list (`summary`) → **Aplicar** = one `edit` (`Project.applyAssistantCommands`, existing `setSpeed`,
   `setMuted`, `updateClip`, `toggleMarker`, `canvas.aspect`). Scope `selection` = selected clip/overlay clip/audio, else
   the main clip under the playhead; `all` = main clips (no gaps) + overlay clips.
- Availability: `Assistant.availability` → `AssistantAvailability` with a message per reason (device not eligible,
  Apple Intelligence off, model not ready, other); the panel shows it instead of the tools. Inside a compound clip the
  panel asks to leave the group.
- Work runs in a panel-owned `Task` with a progress row and **Cancelar**; closing the panel cancels it.

## Files

- New: `Engine/Assistant.swift` (only file importing `FoundationModels`), `Model/AssistantEdits.swift` (pure),
  `Editor/EditorModel+Assistant.swift`, `UI/AssistantPanel.swift`, `OpenCutTests/AssistantTests.swift`,
  `specs/051-on-device-assistant/spec.md`.
- Shared, additive one-liners: `EditorModel.swift` (`case assistant` in `Panel`), `Panels.swift` (switch case),
  `PanelTarget.swift` (`(.assistant, _): true`), `EditorView.swift` (detents), `EditorToolbar.swift` (tool button),
  `HelpContent.swift` (new topic "assistant"), `Localizable.xcstrings` (≈60 keys inserted by key, English for all;
  plurals for "%lld legenda(s) corrigida(s)." and "Aplicar %lld correções"), `docs/guide/text.md`,
  `docs/en/guide/text.md` (new "Assistente/Assistant" section).
- No new `Codable` fields, no Info.plist change (Foundation Models needs no permission), no networking.

## Tests (pure / editor, no model)

Availability messages; transcript lines (order, captions only, tidy), numbered budget and durations, plain cut;
publishing clean-up; clean-up acceptance rules, proposal filtering, chunking, applying with karaoke; highlight
validation (each error), plan (padding, clamp, merge, empty), `keepOnlyMainTrack` (pieces, source starts, unique ids,
overlays/captions/audio/markers mapping, transitions, no-op), `mainTrackPiece` slivers; command parsing (every action,
aliases, invalid values, NaN, limit/dedupe), summaries; applying commands (all/selection/playhead fallback, gaps,
audio target, mute, volume, colour, marker idempotent, ratio, filter on/off, text selection = no target); editor: each
apply is one undo step, invalid picks throw `AssistantError.unusableAnswer`; `Panel.assistant.follows` every kind.
Tool title "Assistente"/"Assistant" is short enough for `everyToolTitleFitsItsTileInBothLanguages`.

## Gaps

- Highlight cut does not cut audio items (voice-over/extracted audio spanning removed time desyncs; music just moves).
- Compound clips are kept whole or dropped by the highlight cut (cannot be split).
- Only the first ~5 000 characters of captions are considered for title and highlights.
- Not cancellable through the global busy overlay (the panel has its own Cancelar).
- No UI test (needs Apple Intelligence on the simulator host; the panel shows the unavailable message otherwise).

## Device-only unknowns

- Answer quality and latency in pt-BR for each action; how many clean-up lines pass the strict same-words rule.
- Whether context-window errors happen with the chosen budgets (5 000 chars, 25 lines/chunk).
- Guardrail false positives on ordinary speech (shown as the system error text).

## APIs I was not 100% sure about (check first when compiling)

- `app/OpenCut/Engine/Assistant.swift:2` `import FoundationModels` (auto-linked; no project.yml change made).
- `Assistant.swift:8,18,26,32,40,46,58` `@Generable` on structs with `String`, `Int`, `Double`, `[String]`, `[Struct]`
  properties; `:10…60` `@Guide(description:)` on each property.
- `Assistant.swift:68` `SystemLanguageModel.default.availability`; `:69–72` pattern matching `.available` and
  `.unavailable(.deviceNotEligible / .appleIntelligenceNotEnabled / .modelNotReady)` (used `if case`, no switch, so a
  new reason cannot break exhaustiveness).
- `Assistant.swift:77,90,102,115` `LanguageModelSession(instructions: String)`.
- `Assistant.swift:83,96,109,122` `session.respond(to: String, generating: T.self)` and `response.content`.
- Concurrency: `enum Assistant` static `async` functions are nonisolated; the session is local to each call and only
  plain `Sendable` values are returned to the main actor. If `LanguageModelSession` or the `@Generable` structs trip
  strict-concurrency diagnostics, that is where.
- `app/OpenCut/UI/AssistantPanel.swift:91` `TextField(_:text:axis:)` + `.lineLimit(1 ... 3)`; `:166–168`
  `.textSelection(.enabled)`; `:238` `UIPasteboard.general.string`.
- `app/OpenCutTests/AssistantTests.swift` uses `#expect(throws: <Equatable error>) { … }`; mutating calls were kept out of
  `#expect(...)` on purpose.

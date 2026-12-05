# 046 Caption translation

Cycle 2026-12-07, squad K (Speech). Charter: `specs/pipeline/2026-12-07/00-charter.md`.

## Goal

Translate the project's captions on the device with Apple's `Translation` framework, either replacing them (one undo
step) or exporting a translated `.srt` through the existing SRT export, with a clear message when the language pair is
not available on the device.

## User stories

- As a creator I open Legendas → Traduzir legendas, pick a language and replace my captions with the translation; Undo
  brings the originals back.
- As a creator delivering two languages I export a translated `.srt` while keeping the original captions in the video.
- As a creator whose language pack is missing I am asked by the system to download it (the app itself has no network
  code); if the pair is unsupported I am told so.

## Decision: replace or export, no second caption set

Two actions instead of a second caption set in the project:
- **Substituir as legendas**: the text of every caption is replaced; start, duration, style, position and animations
  are kept. Captions with karaoke get new word times shared out by letters over the line (the original word times
  belong to the other language), so the highlight keeps working. One `edit` → one undo step.
- **Exportar SRT traduzido**: `Project.translatedCaptionCues` + `SRT.format` → `<project>.<lang>.srt`, shared with the
  share sheet. The project does not change.

Why: a second set would need a new `Codable` field (caption language/set id) that older app versions ignore, both sets
on screen at once, and two-language SRT export rules. Replace + export covers "translated video" and "bilingual
delivery" with no model change.

## Design

- `Model/CaptionTranslation.swift` (pure): target language list (own names), `sources(in:)` (captions in time
  order), `texts(from:)` (responses matched by client identifier = caption id), `timedWords(for:duration:)`,
  `Project.replaceCaptionTexts(_:)`, `Project.translatedCaptionCues(_:)`.
- `Editor/EditorModel+CaptionTranslation.swift`: `applyCaptionTranslation` (one undo step, toast with the count),
  `exportTranslatedSRT`.
- `UI/CaptionTranslationView.swift`: sheet from the captions panel (button id `captions-translate`, shown when there are
  captions). `.translationTask(configuration)` is the entry point: tapping an action sets a
  `TranslationSession.Configuration(source: nil, target:)` (or `invalidate()`s the same one to run again). The action
  closure is `@Sendable`, so the session stays in that task; it reads the caption texts from the main actor, calls
  `translations(from:)` (batch; the system may ask to download languages), and hands only strings back. Source language
  `nil`: the framework detects it (and asks the user when it cannot).
- Errors: `TranslationError` cases mapped to clear messages (unsupported pair/source/target, cannot identify language,
  not installed); anything else shows the framework's description.

## Acceptance criteria

- Pure tests: sources order (captions only), id matching (unknown/empty ignored), replace keeps times/style/position,
  karaoke still highlights after translation, word time sharing, translated cues without touching the project.
- Editor tests: replace is one undo step; nothing translated → no undo step; translated SRT round-trips and the
  project keeps its captions.

## Non-goals

- Translating ordinary (non-caption) texts; choosing the source language; bilingual captions on screen.

## Risks

- `translationTask` closure isolation and `TranslationSession` sendability under Swift 6 (see report).
- The framework rejects batches that mix languages; captions from one recognition run are one language.

## Device-only checks

1. pt-BR → en with languages installed: replace, undo, export SRT.
2. Language not installed: the system download prompt appears; declining shows a message.
3. Unsupported pair shows the message.

# 045 Captions with SpeechAnalyzer

Cycle 2026-12-07, squad K (Speech). Charter: `specs/pipeline/2026-12-07/00-charter.md`.

## Goal

Automatic captions use iOS 26's `SpeechAnalyzer` + `SpeechTranscriber` (on-device, better word timing, more languages)
whenever the transcriber supports the spoken language and its model is installed, and keep today's on-device
`SFSpeechRecognizer` path (`Engine/Captioner.swift`) as the fallback. Word timings keep feeding the karaoke captions.

## User stories

- As a creator I tap Legendas → Gerar legendas and get captions with accurate word-by-word highlighting, without any
  network use by the app.
- As a creator whose language has a new model that is not installed yet, I see that in the captions panel and can ask
  the system to install it; until then the older on-device recogniser is used when it can do the language.
- As a creator whose language has no on-device recognition at all, I get a clear message (never a server fallback).

## Design

- `Engine/SpeechTranscription.swift` (the only file that touches the new API):
  - `makeTranscriber(locale)`: `SpeechTranscriber(locale:transcriptionOptions: [], reportingOptions: [],
    attributeOptions: [.audioTimeRange])` (final results only, with word time ranges).
  - `support(for:) -> SpeechSupport`: `SpeechTranscriber.isAvailable`, `supportedLocale(equivalentTo:)`,
    `AssetInventory.status(forModules:)` (installed / supported·downloading → installable / unsupported) and
    `SFSpeechRecognizer.supportsOnDeviceRecognition` for the fallback.
  - `installModel(for:)`: `AssetInventory.assetInstallationRequest(supporting:)` → `downloadAndInstall()`. Only on the
    user's tap ("Instalar modelo de fala do sistema"). The download is done by the system; the app has no networking
    code (constitution I).
  - `words(in:locale:audioSeconds:)`: analyser when `SpeechSupport.engine == .analyzer`; if the analyser throws (not a
    cancellation) and the recogniser can do the language, falls back to `Captioner.words`; otherwise
    `CaptionError.unavailable`.
  - `analyzerWords`: `SpeechAnalyzer(modules: [transcriber])`, results collected with `async let` while
    `analyzeSequence(from: AVAudioFile)` + `finalizeAndFinish(through:)` run (Apple's documented file pattern);
    cancelling the task (busy overlay Cancelar) calls `cancelAndFinishNow()`.
- `SpeechSupport` (pure): `engine` = analyser if installed, else recogniser if available, else nil; `canInstall`.
- `Model/TranscriptWords.swift` (pure): the transcriber reports `AttributedString` runs with
  `AttributeScopes.SpeechAttributes.TimeRangeAttribute`. Runs are turned into `HeardWord`s: a run with a space before it
  starts a word, a run without continues it (suffixes, punctuation), a run with inner spaces is split by letters, runs
  without a time join the neighbouring word, every result starts a new word. The words then go through the unchanged
  `Captioner.lines` and `Karaoke.timedWords`, so line breaking and karaoke behave as before.
- `EditorModel.runCaptions` changes one call (`Captioner.words` → `SpeechTranscription.words`). Permission handling,
  timeouts of the old path, busy overlay and the one-undo-step edit are unchanged.
- UI: `UI/SpeechModelStatusView.swift` under the language picker of the captions panel: one line saying which engine
  will be used (id `speech-engine-status`), and the install button (id `speech-install-model`) when `canInstall`.

## Acceptance criteria

- Pure tests: run-to-word merging (spaces, suffixes, punctuation with and without time, multi-word runs, result
  boundaries, empty runs); words → lines → karaoke highlight; engine choice and install offer.
- No new `Codable` fields; projects are unchanged (captions are ordinary text items as before).

## Non-goals

- Live (microphone) transcription, alternatives, confidence display, `SpeechDetector`.
- Reserving locales (`AssetInventory.reserve`), progress of the system download.

## Risks

- API details compiled for the first time in CI (see the squad report's uncertain-API list).
- `analyzeSequence(from:)` with the `.m4a` written by `Captioner.exportSound`: the analyser is expected to convert
  the file's format itself. If not, convert with `SpeechAnalyzer.bestAvailableAudioFormat` first.
- Whether `SpeechTranscriber` needs the Speech Recognition permission: the existing prompt is kept before captioning.

## Device-only checks

1. pt-BR and en-US captions with the model installed: word timing and karaoke look right.
2. A language that needs the model: the panel offers the install, the system installs it, the status changes.
3. Cancel during analysis stops quickly; a language with neither engine shows the message.

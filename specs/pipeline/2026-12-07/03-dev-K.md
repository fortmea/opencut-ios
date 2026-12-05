# 03 Development, Squad K (Speech), cycle 2026-12-07

Specs: `specs/045-speech-analyzer/spec.md`, `specs/046-caption-translation/spec.md`, `specs/047-silence-cut/spec.md`.
Tests: new file `app/OpenCutTests/SpeechTests.swift` (10 suites, ~50 tests). **Not compiled or run**: this cycle has no Mac;
leadership compiles in CI. No new `Codable` fields, no new permissions (speech permission already in Info.plist).

## 045 Captions with SpeechAnalyzer: done (device-only engine)
- `Engine/SpeechTranscription.swift` is the only file that uses the iOS 26 Speech API: `SpeechTranscriber` (final results
  with `.audioTimeRange`), `SpeechAnalyzer.analyzeSequence(from:)` + `finalizeAndFinish(through:)`, results collected with
  `async let` (Apple's documented file pattern), cancel → `cancelAndFinishNow()`. `AssetInventory.status(forModules:)` for the
  model state; `assetInstallationRequest(supporting:)` → `downloadAndInstall()` only on the user's tap (system download, no
  app networking).
- Fallback: `SpeechSupport.engine` = analyser when its model is installed, else `SFSpeechRecognizer` on device
  (`Captioner.words`, unchanged), else `CaptionError.unavailable`. An analyser failure (not cancel) falls back to the recogniser.
- `Model/TranscriptWords.swift` (pure): attributed-string runs → `HeardWord`s (suffixes, punctuation, multi-word runs, untimed
  runs, result boundaries) → unchanged `Captioner.lines` → `Karaoke.timedWords`.
- `EditorModel.runCaptions`: one line changed (`SpeechTranscription.words`). UI: `UI/SpeechModelStatusView.swift` under the
  language picker (engine line + install button).

## 046 Caption translation: done (device-only framework)
- Decision: **replace or export, no second caption set** (spec explains: no model change, no two sets on screen).
- `Model/CaptionTranslation.swift` (pure): sources in time order, id matching (client identifier = caption id), replace keeps
  times/style/position, karaoke words re-timed by letters so the highlight keeps working, translated SRT cues.
- `Editor/EditorModel+CaptionTranslation.swift`: replace = one `edit` (one undo step); translated SRT `<name>.<lang>.srt`
  through `SRT.format` without touching the project.
- `UI/CaptionTranslationView.swift`: sheet from the captions panel ("Traduzir legendas"). `.translationTask(configuration)`
  with a `@Sendable` action, so the session never crosses actors; only strings go to/from the main actor via the
  `@MainActor @Observable CaptionTranslationJob`. Source language nil (auto-detect). `TranslationError` cases → clear messages.

## 047 Silence and filler cut: done
- Pure `Model/SilenceCut.swift`: `LevelMeter` (RMS per 20 ms, chunked), `silences` (threshold dBFS, minimum, padding, no
  padding at the outer edges), fillers (pt/en defaults, editable list, case/punctuation-insensitive, accents kept, phrases
  first, ambiguous ones unticked), `eligibleSpans` (audible video clips, minus transition overlap; never photos, gaps, groups,
  muted), `proposals`, `Project.cutMainSpans` (split at edges with `Project.split`, slivers under 0.1 s go with the cut,
  middle removed with `rippleDeleteClip`, last cut first).
- Sync decision: ripple like "Excluir e fechar espaço" (later overlays/texts/audio/markers move back; markers inside dropped;
  captions entirely inside a cut deleted; items starting before/inside a cut keep their start, so music plays on).
- `Engine/SoundLevels.swift` reads the main-track-only mix (CompositionBuilder on a copy without overlays/audio, exported with
  `Captioner.exportSound`). Fillers via `SpeechTranscription.words`.
- `Editor/EditorModel+SilenceCut.swift`: `analyzeCuts` (busy overlay, nothing changes), `applyCuts` (refused when the main
  track changed since analysis; one undo step). UI: tool **Silêncios** (project tool bar) → `Panel.silenceCut`
  (`UI/SilenceCutPanel.swift`): options, Analisar, review list with toggles and seek, Cortar N.

## Shared files touched (small, additive)
- `Editor/EditorModel.swift`: `case silenceCut` in `Panel`; one call in `runCaptions`.
- `UI/Panels.swift`: `PanelView` case; captions panel gets the status view, the translate button and its sheet.
- `UI/EditorToolbar.swift`: one `ToolButton` ("Silêncios" / "Silences", fits the 70 pt tile).
- `Resources/Localizable.xcstrings`: 44 new keys with English; help bodies for "text" and "edit" replaced (old keys removed;
  their English was out of date and is now complete). `Help/HelpContent.swift`, `docs/guide` + `docs/en/guide` (`text.md`,
  `edit.md`).
- `Panel.follows`: unchanged (the new panel does not edit the selection; default `false`).

## Gaps
- Busy overlay for silence analysis has no Cancel button (the busy-cancel task is private to `EditorModel.swift`; kept the
  shared-file edit minimal). Speech recognition there still has the old recogniser's timeout.
- No UI tests (cannot run here); ids are in place: `silence-analyze`, `silence-apply`, `silence-cut-row`,
  `captions-translate`, `translate-replace`, `translate-export-srt`, `speech-engine-status`, `speech-install-model`.
- Filler detection depends on what the recognisers write: both often omit hesitations ("um", "hum").

## Device-only unknowns
- SpeechAnalyzer quality/timing vs the old recogniser; whether it reads the exported `.m4a` directly (else convert with
  `SpeechAnalyzer.bestAvailableAudioFormat`); whether it needs the Speech Recognition permission (prompt kept).
- System model install UX (prompt/progress) after `downloadAndInstall()`.
- Translation download prompt, batch size limits, quality; behaviour when captions mix languages.
- Silence thresholds on real footage; lip sync after many cuts; time for long timelines.

## APIs I was not 100% sure about (check these first when compiling)
Verified against Apple's documentation JSON (developer.apple.com) where noted; the rest is from memory.
1. `Engine/SpeechTranscription.swift:126`: `run[AttributeScopes.SpeechAttributes.TimeRangeAttribute.self]` (Run key-type
   subscript) and its `Value` being `CMTimeRange` (`.start.seconds`, `.duration.seconds`). Alternative: `run.audioTimeRange`.
2. `Engine/SpeechTranscription.swift:98-116`: `async let` over `transcriber.results` inside `withTaskCancellationHandler`;
   sending the local `AVAudioFile` into the actor method `analyzeSequence(from:)` (region isolation). Docs: `final actor
   SpeechAnalyzer`, `analyzeSequence(from: AVAudioFile) async throws -> CMTime?`, `finalizeAndFinish(through:) async throws`,
   `cancelAndFinishNow() async` (the doc sample writes `try analyzer.cancelAndFinishNow()`, the declaration is `async`, not throwing).
3. `Engine/SpeechTranscription.swift:41`: `SpeechTranscriber(locale:transcriptionOptions:reportingOptions:attributeOptions:)`
   with empty sets (verified declaration).
4. `Engine/SpeechTranscription.swift:46-47`: `SpeechTranscriber.isAvailable` (sync static var) and
   `supportedLocale(equivalentTo:) async` (verified declarations).
5. `Engine/SpeechTranscription.swift:53-58`: `AssetInventory.status(forModules:)` compared with `==` (Status is Equatable; I
   avoided a `switch` because I do not know if the enum is frozen); `assetInstallationRequest(supporting:)`/`downloadAndInstall()`
   at :72-73 (verified).
6. `UI/CaptionTranslationView.swift:149`: `.translationTask(_:action:)` given a `@Sendable` closure literal
   (`{ @Sendable [job] session in`); declared `action: @escaping (TranslationSession) async -> Void`. If the compiler still
   complains about `TranslationSession` sendability, the fallback is calling `session.translations(from:)` directly in a
   main-actor closure as Apple's sample does.
7. `UI/CaptionTranslationView.swift:37`: `TranslationSession.Configuration.invalidate()` assumed `mutating` (called through
   an optional on a stored property) and that a new version re-runs the task.
8. `UI/CaptionTranslationView.swift:79-88`: `TranslationError.x ~= error` (declared `static func ~= (TranslationError, any Error) -> Bool`).
9. `UI/CaptionTranslationView.swift:152-154`: `TranslationSession.Request(sourceText:clientIdentifier:)`, `translations(from:)`,
   `Response.clientIdentifier`/`targetText` (verified declarations).
10. `UI/SpeechModelStatusView.swift:49`: exhaustive `switch` over `(SpeechSupport.Engine?, Bool)` with `.none` patterns.
11. `Engine/SoundLevels.swift`: `AVAudioFile.read(into:frameCount:)`, `floatChannelData` on the processing format
    (standard float, deinterleaved).

# 03 Development, Squad L (Auto edit), cycle 2026-12-07

Specs: `specs/048-auto-color/spec.md`, `specs/049-highlights/spec.md`, `specs/050-sound-classification/spec.md`.
**Not compiled** (no Mac this cycle): written against the iOS 26 SDK from memory and the repo's own patterns
(`Stabilizer` for frame reading, `BeatDetector` for decoding plus a detached task, `runCaptions` for exporting the mix).
New tests: `app/OpenCutTests/AutoEditTests.swift` (52 tests, 6 suites), not run yet.

## 048 Auto colour: done
- Pure mapping in `Model/AutoColor.swift`: `AutoFilterReading` (filter name + number/vector inputs) → `AutoColorSuggestion`
  (optional value per slider). It inverts `FilterLibrary.apply(_:to:)`: exposure = EV/1.5, vibrance, highlights = amount−1
  (≤ 0), shadows, tone curve (middle lift → brightness, quarter-point slope → contrast), colour controls, temperature/tint,
  face balance as a small (±0.3) warmth/tint hint; red-eye/unknown ignored; clamp; dead zone 0.02. Frames averaged.
  `apply` sets only suggested fields (sharpen, vignette, fade untouched); idempotent.
- Engine `Engine/AutoColorAnalyzer.swift`: 3 frames (20/50/80 %) via `AVAssetImageGenerator.images(for:)`, photo via
  `CGImageSource` thumbnail; `CIImage.autoAdjustmentFilters()` read into values.
- UI: **Auto** button on top of the Ajustar panel (`AutoColorButton`, id `adjust-auto`), disabled for gaps/groups.
  `EditorModel.autoColorSelected()` → `applyAutoColor(_:toClip:)` = one `edit`. Busy overlay with Cancel.

## 049 Highlights: done
- Pure in `Model/Highlights.swift`: sample times (2 fps, ≤ 240/clip), frame scores, scene cuts (change ≥ 3× median and ≥ 0.05),
  best window per scene, greedy selection to the target (last piece trimmed around its middle, then story order), beat
  snapping (±0.6 s, piece ≥ 1 s, inside its scene), `plan`, and `Project.applyHighlights` (copies of the clips at speed 1,
  no curve/keyframes/animations/fades/transition; look, crop, volume and stabilization kept).
- Engine `Engine/HighlightAnalyzer.swift`: per frame feature print (distance to previous), faces, aesthetics score
  (`VNCalculateImageAestheticsScoresRequest`; after the first failure it stops and the score uses sharpness), Core Image
  sharpness (`CIEdges` + `CIAreaAverage`) and brightness.
- **Decision:** the reel **replaces the main track** of the current project as one undo step (no new project). Overlays,
  texts, audio and markers stay; photos, gaps and groups leave the track. Documented in the spec and the panel text.
- UI: tool **Destaques** (no selection) → `HighlightsPanel` (15/30/60 s, "Cortar nas batidas da música" using the first music
  item with beats, "Criar destaques"). Progress over all clips, Cancel; unreadable clips skipped.

## 050 Sound classification: done
- Engine `Engine/SoundClassifier.swift`: decode to CAF (`AudioEffects.decode`), `SNClassifySoundRequest(.version1)`,
  overlap 0.5, `SNAudioFileAnalyzer.analyze()` in a synchronous helper inside a detached task, results collected by a
  locked `SNResultsObserving` class into `SoundWindow` values.
- Pure in `Model/SoundClasses.swift`: groups of identifiers (laughter, applause, music, speech), thresholds, window merging
  (gap ≤ 0.75 s), markers (min duration per group, ≥ 1 s apart incl. existing, ≤ 60), timeline mapping of source spans through
  speed slices, project helpers (candidate files, store/prune detected speech, labelled markers add/remove/prune).
- (a) **Sons → Marcar sons**: exports the project mix like captions, classifies, adds labelled markers (one undo step).
  New optional `Project.markerLabels: [MarkerLabel]?` (time + text) next to `markers`; ruler draws the label; jumping to a
  labelled marker toasts it; toggling a marker off drops its label; ripple delete moves labels (small edit in
  `EditOperations.rippleDeleteClip`); "Apagar marcadores de sons".
- (b) **Abaixar sob: Fala**: third picker choice (`DuckChoicePicker`). Stored as `trigger = .voice` + new
  `AudioDucking.detectedSpeech: Bool?` so older app versions still decode the file (a new enum case would make the whole project
  unreadable for them). Spans live in new `Project.detectedSpeech: [DetectedSpeech]?` keyed by **media file name** (source
  seconds), so they follow split/trim/duplicate/paste; pruned to used files when stored. `CompositionBuilder` collects
  `speech` spans from audible main clips (incl. groups), overlay clips and non-music audio; `AudioDucking.triggerSpans`
  picks voice + speech. Analysis + choice = one undo step; "Analisar"/"Analisar de novo" under the picker.

## Shared files touched (small, additive)
`EditorModel.swift` (Panel cases `highlights`, `sounds`; `autoEditTask`; `setBusy`/`setBusyProgress`; cancel on close/cancelBusy;
marker label toast), `Panels.swift` (2 switch cases, Auto button, picker replaced by `DuckChoicePicker`), `EditorToolbar.swift`
(2 tools), `EditorTimeline.swift` (ruler labels), `Project.swift` (2 optional fields), `Ducking.swift` (1 optional field),
`LenientDecoding.swift` (new fields + `SoundSpan`/`DetectedSpeech`/`MarkerLabel` inits), `Markers.swift` (1 line),
`EditOperations.swift` (labels in ripple delete), `CompositionBuilder.swift` (speech spans), `HelpContent.swift` (new topic
"Edição automática", id `auto`), `Localizable.xcstrings` (41 keys, inserted by case-folded key order).
Docs: `docs/guide/edit.md` + `docs/en/guide/edit.md` (new "Edição automática" section), `docs/guide/audio.md` +
`docs/en/guide/audio.md` (Fala choice). No version numbers, media, roadmap or AGENTS.md.

## Tests (`AutoEditTests.swift`)
Mapping of every filter, clamping, dead zone, averaging, apply/idempotence, sample times; scores, scenes, best window,
selection, beat snapping, end-to-end plan, `applyHighlights`; group confidence, merging, markers, cap, timeline mapping (speed and
curve vs `Clip.sourceOffset`), duck choice ⇄ trigger+flag, trigger spans, forward-compatible JSON; candidate files, store/prune,
labelled markers, toggle and ripple delete, round trip + old file, every stored property of the new structs decoded; editor:
auto colour / highlights / sound markers / detected speech + choice are one undo step each, immediate choice when analysed.

## Gaps
- No UI tests (no seed media that Vision/SoundAnalysis could analyse in the simulator). Ids are in place for later.
- Cancelling sound analysis cannot stop `SNAudioFileAnalyzer` mid-file; the result is discarded.
- Highlights do not use transcripts; reel replaces the main track only (no "new project" variant).
- The Auto button sits above the sliders in Ajustar: existing UI tests `testAdjustSlidersChangeTheLook` / `testSliderDragIsOneUndoStep`
  find "Brilho" by name; if the panel is short they may need a scroll (check in CI).

## Device-only unknowns
- Quality of Auto on real footage; which filters `autoAdjustmentFilters()` returns on iOS 26.
- Availability/speed of `VNCalculateImageAestheticsScoresRequest`; total analysis time and heat for long 4K clips.
- SoundAnalysis identifier names and accuracy (laughter/applause markers within ~1 s; speech under music).
- Audible ducking under detected speech.

## APIs I was not 100 % sure about (check first when compiling)
- `app/OpenCut/Engine/AutoColorAnalyzer.swift:45` `CIImage.autoAdjustmentFilters()` (no-argument overload vs `options:` default nil: possible ambiguity).
- `app/OpenCut/Engine/AutoColorAnalyzer.swift:50` `CIVector.count` / `value(at:)`.
- `app/OpenCut/Engine/HighlightAnalyzer.swift:43` `VNFeaturePrintObservation.computeDistance(_:to:)` with `&Float`.
- `app/OpenCut/Engine/HighlightAnalyzer.swift:49-54` `VNCalculateImageAestheticsScoresRequest`, `results?.first` typed as
  `VNImageAestheticsScoresObservation`, `.overallScore` (Float), `.isUtility` (Bool).
- `app/OpenCut/Engine/HighlightAnalyzer.swift:76` `CIContext.render(_:toBitmap:rowBytes:bounds:format:colorSpace:)` with `&[UInt8]`.
- `app/OpenCut/Engine/SoundClassifier.swift:21-26` `SNClassifySoundRequest(classifierIdentifier: .version1)`, `overlapFactor`,
  `SNAudioFileAnalyzer(url:)`, `add(_:withObserver:)`, synchronous `analyze()` (kept in a non-async helper so the async overload is not picked).
- `app/OpenCut/Engine/SoundClassifier.swift:33,51-63` `SNResultsObserving` conformance from a non-isolated `NSObject` subclass under Swift 6;
  `SNClassificationResult.timeRange`, `.classifications`, `SNClassification.confidence` (Double).
- `app/OpenCut/Model/AutoColor.swift:47-90` passing a local function (with a defaulted labelled parameter, capturing a local `var`) as a
  non-escaping closure argument.
- `app/OpenCut/UI/EditorToolbar.swift:198` SF Symbol `ear`; `star.circle`, `wand.and.stars` (both widely available).

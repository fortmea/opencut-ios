# 03 Development, Squad I (Engine polish), cycle 2026-12-06

Spec: `specs/041-engine-polish/spec.md`. Unit tests: `-only-testing:OpenCutTests` green (246 tests, 43 suites), new file
`app/OpenCutTests/EnginePolishTests.swift`. UI: `OpenCutUITests/SubjectPickTests` (2 tests) green. Simulator clone `squad-i`.

## A. Ducking trigger: done
- `AudioDucking.trigger: DuckTrigger` (`.voice` default, `.allSound`). Voice triggers = audio items with role `.voiceover`
  (recording and text to speech); `.allSound` = the previous behaviour. `CompositionBuilder` collects both span lists.
- Migration: `AudioDucking.init(from:)` in `LenientDecoding.swift`; missing `trigger` decodes as `.allSound`, so old projects sound
  the same. No version bump. UI: segmented picker "Abaixar sob" (id `ducking-trigger`) in the volume panel.
- Tests: spans per choice, music stays up under non-voice sound with `.voice`, default, old JSON, round trip, old project file.

## B. Seguir objeto: done (engine part device-only)
- Flow: button closes the panel (`startPickingSubject`), preview shows "Toque no objeto" + Cancelar (ids `subject-hint`,
  `subject-cancel`); a preview tap names the subject (`pickSubject(atCanvas:)`); a tap that misses the picture is ignored.
- Pure `Tracking.subjectPoint` maps the tap through motion (keyframes, offset, scale, rotation), fit, flips, quarter turns and crop to
  source coordinates; `Tracking.subjectBox` (20 %, clamped); `Tracking.localTime(ofSourceOffset:slices:)` honours speed curves
  (checked against `Clip.sourceOffset(atLocal:)` for every curve).
- `SubjectTracker.track` now takes the start box (no saliency), source range from the playhead to the clip end, a time-mapping
  closure, and a progress callback; cancelling throws `CancellationError` and cancels the reader. Busy overlay shows progress and Cancelar
  (`trackingTask`, also cancelled on `close()`); result is one undo step.
- Limits: tracking runs from the playhead forward only (frames before it hold the first position); no re-detect when lost.

## C. LUT: done
- Thumbnail: `LookPreview.lut(URL)` through the test card, used in the filter tile.
- Delete: context menu "Excluir look" -> `Project.removeLUT` (also clears the filter on main and overlay clips), one undo step; the file
  goes with the unused-media cleanup when the editor closes (so undo works in-session).
- Paste across projects: `ProjectStore.clipboardLUTs` set on copy; paste copies the `.cube` and registers the look in the same
  undo step; `removeUnusedMedia` keeps the clipboard's look files. Tested end to end with two `EditorModel`s.
- Gap: if the source `.cube` file is gone at paste time, the clip pastes without the look file (renders unchanged).

## Strings, docs, help
`Localizable.xcstrings` (new keys; help bodies for audio, looks and preview renamed with their text; the preview help body had no
catalog entry before, now added with English), `docs/guide` and `docs/en/guide` (audio, layers, looks), `Help/HelpContent.swift`.
No version numbers or media touched.

## Device-only unknowns
- Vision tracking quality from a 20 % box on real footage; time and memory for long clips; progress smoothness.
- Hit mapping of the tap on rotated/cropped/flipped clips on screen (maths tested, not eyeballed).
- LUT thumbnail cost with 65^3 cubes (computed once per tile, cached).
- Audible result of voice-only ducking against real recordings.

# 03 Dev WP3: timeline snapping and trim to playhead (2026-12-04)

Not pushed. Commits: see `git log` (code + unit tests; UI tests + docs + report).

## Per criterion

| # | Status | What / where | Tests |
|---|---|---|---|
| 1 | Met | `Timeline.snap(_:candidates:threshold:)` (nearest within threshold, nil outside or when empty, tie goes to the earlier time) and `Timeline.snapSpan` (a moved item: either its start or its end may snap) in new `Model/Snapping.swift`. Excluding the dragged item is done by `Project.snapCandidates(excluding:playhead:)`. | `SnappingTests.snapNearestWithinThreshold`, `snapOutsideThresholdIsNil`, `snapExcludesDraggedItem`, `snapNoCandidates`, `snapSpanSnapsEitherEdge` (suite "Snapping and trim to playhead" in `ModelTests.swift`) |
| 2 | Met | Candidates: 0, playhead, markers, main clip starts/ends, overlay and audio starts/ends (not the dragged item), `AudioItem.timelineBeats` (not the dragged item's). | `snapCandidatesIncludeMarkersEdgesPlayhead` |
| 3 | Met | `Timeline.snapThreshold(pixelsPerSecond:)` = 8 pt / pps. | `snapThresholdScalesWithZoom` |
| 4 | Met | `OverlayBlock` and `AudioBlock` move gestures and the overlay/audio trim handlers snap (`EditorModel.snappedStart`, `snapped`). Candidates are captured when the gesture begins; each change recomputes from the raw translation (the snapped value is never fed back); the snapped start is stored in `@State moveStart` and used at `.onEnded`, so the result is exact. Guide line (`snap-guide`, pink) in the tracks area and `.sensoryFeedback(.alignment, trigger: model.snapGuide)` on the timeline (fires only when a snap engages). Undo: still one step per gesture. | UI `TimelineTests.testOverlayMoveSnapsToClipBoundary` (sticker start == 3.000, undo back to 4.000), `testAudioMoveSnapsToPlayhead` (start == playhead, undo back to 0), `testOverlayTrimSnapsToMarker` (end == marker 2.5, undo back to dur 2) |
| 5 | Met | `EditorModel.snapEnabled`, stored in `UserDefaults` key `snapEnabled` (default on; also readable as a launch argument, which the tests use). Toggle tool "Ímã" in the project toolbar and in the overlay-clip, text and audio toolbars. `UITestSeed.run` removes the key so a toggle in one test cannot leak. | `testSnapOffDoesNotSnap` (start 3.07, not 3.0), `testSnapToolTogglesTheSetting` |
| 6 | Met | `Project.trim(_ selection:keep:at:)` + `TrimKeep` (`.after` = cut start, `.before` = cut end) for main clips, photos, overlay clips, overlay texts, audio. No-op (returns false) when the playhead is outside the item or within 1/30 s of an edge, and for transitions. Source time via `Clip.sourceOffset(atLocal:)` (speed curve: replaced by the average speed of the kept part, as `split` does). Keyframes: head cut drops earlier ones, shifts later ones and inserts a keyframe at 0 holding the look at the cut (so the item does not jump); tail cut keeps keyframes up to the cut. Main track: the clip keeps its start, later clips shift (the track has no gaps). | `trimKeepAfterConstantSpeed`, `trimKeepBeforeSpeedCurve`, `trimMainTrackClosesTheGap`, `trimPhoto`, `trimOverlayKeepAfterShiftsKeyframes` (also text), `trimAudio`, `trimOutsidePlayheadIsNoOp`, `trimToPlayheadIsOneUndoStepAndToastsOutside` |
| 7 | Met | Tools "Cortar início" / "Cortar fim" right after "Dividir" in the clip, text and audio toolbars; shortcuts Cmd+[ and Cmd+] (plain letters were rejected: they would steal typing in text fields). Toast "Cursor fora do item." when it is a no-op. | `ClipToolTests.testCutStartAtPlayhead`, `testCutEndAtPlayhead`, `testCutOutsideTheClipChangesNothing`, `testCutToolsAvailableForOverlayAndAudio` (also cuts the audio item and checks start/dur) |
| 8 | Met | `trimToPlayhead` uses `edit` (one undo step; no-op does not add one). Gestures keep `beginInteraction`/`endInteraction` (move: one `edit` at the end). | undo asserts in the UI tests above |

## Existing tests
No existing test had to be changed. Unit and UI regression runs below.

## Localisation / docs
`Localizable.xcstrings` (sorted): "Cortar início", "Cortar fim", "Ímã", "Cursor fora do item."; Help topics "timeline" and "edit" (pt key and English value both changed). Docs: `docs/guide/{timeline,edit,keys}.md` and `docs/en/guide/...`. No new screenshot entries. Accessibility hints for the two tools were not added (ToolButton has no hint parameter; labels come from the visible title).

## Test results
Unit: `Test run with 97 tests in 21 suites passed` / `** TEST SUCCEEDED **` (82 before, +15 in `SnappingTests`).
UI, new tests (one run): ClipToolTests cut x4 passed; TimelineTests testAudioMoveSnapsToPlayhead, testOverlayTrimSnapsToMarker, testSnapToolTogglesTheSetting passed; testOverlayMoveSnapsToClipBoundary and testSnapOffDoesNotSnap failed at first (see below), then passed.
UI regression: `TimelineTests` + `UndoTests` + `PreviewTests`: 53 passed, `** TEST SUCCEEDED **`.
`ClipToolTests` + `TextAudioTests` + `ClipboardTests`: 43 passed, `** TEST SUCCEEDED **`. Not run: the other UI classes (QA runs the full suite).

Failures fixed on the way (all test or wiring issues, none in the snapping maths):
- `testOverlayMoveSnapsToClipBoundary` / `testSnapOffDoesNotSnap`: the drag moves the block about 8 pt less than the finger (long-press slop), so -57 pt left the start 0.17 s from 3.0, outside the 8 pt zone. Test drag changed to -63 pt (start about 3.07).
- `-snapEnabled NO` launch argument was ignored: the argument domain stores a string, `as? Bool` failed. Now `object(forKey:) == nil ? true : bool(forKey:)`.
- Simulator "Busy" after `simctl shutdown all`: boot with `simctl bootstatus -b` and wait before running.

## Not done / why
- Main-track clips do not snap (main reorder is not time based; main trims ripple). Criteria only name overlay, text and audio.
- No auto-scroll or time badge while dragging (non-goal).
- Multi-selection: the cut tools act on the single selection only.
- Haptic and guide line cannot be seen in the simulator tests (the guide has an accessibility id `snap-guide`, not asserted).

## Risks for QA
- Snapping uses 8 pt, which is generous at low zoom: many candidates (every edge and beat) can make a drag feel sticky. Beats from a 9 s analysed track add ~18 candidates.
- The playhead is a candidate, captured at drag start; scrolling the timeline during a move does not update it.
- Cutting the head of a main clip leaves the playhead where it was, which may now be past the clip's end (later clips moved left).
- Head cut with a speed curve flattens the curve to the average speed of the kept part (same as Split).
- `snapEnabled` is read once when the editor opens; the toggle writes UserDefaults immediately.
- Toolbars get 2 to 3 more buttons each (toolbar overflow, U7).
- Cmd+[ / Cmd+] may collide with system "back" shortcuts on iPad with a hardware keyboard.

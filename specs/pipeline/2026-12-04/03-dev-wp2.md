# 03 Dev WP2: interaction correctness (2026-12-04)

Not pushed. Commits: see `git log` (code + unit tests, UI tests + helpers, docs/report).

## Per criterion

| # | Status | What / where | Tests |
|---|---|---|---|
| 1 | Met | Pure `Project.localTime(of:at:)` (`Model/EditOperations.swift`): nil outside `[0, duration]` with 1/60 s tolerance, nil for non-visual selections. `EditorModel.selectedLocalTime` uses it, so `selectedMotion`, `hasKeyframeAtPlayhead`, `setSelectedMotion`, `toggleKeyframe` and the keyframe button (`.disabled(selectedLocalTime == nil)`) all follow. | `InteractionTests.selectedMotionNilOutsideItemRange`, `selectedMotionNonNilAtEdges` (suite "Interaction correctness" in `ModelTests.swift`; names as in the plan). Model tests cannot seek (the preview duration is 0 without a built composition), so range logic is asserted on the pure function and the model is checked at playhead 0. |
| 2 | Met | The preview gesture was already `isEnabled: selectedMotion != nil`; now the item range makes that false outside. `PreviewArea` also drops its gesture base and ends the interaction when `selectedMotion` becomes nil or the selection changes mid-gesture. | UI `PreviewTests.testDragOutsideItemRangeDoesNothing` (preview reports `sel=none`, keyframe disabled, drag adds no undo step, x unchanged back inside, drag then works). Existing PreviewTests unchanged and passing. |
| 3 | Met | `EditorModel.selection.didSet` calls new `endDanglingInteraction()` (no-op unless `interacting`); `EditorView` calls it on scene phase not `.active`, before `saveNow()`. `isInteracting` exposed for tests. Timeline statics: see 4. | `InteractionTests.editAfterUnmatchedBeginInteractionIsUndoable`, `danglingInteractionEndsOnDemandAndIsHarmlessWhenIdle` |
| 4 | Met, partly verified | `TrimHandles.active` static removed. Each handle is a `TrimHandle` view with `@State began` and `@GestureState dragging`; `.ended` is sent from `onEnded`, from `onChange(of: dragging)` going false (this fires on a cancelled gesture, where `onEnded` does not) and from `onDisappear`. `TrimHandles.origin` is cleared there. `OverlayOrigin`/`AudioOrigin` are overwritten at each `.began` and cleared at `.ended`, which is now always delivered. | UI `TimelineTests.testTrimAfterAbortedTrimStillWorks`. **Not simulated:** a true cancelled drag. XCUITest press-drag blocks until it lifts, so the test trims, changes the selection (deselect, reselect), trims again and checks the second trim works and undo reverts exactly it. The cancel path itself is covered by the unit test of the model counter. |
| 5 | Met | Undo, redo, keyframe, close: 44 x 44 frames with `contentShape`, row height kept by negative padding. Transition marker: 26 pt visual inside a 44 x 44 hit frame (offset adjusted). Trim handles: 44 x max(h,44) element, visual still 14 wide, layout size unchanged. Slider reset: 44 x 44, `-14` vertical padding, identifier `slider-reset`. Deselect got `contentShape` (its frame was reporting the 15 pt glyph). | `TimelineTests.testHitTargetsAre44pt`. Slider reset is asserted at >= 42 pt: inside the panel sheet frames are reported at about 96% (44 reports 42.25). |
| 6 | Met | `Panel.detents`: transform, crop, blend, chromaKey, mask, volume, speed now `[.height(300), .height(340), .large]`. Transform hint reworded: "Para animar, mova o cursor até o ponto e toque em ◇ antes de abrir este painel." | `PreviewTests.testTransformOpacitySliderReachableAtLargeDetent` |
| 7 | Met | `accessibilityLabel` on close, undo, redo, keyframe, deselect, trim leading/trailing, transition marker, slider reset. Identifiers unchanged. | label asserts in `testHitTargetsAre44pt` |

## Test helper change (legitimate)
`UITestCase.setSlider`/`dragSlider` pulled the sheet content up by dragging in the left padding. With the new `.large` detent that drag resizes the sheet instead, leaving the slider hittable but inside the home-indicator strip, where `adjust` silently did nothing (`ClipToolTests.testTransformSlidersMoveTheClip` failed: opacity unchanged). Helpers now use `pullPanelUp()` (drag the panel title to the top, or scroll when already large) and `sliderReachable` (hittable and 60 pt above the screen bottom).

## Localisation / docs
New keys (en): Fechar, Desfazer, Refazer, Quadro-chave, Desmarcar, Ajustar início, Ajustar fim; reworded Transform hint; Help "Prévia" body (key and en changed). Existing: Transição, Redefinir. No toast was added for "Mova o cursor para dentro do item." (the gesture is simply disabled, so there is no hook; the plan said "if shown"). Docs: `docs/guide/layers.md` and `docs/en/guide/layers.md` one line; `HelpContent.swift` gesture topic one line. `docs/guide/edit.md` has no section on preview gestures, so no line was added there.

## Test results
Unit: `Test run with 82 tests in 20 suites passed` / `** TEST SUCCEEDED **` (78 before, +4 InteractionTests).
UI, after all changes (one run each, simulator `24E0E19B`):
- `TimelineTests` + `PreviewTests` + `UndoTests` + `ClipboardTests` + `LifecycleTests`: 48 test cases passed, `** TEST SUCCEEDED **` (includes the new `testTrimAfterAbortedTrimStillWorks`, `testHitTargetsAre44pt`, `testDragOutsideItemRangeDoesNothing`, `testTransformOpacitySliderReachableAtLargeDetent`).
- `ClipToolTests` + `TextAudioTests`: 35 passed, `** TEST SUCCEEDED **`.
Not run: the other UI classes (QA runs the full suite). Intermediate failures that were fixed: close button 36 pt, deselect glyph-sized frame, slider helper (above).

## Not done / could not be done
- True cancelled-drag simulation (XCUITest limitation, see 4). The `.ended`-on-cancel path (`onChange(of: dragging)`) is untested at runtime; the selection-change and `onDisappear` paths are exercised indirectly.
- No "Mova o cursor para dentro do item." toast (see above).
- Trim handle `.began` on `OverlayOrigin`/`AudioOrigin` statics were left as statics (now always reset); converting them to per-view state is a refactor beyond the criteria.

## Risks for QA
- Trim handle hit area is now 44 pt wide centred on the 14 pt visual, overlapping 15 pt into a selected block (previously about 26 pt). Check that long-press move of a selected block is still easy near its edges and that adjacent short blocks (laneHeight 30, min 44 pt tall handles overflow the lane) do not steal taps.
- Transition marker hit frame is 44 x 44 over neighbouring clips' edges.
- Selection change now ends any interaction in progress: any flow that changes selection during a slider/gesture would drop its undo grouping (none found in the existing suite).
- New detents: dragging in the left padding of Transform/Crop/Speed/Volume/... panels now resizes the sheet instead of scrolling (affects only helpers that did that).
- Transport row height: 44 pt buttons with -4 pt padding; check on 375 pt wide devices for crowding (time label 110 + play 44 + 132 buttons).

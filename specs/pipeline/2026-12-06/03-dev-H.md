# 03 Dev: Squad H (Interface polish), cycle 2026-12-06

Branch: `worktree-agent-a586228d6b69b8660`. Spec: `specs/040-interface-polish/spec.md`.
Files: `UI/Components.swift` (`ToolTitle`), `UI/EditorTimeline.swift`, `Model/TimelineLayout.swift`, `Info.plist`,
`Localizable.xcstrings` (7 `·curto` keys), docs `audio.md` (pt + en), tests `OpenCutTests/InterfacePolishTests.swift`,
`OpenCutUITests/InterfacePolishTests.swift` (class `InterfacePolishUITests`), `TimelineDragTests.swift`.

| Item | Status | Root cause / change | Tests |
|---|---|---|---|
| a Tool titles | done | Long English names (Trim end at playhead, Delete and close gap...). `ToolTitle.labelKey` maps 7 tools to a short key; full name stays accessibility label and `tool-<name>` identifier. Call sites untouched, so a button added by another squad needs nothing unless its name is long. | Unit: scans `EditorToolbar.swift`, every title <= 70 pt in en and pt-BR (it caught pt "Remover fundo", 77 pt, which got "Sem fundo"). UI: `testEnglishToolTilesDoNotOverlapForEveryTool` |
| b Pinch selects a clip | done | Not a regression: the 0.35 s hold-to-drag gesture is from the first commit. Two resting fingers satisfy it (confirmed by disabling the tap gesture: still selected). Pinch now blocks new holds and cancels one in progress (selection restored, no edit on end) for clips, overlays and audio. | UI `testPinchOnTheTimelineSelectsNothing` (failed before the fix) |
| c Audio leading trim | done | Two causes. Test geometry: `select` centres the block's middle under the playhead, the handle of a block at 0 is off screen (frame x = -98). Real bug: the vertical zone `ScrollView`s clip content left of time 0, cutting the handle's touch area to 15 of 44 pt, the rest fell to the background tap (deselected). Fix `zoneSlack` 30 pt. Not a conflict with the fade handles. | UI `testAudioLeadingTrimHandleTrimsTheStart` (seeks to 0; failed with slack 0, passes with 30) |
| d Fade handle | done | `TimelineLayout.fadeHandleOffset`: handle at wedge end, min 30 pt from the edge (trim reaches 15 pt in; handle touch area 30 wide), max at mid-block. Min block width 140. Docs pt/en updated. | Unit `fadeHandleSitsAtTheWedgeEnd...`; existing fade tests and trim tests unchanged and green |
| e Landscape | done | The iPhone was portrait-only in `Info.plist`, so squad E's `.landscape` layout could never appear. Landscape left/right enabled on iPhone. | UI `testPhoneLandscapeLayout` (frames: preview left of timeline/tools, transport under preview, top bar above, no overlaps, on screen, tool works); skips on iPad |

Not done: DocVideosTests still deselects after the pinch (harmless; left because docs media is out of scope).
Landscape on a device: panels (sheets) and the projects list were not reviewed in landscape.

## Result
Unit tests: 230 in 41 suites pass. Full OpenCutUI scheme (iPhone 17 clone `squad-h`): 143 tests, 1 skipped (iPad-only), 0 failures.

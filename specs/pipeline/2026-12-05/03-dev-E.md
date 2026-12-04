# Squad E (Panels, accessibility, iPad): development report, cycle 2026-12-05

Branch: `worktree-agent-a953960cd19da4079`. Tests: unit `EditorUILogicTests`, UI `PanelsLayoutTests`;
full UI suite on iPhone 17 Pro clone, ClipToolTests + PanelsLayoutTests on an iPad Pro 11" clone.

| Item | Status | Notes / tests |
|---|---|---|
| 9 Compact Transform sliders, mini scrub bar | Done | Transform sliders in a two-column grid (one column at accessibility text sizes). `MiniScrubBar` (id `panel-scrub`) under the title of every panel that edits the selected item. UI: `testTransformSlidersShareRows`, `testPanelHasAScrubBarThatMovesThePlayhead`. |
| 10 Accessibility | Done (partly) | Machine strings moved: `View.machineState(_:human:)` attaches them as accessibility value only under `-UITestScenario` (DEBUG); real users get a human value (sliders: formatted value) or none. UI helpers unchanged (same ids/values under test). `@ScaledMetric` on tool buttons and tool bar height (tool bar capped at accessibility1). Toasts post an `AccessibilityNotification.Announcement`. Slider/scrub labels. Not done: human accessibility values for timeline blocks (start/duration/selected) and `@ScaledMetric` for top/transport bars. |
| 11 Toolbar | Done | `ToolGroupDivider` groups; Excluir and a Camada menu (Camada acima/abaixo, overlays and texts) pinned at the right (`toolbar` scroll view has fading edges via `onScrollGeometryChange` + mask); disabled tools stay disabled for VoiceOver/tests but a tap shows a reason toast (`ToolButton(reason:)`, `showToast` environment). Transition's "Remover" is now the pinned "Excluir". Tests: `testDeleteAndLayerStayPinned`, `testDisabledToolExplainsItself`; existing Camada tests use `tapLayer`. |
| 12 Selection model | Done | `PreviewHit` (pure): rotation-aware hit test, tap on selected item keeps it, repeated tap at same spot (8 pt, 2 s) cycles to the item behind. `Panel.follows(SelectionKind)` (pure): an open panel follows a new compatible selection instead of closing (`EditorModel.selection.didSet`). Unit: `PreviewHitTests`, `PanelFollowTests`. UI: `testTappingTheSelectedItemKeepsItSelected`, `testOpenPanelFollowsANewSelectionInThePreview`. Timeline block taps (EditorTimeline) untouched. |
| 13 iPad/landscape | Done | `EditorLayout` (pure): `.sidebar` (regular width and height: panel in a 360 pt right sidebar, timeline 28 % of height, 236...420), `.landscape` (compact height: preview left 42 %, timeline+tools right), `.stacked`. Phone landscape not UI-tested. Unit: `EditorLayoutTests`. UI: `testSidebarPanelNextToTheTimelineOnIPad` (skips on iPhone); iPad run of ClipToolTests/PanelsLayoutTests passed. |
| 25 Speed presets | Done | Adaptive grid (min 62 pt, 44 pt tall), slider id `slider-speed`. `testSpeedPresetsAreAllReachable`. |
| U12 localisation, plural, empty state | Done | Plural variations (pt-BR and en) for selected count, beats, captions, aligned cuts, unreadable projects; new keys with English; empty-state "Adicionar mídia" button (`empty-add-media`) opens the picker. Test `testEmptyProjectOffersAnAddMediaButton`. |

Docs: `docs/guide|en/guide/layers.md` (Camada menu), `keys.md` (iPad/landscape section), `Help/HelpContent.swift` + xcstrings keys
(layers, preview), `specs/testing/ui-test-matrix.md`.

## Merge notes for other squads
- Toolbar: add buttons inside `clipTools`/`textTools`/`audioTools`/`projectTools`; Excluir and Camada are no longer in those lists (`pinned`). Use `ToolGroupDivider()` between groups and `reason:` for disabled tools.
- Panels: wrap content in `PanelContainer`; panels that edit the selection must be listed in `Panel.follows` (PanelTarget.swift), otherwise they close on selection change.
- `.accessibilityValue` with machine strings must use `.machineState(...)`. Changed lines in EditorTimeline.swift: four `accessibilityValue` -> `machineState`.
- Do not set `.accessibilityIdentifier` on a container: it overrides child identifiers (found with the iPad sidebar).
- Tests: Excluir/Camada are found without scrolling (`reveal` special-cases them); layer actions use `tapLayer("Camada acima")`.

## Findings
- `build-e` derived data was briefly committed by accident and removed from history before the final commit.

# 03 Dev: Squad D (Timeline UI), cycle 2026-12-05

Branch: `worktree-agent-a51d46d85269eccb8`. Files: `UI/EditorTimeline.swift`, new `Model/TimelineLayout.swift` (pure logic),
`EditorView.swift` (removed the fixed 236 pt frame; the timeline sizes itself), `UITestSeed.swift` (DEBUG `-UITestLayers N`,
resets `timelineHeight`), strings, docs (guide pt + en: timeline, layers, audio), `HelpContent.swift`.

| # | Item | Status | Notes |
|---|---|---|---|
| 3 | Flexible height, pinned main track, scroll to selection | done | Grip (top-right, 44 pt) resizes 150...400 pt, stored in `@AppStorage("timelineHeight")`. Layers zone above, main track pinned, audio zone below; each zone scrolls by itself (`TimelineLayout.zoneHeights`: audio keeps at most 40 %). Selecting an overlay/audio scrolls its row into view. |
| 14 | Layer drag | done | Row target from cumulative row geometry (`rowIndex`, `rowCentre`, `layerDrop`), highlighted drop row, accent line for "new layer above/below", toast when a lone item is already on the top/bottom layer. |
| 15 | Auto-scroll, time badge, reorder marker | done | Finger within 56 pt of an edge scrolls (up to 520 pt/s) and moves the playhead; block follows by `scrollExtra`. Time badge for overlay/audio/clip drags ("Posição n de m" for clips). Pink insertion marker on the main track. |
| 19 | Audio fade handles | done | Round handles on a selected audio block 62 pt in from each edge (past the 44 pt trim touch area), moving with the fade; writes `fadeIn`/`fadeOut` through `model.edit` inside begin/endInteraction (one undo step), clamped 0...5 s and to the duration minus the other fade. Hidden when the block is under 200 pt wide (panel sliders remain). |

Design note: a gesture blocks XCUITest, so the transient UI (drop row, badge, marker, scrolled distance) is reported in the
`timeline` accessibility value as `dragscroll`, `dropseen`, `badgeseen`, `markerseen` (plus `height`); audio blocks also report `fadeOut`.
Bug found while testing: the first `onChanged` of the sequenced gesture has no drag value, so the finger x must not default to 0
(it scrolled the timeline left at full speed).

## Tests

- Unit (`OpenCutTests/TimelineLayoutTests.swift`): row hit with unequal heights, gaps, drift, layer drop and limits (incl. against
  `Project.moveOverlayLayer`), auto-scroll speed and clamp, reorder target/marker, zone heights, height clamp, fade clamp.
- UI (`OpenCutUITests/TimelineDragTests.swift`): grip resize and clamp, main track visible with 9+ layers, selection scrolls into
  view, drop row + badge, limit toast, edge auto-scroll, reorder marker, fade in/out handles (one undo step, no move/trim),
  fade clamp and trim handle still working.
- Existing TimelineTests, UndoTests, PreviewTests, ClipToolTests re-run: see result below.

## Result

Unit tests: 97 passed (before the last UI-only edits). UI: TimelineDragTests 9/9, TimelineTests (31 incl. existing, run earlier), UndoTests,
PreviewTests, ClipToolTests all green with no failures; only TimelineDragTests fade test was adjusted after a real conflict was found
(fade handle at 34 pt shadowed the trim handle, moved to 62 pt).

Known: dragging a *leading* audio trim handle with the UI test (block starting at 0) does not change the item, with or without fade
handles (pre-existing, not investigated; trailing trim is covered). Fade wedge is drawn at the real fade length while the handle sits 62 pt further in.

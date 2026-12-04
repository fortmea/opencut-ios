# Feature Specification: Interface polish

**Feature Branch**: `040-interface-polish`

**Created**: 2026-12-06 (cycle 2026-12-06, squad H)

**Status**: Implemented (host + UI tests; untested on device)

**Input**: Gaps left after cycle 2026-12-05 (`specs/pipeline/2026-12-05/04-qa.md` risks, `03-dev-D.md`, `03-dev-E.md`).

## Goal

Close five small interface defects: long English tool names, a pinch that selects a clip, a leading audio trim handle
that does nothing, a fade handle far from the fade it controls, and a phone-landscape layout nobody has tested.

## User stories and acceptance criteria

### (a) Tool names that fit their tile
- Tools whose full name is too long for a tile get a short label (`ToolTitle.labelKey(for:)`, localisation key
  `<pt full name>·curto`, pt-BR and English values). The full name stays the accessibility label and the identifier (`tool-<name>`).
- AC: a unit test scans every `ToolButton(title:)` in `EditorToolbar.swift` and checks the localised label is at most
  70 pt wide at 10.5 pt medium, in `en` and `pt-BR`. A new tool with a long name fails the test.
- AC: a UI test (English) scrolls the clip tool bar and the project tool bar and checks neighbouring tiles never overlap.

### (b) Pinch must not select
- AC: pinching on the timeline leaves the selection as it was (UI test `testPinchOnTheTimelineSelectsNothing`).
- Finding: not a regression of the timeline rework. The hold-to-drag gesture (`LongPressGesture` 0.3-0.35 s + drag)
  exists since the first commit; two fingers resting on a block for that long satisfy it, select the block and start
  a drag. Fix: while a pinch is active a hold cannot begin; if one began first, the pinch cancels it, restores the previous
  selection and its end makes no edit (no move/reorder from a pinch). Applies to main clips, overlays and audio blocks.

### (c) Leading trim handle of audio
- Findings: two causes. (1) The UI test geometry: `select` scrolls to the middle of the block, so the leading handle of a
  block starting at 0 is off screen; the test must put the playhead at 0. (2) A real bug: the layers and audio zones are
  vertical `ScrollView`s, which clip what sticks out to the left, and the leading handle (44 pt wide, centred 7 pt outside its
  block) of any block at time 0 lost most of its touch area (touches fell through to the timeline and deselected).
- Fix: the zones get 30 pt of room left of time 0 (`EditorTimeline.zoneSlack`: content padded, scroll view grown by the same
  amount, so layout is unchanged). Applies to overlays too.
- AC: UI test drags `trim-leading` of the audio block at 0 and sees `start` and `dur` change.

### (d) Fade handle at the end of the wedge
- The handle sits at the end of the drawn wedge (`TimelineLayout.fadeHandleOffset`). Its touch area is 30 pt wide and top
  only in the sense of its circle; it is never closer than 30 pt to the block edge, so it never overlaps the trim handle's
  touch area (which reaches 15 pt inside the block) and never goes past the middle of the block. With no fade it rests 30 pt in.
- Minimum block width for showing the handles drops from 200 to 140 pt.
- AC: unit test for the offset (long fade, none, short, past the middle, narrow block); the existing fade and trim UI tests pass.

### (e) Phone landscape
- Finding: the iPhone could never rotate (`UISupportedInterfaceOrientations` was portrait only), so the `.landscape`
  layout of squad E was unreachable. Landscape left and right are now supported on iPhone.
- AC: UI test rotates the phone and checks preview and transport left, timeline above the tools on the right, top bar above
  both, nothing overlapping or off screen, minimum heights, tool tiles not overlapping, a tool still works. Skipped on iPad.

## Non-goals
- Per-language layout of panels in landscape; rotating inside the projects list design pass; changing fade behaviour or limits;
  new docs media.

## Decisions
- Short labels are separate localisation keys (pt-BR key + English value as always) instead of abbreviating the key, so
  accessibility labels and test identifiers keep the full name.
- The pinch fix is in the session shared by the three block types, not in each gesture's recogniser: SwiftUI gives no
  touch count to `LongPressGesture`.

## Risks
- Device: pinch timing differs from XCUITest; the hold cancel path only runs when a hold began first.
- Landscape on a real iPhone: panels are sheets and may be cramped; only the editor layout is tested.
- 70 pt label limit is measured at the base type size; larger Dynamic Type grows tiles (they size to the text) rather than overlap.

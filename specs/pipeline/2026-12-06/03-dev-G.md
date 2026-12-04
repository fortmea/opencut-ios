# 03 Dev G: compound clips (spec 039)

Branch `worktree-agent-adbde426d94458b6e`, based on `main` (fd361e0). Spec: `specs/039-compound-clips/spec.md`.

## Criteria

| AC | Status | Where |
|---|---|---|
| AC-1 group only 2+ contiguous main clips, none compound | done | `Project.group` (`Model/CompoundClips.swift`); `CompoundModelTests.groupingRefusesWhatCannotBeGrouped` |
| AC-2 same start/length, transition after the last moves to the compound | done | `groupingKeepsPlaceAndLength` |
| AC-3 ungroup restores ids/order and transition | done | `ungroupingBringsTheClipsBack`, `ungroupingPassesVolumeAndMuteOn` |
| AC-4 compound renders like the flat clips | done | `CompoundRenderTests.aCompoundDrawsTheSameFramesAsTheFlatClips` (5 moments, incl. inner and outgoing dissolves) |
| AC-5 look/animation/keyframes/volume/transition on the group | done (filter proven by test; other steps share the same `processedPicture` path) | `theGroupsOwnLookAppliesToTheWholePicture` |
| AC-6 enter/exit with own undo, one outer step | done | `EditorModel` section "Compound clips"; `CompoundEditorTests`; UI `testEnterEditInsideAndExit` |
| AC-7 save/close/export use the whole project | done (`fullProject`; opening Export exits the group first) | `EditorModel.saveNow/close`, `panel.didSet` |
| AC-8 media walkers recursive | done | `Clip.mediaRefs` used by `allMedia`, `ProjectStore.usedMedia` (duplicate, package export), `removeUnusedMedia`, clipboard, cover; `mediaFilesIncludeTheInnerClips` |
| AC-9 lenient decoding | done | `Clip.compound`, `CompoundContent` in `LenientDecoding.swift`; `everyStoredPropertyIsDecoded`, `aCompoundSurvivesSavingAndOldFilesStayReadable` |
| AC-10 timeline thumbnails, strings, docs, help | done | `EditorTimeline` (inner thumbnails + badge), `Localizable.xcstrings`, `docs/guide/edit.md`, `docs/en/guide/edit.md`, `HelpContent` topic "Grupos de clipes" |

## How it works (short)

- `Clip.compound: CompoundContent?`; placeholder media (empty file name) with the first inner clip's size and the audio flag.
- `CompositionBuilder.placeMain` is recursive: a compound's clips get their own A/B tracks; `PlanSource.nested(RenderPlan)`;
  `FrameRenderer.processedPicture` draws the nested main frame, then applies the compound's own look.
- `TimelineStructure` lists the inner spans (preview rebuilds when they change).
- Editing: `EditorModel.compoundSession` swaps `project` for the inner view; `edit` refuses overlays/audio inside a group
  (toast); exit merges with `Project.mergingCompoundEdit` and pushes one undo snapshot only when something changed.
- Not allowed on a closed group (disabled with a reason in the toolbar and guarded in the model): split, trim, speed,
  replace, extract audio (freeze/reverse/stabilize are already video-only and stay disabled).

## Skipped (non-goals in the spec)

Overlays, text and audio inside a group; grouping inside a group (UI refuses, renderer supports nesting anyway);
non-contiguous selection; ungroup keeps nothing of the group's own look (toast tells).

## Tests

- Unit: 14 new (`app/OpenCutTests/CompoundTests.swift`): 8 model, 3 editor, 3 rendering; whole suite 241 tests in 43 suites passed
  (clone `squad-g`, `-derivedDataPath build-g`).
- UI (`app/OpenCutUITests/CompoundClipTests.swift`): `testGroupThenUngroupWithUndo`, `testEnterEditInsideAndExit` pass.
  A re-run of HelpTests, MultiSelectTests, RippleGapTests, ClipToolTests after the toolbar/help change: see the end of this file.

## Device-only unknowns

- Preview frame rate of a compound with heavy effects or 4K inner clips (extra compositing step, two decoders per group).
- Memory/time of 4K export with several groups (each group opens its own pair of tracks).
- Audio crossfade feel at the group's edges (fades are applied to the first/last inner clip).
- Thumbnails of a group with many inner clips on a small iPhone (one strip per inner clip).

## Notes for leadership

- `EditorToolbar`, `EditorTimeline`, `Components` edits are small and local (exit button at the bar's start, `Agrupar` in
  the multi tools, group tools at the start of `clipTools`, one `else if` branch in the clip block, `group=N` in the
  accessibility summary). `EditorModel` got a new section at the end plus `panel.didSet`, `fullProject` in save/close.
- A pasted compound inside a group renders (recursive builder) but the UI never creates nesting.
- Help: added a new topic instead of editing the "edit" body, so existing translated keys are untouched.

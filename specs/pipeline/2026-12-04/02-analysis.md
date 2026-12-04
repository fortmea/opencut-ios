# 02 Analysis (2026-12-04)

Inputs: `00-charter.md` (max 3 work packages, sequential dev, simulator shared) and the three `01-prospecting-*` reports.
Paths relative to `app/OpenCut/` unless stated.

## 1. Verification of the claims that drive decisions

| Claim | Result | Evidence |
|---|---|---|
| (a) `removeUnusedMedia` ignores `store.clipboard` and deletes `Media/Proxies` | CONFIRMED (both) | `Persistence/ProjectStore.swift:214-222`: `used` is built from `clips`, `overlays`, `audio` only; every other entry of `Media/` (including the `Proxies` directory, see `Engine/MediaProxy.swift` folder) is removed. Called from `Editor/EditorModel.swift:164` in `close()`. Clipboard lives on the store (`ProjectStore.swift:22`), is set at `EditorModel.swift:403`, and `paste()` (`:415-433`) copies only when `source != project.id`, so a same-project paste after reopen points at a deleted file with no error. Cross-project paste fails with the toast at `:428`. |
| (b) No save on background | CONFIRMED | `grep scenePhase` over `app/OpenCut` returns nothing. `saveNow` is called only from the 0.7 s timer (`EditorModel.swift:145`), `close()` (`:163`) and `UI/Panels.swift:999,1008`. |
| (c) `selectedMotion` does not check the item range | CONFIRMED | `EditorModel.swift:724-738`: `selectedLocalTime` returns `time - start` with no `0...duration` test; `selectedMotion` therefore is non-nil outside the item. `UI/PreviewArea.swift:~34` enables the manipulation gesture with `isEnabled: model.selectedMotion != nil`; `setSelectedMotion` (`:~758`) upserts a keyframe clamped with `Motion.clamp(local, 0, item.duration)` or overwrites the static transform. Same cause makes the keyframe button usable outside the item (`hasKeyframeAtPlayhead`, `toggleKeyframe`). |
| (d) Cancelled trim gesture can stick `TrimHandles.active` / `interacting` | CONFIRMED by code path (not observed at runtime) | `UI/EditorTimeline.swift:~359-404`: `TrimHandles.active` is a static, set true in `.onChanged`, reset only in `.onEnded`. SwiftUI does not call `onEnded` when the view is removed or the gesture is cancelled mid-drag. The handles exist only for the selected block, and `selection` changes remove them (and `selection.didSet` closes panels, `EditorModel.swift:25-27`). Then `active` stays true, `.began` never fires again, `TrimHandles.origin` stays stale/nil, and `interacting` (`EditorModel.swift:98-112`, `guard !interacting`) stays true, so `beginInteraction` is a no-op and later edits are not pushed as undo steps (edit only snapshots when `!interacting`, `:89`). Same static-state pattern for `OverlayOrigin`/`AudioOrigin` (`EditorTimeline.swift:~561-569`). Move/reorder gestures use `@State` and are not affected the same way. |
| (e) `Project.deleteClip` does not shift later overlays/texts/audio | CONFIRMED | `Model/EditOperations.swift:102-107` only removes the clip and clears a dangling `transitionOut`. `deleteSelected` (`EditorModel.swift:395-399`) just calls it. No ripple code anywhere (`grep ripple` empty). Whether this is a bug or intended is a product decision (default off keeps today's behaviour). |
| (f) No snapping while moving/trimming in the timeline | CONFIRMED | `grep -i snap` in `UI/EditorTimeline.swift` and `Model/Timeline.swift` is empty. Only `PreviewArea` snaps (centre, right angles). |
| (g) Microphone/speech prompts have no status check | CONFIRMED | `Engine/VoiceRecorder.swift:15-17` calls `AVAudioApplication.requestRecordPermission()` directly; `Engine/Captioner.swift:49-55` calls `SFSpeechRecognizer.requestAuthorization` directly. The LiveContainer crash itself is UNVERIFIED (device/host question, put in the device batch); the missing status check and missing `saveNow()` before the prompt are confirmed. |

Other robustness claims not re-verified line by line (taken from the report, plausible, not driving the pick): thumbnails cache of cancelled results (item 6), duplicate proxy tasks (7), temp package leak (8), picker failures (9), voice interruptions (10), caption hang (11), smaller risks (12). Item 4 (no `.bak`, no version check, no fixture test) is UNVERIFIED in detail but consistent with `ProjectStore.save` using one `.atomic` write.

## 2. Scoring

Scale: value H/M/L (user impact), effort S/M/L, risk L/M/H, sim-test = how testable on the simulator (Y = unit and/or UI gesture test; D = device only). Dups merged; none refuted.

### Robustness report
| # | Item | Value | Effort | Risk | Sim-test | Decision |
|---|---|---|---|---|---|---|
| R1 | Clipboard media deleted on close | H (data loss) | S | L | Y unit + UI | WP1 |
| R2 | Proxies folder deleted on close | H (heat/battery, every open) | S | L | Y unit | WP1 |
| R5 | No save on background | H | S | L | Y unit + UI (home + relaunch) | WP1 |
| R3 | Permission status check + save before prompt | H (crash class) | S | L | Y with fake provider | WP1 (guard + save only) |
| R4 | Corrupt/old/newer project.json | H | M | M | Y unit | WP1 partial: `.bak` fallback, refuse newer version, fixture test. Rows for unreadable folders and `decodeIfPresent` migration go to backlog |
| R6 | Thumbnail cache stores cancelled result | M | S (guard) / M (LRU) | L | Y unit | WP1 guard only (`!Task.isCancelled`, non-empty) if time; LRU backlog |
| R7 | Duplicate/uncancelled proxy generation | M | S-M | L | Y unit | Backlog (first in line next cycle) |
| R8 | Package export leaves temp copy | M | S | L | Y unit | Backlog |
| R9 | Picker failures invisible, empty project | M | S | L | Y unit | Backlog |
| R10 | Voice interruption/close loses take | M-L | M | M | Y with protocol | Backlog |
| R11 | Captions hang, no cancel | M-L | M | M | Y with protocol | Backlog |
| R12 | BlankVideo cache, rename/delete try?, Exporter cleanup/space, Segmenter cost, builder cache | L-M | S each | L | mixed (Segmenter D) | Backlog |

### UX audit
| # | Item | Value | Effort | Risk | Sim-test | Decision |
|---|---|---|---|---|---|---|
| U2 | Preview gestures on item not visible at playhead (c) | H | S | L | Y unit + UI | WP2 |
| U3 | Stuck trim/interaction on cancel (d) | H | S | L-M | Y unit; UI trim then deselect/background then trim | WP2 |
| U9 | Hit targets under 44 pt (undo/redo/keyframe, transition marker, trim handle height, slider reset) | M | S | L | Y UI frame asserts | WP2 (Speed presets layout to backlog) |
| U1 | Panels hide timeline / Transform below the fold | H | S-M | M | Y UI | WP2 small fix only: Transform/slider panels get `.large` detent and the open-panel hint no longer lies; compact two-column sliders and mini scrub bar to backlog |
| U5 | VoiceOver labels, machine strings as accessibility value | H a11y | M | L-M (UI tests read these values) | Y audit | WP2 partial: add `accessibilityLabel` on icon-only controls we touch (close, undo, redo, keyframe, deselect, trim, transition marker). Moving test data out of `accessibilityValue` is backlog (would rewrite UI test helpers) |
| U6 | Haptics, snapping, auto-scroll | M | M | L | Y unit | Snap + haptic in WP3; auto-scroll and time badge backlog |
| U4 | Many layers push main track out of view | H | M | M | Y UI | Backlog (next cycle candidate) |
| U7 | Toolbar grouping/discoverability | M | M | L | Y UI | Backlog |
| U8 | Selection model surprises | M | S-M | M (changes tested behaviour) | Y | Backlog |
| U10 | iPad/landscape layout | M | M-L | M | Y | Backlog |
| U11 | Layer drag target drift, limits toast | L-M | S-M | L | Y | Backlog |
| U12 | Localisation/plural/toast gaps, empty-state button | L-M | S | L | Y | Backlog |

### Feature gaps
| # | Item | Value | Effort | Risk | Sim-test | Decision |
|---|---|---|---|---|---|---|
| F1 | Timeline snapping | H | S-M | L | Y unit + UI | WP3 |
| F2 | Trim to playhead (cut start/end) | H | S | L | Y unit + UI | WP3 |
| F9b | Ripple delete (e) | M-H | S | M (default decision) | Y unit | Backlog, first candidate next cycle (needs owner decision on default) |
| F11 | SRT export | M | S | very L | Y unit | Backlog (cheap filler) |
| F4 | Per-keyframe easing | M | S | L | Y unit | Backlog |
| F8 | Fade handles on timeline | M | S | L-M gesture conflict | Y | Backlog |
| F5a/b | Export presets, save frame | M | S | L | Y | Backlog |
| F3 | Ducking | M-H | M | M | Y ramps | Backlog |
| F6 | LUT import | M | M | M | Y parser | Backlog |
| F7 | Text templates; karaoke | M | S-M / M | M | Y | Backlog |
| F5c | GIF export | L-M | M | L | Y | Backlog |
| F9a | Gap clip | M | M | M (Codable) | Y | Backlog |
| F10 | Auto reframe/tracking | M | L | H | partial | Backlog |
| F12 | Project templates | L-M | M-L | M | Y | Backlog |

Order rationale: data loss/correctness first (WP1), then interaction bugs (WP2), then the feature with the best value/effort that builds on them (WP3).

## 3. Selected work packages (sequential: WP1, then WP2, then WP3)

File overlap: `Editor/EditorModel.swift` is touched by all three (small, separate regions); `UI/EditorView.swift` by WP1 (scenePhase) and WP2 (transport buttons, detents); `UI/EditorTimeline.swift` by WP2 and WP3. Sequential development makes this safe; each dev must rebase on the previous commit and not reformat unrelated code.

### WP1 Data safety bundle

**Goal:** closing or backgrounding the editor never loses user data: clipboard media and proxies survive `close()`, the last edit is saved when the app leaves the foreground, prompts that can kill the process are preceded by a save and a status check, and a damaged `project.json` falls back to a backup.

**Files likely touched:**
- `Persistence/ProjectStore.swift` (`removeUnusedMedia`, `save`, `load`, `reload`)
- `Editor/EditorModel.swift` (`close`, `paste`, permission call sites around `:31` and `:148`)
- `UI/EditorView.swift` (scenePhase observer)
- `Engine/VoiceRecorder.swift`, `Engine/Captioner.swift` (status check; small `PermissionProvider` protocol with a live and a fake implementation, inject through `EditorModel.init` with a default)
- `UI/EditorTimeline.swift` (`ThumbnailStrip` task guard only, one line) and `Engine/MediaTools.swift` if `frames` must report cancellation
- Tests: `OpenCutTests/ModelTests.swift`, `OpenCutTests/EngineTests.swift`, new `OpenCutTests/Fixtures/project-0.2.1.json` (add to `app/project.yml` resources if needed), `OpenCutUITests/ClipboardTests.swift`, `OpenCutUITests/UndoTests.swift` or a new `LifecycleTests.swift`

**Acceptance criteria:**
1. After `removeUnusedMedia`, files referenced by `store.clipboard` (when `clipboard.source == project.id`) still exist. Test `ModelTests.removeUnusedMediaKeepsClipboardMedia`.
2. After `removeUnusedMedia`, `Media/Proxies/` and its files still exist while an unused `Media/y.mov` is gone. Test `ModelTests.removeUnusedMediaKeepsProxiesFolder`. Proxies of removed media files are deleted (test `removeUnusedMediaDeletesProxyOfRemovedFile`).
3. `paste()` with a missing source file shows a toast and does not insert an item (test `ModelTests.pasteWithMissingMediaToastsAndDoesNothing`); same-project paste checks the file too.
4. UI: cut a clip, close the editor, reopen the project, paste; the clip count is restored and the clip block exists (`ClipboardTests.cutCloseReopenPasteKeepsMedia`; assert via the media file existing through a UITestSeed hook if the clip is not visible in the UI).
5. `EditorView` calls `model.saveNow()` on scene phase `.inactive` and `.background`. Unit test `ModelTests.saveNowPersistsLastEditImmediately` (edit then `saveNow`, reload store, edit present). UI test `LifecycleTests.editSurvivesHomeAndTerminate`: edit, `XCUIDevice.shared.press(.home)` immediately, terminate, relaunch, project has the edit.
6. Before any system permission prompt (microphone, speech) the code reads the current status; `.denied`/`.restricted` shows a toast with a hint (open Settings, or import audio from a file) and never prompts; `.undetermined` calls `saveNow()` first, then prompts. Tests with a fake provider: `EngineTests.voiceDeniedNeverPrompts`, `EngineTests.captionUndeterminedSavesBeforePrompt`.
7. `ProjectStore.save` keeps the previous good file as `project.json.bak`; `load`/`reload` fall back to it when `project.json` is truncated or does not decode. Tests `ModelTests.truncatedProjectFallsBackToBackup`, `ModelTests.version99ProjectIsRefusedAndNotOverwritten`, and `ModelTests.fixture021StillDecodes` (checked-in 0.2.1 `project.json`).
8. (Small, optional if time) a cancelled thumbnail task does not store its partial or empty result in `TimelineMediaCache`. Unit test on the extracted cache/helper.

**Non-goals:** recovery/delete rows for unreadable folders; `decodeIfPresent` migration of all structs; proxy task de-duplication and cancellation; temp package cleanup; voice interruption and caption timeout; LRU thumbnail cache; Help text rewrite beyond one line.

**Risks:** the fake permission seam touches init signatures (keep defaults so existing tests compile); `.bak` doubles small JSON writes (negligible); fixture must match the real 0.2.1 encoder output (generate it from the shipped tag, not from the current code); UI test with `press(.home)` can be flaky on the simulator (retry-safe, fall back to unit coverage if so); LiveContainer behaviour stays unverified, so the status check only reduces, not removes, the risk.

**Localisation:** new toast keys (pt-BR key, English value): "Microfone sem permissão. Ative em Ajustes ou importe um arquivo de áudio." / "Microphone access is off. Turn it on in Settings or import an audio file."; "Reconhecimento de fala sem permissão. Ative em Ajustes." / "Speech recognition access is off. Turn it on in Settings."; "A mídia copiada não existe mais." / "The copied media no longer exists."; "Projeto restaurado da cópia de segurança." / "Project restored from backup." (only if surfaced).

**Docs:** `docs/guide/troubleshooting.md` (+ `docs/en/guide/troubleshooting.md`): recovery from backup, permission denied; `docs/guide/audio.md` (+ en) one line on microphone permission; `Help/HelpContent.swift` troubleshooting topic if it exists (pt-BR + en).

### WP2 Interaction correctness

**Goal:** gestures only act on what is visible and active, a cancelled drag can never leave the editor in a stuck state, and the main controls are reachable.

**Files likely touched:**
- `Editor/EditorModel.swift` (`selectedLocalTime`/`selectedMotion`, `selection` didSet, `interacting` safety)
- `UI/PreviewArea.swift` (disable gesture outside range, hint toast)
- `UI/EditorTimeline.swift` (`TrimHandles`, `OverlayOrigin`, `AudioOrigin`, transition marker, handle hit area)
- `UI/EditorView.swift` (transport button frames, labels, `Panel.detents`)
- `UI/Components.swift` (slider reset target size), `UI/Panels.swift` (Transform hint text)
- Tests: `OpenCutTests/ModelTests.swift`, `OpenCutUITests/PreviewTests.swift`, `TimelineTests.swift`, `UndoTests.swift`, `UITestCase.swift` (helper for frame-size assert)

**Acceptance criteria:**
1. With an overlay selected and the playhead outside `[start, start+duration]`, `selectedLocalTime`, `selectedMotion` are nil, so `hasKeyframeAtPlayhead` is false and the keyframe button is disabled. Test `ModelTests.selectedMotionNilOutsideItemRange`. Inside the range (inclusive edges with a 1/60 s tolerance) they are non-nil (`selectedMotionNonNilAtEdges`).
2. UI: select an overlay, seek past its end, drag in the preview; the preview accessibility value (`x=`) is unchanged and no undo step was added (`PreviewTests.dragOutsideItemRangeDoesNothing`). Seek back inside, drag, value changes (existing behaviour still passes).
3. Safety net: when `selection` changes, or the scene leaves the foreground, `EditorModel` ends any dangling interaction (`endInteraction()` semantics) and the timeline handle statics are reset. Test `ModelTests.editAfterUnmatchedBeginInteractionIsUndoable`: `beginInteraction`, change `selection`, `edit`, `undo` restores the earlier state.
4. Trim gesture state is per gesture (`@GestureState`/`@State` or reset in `onDisappear` of the handles) rather than static; a trim that begins after an aborted trim receives `.began`. UI test `TimelineTests.trimAfterAbortedTrimStillWorks`: start a trim drag, change selection mid-drag (tap another block via a second finger or programmatic tap after press-hold), then trim again and assert the duration label changed and undo reverts it.
5. Undo, redo, keyframe, transition marker, trim handles and slider reset have a hit frame of at least 44 x 44 pt (UI assert on `frame` for identifiers `undo`, `redo`, `keyframe`, `trim-leading`, `trim-trailing`, the transition marker, `slider-reset`), without changing the visual size of the transport row or the lane heights. Test `TimelineTests.hitTargetsAre44pt`.
6. Transform, Adjust-type slider panels expose a `.large` detent, and the Transform hint no longer asks the user to scrub while the panel covers the timeline (reword: "Mova o cursor até o ponto e toque em ◇ antes de abrir este painel" or equivalent). UI test `PreviewTests.transformOpacitySliderReachableAtLargeDetent` (the slider is hittable after dragging the sheet up).
7. Icon-only controls we touch carry `accessibilityLabel` (close, undo, redo, keyframe, deselect chevron, trim handles, transition marker). UI test asserts the labels exist; existing identifier-based tests keep passing.

**Non-goals:** moving test data out of `accessibilityValue`; compact two-column sliders; mini scrub bar; flexible timeline height/auto-scroll to selection; selection model changes (tap on selected block); Speed presets grid; iPad/landscape.

**Risks:** changing `selectedLocalTime` affects the keyframe button and `setSelectedMotion` (check callers: grep before editing); 44 pt frames can overlap neighbours in the transport row (use `contentShape` plus padding, not bigger visuals); simulating a cancelled drag in XCUITest is awkward (fallback: cover the safety net with the unit test and the selection-change UI test); `.large` detent may change existing UI test coordinates for panels (run the whole UI suite).

**Localisation:** labels (pt-BR key, English value): "Fechar" / "Close", "Desfazer" / "Undo", "Refazer" / "Redo", "Quadro-chave" / "Keyframe", "Desmarcar" / "Deselect", "Ajustar início" / "Trim start", "Ajustar fim" / "Trim end", "Transição" / "Transition", "Redefinir" / "Reset" (reuse existing keys where present); toast "Mova o cursor para dentro do item." / "Move the playhead inside the item." (if shown); reworded Transform hint in both languages.

**Docs:** `docs/guide/layers.md` and `docs/guide/edit.md` (+ en) one line each: preview gestures act only on the item at the playhead; `Help/HelpContent.swift` Transform/keyframes topic wording.

### WP3 Timeline snapping and trim to playhead

**Goal:** moving and trimming on the timeline snaps to useful times, and cutting the head or tail at the playhead takes one tap.

**Files likely touched:**
- `Model/Timeline.swift` (pure `Timeline.snap(_:candidates:threshold:)` and a `snapCandidates(excluding:)` helper), `Model/EditOperations.swift` (`trim(_:keep:at:)` for clips, overlays, texts, audio), `Model/Markers.swift` (read only)
- `Editor/EditorModel.swift` (`trimToPlayhead(keep:)`, snap setting, last-snap time for the guide)
- `UI/EditorTimeline.swift` (move/trim closures at roughly `:302-355`, `:490-556`, `:630-674`; guide line; haptic via `.sensoryFeedback(.alignment, trigger:)`)
- `UI/EditorToolbar.swift` (two tools in clip, overlay, text and audio toolbars, plus an "Ímã" toggle; iPad shortcuts next to existing ones, see `UI/EditorView.swift` keyboard shortcuts)
- Tests: `OpenCutTests/ModelTests.swift`, `OpenCutUITests/TimelineTests.swift`, `ClipToolTests.swift`

**Acceptance criteria:**
1. `Timeline.snap`: returns the nearest candidate within the threshold, nil outside, ties pick the nearer-to-original, excluded self edges are ignored, empty candidates return nil. Tests `ModelTests.snapNearestWithinThreshold`, `snapOutsideThresholdIsNil`, `snapExcludesDraggedItem`, `snapNoCandidates`.
2. Candidates are: playhead, 0, markers, every main/overlay/audio start and end except the dragged item, and audio beats (`AudioItem.timelineBeats`). Test `ModelTests.snapCandidatesIncludeMarkersEdgesPlayhead`.
3. Threshold is about 8 pt converted with the current `pixelsPerSecond` (zoom independent in points). Test `ModelTests.snapThresholdScalesWithZoom`.
4. UI: drag an overlay so its start is within a few points of a main-clip boundary; its start equals the boundary exactly (read from the block accessibility value) (`TimelineTests.overlayMoveSnapsToClipBoundary`). Same for audio move near the playhead (`audioMoveSnapsToPlayhead`) and for an overlay trailing-edge trim to a marker (`overlayTrimSnapsToMarker`). Undo still reverts each gesture as one step.
5. With "Ímã" off, the same drags do not snap (`TimelineTests.snapOffDoesNotSnap`); the setting lives in `UserDefaults`, not in the project.
6. `Project.trim(keep: .after, at:)` (cut start) and `.before` (cut end) work for main clips (constant speed and speed curve through the existing source-time mapping), photos, overlays, texts and audio; a playhead outside the item or within 1/30 s of an edge is a no-op; keyframes are shifted/dropped consistently with the trimmed head; on the main track later clips close the gap automatically. Tests `ModelTests.trimKeepAfterConstantSpeed`, `trimKeepBeforeSpeedCurve`, `trimPhoto`, `trimOverlayKeepAfterShiftsKeyframes`, `trimAudio`, `trimOutsidePlayheadIsNoOp`.
7. UI: select a seeded clip, seek to its middle, tap "Cortar início"; the clip duration label halves; undo restores it (`ClipToolTests.cutStartAtPlayhead`, `cutEndAtPlayhead`). Both tools exist for overlay, text and audio selections (`ClipToolTests.cutToolsAvailableForOverlayAndAudio`).
8. Everything goes through `EditorModel.edit` (one undo step per tool tap and per gesture).

**Non-goals:** edge auto-scroll while dragging, time badge during drag, main-track reorder insertion marker, ripple on delete, ducking, fade handles, per-keyframe easing.

**Risks:** snap jitter if the threshold ignores zoom or if the snapped value feeds back into the drag origin (compute from the raw translation each change); snapping with the playhead while scrolling during a drag (playhead moves): capture candidates at `.began`; keyframe shifting on trimmed heads and speed-curve mapping are the likely bugs, hence the many unit tests; toolbar already overflows (U7), two more buttons worsen discoverability: place them right after "Dividir"; gesture closures in `EditorTimeline.swift` are shared with WP2 changes, rebase carefully.

**Localisation:** tools "Cortar início" / "Trim start to playhead", "Cortar fim" / "Trim end at playhead", "Ímã" / "Snap", toast "Cursor fora do item." / "Playhead is outside the item." (if shown), accessibility hints for the two tools.

**Docs:** `docs/guide/timeline.md`, `docs/guide/edit.md`, `docs/guide/keys.md` (shortcuts) and the English copies under `docs/en/guide/`; `Help/HelpContent.swift` topics for timeline and cutting; new screenshot entries in `DocShotsTests` only if cheap.

## 4. Backlog (one line each, in rough priority)

1. Ripple delete (deleteClip does not shift overlays/texts/audio/markers; needs owner decision on default; S) (F9b, claim e).
2. Proxy generation: single task, in-flight set, cancel on close, delete temp file on error, toast on failure (R7).
3. Flexible timeline height, pin main track, scroll to selection with many layers (U4).
4. Corrupt-project rows (recover/delete), `decodeIfPresent` defaults for all structs, schema migration (rest of R4).
5. Caption recognition: keep task, cancel button, timeout (R11); voice-over interruption handling and import on close (R10).
6. Picker failures: report skipped files, do not create an empty project (R9).
7. Package export: clean temp folder after share and at launch, warn on missing files (R8).
8. Thumbnail cache LRU with pixel cap and clear on close; waveform failure not cached (R6 rest).
9. Panels: compact two-column Transform sliders, mini scrub bar in panel container (U1 rest).
10. Accessibility: move machine strings out of `accessibilityValue`, Dynamic Type via `@ScaledMetric`, toast announcements (U5 rest, U12).
11. Toolbar grouping, pinned Excluir/Camada, edge fade, reason toast for disabled tools (U7).
12. Selection model: tap selected keeps selection, retarget panels, rotation-aware preview hit test, cycle overlapped items (U8).
13. iPad/landscape layout: inspector sidebar, proportional timeline (U10).
14. Layer drag: row target from cumulative geometry, drop highlight, limits toast (U11).
15. Edge auto-scroll and time badge while dragging; reorder insertion marker (U6 rest).
16. Smaller risks: BlankVideo existence check, rename/delete error toasts, duplicate copies only used media, Exporter free-space check and partial-file cleanup, builder cache trimming (R12). Segmenter downscale (device-only validation).
17. SRT export/import (F11).
18. Per-keyframe easing (F4).
19. Audio fade handles on the timeline (F8).
20. Export presets, save frame, GIF export (F5).
21. Audio ducking (F3).
22. LUT import (F6).
23. Text templates, then karaoke captions (F7).
24. Gap clip on the main track (F9a).
25. Speed presets grid for 375 pt screens (U9 rest).
26. Auto reframe / subject tracking (F10), project templates (F12), compound clips: not this half-year.
27. Device batch additions: LiveContainer microphone/speech prompt behaviour, interrupted export, 4K export time/heat, PhotosPicker file types.

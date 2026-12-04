# UX and interaction audit (prospecting), 2026-12-04

Read-only audit of code and docs/assets/shots. Nothing was run on a device; gesture-conflict items are from code reading and marked "risk" where the behaviour was not observed. Ranked by severity/effort. Paths are under app/OpenCut/.

## 1. Panels hide the timeline; Transform sliders fall below the fold (high, S-M)
- Evidence: UI/EditorView.swift:290-295 (detents .height(300)/.height(340) only; the two differ by 40 pt, Transform has no .large); :57 background interaction only up to 340. Timeline (236) + toolbar (68) + transport = ~350 pt, so a 340 sheet covers the whole timeline (screenshot panel-adjust-pt.png: only slivers of play/undo visible). Transform has a hint plus 5 sliders plus keyframe row (UI/Panels.swift:561-594), about 450 pt of content in ~280 pt of body, so Opacity needs scrolling. The hint tells users to place keyframes "at the playhead" but the playhead cannot be scrubbed while the panel is open.
- Fix: give every slider panel [.height(340), .large] or a compact detent (~220) that leaves the timeline strip visible; for Transform use compact two-column sliders (X/Y, Scale/Rotation, Opacity) in UI/Panels.swift and UI/EditorView.swift Panel.detents. Add a mini scrub bar/time label to PanelContainer (UI/Components.swift:175).
- Verify: UI test opens Transform, asserts slider-Opacidade is hittable without scrolling; asserts timeline scrub works with panel open.

## 2. Preview drag moves an item that is not visible at the playhead (high, S)
- Evidence: Editor/EditorModel.swift:724-738 `selectedLocalTime`/`selectedMotion` do not check 0...duration, so selection frame is drawn and drag/pinch edits apply (or silently upsert a clamped keyframe, :758) when the playhead is outside the selected overlay; UI/PreviewArea.swift:20-25,134-139.
- Fix: return nil from selectedMotion outside the item range (or disable the manipulation gesture and dim the frame), show toast "Mova o cursor para dentro do item". Where: EditorModel.selectedLocalTime + PreviewArea `isEnabled`.
- Verify: unit test on selectedMotion outside range; UI test: select overlay, seek past its end, drag, assert preview accessibilityValue x unchanged.

## 3. Stuck undo/interaction if a trim gesture is cancelled (high-med risk, S)
- Evidence: UI/EditorTimeline.swift:359-404: trim uses static mutable TrimHandles.active/origin and DragGesture.onEnded only. Cancellation (sheet appears, view rebuilt, system gesture) skips onEnded: `active` stays true so .began never fires again, overlay/audio trim then early-returns (`guard let original`, :526, :658), and EditorModel.interacting (Editor/EditorModel.swift:98-112) stays true so later edits are not undoable.
- Fix: replace statics with @GestureState/@State per handle and use `.updating`/onChange of a gesture-active flag to guarantee end; add a model safety (`endInteraction` on selection change and on scenePhase). Where: TrimHandles, EditorModel.selection didSet.
- Verify: unit test that edit() after an unmatched beginInteraction + selection change is undoable; UI test trim, background the app, trim again.

## 4. Many layers push the main track and audio out of view, no auto-scroll (high, M)
- Evidence: UI/EditorTimeline.swift:37-41,100-130 vertical ScrollView; fixed height 236 (UI/EditorView.swift:38). Overlay rows are 30-38 pt: with 4 text layers rows+main+audio need ~242 pt versus ~212 visible. Overlays are above the main track so the main track scrolls off first; nothing scrolls to the selected block or keeps the main track pinned. Vertical drag to change layer (:490-516) also fights this scroll view and cannot reach a new top layer beyond the visible area.
- Fix: make timeline height flexible (min 236, grow with rows, cap ~45% of height; use GeometryReader/sizeClass), pin the main track, scroll to selection via ScrollViewReader. Where: EditorView.swift:38, EditorTimeline.tracks.
- Verify: UI test with 5 overlay layers asserts clip-0 and audio-0 are hittable.

## 5. No VoiceOver support; machine strings are the accessibility value (high for a11y, M)
- Evidence: grep finds one accessibilityLabel in the whole app (UI/ProjectsView.swift:188). Icon-only buttons have no label: close (UI/EditorView.swift:166-176), undo/redo/keyframe (:247-258), deselect (UI/EditorToolbar.swift:11-17), trim handles (UI/EditorTimeline.swift:385), transition marker (:424), value-slider reset (UI/Components.swift:81-88). Timeline blocks expose `start=0.000;dur=...;filter=...` as accessibilityValue (:258,:481,:616), which VoiceOver reads aloud; the same for preview (UI/PreviewArea.swift:29-33). Tool labels use fixed 10.5 pt fonts (UI/Components.swift:50), so Dynamic Type is ignored; toolbar height is fixed 68 (EditorToolbar.swift:29).
- Fix: add .accessibilityLabel/.accessibilityHint to controls and blocks ("Clipe 1, 0:02, 3 s"); move test data to a DEBUG-only hidden element or `accessibilityIdentifier`-adjacent attribute gated by UITestSeed; add accessibilityAdjustableAction for trim handles; use @ScaledMetric for toolbar height/fonts.
- Verify: UI test asserting labels exist on close/undo/redo; accessibility audit (`performAccessibilityAudit`) in a UI test.

## 6. Zero haptics and no timeline snapping or edge auto-scroll (med, M)
- Evidence: grep for sensoryFeedback/UIImpact finds nothing. Preview snaps to centre/90 degrees with guide lines (UI/PreviewArea.swift:150-170) but with no haptic tick and no rotation guide. Timeline moves/trims (:302-327,:490-517,:630-649,:329-355) have no snap to playhead, neighbouring edges or markers, no time readout while dragging, and no auto-scroll at the edges (finger-hold drags are limited to about 6 s of timeline at 60 pps).
- Fix: `.sensoryFeedback(.alignment, trigger:)` on snap-state change and `.impact` on long-press lift; pure `Timeline.snap(_:candidates:threshold:)` (playhead, clip edges, markers) in Model/Timeline.swift used by move/trim; floating timecode badge during drags; edge auto-scroll timer.
- Verify: unit tests for Timeline.snap; UI test: drag overlay near a clip boundary lands exactly on it.

## 7. Tool bar discoverability: 20+ unlabelled-order tools in one scroller (med, M)
- Evidence: UI/EditorToolbar.swift:150-179 clipTools has about 24 buttons; the screenshot layers-pt.png shows Inverter, Extrair áudio, Substituir, Camada acima/abaixo already clipped, with no scroll indicator (:23, showsIndicators false) or fade edge. Layer buttons sit at the far end although layers were the weakest area; destructive Excluir is last, a scroll away. Disabled tools (e.g. Extrair áudio) are only dimmed with no reason.
- Fix: group (Edit / Look / Motion / Layer / Audio) with section dividers, put Camada up/down and Excluir first or in a pinned trailing slot, add edge fade or page indicator, toast the reason when a disabled tool is tapped. Where: EditorToolbar.swift, ToolButton.
- Verify: UI test asserting tool-Camada acima is hittable without scrolling for an overlay selection.

## 8. Selection model surprises (med, S)
- Evidence: Editor/EditorModel.swift:209-215 tapping the selected block deselects it and closes any panel (:25-27 didSet); a tap on the selected main clip in the preview also deselects (UI/PreviewArea.swift:133-134); preview hit test ignores rotation (:117-127) and cannot reach an overlay hidden under another; long-press lift selects and closes the open panel while dragging (EditorTimeline.swift:309,:497); tapping a block does not move the playhead into it.
- Fix: tap on selected = keep selected (deselect only via chevron or empty area); do not close the panel on a selection change to the same item type, instead retarget it; rotation-aware hit test; second tap in the same spot cycles to the item beneath. Where: EditorModel.select, PreviewArea.tap.
- Verify: unit tests on `select`; UI test taps overlapped overlays in preview.

## 9. Small hit targets (med, S)
- Evidence: transport undo/redo/keyframe icons have no frame (UI/EditorView.swift:247-260, about 22 pt); slider reset icon (UI/Components.swift:81-88); trim handle hit area 26 pt wide but handle height equals a 30 pt lane (EditorTimeline.swift:379-386); transition marker 26x26 (:419); tool buttons 54 wide but only 10.5 pt text; Speed preset buttons (9 in one HStack, UI/Panels.swift:111-118) will truncate on 375 pt screens.
- Fix: min 44x44 frames with contentShape; lay Speed presets in a LazyVGrid/ScrollView. 
- Verify: UI test asserting frame.width/height >= 44 for those identifiers.

## 10. iPad / landscape layout is the phone layout (med, M)
- Evidence: no horizontalSizeClass/GeometryReader use for layout (grep); timeline fixed 236 (EditorView.swift:38), toolbar 68, panels are bottom sheets with phone detents; on iPad a 340 pt sheet floats wide with sliders stretched. Landscape iPhone: preview height collapses because 236+68+transport+top bar are fixed (about 350 pt of 390).
- Fix: regular width: side inspector panel instead of sheet, timeline height proportional (e.g. 30% of height); landscape: preview left, timeline/tools right or timeline compact. Where: EditorView body, Panel presentation.
- Verify: UI tests on iPad simulator and iPhone landscape: preview height >= 40% and timeline hittable.

## 11. Layer drag feedback and row mismatch (low-med, S-M)
- Evidence: UI/EditorTimeline.swift:506-507 rows = lift / (own height + 5), but rows have mixed heights (38 for media, 30 for text, :108), so the target drifts; no drop-row highlight or "new layer" indicator, no layer number on rows; layer count invisible; Camada acima/abaixo give no toast when already at top/bottom (Model/Layers.swift:92-103 silently returns).
- Fix: compute the target row from cumulative row geometry (preference key of row frames); highlight the target row and show a "+ nova camada" ghost row; label rows; toast at limits.
- Verify: unit tests for moveOverlayLayer limits (exists in part); UI test mixed media/text rows dragged one row.

## 12. Localisation and error-message gaps (low, S)
- Evidence: many strings are Portuguese literals used as keys passed through LocalizedStringKey at the view level (Components.swift:49,77,152,183,215) but some go through `Text(verbatim:)`/String formats: Menu items with `Button("\(speed.formatted())x")` (EditorToolbar.swift:79), `"\($0) fps"` (EditorView.swift:198), multi-select count "selecionado(s)" (:69) is not pluralised via xcstrings plural variations, `toast = error.localizedDescription` (EditorModel.swift:324,500,527,559,615,636,655,716) shows raw system error text with no recovery action; empty state for audio row/timeline is plain caption (EditorTimeline.swift:123-128) and the preview placeholder points to the "timeline" instead of offering an Add button (PreviewArea.swift:62-69). Toasts last 2.6 s with no VoiceOver announcement (Components.swift:224).
- Fix: audit Localizable.xcstrings for these keys and add plural variants; wrap errors in app-specific messages; make the empty preview a button that opens the picker; post UIAccessibility announcement for toasts.
- Verify: unit test iterating the xcstrings for missing "en" values; UI test in English locale for the empty state.

## Other bugs noticed
- Reorder of main clips shows no insertion marker and no auto-scroll (EditorTimeline.swift:302-327).
- Preview tap hit-test for overlays ignores rotation and scale-keyframed state edges (PreviewArea.swift:117-127).
- `Timeline background .onTapGesture { selection = nil }` (EditorTimeline.swift:49-53) fires after taps on empty lane space; accidental deselection closes panels.
- Static `OverlayOrigin.item`/`AudioOrigin.item` (EditorTimeline.swift:561-569) are shared across blocks, same cancel risk as item 3.
- Preview area has a large blank band under the picture in layers-pt.png: canvas is fitted to height but the available area is wider than it needs; the panels leave the preview as the only region that can be interacted with.

# 01 Prospecting: feature gaps (agent "feature gaps", 2026-12-04)

Method: read the Model/Engine/Editor/UI sources and grepped for each candidate before listing it.
Verified as ALREADY PRESENT (do not re-propose): waveforms (`Engine/MediaTools.swift:131`, drawn in
`UI/EditorTimeline.swift:586`), eased keyframes (smoothstep, `Model/Motion.swift`), in/out animations,
speed curves, freeze/reverse, markers, beat snapping of cuts, audio fade in/out as sliders, noise reduction
(voice effects, `Engine/AudioEffects.swift`), crop to aspect ratio, text style presets (colours only),
copy/paste, 4K export, audio-only export, share via `ShareLink`.
Verified ABSENT: any timeline snapping while dragging/trimming (no `snap` in `EditorTimeline.swift`),
ducking, LUT import, GIF/still export, subject tracking / auto reframe, per-keyframe easing choice,
trim-to-playhead, gaps on the main track, export presets, subtitle (SRT) export.

Ranked by value / effort. Tests live in `app/OpenCutTests` (unit) and `app/OpenCutUITests` (gestures).

## 1. Timeline snapping (playhead, markers, clip edges, beats) while moving and trimming
- Value: highest daily friction in CapCut/LumaFusion/VN; lining an overlay, text or music up with a cut or
  marker by eye at 0.1 s precision is painful on a phone.
- Today: overlay/text/audio `move` and `trim` gestures (`UI/EditorTimeline.swift:490, 519, 630, 651`) and
  main-track trim (`:329`) use raw pixel to seconds conversion; only the preview has snapping
  (`UI/PreviewArea.swift`). Markers (`Model/Markers.swift`), beats (`AudioItem.timelineBeats`) and
  `Timeline.starts(of:)` already give all the candidate times.
- Approach: pure `Timeline.snap(_ t: Double, candidates: [Double], threshold: Double) -> Double?` in
  `Model/Timeline.swift`; candidates = playhead, 0, markers, every main/overlay/audio start and end, beats
  (excluding the dragged item). Threshold = ~8 pt converted via current zoom. Call it in the move/trim
  closures; light haptic (`UIImpactFeedbackGenerator`) and a thin vertical guide line when snapped; toggle
  "Ímã" in the toolbar (stored in UserDefaults, not in the project).
- Effort: S-M. Risk: low (gesture closures change only the computed time; undo grouping unchanged);
  jitter if threshold ignores zoom.
- Verify: unit tests for `snap` (nearest wins, threshold, excluded self, no candidates). UI test: drag an
  overlay near a clip boundary and assert its start equals the boundary exactly (accessibility value).

## 2. Trim to playhead (delete left / delete right) and split-and-delete shortcuts
- Value: the most-used CapCut cut shortcut; today it takes split, select, delete (3 taps).
- Today: `splitSelected` (`Editor/EditorModel.swift:382`), `trimClip`/`trimAudio`/overlay trim exist in
  `Model/EditOperations.swift:171,313`, but no "keep before/after playhead" operation; toolbar at
  `UI/EditorToolbar.swift:124`.
- Approach: `Project.trim(_ selection:, keep: .before/.after, at time:)` built on the existing
  `trimmed(_:sourceStart:sourceDuration:)`, speed and curves aware (convert via `speedSlices`). Two buttons
  ("Cortar início" / "Cortar fim") in the clip, overlay, text, audio toolbars; iPad shortcuts next to the
  existing ones. Main track is sequential, so deleting the head shortens the timeline automatically.
- Effort: S. Risk: low; speed curves need care (use source time mapping), keyframes on trimmed head must be
  shifted.
- Verify: unit tests (constant speed, curve, photo, overlay, audio, playhead outside item is a no-op,
  keyframes shifted). UI test: select a seeded clip, seek, tap button, assert duration label.

## 3. Audio ducking (auto-lower music under voice)
- Value: CapCut/InShot headline feature for talking videos and voice-over; avoids manual volume keyframes.
- Today: only constant volume, mute and fades (`AudioItem.volume/fadeIn/fadeOut`, `Model/Project.swift:380`);
  mixed in `Engine/CompositionBuilder.swift:171,211,241` via `setVolume` on `AVMutableAudioMixInputParameters`;
  per-second peaks already computed (`MediaTools.waveform`).
- Approach: per-music-item option `duck: Double?` (amount dB, default off, Codable optional so old projects
  load). A pure `Ducking.regions(speechRanges:[ClosedRange<Double>], attack:, release:)` produces gain ramps;
  speech ranges = voice-over / TTS / extracted items plus main clips whose waveform peaks exceed a threshold
  (smoothed, merged if gap < 0.4 s). Builder emits `setVolumeRamp` segments, so preview and export share it.
- Effort: M. Risk: medium; loudness threshold heuristics on music-heavy clips; ramp count per track must stay
  small (merge regions). Real taste check needs a device/ears, but the ramps are unit-testable.
- Verify: unit tests for `Ducking.regions` (merge, attack/release, empty) and for builder output
  (`AVAudioMix` parameters ramps exist at expected times via `getVolumeRamp`). UI test: toggle in volume panel
  persists.

## 4. Per-keyframe easing (linear, ease in/out, hold, bounce) plus a visual curve picker
- Value: keyframe curves are what separates "animated" from "slideshow"; CapCut offers curve presets.
- Today: keyframes always use smoothstep (`Model/Motion.swift`, `easeInOut` in `state(of:at:)`); easing
  helpers `easeOut`, `easeOutBack`, `easeOutBounce` already exist and are used only by animations.
  `Keyframe` has no ease field (`Model/Project.swift:58`).
- Approach: add `var ease: KeyframeEase = .smooth` to `Keyframe` (Codable default via `decodeIfPresent`
  so old files load), apply the ease of the earlier keyframe in `Motion.state`. UI: row of 5 tiles in the
  Transform panel when a keyframe is at the playhead. Optionally "speed ramp" curve presets already covered
  by item speed curves (024), so no work there.
- Effort: S. Risk: low; need a migration test for decoding projects without `ease`.
- Verify: unit tests (value at t=0.25 per ease, hold stays at A until B, old JSON decodes). UI test: pick
  "Linear" and assert persisted state via project reload.

## 5. Export presets and still frame / GIF export
- Value: users think in "TikTok 1080x1920 30 fps", "Instagram 4:5", "WhatsApp small"; "save this frame as a
  photo" and GIF are standard in InShot/CapCut.
- Today: `ExportSettings` (resolution, fps, codec; `Model/Project.swift:458`) and `Engine/Exporter.swift`
  with `AVAssetExportSession`; aspect ratios exist (`AspectRatio`, `CanvasSettings`). No frame/GIF export.
- Approach (three small pieces, ship in order): (a) presets row in the export sheet that sets aspect +
  resolution + fps + codec in one tap (pure table `ExportPreset.all`); (b) "Salvar quadro": reuse the
  composition + video composition (`CompositionBuilder.build`) with `AVAssetImageGenerator` at playhead to
  PNG/JPEG, save to Photos via the existing save path or `ShareLink`; (c) GIF: same generator for N frames
  (<= 15 fps, <= 480 px, selected range <= 15 s) written with ImageIO `CGImageDestination` (UTType.gif).
- Effort: (a) S, (b) S, (c) M. Risk: low; GIF size/memory for long ranges (cap range and stream frames).
- Verify: unit tests for the preset table and for GIF writer on a seeded 1 s project (frame count, size).
  UI test: choose preset, assert the settings summary text.

## 6. LUT import (.cube) as a filter
- Value: creators bring their own looks; LUTs are the lingua franca (LumaFusion, VN, CapCut Pro). Fully
  offline, and the file comes from Files, no network.
- Today: 19 built-in filters in `Engine/FilterLibrary.swift`; `FilterSetting(id, intensity)`; chroma key
  already builds a colour cube with `CIColorCubeWithColorSpace` (`Engine/Keying.swift:11`), so the CI path is
  proven. Document picker exists (`UI/DocumentPicker.swift`).
- Approach: `CubeLUT.parse(_ text:) -> (size:Int, data:Data)?` (supports `LUT_3D_SIZE`, DOMAIN_MIN/MAX
  ignored beyond a clamp, size <= 65), copy the file into the project Media folder (so the .opencutproj
  package, feature 032, carries it), `FilterSetting.id = "lut:<fileName>"`, cache the `CIFilter` in
  `RenderCaches`; intensity = mix with the original (`CIDissolveTransition` or linear blend). A "Meus LUTs"
  section in the filters panel with import.
- Effort: M. Risk: medium; malformed files must fail gracefully; large 3D cubes cost memory per frame on
  4K (build the filter once). Colour space (sRGB vs. Rec.709 gamma) makes some LUTs look off; document it.
- Verify: unit tests for the parser (valid 2x2x2, comments, bad size, wrong row count) and a render test
  that an identity LUT leaves a gradient unchanged (`FrameRenderer` on a CIImage). UI test: import a bundled
  test .cube via the seeded Files path if available; otherwise unit only.

## 7. Text templates (style + animation + position bundles) and karaoke caption style
- Value: ready-made titles and word-by-word highlighted captions are the reason people open CapCut;
  currently 4 colour-only presets.
- Today: `TextStyle` has font, colours, stroke, background, glow, shadow, spacing; presets are closures at
  `UI/Panels.swift:367-377` and change colours only. `ItemAnimation` (in/out incl. typewriter) exists.
  `Captioner` already has per-word times (`HeardWord`, `Engine/Captioner.swift:70`) but groups them into
  static captions.
- Approach: `TextTemplate` struct = TextStyle + animationIn/out + transform + sample text; ~12 built-in
  templates (lower third, title card, neon, label, stamp, etc.) as a pure table, shown as tiles with
  `LookThumbnails`-style previews. Karaoke: for captions create one `TextItem` per word group with an
  extra `highlight` run... simplest on this architecture: per word emit a duplicate caption item whose
  `color` of the active word differs is heavy; so instead add `TextItem.activeWordColor` + word timings
  `[Double]` and have `TextRasterizer` colour the active word (cache key includes the active index).
- Effort: templates S-M; karaoke M. Risk: medium for karaoke (text cache invalidation per word, 4K export
  time); do templates first.
- Verify: unit tests on the template table (unique ids, fonts exist via `UIFont(name:)`), on word-index
  selection by time, and a `TextRasterizer` snapshot comparing two active indexes differ. UI test: apply
  template, assert style label.

## 8. Audio fade handles on the timeline (drag the corner)
- Value: direct manipulation is what CapCut/VN do; the slider in the panel is slow and not visible on the
  waveform.
- Today: `fadeIn/fadeOut` exist on `Clip` and `AudioItem` and are applied in the builder; the audio block in
  the timeline shows the waveform (`EditorTimeline.swift:586`) and only the cache key reads `fadeIn` (`:617`).
  No fade shape drawn, no handle.
- Approach: draw a triangular fade overlay on the waveform and a small circle handle at each top corner of a
  selected audio block / main clip with audio; drag changes the value through `beginInteraction`/
  `endInteraction` (one undo step), clamped to half the duration.
- Effort: S. Risk: low; gesture conflict with trim handles (use `highPriorityGesture` and a 32 pt hit area
  like the existing handles at `:379-395`).
- Verify: unit test for clamping helper; UI test drags the handle and asserts the fade label in the volume
  panel.

## 9. Gaps and ripple behaviour (blank clip on the main track; ripple delete across lanes)
- Value: leaving black between scenes on purpose, and deleting a main clip without desynchronising the
  music/overlays/text, are common LumaFusion/iMovie expectations.
- Today: the main track is strictly sequential (`Timeline.starts(of:)`); `Project.deleteClip`
  (`Model/EditOperations.swift:102`) removes the clip but does NOT shift overlays, texts or audio that follow
  it (unverified on device but follows from the code), so later items drift relative to the picture.
  There is no way to insert a pause (a photo works as a workaround; background is always the 128 px black
  video).
- Approach: (a) `MediaKind.gap`-like blank `Clip` (photo-like, `media` = synthetic black, `hasAudio` false)
  inserted via "Inserir pausa"; the builder already renders the canvas background for photos, so a black
  solid needs only a flag in `PlanVisual`; (b) option "Ondulação" (ripple) toggle: on delete/trim of a main
  clip, shift every overlay/audio/text whose start >= the clip's end by the removed duration (pure function
  over `Project`, easy to test).
- Effort: (b) S, (a) M. Risk: medium (a) changes `MediaKind` Codable; (b) default must be decided (off to
  keep today's behaviour; on is what users expect).
- Verify: unit tests for ripple shift (before/after/straddling items, markers shifted too) and a builder
  test that a gap clip yields a composition of the expected duration. UI test: delete a middle clip with
  ripple on and assert overlay start label.

## 10. Auto reframe and subject tracking (follow the subject when changing aspect; pin text/sticker to it)
- Value: 16:9 to 9:16 reframing is a top reason people use CapCut/InShot; sticker/text that follows a
  moving face or object is the second most requested effect.
- Today: `Stabilization.swift` already measures per-frame motion with Vision off the main thread and stores
  `ClipStabilization.corrections` (`Model/Project.swift:150-165`) consumed by `FrameRenderer`; crop and
  `Transform` exist; `Masking`/`Keying` apply on the canvas. Nothing tracks a subject.
- Approach: `SubjectTracker` modelled on `Stabilization`: sample at 10 fps, seed from
  `VNGenerateAttentionBasedSaliencyImageRequest` (reframe) or from a user-tapped rectangle
  (`VNTrackObjectRequest` chain, sequence handler), smooth with the same filter, and write the result as
  keyframes (`Keyframe` list, existing and undoable, editable by the user). Reframe writes clip transform
  keyframes; "Seguir" on a text/sticker converts the track into that item's keyframes.
- Effort: L (reframe M, tracking M). Risk: high: Vision cost on long clips, drift on occlusion, and
  quality is device-only knowledge; keep it explicit (user starts, progress + cancel like stabilisation).
- Verify: unit tests only for the pure parts (smoothing, conversion of track to keyframes, keyframe
  decimation); a Vision test on a synthetic moving white square video generated with `AVAssetWriter`
  (square moves left to right, assert x increases). UI test: run tracking on the seed and assert
  keyframe badge appears.

## 11. Subtitle export (.srt) and caption editing in bulk
- Value: captions made on device are useful outside OpenCut (YouTube upload, other editors); CapCut/iMovie
  export SRT.
- Today: captions are ordinary `TextItem`s with `isCaption` (`Model/Project.swift:324`), created in
  `Editor/EditorModel.swift:586`; no export; share sheet used for video only.
- Approach: pure `SRT.make(from texts: [TextItem], starts:)` sorted by start; button in the captions
  panel using `ShareLink` with a temp file (`Exporter.fileName` style). Reverse (import .srt to captions)
  fits the same parser.
- Effort: S. Risk: very low.
- Verify: unit tests (time format `00:00:01,500`, escaping, ordering, empty).

## 12. Project templates (save a project as a reusable skeleton)
- Value: repeating a format (intro, lower thirds, outro) quickly; VN/CapCut have templates, but ours must be
  user-made and local.
- Today: projects can be duplicated and shared as a `.opencutproj` package (`Persistence/ProjectStore.swift`,
  feature 032); cross-project copy/paste exists (`Model/Clipboard.swift`). No concept of "replace media
  slot".
- Approach: a template is a package with a flag; "Usar modelo" duplicates it and opens a "slots" flow that
  uses the existing `replaceSelected(with:)` (`Editor/EditorModel.swift:367`) to swap each main clip while
  keeping all looks/animations/text. Needs a small "slot" marker (clip index list) and a replace that keeps
  duration or trims to fit.
- Effort: M-L. Risk: medium (replace keeps speed/trim semantic edge cases); lowest user value-per-effort
  here, therefore last.
- Verify: unit tests on slot replacement (shorter, longer, photo to video); UI test: create template, use
  it, assert the new project name and clip count.

## Considered and not recommended this cycle
- Compound/nested clips: needs nested `AVComposition` or flattening, touches undo, the plan, the proxy
  logic; L effort, high risk. Revisit after ripple (9).
- Cloud-style AI (auto-cut, AI avatars, text-to-video): violates the on-device constraint.
- HDR / 10-bit export, ProRes: `Compositor` works in 8-bit BGRA; large change, device-only validation.
- Voice-over during playback, freeze and reverse: already present (007, 021).

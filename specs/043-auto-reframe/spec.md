# 043 Auto reframe

Cycle 2026-12-07, squad J (Vision).

## Goal

A landscape clip in a portrait project (or any clip whose shape differs from the canvas) should fill the canvas and keep
its subject in view, in one tap: analyse the clip on the device (faces first, else the most eye-catching area), smooth the
path and write position + scale keyframes.

## User stories

1. My project is 9:16 and I drop in a 16:9 interview. I select the clip and tap **Reenquadrar**: the clip zooms to fill
   the frame and pans to keep the speaker's face in view, with smooth motion.
2. On a clip with no faces (a skateboarder), the pan follows the most salient area.
3. A long clip shows progress and I can cancel; cancelling changes nothing. The result is one undo step and I can edit
   the keyframes afterwards in Transformar.

## Design

- Pure part (`Model/Reframe.swift`, `Model/PictureMapping.swift`), Foundation/CoreGraphics only:
  - `PictureMapping.fit(of:canvasAspect:)` (crop and quarter turns included) and `Reframe.needsReframe` (fit differs
    from 1×1 by more than 2 %). A clip that already fits shows "O clipe já tem o formato do quadro.".
  - `PictureMapping.sampleTimes`: ~5 samples a second over the clip's source range, at most 600 (long clips sampled less
    often), stopping 0.05 s before the end.
  - `Reframe.target(of:)`: area-weighted centre of the faces, else centre of the strongest salient object, else nil;
    `Reframe.filled` holds the last known point through gaps (centre if nothing at all).
  - `Reframe.smooth`: centred moving average over ±0.6 s, the same shape as `Stabilizer.corrections`.
  - Smoothed source points are mapped to the shown picture (`PictureMapping.shown`: crop, turns, flips) and handed to the
    existing `Tracking.keyframes` (smoothing 0) with zoom = max(clip scale, `Tracking.fillZoom`), which clamps offsets so
    no empty edge ever shows. Keyframes get `.linear` easing (eased segments would stop at every sample) and
    `Reframe.simplify` drops keyframes that lie on the straight line between their neighbours (±0.004 of the canvas).
  - Times: source → timeline with `Tracking.localTime(ofSourceOffset:slices:)`, so speed and speed curves are honoured.
- Vision part (`Engine/VisionAnalysis.swift`): `VisionSampler.sample` reads upright frames (≤ 640 px) with
  `AVAssetImageGenerator.images(for:)` (as `Stabilizer`), `VisionDetectors.reframe` runs
  `VNDetectFaceRectanglesRequest` + `VNGenerateAttentionBasedSaliencyImageRequest` in one handler and returns top-left
  rectangles. Frames that fail are skipped; cancellation throws `CancellationError`.
- Editor (`EditorModel+Vision.swift`): `autoReframeSelected` (main-track video clips only, not groups) starts
  `visionTask`; busy overlay with progress and Cancelar (`cancelBusy` and `close` cancel it); `applyReframe` writes the
  keyframes in one `edit` (replacing the clip's keyframes, as Seguir objeto does) or shows "Nenhum rosto ou objeto
  encontrado.".
- UI: tool **Reenquadrar** in the clip tools of main-track clips (disabled with a reason for photos).

## Acceptance criteria

- Faces beat saliency; bigger faces weigh more; nothing found → nil. ✔ test
- Gaps filled; moving average; simplification keeps ends and bends. ✔ test
- 16:9 clip on 9:16 canvas with a still subject at x = 0.25: two keyframes, scale = fill zoom, x = 0.25 × zoom, linear. ✔ test
- Moving subject: monotonic pan, always within the no-empty-edge limit, times through the local-time mapping. ✔ test
- Flipped clip pans the other way. ✔ test
- `applyReframe` is one undo step and does nothing when nothing was seen; a clip that fits is refused. ✔ test
- On device: reframing a real interview keeps the face in view without jitter.

## Non-goals

- Reframing photos (one frame; could come later).
- Scene-cut awareness (a hard cut inside one clip pans across it; split the clip first).
- Automatic reframing when the canvas format changes; overlays.

## Decisions

- Reuses `Tracking.keyframes` for the offset maths and clamping so Seguir objeto and Reenquadrar behave the same.
- Linear keyframes + simplification instead of one keyframe per sample: smooth motion and few keyframes to edit.
- Replaces the clip's existing keyframes (the zoom has to be keyframed anyway), like Seguir objeto.

## Risks

- Saliency can wander on busy backgrounds; the ±0.6 s average may lag fast subjects.
- Analysis time for long 4K clips (frames are decoded at ≤ 640 px; up to 600 samples).
- `AVAssetImageGenerator.images(for:)` delivering results in request order is assumed (as `Stabilizer` already does).

## Device-only checks

- Analysis time per minute of 1080p/4K video; progress smoothness; cancel responsiveness.
- Visual quality of the pan on interviews, sports, pets.

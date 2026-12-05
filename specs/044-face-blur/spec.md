# 044 Face blur

Cycle 2026-12-07, squad J (Vision).

## Goal

Hide faces in a video (bystanders, children) with a blur or pixels that follow each face, found and tracked on the device.
Each face can be turned on or off.

## User stories

1. I select a street clip and open **Rostos**, tap **Procurar rostos**: after a progress bar, every face is blurred and
   the blur follows them as they move.
2. I want my friend visible: I turn **Rosto 2** off; the arrow next to it moves the playhead to where that face shows.
3. I switch to **Pixels** and raise **Intensidade**; preview and export match.
4. I trim or slow down the clip: the blur stays on the faces (it is stored in source time).

## Design

- Model (`Model/FaceBlur.swift`, `Clip.faceBlur: FaceBlur?`):
  `FaceBlur { style: .blur | .pixelate, strength 0...1 (0.6), faces: [FaceTrack] }`,
  `FaceTrack { id, isOn, samples: [FaceSample] }`, `FaceSample { time (seconds in the source file), rect: FaceRect }`,
  `FaceRect` normalised to the upright source picture, top-left origin. All decoded leniently; old projects have nil.
- Pure parts (tested):
  - `FaceTracking.associate`: per sample time, greedy matching of detections to live tracks (last sample ≤ 1 s ago) by
    intersection-over-union (≥ 0.1), with a weaker fallback for fast moves (centres closer than the face size, similar
    area); unmatched detections start new tracks; tracks with fewer than 2 samples are dropped (stray detections).
  - `FaceTrack.rect(at:)`: linear interpolation between samples; held 0.3 s before the first and after the last sample;
    across a gap longer than 1 s the face is hidden only within 0.3 s of the samples around it.
  - `FaceBlurGeometry.region`: face grown by 25 % on every side, mapped to Core Image coordinates (bottom-left) and
    clipped to the picture; blur radius / pixel size proportional to the region's short side and the strength, so the
    720p preview and a 4K export look the same.
- Analysis (`Engine/VisionAnalysis.swift`): `VisionSampler.sample` at ~5 fps (≤ 600 samples) + `VisionDetectors.faces`
  (`VNDetectFaceRectanglesRequest`). Editor: `detectFaces` → `visionTask` with progress and Cancelar →
  `applyFaces` (one `edit`; keeps the chosen style and strength; "Nenhum rosto encontrado." when empty).
- Render (`Engine/FaceBlurRenderer.swift`, called from `FrameRenderer.processedPicture` right after orientation and before
  stabilisation, crop, turns and effects, at the clip's source time): for each face that is on and present, the region is
  blurred (`applyingGaussianBlur` on the clamped picture) or pixelated (`CIPixellate`), then blended in through a soft
  oval mask (`CIRadialGradient` stretched to the region, `CIBlendWithMask`). Because it runs on the source picture, crop,
  turns, flips, keyframes and stabilisation all carry the blur along.
- UI (`UI/VisionPanels.swift`): tool **Rostos** (video clips) opens "Desfocar rostos": Procurar rostos / Procurar de novo,
  Remover, segmented Desfoque / Pixels, Intensidade slider (one undo step per drag), one row per face with a switch and
  a "go to" arrow (`seekToFace`).

## Acceptance criteria

- IoU maths; two crossing-order faces → two tracks with the right samples; fast move continues a track; strays dropped;
  long gap splits. ✔ test
- Interpolation, edge hold, gap hiding, empty track. ✔ test
- Region mapping to bottom-left coordinates, padding, clipping, outside → empty; strength monotonic, scale-invariant. ✔ test
- Round trip, old clip has none, partial JSON keeps defaults; every new property decoded. ✔ test
- `applyFaces` one undo step, keeps style/strength, empty result changes nothing; face on/off. ✔ test
- On device: blur follows faces in preview and export; off faces stay sharp.

## Non-goals

- Recognising the same person across clips, naming faces, manual face boxes, tracking between detections with a tracker
  (interpolation between 5 fps detections is the stand-in), photos.

## Decisions

- Source time and source coordinates, so trimming, speed changes, crop and stabilisation keep the blur in place.
- Detection at 5 fps with interpolation instead of `VNTrackObjectRequest` per face: simpler, cheaper, no drift.
- Blur applied before stabilisation so the stabiliser moves the blurred pixels with the frame.

## Risks

- Missed detections (profile faces, small faces) leave a face visible for a moment; the 0.3 s hold and 1 s gap bridge
  short misses only.
- Fast motion between samples can leave the face partly outside the padded region.
- Face rectangles near the frame edge after stabilisation zoom.

## Device-only checks

- Detection quality on real footage (profiles, crowds, low light); analysis time per minute.
- Preview frame rate with several blurred faces; export time.

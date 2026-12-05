# 048 Auto colour (one-tap colour correction)

Cycle 2026-12-07, squad L. Builds on feature 011 (adjustments).

## Goal

One tap on **Auto** in the Ajustar panel corrects the selected clip's colour the way Photos' "magic wand" does,
using Core Image's on-device automatic enhancement, and lands on the **existing** adjustment sliders so the user
can keep tweaking. Nothing new is rendered: the result is ordinary `Adjustments` values.

## User stories

- As an editor with a dull or dark clip, I tap Auto and the clip looks balanced; I then nudge Brilho or
  Temperatura by hand.
- As an editor who does not like the result, one Desfazer brings back the previous values.
- As an editor with a vignette or fade look, Auto fixes exposure and colour but keeps my creative settings.

## Acceptance criteria

- The Ajustar panel shows an **Auto** button (id `adjust-auto`) above the sliders; it is disabled for gaps and
  groups (compound clips), enabled for video and photo clips (main track and overlays).
- Auto samples the clip (three frames at 20 %, 50 % and 80 % of its source range; a photo once), runs
  `CIImage.autoAdjustmentFilters()` on each, maps each frame's filters to slider values and averages them.
- Mapping (pure, `Model/AutoColor.swift`), the inverse of how `FilterLibrary.apply(_:to:)` renders each slider:
  - `CIExposureAdjust.inputEV` → exposure = EV / 1.5
  - `CIVibrance.inputAmount` → vibrance
  - `CIHighlightShadowAdjust.inputHighlightAmount` → highlights = amount − 1 (only ≤ 0 has a slider);
    `inputShadowAmount` → shadows
  - `CIToneCurve`: middle point lift → brightness = (y − x) / 0.25; slope through the quarter points →
    contrast = (slope − 1) / 0.5
  - `CIColorControls` (if ever returned): brightness / 0.25, (contrast − 1) / 0.5, saturation − 1
  - `CITemperatureAndTint`: warmth = (neutral.x − target.x) / 2500, tint = (neutral.y − target.y) / −60
  - `CIFaceBalance` (skin tone, YIQ): a small warmth/tint hint, at most ±0.3, from the measured skin chroma
    against a typical skin tone
  - `CIRedEyeCorrection` and unknown filters are ignored.
  - Values are clamped to the slider range; |value| < 0.02 is noise and dropped.
- Applying sets only the suggested fields; sharpen, vignette, fade and untouched sliders keep the user's values.
  Running Auto twice on the same clip gives the same values (idempotent).
- The change is **one undo step** (`EditorModel.applyAutoColor` through `edit`). When nothing needs changing, a toast
  says the picture already looks balanced and no undo step is recorded.
- The analysis shows the busy overlay with Cancel; cancelling changes nothing.

## Non-goals

- Per-frame or keyframed correction; matching colour between clips; white balance picker.
- Using the clip's own filter/look as input (Auto looks at the source pixels).

## Design decisions

- Map onto existing sliders instead of storing Core Image's filter chain: one render path (constitution II),
  editable, old app versions read it, nothing new to decode.
- Three frames averaged: one frame can be unrepresentative (a flash, a dark cut); more frames cost time for little gain.
- `autoAdjustmentFilters()` without options (no red-eye or crop keys) keeps to API names that certainly exist;
  red-eye is ignored by name.

## Risks

- Core Image may return filters or parameter ranges different from what the mapping expects on iOS 26
  (e.g. a `CILocalToneMap`-style filter): unknown filters are ignored, so the worst case is a weaker correction.
- The face-balance hint uses an assumed typical skin chroma (I ≈ 0.12, Q ≈ 0.03): heuristic.

## Device-only checks

- Auto on a dark indoor clip, a backlit clip and a well-exposed clip: plausible, never extreme.
- Time to analyse (three frame decodes) on a 4K HEVC clip.

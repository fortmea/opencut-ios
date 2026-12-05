# 042 Object cutout

Cycle 2026-12-07, squad J (Vision). Extends background removal (feature 019, `Engine/Keying.swift`).

## Goal

"Remover fundo" today keeps only people (`VNGeneratePersonSegmentationRequest`). Let it keep **any** foreground subject
(a dog, a product, a car, a person) with `VNGenerateForegroundInstanceMaskRequest`, and let the user choose which of
several subjects stay, by tapping them on the preview. Everything on the device.

## User stories

1. As an editor, I turn on background removal on a clip of my dog and choose **Objeto**: the dog stays, the rest is
   transparent (the canvas background or the clips below show through).
2. With two subjects in the frame (a person holding a cup), I tap **Escolher na imagem** and tap the cup: only the cup
   stays. Tapping next to a picked point unpicks it; **Todos** keeps every subject again.
3. My old projects with "Remover fundo" on still cut out people, exactly as before.

## Design

- Model (`Model/Cutout.swift`, `Model/Project.swift`):
  - `Clip.removeBackground` stays the on/off switch (old files unchanged).
  - `Clip.cutoutSubject: CutoutSubject?` (`.people`, `.object`); nil means people, so a missing key decodes as today.
    Choosing "Pessoas" stores nil and clears the picks.
  - `Clip.cutoutPicks: [CutoutPoint]?`: points in the clip's **upright source picture** (0...1, top-left), so they
    stay on the same spot if the crop, turns or flips change. Nil or empty = keep every subject.
  - Both decoded leniently (`LenientDecoding.swift`, `CutoutPoint.init(from:)`).
- Picking (`Editor/EditorModel+Vision.swift`): reuses the Seguir objeto flow. **Escolher na imagem** closes the panel,
  pauses, turns the object cutout on and sets `cutoutPicking`; the preview shows "Toque nos objetos que ficam" +
  **Concluir** (`UI/VisionPanels.swift`, `CutoutPickHint`). Each preview tap goes through `Tracking.subjectPoint`
  (motion, fit, crop, quarter turns, flips) to a source point, then `Cutout.toggling` adds it or removes the pick within
  6 % of it. Each tap is one undo step. Taps beside the picture show "Toque sobre a imagem do clipe.". Changing the
  selection ends picking.
- Render (one render path, `FrameRenderer.processedPicture`): where the person segmenter ran, a clip with
  `cutsOutObjects` goes to `RenderCaches.objectSegmenter` (`Engine/ObjectCutout.swift`):
  1. run `VNGenerateForegroundInstanceMaskRequest` on the processed picture (after crop, turns, flips, chroma key);
  2. with picks: read the instance label map (`instanceMask`, one byte per pixel) and keep, per pick, the instance
     under it, or, when the pick falls on the background (the subject moved), the instance whose centre is nearest
     (`Cutout.instances`, pure). Picks hidden by the crop are ignored. If nothing matches, every instance stays;
  3. `generateScaledMaskForImage(forInstances:from:)` → `CIBlendWithMask` over transparent (same as the person path).
     A frame with no subject becomes fully transparent (like the person path with nobody in the frame).
  - Masks are cached (4 entries) by clip, source time (ms), picture size, crop/turns/flips, chroma key, stabilisation
    flag and picks, so a paused frame redrawn after an unrelated edit does not run Vision again. Photos use time 0.
    (The person path has no cache; unchanged.)
- UI: tool **Isolar** (after "Remover fundo", which stays a plain toggle so existing UI tests and habits keep working)
  opens the panel "Remover fundo": toggle, segmented **Pessoas / Objeto**, pick count, **Escolher na imagem**, **Todos**.
  The panel follows main and overlay clip selections (`Panel.follows`).

## Acceptance criteria

- Old project JSON with `removeBackground: true` decodes to people cutout (`cutoutSubject == nil`). ✔ test
- New fields round-trip and are read by `init(from:)` (key log check). ✔ test
- `PictureMapping.shown(fromSource:)` is the exact inverse of the tap mapping for every turn/flip combination. ✔ test
- Label lookup (top-left rows, clamping), centroids, pick → instance (under / nearest / empty frame). ✔ test
- Tap toggling (add, remove nearby), picks outside the crop dropped. ✔ test
- Editor flow: start picking closes the panel and turns the object cutout on; taps add/remove picks; Todos clears;
  Pessoas clears picks; selection change stops picking. ✔ test
- On device: Objeto keeps a pet/product; picking one of two subjects keeps only it in preview and export.

## Non-goals

- Per-frame tracking of the picked instance (the nearest-centre rule is the cheap stand-in).
- Refining mask edges, feathering controls, a brush to add or remove areas.
- Showing pick dots on the preview (the preview itself shows what stays).

## Decisions

- A separate **Isolar** tool instead of turning "Remover fundo" into a panel: keeps the one-tap toggle (and its UI test)
  and puts the new choices one tap away.
- Picks in source space, mapped forward at render time (`PictureMapping.shown`), so editing the crop does not move them.
- No match → keep all instances rather than show nothing: a wrong pick is easier to notice and fix than an empty clip.

## Risks

- Cost: the instance mask request is heavier than person segmentation; preview frame rate on older devices.
- `instanceMask` pixel format assumed `OneComponent8`; any other format falls back to "all instances" (picks ignored).
- The foreground request may merge or split subjects differently from frame to frame (flicker at edges).

## Device-only checks

- Preview frame rate with Objeto on a 1080p clip; export time.
- Picking on rotated/cropped/flipped clips lands on the right subject.
- Behaviour when a picked subject leaves the frame (should fall back to the nearest remaining subject).

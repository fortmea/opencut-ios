# 03 Development, Squad J (Vision), cycle 2026-12-07

Specs: `specs/042-object-cutout/spec.md`, `specs/043-auto-reframe/spec.md`, `specs/044-face-blur/spec.md`.
**Not compiled** (no Mac in this cycle): written against the iOS 26 SDK from memory and the patterns already in the repo.
New tests: `app/OpenCutTests/VisionTests.swift` (5 suites, 33 tests). Nothing run.

## 042 Object cutout: done (render device-only)
- Model: `Clip.cutoutSubject: CutoutSubject?` (nil = people, so old files unchanged) and `Clip.cutoutPicks: [CutoutPoint]?`
  (upright source space). Lenient decoding for both (`LenientDecoding.swift`) and `CutoutPoint.init(from:)` (`Model/Cutout.swift`).
- Render: `FrameRenderer` sends `clip.cutsOutObjects` to `RenderCaches.objectSegmenter` (`Engine/ObjectCutout.swift`):
  `VNGenerateForegroundInstanceMaskRequest` → instance labels → `Cutout.instances` (pick under / nearest centre) →
  `generateScaledMaskForImage` → `CIBlendWithMask`. 4-entry mask cache keyed by clip, source ms, size, geometry, chroma key,
  stabilisation, picks. Person path unchanged.
- UI: tool **Isolar** opens panel "Remover fundo" (toggle, Pessoas/Objeto, Escolher na imagem, Todos). Pick flow mirrors
  Seguir objeto: hint "Toque nos objetos que ficam" + Concluir (`cutout-hint`, `cutout-done`); preview taps go through
  `Tracking.subjectPoint`; a tap within 6 % of a pick removes it. "Remover fundo" stays a toggle (UI test unchanged).

## 043 Auto reframe: done (analysis device-only)
- Pure: `Model/Reframe.swift` (targets, gap filling, moving average like `Stabilizer.corrections`, linear keyframes,
  simplification) on top of `Tracking.keyframes` (clamping, fill zoom); `Model/PictureMapping.swift` (fit with crop/turns,
  source → shown mapping, sample times ~5 fps, ≤ 600).
- Engine: `Engine/VisionAnalysis.swift` (`VisionSampler` over `AVAssetImageGenerator.images(for:)`, faces + attention
  saliency). Editor: `autoReframeSelected` (main-track video only; refuses a clip that already fits) → `visionTask` with
  progress/cancel → `applyReframe` (one `edit`).
- UI: tool **Reenquadrar** (main-track clips).

## 044 Face blur: done (render device-only)
- Model: `Clip.faceBlur: FaceBlur?` with `FaceTrack`/`FaceSample`/`FaceRect` (source time, source coordinates); lenient inits
  in `Model/FaceBlur.swift`. Pure association (IoU greedy + fast-move fallback, strays dropped), interpolation (edge hold,
  gap hiding), region mapping and strength maths.
- Render: `Engine/FaceBlurRenderer.swift` from `FrameRenderer` right after orientation (before stabilisation/crop): blur or
  `CIPixellate` inside a soft oval (`CIRadialGradient` + `CIBlendWithMask`).
- UI: tool **Rostos** (video) opens "Desfocar rostos": Procurar rostos / de novo, Remover, Desfoque/Pixels, Intensidade,
  per-face switch + go-to arrow. `detectFaces` → `applyFaces` (one `edit`, keeps style/strength).

## Shared-file edits (all small, additive)
`EditorModel.swift` (Panel cases `cutout`, `faceBlur`; `visionTask`, `cutoutPicking`; cancel in `close`/`cancelBusy`; selection
change ends picking; `setBusy`/`setBusyProgress` for extensions), `PanelTarget.swift`, `Panels.swift` (2 switch cases),
`EditorToolbar.swift` (3 tools), `PreviewArea.swift` (hint overlay + tap route), `Components.swift` (machine summary keys
`cutout`, `picks`, `faces`), `Project.swift` (3 fields), `LenientDecoding.swift` (3 fills), `Compositor.swift` (1 property),
`FrameRenderer.swift`, `HelpContent.swift` (new topic `vision`), `Localizable.xcstrings` (30 keys, en), docs `edit.md` (pt/en).

## Tests (`VisionTests.swift`)
Mapping inverse for every turn/flip, crop, fit, sample times; label map, centroids, pick → instance, toggling, shown picks,
old JSON / round trip; IoU, two-face association, fast move, strays + gap split, interpolation, region mapping, strength;
reframe targets, filling, smoothing, simplification, still/moving/flipped subject keyframes, nothing seen; key-log check of every
new stored property; editor: reframe and faces one undo step, refusal when the clip fits, pick flow, selection ends picking,
panels follow clips.

## Gaps
- No UI test (needs a seeded video and Vision on the simulator).
- Picked instances are re-found each frame by "under the point, else nearest centre", not tracked.
- Reframe and face search are video-only; photos not supported.
- Face blur covers only detected samples (5 fps) with interpolation; brief misses > 1 s show the face.

## Device-only unknowns
- Preview frame rate with Objeto cutout (instance masks are heavier than person segmentation) and with several blurred faces.
- Analysis time per minute (reframe, faces), progress smoothness, cancel latency.
- Quality: reframe pan on interviews/sports; face detection on profiles/crowds; mask stability frame to frame.

## APIs I was not 100% sure about (check these first when compiling)
- `app/OpenCut/Engine/ObjectCutout.swift:29` `VNGenerateForegroundInstanceMaskRequest()` (iOS 17+), results type.
- `app/OpenCut/Engine/ObjectCutout.swift:67-68` `VNInstanceMaskObservation.allInstances` (IndexSet), `.instanceMask` (CVPixelBuffer).
- `app/OpenCut/Engine/ObjectCutout.swift:73` `generateScaledMaskForImage(forInstances:from:)` label/signature.
- `app/OpenCut/Engine/ObjectCutout.swift:86` instance mask pixel format assumed `kCVPixelFormatType_OneComponent8` (runtime; falls back to all instances).
- `app/OpenCut/Engine/VisionAnalysis.swift:40` `case .success(let requested, let image, _)` on `AVAssetImageGenerator.images(for:)` elements (copied from `Exporter.swift:110`).
- `app/OpenCut/Engine/VisionAnalysis.swift:68` `VNSaliencyImageObservation.salientObjects` / `VNRectangleObservation.confidence`.
- `app/OpenCut/Engine/VisionAnalysis.swift` `VisionResults.of` takes `[VNObservation]?`; passing typed `results` arrays relies on implicit upcast (avoids "cast always succeeds" warnings).
- `app/OpenCut/Engine/FaceBlurRenderer.swift:20,24,45` `applyingGaussianBlur(sigma:)` with Double, `CIPixellate` keys, `CIRadialGradient` keys.
- `app/OpenCut/Editor/EditorModel+Vision.swift:97,146` `@Sendable` closure literal `analyse:`/`progress:` formed on the main actor and passed to a nonisolated async function (same pattern as `SubjectTracker.track`).
- `app/OpenCut/Model/Cutout.swift`, `Model/FaceBlur.swift`: `init(from:)` for new structs declared in an extension in the same file (synthesized `encode(to:)` kept).

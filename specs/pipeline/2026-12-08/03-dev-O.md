# 03 Development, Squad O (Smooth slow motion), cycle 2026-12-08

Spec: `specs/053-smooth-slow-motion/spec.md`. Not compiled (Linux, no Swift): leadership compiles in CI. Codes against squad
N's contract (`ModelPackStore.shared.installed(kind: .frameInterpolation)`, `InstalledModel`, `ModelPackManifest`) and squad
P's `TinyBlend.opencutmodel` fixture; neither exists on this branch, so **this branch only compiles after N (and P for the
render tests) are merged** (merge order N, P, O).

## Done

- **Design (deviation from the brief, documented in the spec):** the renderer writes a *high frame rate* file over the
  same source span (factor× frames, like camera slow-motion files), copies the original sound unchanged, and divides the
  clip's speed by the factor. The audio therefore goes through the existing speed path with pitch kept (charter), the
  speed panel shows 0.5x/0.25x/0.125x, and source-time data only needs a shift. The end-to-end test checks
  duration ≈ source span and frame count `(n − 1) × f + 1`; the timeline duration ×factor is checked on the model edit.
- `Model/InterpolationPlan.swift` (pure): `InterpolationPlan` (between/schedule/counts/speed rules/labels),
  `SlowMotionProblem.check`, `Project.applySlowMotion` (media swap, `sourceStart = 0`, speed ÷ factor via `setSpeed`,
  stabilisation and face sample times shifted), `InterpolationSizing.layout` (range/enumerated sizes, multiples of 64,
  scale-down with aspect, padding), `TensorPacking` (BGRA ↔ planar RGB with strides, edge padding, Float16 via
  `HalfFloat`).
- `Engine/FrameInterpolator.swift`: loads the compiled model (`computeUnits = .all`), validates I/O names, reads the
  `img0` shape constraint, packs into Float32 `MLMultiArray`, predicts each timestep, unpacks Float32/Float16 outputs
  into pool buffers, Core Image scaling when the model cannot take the frame size.
- `Engine/SlowMotionRenderer.swift`: one `AVAssetReader` stream over the source range (BGRA, ≤1920 px), originals +
  interpolated frames appended at 240 000-timescale times, HEVC if `canApply` else H.264, source transform kept; with
  sound a passthrough mux (`AVMutableComposition` + `AVAssetExportPresetPassthrough`); progress; cancellation
  (`CancellationError`, reader/writer cancelled, temp and final files deleted); refuses outputs above 1000 fps.
- `Editor/EditorModel+SlowMotion.swift`: `smoothSlowMotion(factor:)` (checks, `slowMotionTask`, busy overlay with
  progress + Cancelar), `applySlowMotion(_:factor:to:)` one undo step + toast. `EditorModel.swift`: `slowMotionTask`
  property, cancelled in `cancelBusy` and `close` (4 lines).
- `UI/SlowMotionSection.swift` + 3 lines in `SpeedPanel` (`UI/Panels.swift`): "Câmera lenta suave" with 0.5x/0.25x/0.125x
  (ids `slowmo-2/4/8`), disabled without the pack or below 0.1x, text "Instale o pacote RIFE em Modelos, na tela de
  projetos." (id `slowmo-no-pack`). Shown only for non-compound video clips (main or overlay).
- Strings: 9 new keys with English; the "edit" help body extended (key renamed in the catalog, English updated).
  Docs: `docs/guide/edit.md`, `docs/en/guide/edit.md` (table row + "Câmera lenta suave" section). No media/versions.

## Tests (`app/OpenCutTests/SlowMotionTests.swift`)

Plan (spacing, schedule for 2/4/8, counts, speeds, exact time scale), checks and edit (refusals, apply on main and
overlay, short file, one undo step in `EditorModel`, photo refused), sizing (flexible, scale-down, min/invalid/unbounded,
enumerated), tensors (planes + padding, round trip, strides, Float16, clamping), and with TinyBlend: interpolator blend
values, render at 2× and 4× (frame count, duration, in-between greys, times, no stray files), sound kept, cancellation.
The fixture is looked up in the test bundle (`ModelPacks/…`, `Fixtures/ModelPacks/…`) and then next to the test file
(`#filePath`, works in the simulator); a missing fixture fails with "TinyBlend.opencutmodel fixture not found".

## Gaps

- Speed curves are not baked; they apply on top of the slower speed. Trimming outward past the rendered range is
  limited to it (as for Reverse).
- No `Panel`/toolbar changes (lives in the existing speed panel), no UI test.
- "Modelos" is already the name of project templates in the library; once N's screen lands the message may need
  rewording (single string in `SlowMotionProblem.noModel` + `SlowMotionSection`).

## Device-only unknowns

- RIFE time per frame on the Neural Engine at 1080p, heat, memory for long clips at 8×.
- `AVAssetWriter` accepting 240–1000 fps HEVC/H.264 at 1080p; `AVPlayer`/export smoothness of such a file at 0.125x.
- Passthrough mux with unusual source audio codecs.
- Visual quality of the edge-replicated padding with real RIFE.

## APIs I was not 100% sure about (check these first)

- `app/OpenCut/Engine/FrameInterpolator.swift:31` `MLModel(contentsOf:configuration:)` sync init, `computeUnits = .all`.
- `FrameInterpolator.swift:42-58` `MLMultiArrayShapeConstraint.type` cases `.range/.enumerated/.unspecified` + `@unknown default`,
  `sizeRangeForDimension` (`[NSValue]`, `.rangeValue`; upper bound taken as `location + length`), `enumeratedShapes`.
- `FrameInterpolator.swift:85-92` `MLMultiArray(shape:dataType:)`, `subscript(Int) = NSNumber`,
  `MLDictionaryFeatureProvider(dictionary:)`, `model.prediction(from:)` sync.
- `FrameInterpolator.swift:113` `MLMultiArray.withUnsafeMutableBytes { bytes, strides in }` and `:135` `withUnsafeBytes { bytes in }`
  (iOS 15.4+); `MLMultiArrayDataType.float16` (`:144`).
- Whether Core ML converts Float32 inputs for a pack with Float16 inputs (contract allows Float16).
- `app/OpenCut/Engine/SlowMotionRenderer.swift:79` `AVAssetWriter.canApply(outputSettings:forMediaType:)`.
- `SlowMotionRenderer.swift` `addSound`: `AVAssetExportSession(asset:presetName: AVAssetExportPresetPassthrough)` with a
  composition and `export(to:as: .mov)`; `videoTrack.preferredTransform` set on the composition track.
- `app/OpenCutTests/SlowMotionTests.swift` `MLModel.compileModel(at:) async`, memberwise
  `InstalledModel(manifest:compiledURL:licenceText:)` (from N), `JSONDecoder` on `ModelPackManifest` (from N).

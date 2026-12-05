# 053 Smooth slow motion (RIFE frame interpolation)

Cycle 2026-12-08, squad O. Consumes the model pack API of `052-model-packs` (squad N) and the `frameInterpolation`
I/O contract and `TinyBlend` fixture of `054-model-pack-builds` (squad P); see `specs/pipeline/2026-12-08/00-charter.md`.

## Goal

Slowing a clip down today repeats frames, so motion stutters. With the optional RIFE model pack installed, the user
can slow a video clip 2×, 4× or 8× with **made in-between frames**, entirely on the device.

## User stories

1. As an editor, I select a video clip, open **Velocidade** and tap **0.5x / 0.25x / 0.125x** under
   **Câmera lenta suave**; after a progress bar the clip is slower and its motion is fluid.
2. I can cancel while it renders; nothing changes and no file is left behind.
3. If I do not like it, one **Desfazer** brings the clip back as it was.
4. Without the pack, the buttons are off and the panel says
   "Instale o pacote RIFE em Modelos, na tela de projetos." (the charter's "Ajustes → Modelos" reworded: the screen
   lives in the projects library, not in iOS Settings).

## Behaviour

- Available for main-track and overlay **video** clips (not photos, gaps or compound clips); the section shows only
  for those, in the speed panel.
- Factors 2, 4, 8 → buttons labelled with the resulting speed of a 1x clip: 0.5x, 0.25x, 0.125x.
- The result file covers the clip's **source range** (`sourceStart … sourceStart + sourceDuration`) and is written
  in the project's media folder (`MediaImporter.probe`, display name "Câmera lenta N×"), at most 1920 px long side.
- One `edit` (one undo step) replaces the clip's media (`Project.applySlowMotion`): `media = new`, `sourceStart = 0`,
  `sourceDuration` kept (clamped to the file), speed divided by the factor through `setSpeed` (keyframes keep their
  pictures), stabilisation `start` and face-blur sample times shifted by the old `sourceStart` (they are stored in
  source seconds).
- Busy overlay "Criando câmera lenta suave…" with progress (by source time) and **Cancelar**
  (`slowMotionTask`, cancelled by `cancelBusy` and `close`).
- Refusals (toast): not a video clip; no pack; resulting speed below 0.1x (the speed panel's minimum: a 0.5x clip
  can go 4× but not 8×; the button is disabled); a source above 125 fps at 8× (output above 1000 fps, e.g. a clip
  that was already slowed).

## Design decisions

### High frame rate file + the existing speed path (audio)

The charter says audio follows the existing speed path (pitch kept) and the speeds are 0.5x/0.25x/0.125x. The
simplest design that honours both:

- The renderer writes a file **as long as the source range** but with `factor` times more frames
  (originals at their times, `factor − 1` made frames evenly spaced between each pair), i.e. a *high frame rate*
  file like the camera's own slow-motion videos (30 fps × 8 = 240 fps).
- The original **sound is copied unchanged** into the new file (passthrough mux), and the clip's **speed is divided
  by the factor**. The composition then slows picture and sound together, and the preview/export already set
  `audioTimePitchAlgorithm = .spectral` on slowed clips, so the pitch is kept, exactly as for any slowed clip.

Why not the "factor× longer file at the original frame rate" alternative: the sound would then have to be
time-stretched into the file by our own code (a second, different audio path), the speed panel would show 1x for a
slowed clip, and source-time data (stabilisation, faces) would need rescaling instead of a shift. With the chosen
design, setting the speed back to 1x simply shows the clip at normal speed (with the made frames skipped), split/trim
work unchanged, and the speed panel tells the truth.

Consequence for the end-to-end test: the rendered file's duration ≈ the source range (not factor ×), its frame count
is `(n − 1) × factor + 1`, and the clip's timeline duration is factor × the old one (tested on the model side).

### Interpolation

- `FrameInterpolator` loads `InstalledModel.compiledURL` with `computeUnits = .all`, checks the inputs `img0`,
  `img1`, `timestep` and output `output`, and reads the `img0` shape constraint (range, enumerated or fixed shape).
- Size choice (pure, `InterpolationSizing.layout`): the frame is kept whole when the model accepts it, padded right
  and bottom to multiples of 64 (edge pixels repeated, so the model sees no black border); above the model's limit it is
  scaled down with its aspect kept (Core Image), and the made frame is scaled back up. Enumerated sizes: the least
  scaled-down picture, then the least padding.
- Packing (pure, `TensorPacking`): BGRA8 → Float32 RGB planes 0…1 honouring the array's strides; outputs Float32 or
  Float16 (decoded by `HalfFloat`, no `Float16` type needed), cropped back, clamped.
- Each pair is packed once and predicted for every timestep `k / factor`.

### Writing

- `AVAssetReader` (BGRA, scaled to ≤1920 px by the reader as in Reverse) streams the source range once; for each new
  frame the previous original and its in-between frames are appended (`AVAssetWriterInputPixelBufferAdaptor`, pool
  buffers), timestamps on a 240 000 time scale (exact for 1/24, 1/25, 1/30, 1001/30000, 1/60 s divided by 2, 4, 8).
- HEVC when the writer accepts it (better at high frame rates), otherwise H.264; the source's preferred transform is kept.
- With sound: video-only temp file, then `AVMutableComposition` (pictures + source audio range) exported with
  `AVAssetExportPresetPassthrough` to the final `.mov`; without sound the temp file is moved.
- Cancellation: `Task.checkCancellation` per frame and per prediction; reader and writer cancelled; temp and final
  files deleted; a cancelled task always surfaces as `CancellationError`.

## Acceptance criteria (host tests, `app/OpenCutTests/SlowMotionTests.swift`)

- Plan: in-between times and timesteps, schedule count `(n − 1) × f + 1`, originals kept, strictly even spacing,
  counts, speed labels, minimum speed rule, exact output time scale.
- Checks and edit: refusals; apply replaces media, slows, moves keyframes, stabilisation and faces; overlay clips;
  file shorter than the range; the editor applies it as one undo step and refuses a photo with the message.
- Size: flexible (HD, small, portrait), above the limit, minimum and invalid ranges, unbounded ranges, enumerated sizes.
- Tensors: planes and edge padding, round trip, strided tensors, Float16 decoding, clamping.
- With the TinyBlend fixture: the interpolator returns the blend at t = 0.25 / 0.5; the renderer produces a file with
  the expected frame count, the source duration and in-between greys halfway between originals (2× and 4×), no stray
  files; a source with sound keeps sound; a cancelled render throws `CancellationError` and leaves no file.

## Non-goals

- Speed curves are not baked in: the curve still applies on top of the slower speed.
- No preview of the effect before rendering; no "smooth" option for normal speed changes.
- No automatic factor choice from the project frame rate (always the chosen factor).
- No re-render when the clip is trimmed later beyond the rendered range (the file only holds the old range; trimming
  outward is limited to it, like Reverse).

## Risks and device-only checks

- RIFE speed on device: a 1080p frame pair per prediction on the Neural Engine; long clips at 8× may take minutes and
  heat the phone (progress + cancel mitigate). Memory: one reader stream, two packed tensors, pool buffers.
- Encoder acceptance of very high frame rates (e.g. 60 fps × 8 = 480 fps HEVC at 1080p) through `AVAssetWriter`.
- Playback of a high frame rate file at 0.125x in `AVPlayer` and export (should behave like camera slow-motion files).
- Passthrough mux of the source's audio codec into `.mov` (AAC and LPCM are fine; unusual codecs may fail with an
  error toast).
- Whether Core ML converts our Float32 inputs when a pack declares Float16 inputs (the contract allows it).
- The "Modelos" name is also used for project templates in the library; the wording may need a tweak once squad N's
  screen is merged.

# 03 Development, Squad R (Separar voz), cycle 2026-12-09

Spec: `specs/056-voice-separation/spec.md`. Not compiled (Linux session, no Swift): leadership compiles in CI. The code uses
squad Q's `ModelKind.sourceSeparation`, `ModelPackManifest.separation`, `SeparationParameters` (`bins`, `frames`,
`vocalsIndex`, `segment`, `overlap`, `sampleRate`, `nfft`, `hop`, `stems`), `DemucsSpectrogram(nfft:hop:)` /
`forward` / `inverse(re:im:length:)` and `SeparationMath.meanStd` / `chunkStarts` / `weights` exactly as in the charter's
Contract; none of those are defined here. The end-to-end tests need squad S's `TinySeparator.opencutmodel` fixture.

## Done

- **Engine** `Engine/SourceSeparator.swift`: `SourceSeparator` (`@unchecked Sendable`, `.cpuAndGPU`), `vocals(left:right:)` for
  one chunk (spectrogram + both normalisations in fp32, `spec`/`wave` arrays written through their strides, `spec_out` /
  `wave_out` read as Float32 or Float16 through their strides, shapes checked), and `separate(_:start:duration:mode:model:into:progress:)`:
  two-pass streaming (pass 1 = track mean/std + exact length, pass 2 = chunks), weighted overlap-add of the vocals only,
  music = mix − voice, AAC `.m4a` writers (192 kbit/s, manifest sample rate, stereo), progress 0…1, cooperative cancellation,
  files removed on error/cancel. Memory is constant (one chunk of mix + one chunk of sums + one decoder block); a 20 min
  per-job limit is kept for time only. Mono sources are decoded as one channel and duplicated; others as 2 channels.
- **Pure model** `Model/VoiceSeparationPlan.swift`: `VoiceSeparationMode`, `VoiceSeparationProblem`, `SeparationSource` +
  `Project.separationSource(for:)`, `Project.addSeparatedAudio(from:voice:music:)`, `RunningStats`, `SeparationWindow`,
  `SeparationAccumulator`, `SeparationMixing`, `SeparationTensors.gather`. No new `Codable` fields (LenientDecoding untouched).
- **Editor** `Editor/EditorModel+VoiceSeparation.swift`: `separationModel`, `separationSource`, `separateVoice(mode:)`,
  `applySeparation(_:from:)` (one `edit`, selects the voice item). `EditorModel.swift`: `Panel.voiceSeparation`,
  `separationTask` (cancelled in `close()` and `cancelBusy()`).
- **UI**: tool "Separar voz" (`person.wave.2`) in the clip tool bar (video with sound, not a group; reason toast otherwise)
  and the audio tool bar → `UI/VoiceSeparationPanel.swift` (segmented choice, Separar, on-device note, no-pack text; ids
  `separation-mode`, `separation-run`, `separation-no-pack`). `Panel.follows` (main clip, overlay clip, audio), `PanelView`.
- **Result edit**: items "Voz" (`.voiceover`) and "Música" (`.music`, keeps the original's ducking if it was music) at the
  item's start with its speed, volume (1 if it was muted) and fades, `sourceStart` 0, `sourceDuration` = used range capped to
  the file; lanes from `Timeline.audioLanes`. Original: clip `muted = true`, audio item volume 0 (no mute flag on audio items).
- **Strings** (pt-BR keys + English) in `Localizable.xcstrings`; help bodies "audio" and "models" renamed with their new text
  (old keys replaced in place). **Docs**: `docs/guide/audio.md`, `docs/en/guide/audio.md` (new "Separar voz" / "Split voice"
  section), `docs/guide/start.md`, `docs/en/guide/start.md` (model packs section lists RIFE and Demucs).

## Tests (`app/OpenCutTests/VoiceSeparationTests.swift`)

- Source and edit (8): modes, main clip source, refused selections, problems, main clip → two items on separate lanes and
  muted, one output only / nothing, overlay clip, music item keeps ducking and is silenced (three lanes), re-separating a
  silenced item gives volume 1.
- Streaming (6, one parameterised ×4): running stats = `SeparationMath.meanStd`, normalise round trip, window chunk/pad/drop,
  **identity-model overlap-add returns the signal** for (length, segment, block) = (1000,256,100), (4096,256,4096),
  (300,256,7), (5000,1024,333) with bounded held samples, finished frames, strided Float32/Float16 gather.
- Editor (`@MainActor`, serialized): apply = one undo step; photo → "Selecione um clipe com som ou um áudio.", no task;
  panel follows.
- Tiny model (serialized, compiles the fixture directly like `SlowMotionTests` does TinyBlend; manifest read with
  `ModelPackManifest.decode`): one chunk through `vocals` ≈ input (max error < 0.01, error RMS < 3 %); a 0.5 s range of a
  1 s stereo `.caf` written in the test → voice ≈ mix (RMS within 10 %, best correlation over ±2200 samples > 0.98),
  music RMS < 5 % of the mix, durations ≈ 0.5 s; voice only writes one file; a `frameInterpolation` manifest is refused.
  Note: the fixture's zero `wave_out` denormalises to the chunk's wave mean (a small constant), hence 0.01 not 1e-4.
  Per squad Q's finding, demucs `_spec`/`_ispec` does not round-trip in the first/last 1.5 hops of a chunk (the real model
  compensates), so the chunk test compares only the middle and the file test compares frames 2400..<19000 (also clear of the
  AAC delay); interior chunk edges are covered by the overlap weights.

## Gaps

- Clips with a speed curve: the parts get the constant base speed (same as `extractAudio`).
- No UI test (no seeded pack in UI tests). No 4-stem output, no strength slider.
- demucs `shifts` not reproduced.
- Progress callback fires per decoded block in pass 1 (one main-actor hop each), as `SlowMotionRenderer` does per frame.

## Device-only unknowns

- Real Demucs pack: quality, time per minute of sound, memory peak, heat; whether `.cpuAndGPU` is right on older devices.
- `AVAssetReaderTrackOutput` resampling 48 kHz → 44.1 kHz and 5.1 → stereo downmix in this configuration.
- AAC priming: separated items should line up with the picture (the reader of the composition honours the m4a's priming info).

## APIs I was not 100% sure about (check first when compiling)

- `app/OpenCut/Engine/SourceSeparator.swift:168-170`: `track.load(.formatDescriptions)` and
  `CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee.mChannelsPerFrame` inside `flatMap` (type `UInt32?`).
- `SourceSeparator.swift:101-105`: feeding Float32 `MLMultiArray`s when the pack declares Float16 inputs (relies on Core ML's
  automatic conversion; the fixture is Float32).
- `SourceSeparator.swift:136`: `MLMultiArray.withUnsafeBytes` closure mutating a captured `var values` (same pattern as
  `FrameInterpolator.picture`, which mutates `written`).
- `SourceSeparator.swift` `StereoReader`/`StemWriter`: non-Sendable `final class`es held across `await` inside the
  nonisolated `separate` (no isolation crossing; should be fine in Swift 6 region checking).
- `SourceSeparator.swift` `StemWriter.init`: `AVAudioFile(forWriting:settings:commonFormat:interleaved:)` with AAC settings and
  a `.m4a` URL (file type inferred from the extension); the file is finished by releasing it (`voiceWriter = nil`), no `close()`.
- `SourceSeparator.swift` `StereoReader.next`: `CMBlockBufferCopyDataBytes` result ignored (imported C function, as in
  `MediaTools.waveform`).
- `app/OpenCutTests/VoiceSeparationTests.swift`: `@Test(arguments: [(Int, Int, Int)])` destructured into three parameters
  (`identityModelGivesTheSignalBack(length:segment:block:)`); `#expect(throws: SourceSeparationError.unsupportedModel) { _ = try … }`.
- `VoiceSeparationTests.swift`: `ModelPackManifest.decode` of the TinySeparator manifest (depends on Q's `separation` parsing).
- `UI/VoiceSeparationPanel.swift`: SF Symbol `person.wave.2` (also used in the tool bar).

## Follow-up (after the merge on `claude/quirky-cerf-h56luv`): demucs short-chunk padding

Squad S measured that the charter's right zero-padding of a short last chunk gives 10.9 dB against demucs (135 dB with
demucs' rule). Now `SeparationChunk(start:segment:trackLength:)` (Model) places each window as `TensorChunk.padded`:
`windowStart = s − (segment − chunkLength) / 2`, track samples inside `[0, length)`, zeros outside, output
`[s − windowStart, +chunkLength)` overlap-added with `weights[0..<chunkLength]`. `SeparationMixing.keepFrom` tells the
streaming window how much history to keep (up to half a segment), so memory stays bounded (≤ 1.5 segments + one decoder
block of mix). `SourceSeparator.separate` uses both; `normalisedChunk` now normalises only the window frames inside the
track. Tests: the identity-model streaming test uses the demucs windows (and checks no history is missing, one more case
with 1-frame decoder blocks); new `shortFinalChunkTakesNeighbouringSamples`; the one-chunk TinySeparator test skips 2 hops at
each end. Charter "Chunks:" line and the spec updated.

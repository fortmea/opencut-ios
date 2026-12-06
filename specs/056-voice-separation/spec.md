# 056 Separar voz (voice / music separation with the Demucs pack)

Cycle 2026-12-09, squad R. Charter: `specs/pipeline/2026-12-09/00-charter.md` (Contract section is authoritative).
Depends on 055 (squad Q: `ModelKind.sourceSeparation`, `SeparationParameters`, `DemucsSpectrogram`, `SeparationMath`) and
057 (squad S: the `Demucs.opencutmodel` pack and the `TinySeparator` test fixture).

## Goal

Separate the voice of a clip or audio item from its music (or from the rest of its sound) on the device, with the optional
Demucs model pack (HTDemucs `htdemucs_ft` vocals specialist, MIT). The parts become new audio items the user can mix, mute or
delete like any other.

## User stories

- As a vlogger, I select a clip with talking over loud music and keep only the voice.
- As a karaoke maker, I select a song and keep only the music.
- As an editor, I split a clip into "Voz" and "Música" and lower the music under the voice.
- Without the pack, I see where to install it instead of a broken button.

## Behaviour

- Tool **Separar voz** (short title, English "Split voice") in the tool bar of a selected main or overlay **video clip with
  sound** (off with a reason for photos, silent clips and groups) and of a selected **audio item**. It opens the panel
  `.voiceSeparation` (listed in `Panel.follows` for main clips, overlay clips and audio, so it follows the selection).
- Panel: an on-device note, a segmented choice **Voz e música** (default) / **Só a voz** / **Só a música**, the button
  **Separar**. Without the pack the choice and the button are off and the text reads "Instale o pacote Demucs em Ajustes →
  Modelos de IA, na tela de projetos." (id `separation-no-pack`). Ids: `separation-mode`, `separation-run`.
- Separar: busy overlay "Separando a voz…" with progress and **Cancelar** (`setBusy`, `separationTask`, cancelled by
  `cancelBusy()` and `close()`). Cancelling leaves no file and no edit; errors show as a toast.
- Result, in **one undo step** (`EditorModel.edit`): new AAC `.m4a` files (manifest sample rate, 44.1 kHz, stereo) in the
  project's media folder holding the item's **used source range** at speed 1; audio items named by their media
  (`displayName` "Voz" / "Música", localised) at the item's timeline start, with its speed, volume (1 when the original was
  muted) and fades; lanes come from the timeline layout, so they never overlap another item. Roles: voice `.voiceover`
  (mic icon; counts as voice for ducking), music `.music` (keeps the original's ducking when the original was music).
  The original is silenced like `extractAudio`: a clip gets `muted = true`, an audio item volume 0 (audio items have no
  mute flag). The voice part becomes the selection.

## Design

- Pure parts (`Model/VoiceSeparationPlan.swift`): `VoiceSeparationMode`, `VoiceSeparationProblem`, `SeparationSource`
  (`Project.separationSource(for:)`), `Project.addSeparatedAudio(from:voice:music:)`, streaming helpers `RunningStats`,
  `SeparationWindow`, `SeparationAccumulator`, `SeparationMixing` (normalise / denormalise / music = mix − voice / finished
  frame), `SeparationTensors.gather` (strided Float32/Float16 outputs).
- Engine (`Engine/SourceSeparator.swift`, `@unchecked Sendable` class, one job at a time): loads the pack's compiled model
  with `.cpuAndGPU` (the transformer and fp16 normalisation do badly on the Neural Engine), checks the four feature names.
  - Decoding: `AVAssetReader` on the first audio track, `timeRange` = source range, LPCM Float32 interleaved at the
    manifest's sample rate (the reader resamples), 1 channel for mono sources (duplicated), else 2 (the reader downmixes).
  - Pass 1 decodes only to measure the track normalisation (demucs `separate`: mean and unbiased std of the mid signal
    `(L + R) / 2`) and the exact length. Pass 2 decodes again and keeps only the samples the next chunk needs.
  - Chunks: `SeparationMath.chunkStarts` / `weights`, windows placed as demucs `TensorChunk.padded` does
    (`SeparationChunk`): a chunk shorter than `segment` (the last one or two) gets a window centred on it, starting
    `(segment − chunkLength) / 2` frames before it, filled with the neighbouring track samples (zeros only outside the
    track); its output is centre-trimmed back to the chunk and overlap-added with `weights[0..<chunkLength]`. The
    streaming window therefore keeps up to half a segment of history (`SeparationMixing.keepFrom`).
    Per chunk: track-normalise the real samples, zero padding outside the
    track end, `DemucsSpectrogram.forward` per channel, `spec` `[1,4,bins,frames]` normalised `(z − mean)/(1e-5 + std)`,
    `wave` `[1,2,segment]` normalised the same way over all its values, predict, read the vocals stem's 4 spectral and 2
    wave channels of `spec_out` / `wave_out` (shape checked: bins, frames, segment; channel count ≥ needed), denormalise
    (`× std + mean`), `inverse(length: segment)`, add the wave part.
  - Weighted overlap-add of the **vocals only**; after each chunk the frames before the next chunk start are final: they
    are divided by the summed weights, track-denormalised, and written (voice), and music = mix − voice is written from the
    held mix samples. Memory: one and a half chunks of mix + one chunk of sums + one decoder block, whatever the length.
  - Files: `AVAudioFile` with AAC settings (192 kbit/s), Float32 non-interleaved processing format; releasing the file
    finishes it. Then `MediaImporter.probe(kind: .audio)`.
  - Cooperative cancellation (`Task.checkCancellation` per block and chunk); on any error both files are removed.
- Limit: 20 minutes of source per job (`SeparationSource.maximumDuration`), for time, not memory (memory is constant).

## Acceptance criteria

- Pure tests: short final chunk window (centred, neighbouring samples, centre-trimmed output); source for main clip, overlay clip and audio item; refused selections (nil, silent clip, photo, gap,
  transition, missing id); problems; the edit (two items, start, speed, length capped to the file, roles, lanes apart,
  original muted / volume 0, ducking kept on music only, one output only, nothing when no file); running stats equal
  `SeparationMath.meanStd`; streaming overlap-add with an identity model returns the signal for several lengths, segment
  sizes and decoder block sizes, with bounded memory; strided Float32 / Float16 gather.
- Editor: applying is one undo step (undo restores the clip, no audio left); nothing selectable shows "Selecione um clipe
  com som ou um áudio." and starts no task; the panel follows clips and audio.
- End to end with `TinySeparator` (vocals = input spectrogram): one chunk through `vocals` gives the chunk back (max error
  < 0.01, error RMS < 3 % — the fixture's zero `wave_out` adds the wave mean, a tiny constant); a 0.5 s range of a stereo
  test file separated into AAC files gives voice ≈ mix (same level within 10 %, correlation > 0.98 allowing the AAC delay)
  and music ≈ silence (RMS < 5 % of the mix); "Só a voz" writes one file; a pack of another kind is refused.
  Comparisons skip 2 hops at each chunk / track end (tolerance ~0.01): a faithful demucs `_spec`/`_ispec` does not
  round-trip there (the real model compensates; interior chunk edges get almost no overlap weight).

## Non-goals

- Four stems (drums, bass, other) or other separators; a strength / mix slider; separating the main track as a whole.
- Speed curves: the new items get the clip's constant speed, like `extractAudio` (a clip with a speed curve plays its
  separated parts at the base speed).
- demucs `shifts` (random time shifts averaging). (The neighbour-sample padding of short chunks is implemented.)

## Risks

- Time and heat on long sources (estimate 0.5–1 min per 3 min of music on A17/A18 GPU, unverified).
- Feeding Float32 arrays to a pack whose inputs are declared Float16 relies on Core ML converting them.
- AAC encoder delay: the m4a files carry the priming info; players and `AVComposition` honour it (checked loosely in
  the end-to-end test).

## Device-only checks

- Real Demucs pack: audible quality on speech over music and on songs; time per minute of sound; memory peak; heat.
- 48 kHz and mono video sound (resampling and duplication by the reader); 5.1 sources (downmix).
- Progress smoothness and Cancel during a long job; the busy overlay over the panel sheet.
- The separated items line up with the picture at speeds other than 1x.

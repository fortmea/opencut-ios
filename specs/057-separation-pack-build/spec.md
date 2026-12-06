# 057 Separation pack build (Demucs conversion, TinySeparator fixture, STFT golden)

Cycle 2026-12-09, squad S. Constitution 1.1.0 (model packs). Consumers: 055-separation-packs (kind, manifest block,
I/O validation, Swift STFT), 056-voice-separation (engine and feature). Charter: `specs/pipeline/2026-12-09/00-charter.md`
(its Contract section is authoritative).

## Goal

Produce, reproducibly and outside the app, the second model pack: **Demucs (voz)**, the `htdemucs_ft` vocals specialist
converted to a Core ML ML Program that takes and returns normalised spectrogram + waveform chunks (STFT, iSTFT and
normalisation stay on the host), published as `Demucs.opencutmodel.zip`; plus the fixtures that let 055 and 056 test the
whole host pipeline without the real model.

## User stories

1. As a maintainer, I run the Model packs workflow with `packs = demucs` (or `all`) and get `Demucs.opencutmodel.zip`
   and its `.sha256`, optionally attached to a release.
2. As a user, I download that zip and import it in Ajustes → Modelos de IA; its MIT licence and the training-data
   provenance are shown.
3. As squad Q, I test the Swift `DemucsSpectrogram` against the real demucs `_spec` (golden JSON) and the manifest
   validation against a real `sourceSeparation` pack.
4. As squad R, I run the full separation pipeline in host tests with a real tiny ML Program whose answer is known
   (voice = mix, music = 0).

## Deliverables

| Path | Purpose |
|---|---|
| `scripts/model-packs/convert_demucs.py` | Pick the vocals specialist from the `htdemucs_ft` bag, download + check, wrap, PyTorch reference check, trace, convert (fp16 with Float32 norms/attention, fp32 fallback), Core ML check (macOS), write `Demucs.opencutmodel` |
| `scripts/model-packs/separation/hostdsp.py` | NumPy reference of the host side (Demucs `_spec`/`_ispec`, meanStd, chunk starts, weights, whole-track pipeline, SNR) |
| `scripts/model-packs/separation/LICENSE-demucs.txt` | Demucs MIT licence text (from the demucs 4.0.1 wheel) |
| `scripts/model-packs/make_separation_fixtures.py` | Builds `TinySeparator.opencutmodel` (MIL builder) and `demucs-spec-golden.json` (real demucs code); `--compare-golden` for CI |
| `app/OpenCutTests/Fixtures/ModelPacks/TinySeparator.opencutmodel/` | Committed fixture (2.5 KB model, no weights item) |
| `app/OpenCutTests/Fixtures/ModelPacks/demucs-spec-golden.json` | Committed golden (74 KB) |
| `scripts/model-packs/packlib.py` | `write_pack(extra=…)` for kind-specific manifest blocks; `check_separation` (charter rules) |
| `scripts/model-packs/requirements.txt`, `requirements-demucs.txt` | demucs dependencies pinned; demucs 4.0.1 installed with `--no-deps` |
| `.github/workflows/model-packs.yml` | Input `packs` (all/rife/demucs); jobs `fixtures`, `rife`, `demucs` (weights cache, zip, sha256, artifact, release upload) |
| `scripts/model-packs/README.md` | Maintainer notes (contract, precision, updating, licences) |

## Contract honoured

- Manifest: `format` 1, `id` `htdemucs-ft-vocals`, `kind` `sourceSeparation`, `name` "Demucs (voz)", `version` "4.0.1",
  `licence` "MIT", `licenceFile`, `source` `https://github.com/facebookresearch/demucs`, `model`, `sizeBytes`, and
  `separation` `{sampleRate 44100, nfft 4096, hop 1024, segment 343980, overlap 0.25, stems [drums, bass, other, vocals],
  spectral "cac"}` (checked by `packlib.check_separation` with the charter's rules).
- Model I/O: inputs `spec` Float32 `[1, 4, 2048, 336]`, `wave` Float32 `[1, 2, 343980]`; outputs `spec_out` Float32
  `[1, 16, 2048, 336]`, `wave_out` Float32 `[1, 8, 343980]` (output shapes declared). Channel order: per stem in `stems`
  order, L.re, L.im, R.re, R.im / L, R (= demucs `_magnitude` / `_mask` CaC layout). iOS 18 target, spec version 9.
- TinySeparator: id `tiny-separator`, name "Tiny Separator (test)", `separation` `{44100, 256, 64, 4096, 0.25, [drums,
  bass, other, vocals], cac}`; `spec` `[1, 4, 128, 64]`, `wave` `[1, 2, 4096]`; `spec_out` = `concat(0·spec ×3, spec)`,
  `wave_out` = `concat(0·wave ×4)`; Float32, no weights (empty `weights` item dropped by `packlib`).
- Golden: `{nfft 256, hop 64, length 1000, bins 128, frames 16, samples[1000], re[2048], im[2048], inverse[1000]}`,
  bins × frames row-major, 7 significant digits. `samples` = 0.5·sin of a linear 200 Hz → 8 kHz chirp at 44.1 kHz.
  `re`/`im` come from calling demucs' own `HTDemucs._spec` (float64); `inverse` from `HTDemucs._ispec(z, 1000)`
  (additional key, see Design decisions).

## Design decisions

- **Vocals specialist, not the bag.** `htdemucs_ft.yaml` lists four models with an identity weight matrix; the script
  selects the one whose row is one-hot on `vocals` (`04573f0d`, file `04573f0d-f3cf25b2.th`). With identity weights the
  bag's vocals output is exactly this model's vocals output, at ¼ of the cost.
- **Wrapper = HTDemucs.forward between normalisation and `_mask`.** `SeparationCore.forward(spec, wave)` copies the
  encoder/decoder loops, the frequency embedding, the cross-transformer with channel up/down-samplers. Two changes, both
  numerically identical: einops `rearrange` → `reshape`, and the frequency embedding is broadcast instead of
  `expand_as` (otherwise the folded constant is C×F×T and adds 16 MB). The segment equals the training length
  (`int(39/5 · 44100) = 343980`, checked from the loaded model), so HTDemucs pads nothing.
- **Weights check.** demucs names files `<sig>-<first 8 hex of SHA-256>.th` and checks that prefix; the script does the
  same and prints the full digest (no full digest could be pinned: dl.fbaipublicfiles.com is unreachable from the build
  session). Loading uses `torch.load(weights_only=False)` (the package pickles the model class and a Fraction; torch ≥
  2.6 defaults to weights_only) after the checksum check.
- **Conversion workarounds.** `torch.backends.mha.set_fastpath_enabled(False)` before tracing (the inference fast path
  traces to `_native_multi_head_attention`, which coremltools cannot convert); a small patch of coremltools' `aten::Int`
  constant folding (`int(array)` of a 1-element 1-D array is an error in NumPy 2.5). `torch.export` is not used: einops
  0.8.2 breaks dynamo.
- **Precision.** `auto` (default): fp16 compute with Float32 for LayerNorm, GroupNorm's decomposition (reduce_mean,
  x − mean, square, var + eps, sqrt, real_div) and `scaled_dot_product_attention` (holds the softmax); on macOS, if the
  rebuilt vocals stem differs from PyTorch by less than 30 dB SNR, everything is rebuilt in Float32 and checked again.
  Sizes: fp16 88.5 MB (zip 76.6 MB), fp32 176 MB. The released weights are stored in fp16 by demucs anyway.
- **Golden `inverse` key.** demucs' `_ispec(_spec(x))` is **not** the identity: `_spec` drops the Nyquist bin and the two
  outer frames on each side, so the first/last ~1.5 hops are wrong (max 0.11 on the chirp; ≤ 5.1e-5 in samples
  128..<872). The charter's `inverse(forward(x)) ≈ x within 1e-4` holds only away from the ends; `inverse` lets 055 test
  the Swift `inverse` against the real demucs output over the whole length.
- **Fixture job.** The workflow always rebuilds the fixtures, runs them through Core ML on macOS and fails if the
  committed golden drifts from the installed demucs/torch by more than 1e-5.

## Acceptance criteria

- PyTorch reference (wrapper + `hostdsp` vs demucs): one chunk vs `HTDemucs.forward` and a 18.4 s track vs
  `apply_model(shifts=0, overlap=0.25)` > 40 dB (measured 130–135 dB with a randomly initialised model; the script
  fails below 40 dB).
- Conversion writes `Demucs.opencutmodel` with the I/O above (done on Linux, random weights).
- On macOS (workflow): Core ML vs PyTorch, vocals stem ≥ 30 dB SNR (fp16, else fp32); TinySeparator exact (≤ 1e-6).
- 055's validation accepts both packs; its STFT test matches the golden within 1e-4; 056's end-to-end test gives
  voice ≈ mix with TinySeparator.

## Non-goals

- 4-stem output in the app, `htdemucs_6s`, the full bag, shifts (test-time augmentation), ANE tuning, quantisation
  below fp16; any download code in the app.

## Risks

- **Last-chunk padding (charter vs demucs).** demucs pads a short chunk by centring the 343980-sample window on it and
  filling with the track's neighbouring samples (zeros only past the track's ends), then centre-trims; the charter says
  "zero-padded on the right". Both give the same result for full chunks (135 dB), but over a whole track the zero-padded
  variant reached only 10.9 dB SNR against demucs with a random model (the chunk statistics and context change). With the
  trained model the gap is expected to be smaller but real. `hostdsp.separate(demucs_padding=True)` shows the exact rule.
- fp16 accuracy on device (GPU/ANE) differs from the macOS runner (which has no GPU: CPU_AND_GPU runs on the CPU).
- Weights URL reachability and integrity rely on demucs' 8-hex prefix check until a full digest is pinned.

## Device-only checks

- Prediction time and memory per chunk on iPhone (estimate 1–2 s on A17/A18 GPU); thermal on a 3-minute song.
- fp16 pack output vs the macOS check (listen: vocals without artefacts); fall back to the fp32 build if needed.

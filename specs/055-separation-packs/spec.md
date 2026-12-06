# 055 Separation packs (kind, manifest block, I/O contract, Demucs STFT, chunk maths)

Cycle 2026-12-09, squad Q. Contract: `specs/pipeline/2026-12-09/00-charter.md` (authoritative). Consumers: squad R
(056-voice-separation, `SourceSeparator`) and squad S (057-separation-pack-build, converter and fixtures).

## Goal

Let the model pack store accept a second kind, `sourceSeparation` (HTDemucs `htdemucs_ft` vocals specialist), check a
pack's model against the shapes its manifest declares, and give the separation engine the exact signal processing demucs
runs around its network: the spectrogram (`HTDemucs._spec` / `_ispec`), the normalisation statistics and the
`apply_model` chunk plan. All pure Swift (Foundation + Accelerate), fp32, no network.

## User stories

1. As a user, I import `Demucs.opencutmodel.zip` in **Ajustes → Modelos de IA**; it is listed as
   "Separação de áudio" with its licence, like the RIFE pack.
2. As a user who imports a broken or mismatched separation pack (missing `separation` block, impossible STFT sizes,
   unknown spectral layout, a model whose tensors do not match the block), I get a clear message and nothing changes.
3. As squad R, I read `manifest.separation` (sample rate, nfft, hop, segment, overlap, stems) and use
   `DemucsSpectrogram`, `SeparationMath.meanStd`, `chunkStarts` and `weights` to feed the model exactly as demucs does.

## Manifest (format stays 1)

New optional block `separation`, required when `kind == "sourceSeparation"` and ignored (nil, not validated) for other kinds:
`{ "sampleRate": 44100, "nfft": 4096, "hop": 1024, "segment": 343980, "overlap": 0.25, "stems": [...], "spectral": "cac" }`.

Rules (`ModelPackManifest.decode`, `SeparationParameters.validate`):
- block absent, `null` or not an object → `missingField("separation")`;
- a field absent or of the wrong JSON type → `missingField("separation.<field>")`;
- `nfft` a power of two ≥ 64 (`separation.nfft`); `hop > 0` and `nfft % hop == 0` (`separation.hop`); `segment > 0`;
  `0 ≤ overlap < 1`; `stems` non-empty, unique, contains `"vocals"` (`separation.stems`);
- `spectral == "cac"`, other values → `unsupportedModel(value)`;
- addition to the charter: `sampleRate > 0` (`separation.sampleRate`), since R resamples to it.
Derived: `bins = nfft / 2`, `frames = ceil(segment / hop)`, `vocalsIndex`.

The stored copy (`<root>/<id>/manifest.json`) is written and read with the synthesized `Codable`; manifests installed
before this change have no `separation` key and still decode (`nil`).

## I/O contract (`ModelContract.validate(_:manifest:)`)

Dispatches on `manifest.kind`; `frameInterpolation` keeps its checks; `ModelPackStore.install` now calls it.
`validate(_:for:)` stays for existing callers; for `.sourceSeparation` it throws `missingField("separation")` (the shapes
need the manifest). Source separation, Float32 or Float16 everywhere:
- input `spec` `[1, 4, bins, frames]`, input `wave` `[1, 2, segment]`; no other input (the app could not feed it);
- output `spec_out` `[1, 4·S, bins, frames]`, output `wave_out` `[1, 2·S, segment]`; an empty declared shape is accepted
  (the consumer checks each prediction); extra outputs are ignored;
- a shape "matches" when it is the fixed shape, one of the enumerated shapes, or lies within the ranges.

## DemucsSpectrogram (`Engine/DemucsSpectrogram.swift`)

Exact port of demucs `main` (`htdemucs.py` `_spec`/`_ispec`, `spec.py` `spectro`/`ispectro`, `hdemucs.py` `pad1d`):
- forward: `le = ceil(L / hop)`, `pad = hop // 2 * 3`, `pad1d` reflect `(pad, pad + le·hop − L)` (with demucs's zero
  extension for short inputs), `torch.stft(center=True, reflect)` = reflect-pad `nfft/2` both sides, periodic Hann over the
  whole frame, one-sided DFT, `normalized=True` → × `1/√nfft`; drop the Nyquist bin; keep frames `2 ..< 2 + le`
  (frames 0, 1, le+2, le+3 are never computed).
- inverse: add a zero Nyquist bin and two zero frames on each side; `torch.istft(center=True, normalized=True,
  length = hop·ceil(L/hop) + 2·pad)` = irfft × `√nfft / nfft`, window, overlap-add, divide by Σ window² (> 1e-11),
  keep from `nfft/2`; crop `[pad, pad + L)`.
- vDSP `vDSP_fft_zrip` (radix 2, so any power-of-two nfft: 256 and 4096 are tested); scaling: forward packed output is
  2 × DFT, inverse returns N × irfft. Window and FFT setup are built once; the struct is `Sendable` (setup in a private
  `@unchecked Sendable` class destroyed in `deinit`).
- Verified on Linux before committing: a Python transcription of this exact code (with vDSP's packing emulated by numpy)
  matches torch 2.7 running the demucs functions to 3e-7 (forward) and 1e-6 (inverse of random spectra), for
  256/64 and 4096/1024 and short inputs.

### Finding: demucs's spectrogram is not an exact round trip at the edges

Because `_spec` drops torch frames 0, 1, le+2, le+3 while `istft` still divides by the envelope of all frames,
`_ispec(_spec(x))` differs from `x` in the first 1.5 hops and from `le·hop − 1.5·hop` on (up to 0.1–0.25 on a chirp in
torch itself); the trained network compensates. Interior samples round-trip within 2e-5 (the dropped Nyquist bin).
The tests therefore check the round trip on `[1.5·hop, le·hop − 1.5·hop)`. For the `TinySeparator` end-to-end test
(squad R): `voice ≈ mix` holds only away from the track's first 1.5·hop samples and its last samples (chunk edges inside
the track are hidden by the triangular weights of the neighbouring chunk; the first chunk's start and the last chunk's
end are not, since `sum_weight` normalises them back to full weight).

## SeparationMath (`Model/SeparationMath.swift`)

- `meanStd`: Double accumulation; std with divisor n − 1 (`torch.std`). Deviation: n < 2 gives std 0 (torch: NaN) and
  n = 0 mean 0, so `/ (1e-5 + std)` stays finite.
- `chunkStarts`: `stride = Int((1 − overlap) · segment)` (truncation like Python `int`, same IEEE product), offsets
  `0, stride, …` below `length`; stride is clamped to ≥ 1 (Python would fail on 0).
- `weights`: `cat(arange(1, segment//2 + 1), arange(segment − segment//2, 0, −1)) / max`, transition power 1.

## Acceptance criteria (host tests, `app/OpenCutTests/SeparationPackTests.swift`)

- Manifest: Demucs manifest decodes with derived values; round trip through `Codable`; block required (absent, string,
  null); ignored for frame interpolation (even when invalid); each field missing; each field mistyped; every rule
  (nfft, hop, segment, overlap, stems, spectral, sampleRate) with valid edge cases (nfft 64, hop = nfft, overlap 0,
  two stems); kind title.
- Contract: Demucs and TinySeparator shapes (Float32, Float16), undeclared outputs pass, undeclared inputs fail, ranges
  and enumerated shapes, missing inputs/outputs (message names the output), extra input refused / extra output fine,
  wrong types and shapes, stem count from the manifest, kind dispatch both ways, `validate(_:for: .sourceSeparation)`.
- Maths: mean/std (values checked against torch), degenerate inputs, long input; chunk starts (Demucs numbers,
  truncation case 0.55 × 100 → 44); weights (4, 5, 1, Demucs size); every sample gets weight.
- Spectrogram: shapes, window, constant signal bins (N/2/√N, −N/4/√N, 0; torch gives 8, −4 for 256), round trip for
  256/64 (lengths 4096 and 1000) and 4096/1024 within 1e-4 on the exact range, padding equals torch/demucs, golden
  fixture (`demucs-spec-golden.json`, squad S) within 1e-4, and its inverse.
- Fixture pack: `TinySeparator.opencutmodel` (squad S) installs, lists by kind and its compiled model validates.

## Non-goals

- The separation engine, UI, help and docs (squad R); the converter and fixtures (squad S).
- Magnitude/mask spectral layouts (only `cac`); other models (Open-Unmix, MDX) until a pack needs them.
- The random time shifts of `apply_model` (`shifts`, an averaging trick that costs one extra pass each): the charter's
  pipeline uses none, so results are deterministic.

## Risks

- vDSP C API names and scaling are written from documentation without a compiler (see the report's uncertain-API list);
  the golden and round-trip tests catch a scaling or packing mistake.
- Debug-build speed of the scalar loops on long inputs (tests use short ones; R runs release builds on device).

## Device-only checks

- Import of the real `Demucs.opencutmodel.zip`: compile time, size, listed as "Separação de áudio".
- Spectrogram speed on 343 980-sample chunks (4 channels per chunk) on device.

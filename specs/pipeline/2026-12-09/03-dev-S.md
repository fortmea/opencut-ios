# 03 Development, Squad S (Conversion), cycle 2026-12-09

Spec: `specs/057-separation-pack-build/spec.md`. No Swift code, no `project.yml`, no `ci.yml`, no Localizable/help/docs
changes (nothing user-facing). Run on Linux (Python 3.13.18, coremltools 9.0, torch 2.7.0, numpy 2.5.5, demucs 4.0.1,
torchaudio 2.7.0, einops 0.8.2) except Core ML prediction (macOS only: done by the workflow, and by Q/R's tests for the
fixture). **dl.fbaipublicfiles.com is blocked here (proxy 403)**, so the real `htdemucs_ft` weights were never loaded:
every number below for the big model is from a randomly initialised HTDemucs with the htdemucs configuration (41.98 M
parameters, segment 39/5 s, dconv_mode 3, bottom_channels 512; a package serialised in demucs' format loads through the
script's real loading path).

## A. Fixtures: done, committed (`make_separation_fixtures.py`)

**`app/OpenCutTests/Fixtures/ModelPacks/TinySeparator.opencutmodel/`** (manifest.json, LICENSE.txt,
`Model.mlpackage/{Manifest.json, Data/com.apple.CoreML/model.mlmodel}`; no weights item: the program has no constants
besides the scalar 0).
```
spec type: mlProgram, specificationVersion: 9           (iOS 18 target; ops mul ×2, concat ×2, Float32)
input spec: FLOAT32 shape=[1, 4, 128, 64]
input wave: FLOAT32 shape=[1, 2, 4096]
output spec_out: FLOAT32 shape=[1, 16, 128, 64]         = concat(0·spec, 0·spec, 0·spec, spec)  (vocals last)
output wave_out: FLOAT32 shape=[1, 8, 4096]              = zeros
```
Manifest: id `tiny-separator`, kind `sourceSeparation`, name "Tiny Separator (test)", version 1.0.0, licence
"MIT (test fixture)", `sizeBytes` 2465, `separation` `{44100, 256, 64, 4096, 0.25, [drums, bass, other, vocals], cac}`.
Output shapes **are declared** (fixed shapes), unlike TinyBlend.

Host pipeline with this pack (NumPy reference `separation/hostdsp.py`, 3×4096+1000 samples of two-tone stereo, amplitude
≤ 0.5): **voice ≈ mix only up to the demucs STFT edge loss**: max |music| = 0.137 at the track's first/last 128 samples,
**0.0034 elsewhere** (chunk joins), SNR voice vs mix 35.4 dB. Suggestion for R's end-to-end test: skip the first and last
`2 * hop` samples and use a tolerance of ~0.01 absolute (or SNR > 30 dB).

**`demucs-spec-golden.json`** (74 KB): `{nfft 256, hop 64, length 1000, bins 128, frames 16, source, samples[1000],
re[2048], im[2048], inverse[1000]}`, row-major `bin * frames + frame`, 7 significant digits. `samples` = 0.5·sin of a
linear chirp 200 Hz → 8 kHz at 44.1 kHz. `re`/`im` from demucs' own `HTDemucs._spec` (called on a stand-in object with
`hop_length`/`nfft`, float64); `inverse` = `HTDemucs._ispec(z, 1000)`. Cross-check with the independent NumPy port:
forward max error 9.2e-8, inverse 4.5e-8.

**Important for Q (055):** demucs `_ispec(_spec(x))` is not the identity. `_spec` drops the Nyquist bin and frames 0, 1,
le+2, le+3; `_ispec` puts zeros there. On the golden chirp `|inverse − samples|` is 0.11 at the ends and ≤ 5.1e-5 in
samples 128..<872 (white noise: wrong everywhere, Nyquist energy). So the charter's "`inverse(forward(x)) ≈ x` within
1e-4" only holds for samples `2*hop ..< length − 2*hop` of a band-limited signal; compare `inverse(forward(samples))`
with the golden `inverse` key for the whole length.

## B. Demucs conversion: done, run here with random weights (`convert_demucs.py`)

Vocals specialist: read from `demucs/remote/htdemucs_ft.yaml` (identity weights) → `04573f0d`, file
`hybrid_transformer/04573f0d-f3cf25b2.th`; checked like demucs (SHA-256 starts with `f3cf25b2`), full digest printed.

**PyTorch reference** (`check_reference`, Float32, wrapper + NumPy host DSP vs demucs), random weights:

| Check | SNR |
|---|---|
| one chunk vs `HTDemucs.forward`, drums / bass / other / vocals | 129.8 / 131.3 / 132.7 / 135.4 dB |
| 18.4 s track (4 chunks, last two short) vs `separate` (track normalisation + `apply_model(shifts=0)`), vocals, **demucs padding** | 135.1 dB |
| same, **charter zero padding** of short chunks | **10.9 dB** |
| same, zero padding, region before the first short chunk | 135.0 dB |

The script fails if a chunk check or the demucs-padding track check is under 40 dB.

**Finding for R (056) and leadership — short chunks:** `apply_model` does not zero-pad a short chunk on the right. It
takes a 343980-sample window **centred** on the short chunk (`start − (segment − chunkLength) / 2`), filled with the
track's neighbouring samples and zeros only beyond the track's ends, runs the model, and keeps the centre
(`center_trim`). Every chunk whose start + segment > length is short; with stride 257985 the last **one or two** chunks
always are. Zero-padding changes their normalisation statistics and context: 10.9 dB against demucs with random weights
(trained weights should be less sensitive, unmeasured). `hostdsp.separate(..., demucs_padding=True)` is the exact rule
(about 6 lines); I recommend R implements it: `windowStart = start − (segment − chunkLength) / 2` (may be negative:
read zeros before sample 0 and after the end), run the model on `[windowStart, windowStart + segment)`, keep output
samples `start − windowStart ..< start − windowStart + chunkLength`, weight them with `weights[0 ..< chunkLength]`.
Charter wording needs amending if adopted.

**Conversion** (`--random-init`): trace (traced vs eager 0.0) → coremltools ML Program, iOS 18, 10 s:
```
spec type: mlProgram, specificationVersion: 9
input spec: FLOAT32 shape=[1, 4, 2048, 336]       input wave: FLOAT32 shape=[1, 2, 343980]
output spec_out: FLOAT32 shape=[1, 16, 2048, 336]  output wave_out: FLOAT32 shape=[1, 8, 343980]
ops kept in Float32: add 74, layer_norm 22, real_div 74, reduce_mean 148, scaled_dot_product_attention 10, sqrt 74, square 74, sub 74
```
fp16 pack 88.5 MB of model (zip 76.6 MB); fp32 pack 176.3 MB. Manifest exactly as the charter example
(`sizeBytes` measured). Workarounds found: MHA fast path off before tracing; patch of coremltools' `aten::Int`
constant fold (NumPy 2.5 refuses `int(1-element 1-D array)`); `freq_emb` broadcast instead of `expand_as` (saved 16.5 MB).
Loading the real package needs `torch.load(weights_only=False)` (demucs 4.0.1's loader fails on torch ≥ 2.6).

**Core ML check (macOS, workflow):** one chunk of the test song through Core ML (`CPU_AND_GPU`) vs the PyTorch wrapper;
prints SNR of `spec_out`, `wave_out`, the rebuilt vocals stem, and seconds per chunk. `--precision auto` (default):
fp16 first; under 30 dB on the vocals stem (or NaN) → fp32 rebuild and recheck; fails if fp32 is also under. **Not
measured yet** (needs a workflow run on `macos-26`; note GitHub's macOS runners have no GPU, so this is CPU numerics).

## C. Workflow: done (`.github/workflows/model-packs.yml`)

Input `packs` (all | rife | demucs, default all) besides `tag` and `runner`. Jobs: `fixtures` (always: TinyBlend,
TinySeparator + Core ML checks on macOS, golden compared with the committed file, tolerance 1e-5), `rife` (unchanged
steps), `demucs` (pip + `--no-deps demucs`, weights cache `actions/cache`, convert, zip `Demucs.opencutmodel.zip`,
`.sha256`, artifact `Demucs.opencutmodel`, `gh release upload --clobber` when `tag` is set; timeout 90 min). Not run
(no dispatch from this session); YAML parses.

## D. Other changes

- `packlib.write_pack(..., extra={"separation": ...})` (cannot replace common keys); `packlib.check_separation` applies
  the charter rules (power-of-two nfft ≥ 64, hop divides nfft, segment > 0, 0 ≤ overlap < 1, unique stems with vocals,
  spectral cac).
- `requirements.txt` pins demucs' dependencies (torchaudio 2.7.0, einops, julius, PyYAML, tqdm, openunmix, dora-search,
  omegaconf); `requirements-demucs.txt` holds `demucs==4.0.1`, installed with `--no-deps` (skips lameenc).
- README: files, building both packs, the contract, precision, updating Demucs, licences.

## Gaps

- Real weights never loaded here (blocked host): the first `macos-26` workflow run with `packs = demucs` is the first
  real conversion. Please read its printed PyTorch reference and Core ML SNRs and the full SHA-256 (could be pinned in
  `convert_demucs.py` afterwards).
- The random-init configuration is my best knowledge of htdemucs' kwargs; the real conversion uses the kwargs stored in
  the package, and `check_configuration` refuses anything but the contract's constants.
- No Swift; fixture predictions in Core ML only checked by the macOS workflow and Q/R's tests.

## Device-only unknowns

Prediction time / memory / heat per 7.8 s chunk on iPhone; fp16 quality on the device GPU (the runner checks CPU).

## APIs I was not 100 % sure about

- `scripts/model-packs/convert_demucs.py` `patch_coremltools_cast`: relies on coremltools 9.0 internals
  (`frontend.torch.ops._cast`, `_get_inputs`); tested here (conversion succeeds). If coremltools is bumped, recheck.
- `convert_demucs.py` `verify_coreml`: `ct.models.MLModel(path, compute_units=ct.ComputeUnit.CPU_AND_GPU)` and
  `predict` output dtype on macOS (outputs are reshaped/cast defensively).
- `.github/workflows/model-packs.yml`: `cache-dependency-path` with a glob (`requirements*.txt`) in setup-python v5.

# Model packs (maintainers)

Optional third-party models are shipped as **model packs** (constitution 1.1.0, specs 052–057): a folder
`<Name>.opencutmodel` with `manifest.json`, `LICENSE.txt` and `Model.mlpackage` (Core ML ML Program). The app never
downloads a pack; the user downloads the zip from the Releases page and imports it (the zip as it is, or the unzipped folder) in
**Ajustes → Modelos**. Nothing in this folder is part of the app.

| File | What it does |
|---|---|
| `make_fixture.py` | Builds the tiny test pack `app/OpenCutTests/Fixtures/ModelPacks/TinyBlend.opencutmodel` (coremltools only) |
| `make_separation_fixtures.py` | Builds `TinySeparator.opencutmodel` (coremltools only) and `demucs-spec-golden.json` (torch + demucs) in the same folder |
| `convert_rife.py` | Downloads the pinned RIFE 4.6 weights, checks SHA-256, converts to Core ML, writes `RIFE.opencutmodel` |
| `rife/ifnet_v4_6.py` | The RIFE 4.6 network (MIT, from Practical-RIFE via vs-rife), adapted for flexible-size conversion |
| `convert_demucs.py` | Downloads the Demucs `htdemucs_ft` vocals specialist, checks it, wraps, converts, writes `Demucs.opencutmodel` |
| `separation/hostdsp.py` | NumPy reference of the app's side of the `sourceSeparation` contract (Demucs STFT/iSTFT, normalisation, chunks) |
| `separation/LICENSE-demucs.txt` | Demucs MIT licence, copied into the pack's `LICENSE.txt` |
| `packlib.py` | Writes the pack folder and manifest (kind-specific blocks such as `separation`); prints a model's inputs and outputs |
| `requirements.txt`, `requirements-demucs.txt` | Pinned coremltools / torch / numpy / demucs dependencies (Python 3.13); demucs itself goes in with `--no-deps` |

## Building the packs

Normally: **Actions → Model packs → Run workflow** (`.github/workflows/model-packs.yml`). Inputs: `tag` (optional,
an existing release such as `v0.6.0`; the zips and their `.sha256` are attached with `gh release upload --clobber`),
`runner` (`macos-26` by default, which also compares Core ML predictions with PyTorch; `ubuntu-latest` converts only) and
`packs` (`all`, `rife` or `demucs`). Each zip is always uploaded as a workflow artifact (`RIFE.opencutmodel`,
`Demucs.opencutmodel`). A `fixtures` job always rebuilds the test fixtures, checks TinyBlend and TinySeparator with Core ML
(macOS) and fails if the committed `demucs-spec-golden.json` no longer matches the installed demucs.

Locally:

```
python3.13 -m venv .venv && . .venv/bin/activate
pip install --extra-index-url https://download.pytorch.org/whl/cpu -r scripts/model-packs/requirements.txt
pip install --no-deps -r scripts/model-packs/requirements-demucs.txt
python scripts/model-packs/convert_rife.py --out build/model-packs          # downloads the weights once
python scripts/model-packs/convert_demucs.py --out build/model-packs        # ≈84 MB download once; a few minutes on a laptop CPU
python scripts/model-packs/make_fixture.py                                  # rewrites the TinyBlend fixture
python scripts/model-packs/make_separation_fixtures.py                      # rewrites TinySeparator + the STFT golden
```

`convert_demucs.py --random-init` converts a randomly initialised HTDemucs of the same configuration (for testing the
script where dl.fbaipublicfiles.com is blocked; never publish it). `--skip-reference` skips the PyTorch reference check.

Conversion takes a few seconds on a laptop CPU; the pack is about 10.8 MB (FP16 weights).

## The `frameInterpolation` contract

Inputs `img0`, `img1`: Float32 `[1, 3, H, W]`, RGB 0…1; `timestep`: Float32 `[1]` in (0, 1). Output `output`:
Float32 `[1, 3, H, W]`. The test pack declares H and W as flexible ranges 64…2048; the RIFE pack enumerates its sizes (up to
1920×1088, both orientations), because a flexible RIFE model fails at prediction time on macOS for any size but the
default ("E5RT: Error(s) occurred reshaping a BNNS Op"). The app picks the nearest allowed size, pads and crops back. `sizeBytes` in the manifest is the total size of the files
inside `Model.mlpackage`.

## The `sourceSeparation` contract (Demucs)

The app computes the Demucs spectrogram (`HTDemucs._spec`: nfft 4096, hop 1024, reflect padding, Nyquist bin and outer
frames dropped) and the normalisation in Swift, Float32; the model gets `spec` `[1, 4, 2048, 336]` (L.re, L.im, R.re,
R.im, normalised) and `wave` `[1, 2, 343980]` (normalised chunk) and returns `spec_out` `[1, 16, 2048, 336]` and
`wave_out` `[1, 8, 343980]` (per stem drums, bass, other, vocals; still normalised). Manifest block `separation`:
`{sampleRate 44100, nfft 4096, hop 1024, segment 343980, overlap 0.25, stems, spectral "cac"}`. Full rules: charter
`specs/pipeline/2026-12-09/00-charter.md`; NumPy reference: `separation/hostdsp.py`.

The test pack `TinySeparator` (nfft 256, hop 64, segment 4096) returns the input spectrogram as vocals and silence for
everything else, so the host pipeline must give voice ≈ mix. Not exactly: demucs' `_spec`/`_ispec` are not a perfect
round trip within ~1.5 hops of a chunk's ends, so the error is largest at the track's first/last 128 samples
(up to 0.14 on test tones of amplitude 0.5) and ~0.003 elsewhere (chunk joins).

## Precision

The RIFE pack computes in Float16 except the backward-warp coordinate path (pixel grid, flow accumulation, `resample`),
which stays Float32: Float16 cannot hold sub-pixel positions beyond ~1000 px (upstream RIFE warps in Float32 too).
`convert_rife.py` selects those ops with `keeps_float32`.

The Demucs pack (`--precision auto`, default) computes in Float16 except the normalisations (LayerNorm; GroupNorm's
reduce_mean / sub / square / sqrt / real_div) and the attention (`scaled_dot_product_attention`), ≈88.5 MB. On macOS the
script compares Core ML (CPU and GPU) with PyTorch on one chunk and, if the rebuilt vocals stem is below 30 dB SNR, rebuilds
everything in Float32 (≈176 MB) and checks again. STFT/iSTFT and the input statistics are never in the model: the mean/std
over ~2.75 M values overflows Float16.

## Updating Demucs

The vocals specialist is found from `demucs/remote/htdemucs_ft.yaml` (the model whose weight row selects only `vocals`)
and `files.txt`; the weights file name carries the first 8 hex digits of its SHA-256, which the script checks (as demucs
does) and prints the full digest of. To follow a new demucs release, bump `requirements-demucs.txt`, rerun the workflow,
read the PyTorch reference and Core ML SNRs, and regenerate the golden (`make_separation_fixtures.py`).

## Updating RIFE

1. Pick the version in vs-rife's release `model` (`https://github.com/HolyWu/vs-rife/releases/tag/model`); 4.7+ adds a
   feature encoder (`Head`) and a different block layout, so `rife/` needs that version's network file.
2. Update `RIFE_VERSION`, `WEIGHTS_URL` and `WEIGHTS_SHA256` (`shasum -a 256 flownet_vX.pkl`) in `convert_rife.py`.
3. Run the workflow on macOS and check the printed Core ML vs PyTorch differences.

## Licences

- Practical-RIFE code: MIT, Copyright (c) 2021 hzwer. Its README states the trained models are under the same MIT licence.
- vs-rife (network file layout, weights mirror): MIT, Copyright (c) 2021 HolyWu.
- Both texts are in `rife/` and are copied into the pack's `LICENSE.txt`, which the app shows.
- Demucs code and weights: MIT, Copyright (c) Meta Platforms, Inc. and affiliates (README: "Demucs is released under the
  MIT license"; no separate terms for the weights). Training data: MUSDB18-HQ + 800 private songs (README); the pack's
  `LICENSE.txt` states this provenance.

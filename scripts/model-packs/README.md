# Model packs (maintainers)

Optional third-party models are shipped as **model packs** (constitution 1.1.0, specs 052–054): a folder
`<Name>.opencutmodel` with `manifest.json`, `LICENSE.txt` and `Model.mlpackage` (Core ML ML Program). The app never
downloads a pack; the user downloads the zip from the Releases page and imports it (the zip as it is, or the unzipped folder) in
**Ajustes → Modelos**. Nothing in this folder is part of the app.

| File | What it does |
|---|---|
| `make_fixture.py` | Builds the tiny test pack `app/OpenCutTests/Fixtures/ModelPacks/TinyBlend.opencutmodel` (coremltools only) |
| `convert_rife.py` | Downloads the pinned RIFE 4.6 weights, checks SHA-256, converts to Core ML, writes `RIFE.opencutmodel` |
| `rife/ifnet_v4_6.py` | The RIFE 4.6 network (MIT, from Practical-RIFE via vs-rife), adapted for flexible-size conversion |
| `packlib.py` | Writes the pack folder and manifest; prints a model's inputs and outputs |
| `requirements.txt` | Pinned coremltools / torch / numpy (Python 3.13) |

## Building the RIFE pack

Normally: **Actions → Model packs → Run workflow** (`.github/workflows/model-packs.yml`). Inputs: `tag` (optional,
an existing release such as `v0.6.0`; the zip and its `.sha256` are attached with `gh release upload --clobber`) and
`runner` (`macos-26` by default, which also compares Core ML predictions with PyTorch at three sizes;
`ubuntu-latest` converts only). The zip is always uploaded as the workflow artifact `RIFE.opencutmodel`.

Locally:

```
python3.13 -m venv .venv && . .venv/bin/activate
pip install --extra-index-url https://download.pytorch.org/whl/cpu -r scripts/model-packs/requirements.txt
python scripts/model-packs/convert_rife.py --out build/model-packs          # downloads the weights once
python scripts/model-packs/make_fixture.py                                  # rewrites the test fixture
```

Conversion takes a few seconds on a laptop CPU; the pack is about 10.8 MB (FP16 weights).

## The `frameInterpolation` contract

Inputs `img0`, `img1`: Float32 `[1, 3, H, W]`, RGB 0…1; `timestep`: Float32 `[1]` in (0, 1). Output `output`:
Float32 `[1, 3, H, W]`. The test pack declares H and W as flexible ranges 64…2048; the RIFE pack enumerates its sizes (up to
1920×1088, both orientations), because a flexible RIFE model fails at prediction time on macOS for any size but the
default ("E5RT: Error(s) occurred reshaping a BNNS Op"). The app picks the nearest allowed size, pads and crops back. `sizeBytes` in the manifest is the total size of the files
inside `Model.mlpackage`.

## Precision

The RIFE pack computes in Float16 except the backward-warp coordinate path (pixel grid, flow accumulation, `resample`),
which stays Float32: Float16 cannot hold sub-pixel positions beyond ~1000 px (upstream RIFE warps in Float32 too).
`convert_rife.py` selects those ops with `keeps_float32`.

## Updating RIFE

1. Pick the version in vs-rife's release `model` (`https://github.com/HolyWu/vs-rife/releases/tag/model`); 4.7+ adds a
   feature encoder (`Head`) and a different block layout, so `rife/` needs that version's network file.
2. Update `RIFE_VERSION`, `WEIGHTS_URL` and `WEIGHTS_SHA256` (`shasum -a 256 flownet_vX.pkl`) in `convert_rife.py`.
3. Run the workflow on macOS and check the printed Core ML vs PyTorch differences.

## Licences

- Practical-RIFE code: MIT, Copyright (c) 2021 hzwer. Its README states the trained models are under the same MIT licence.
- vs-rife (network file layout, weights mirror): MIT, Copyright (c) 2021 HolyWu.
- Both texts are in `rife/` and are copied into the pack's `LICENSE.txt`, which the app shows.

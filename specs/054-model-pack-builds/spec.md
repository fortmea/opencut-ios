# 054 Model pack builds (RIFE conversion, test fixture, licences)

Cycle 2026-12-08, squad P. Constitution 1.1.0 (model packs). Consumers: 052-model-packs (import, validation),
053-smooth-slow-motion (interpolation).

## Goal

Produce, reproducibly and outside the app, the model packs that 052 imports and 053 uses: the RIFE frame
interpolation pack for users (published as `RIFE.opencutmodel.zip` on a GitHub release) and a tiny pack that the host
tests can load without network or large files.

## User stories

1. As a maintainer, I run one workflow and get `RIFE.opencutmodel.zip`, optionally attached to a release.
2. As a user, I download that zip from the Releases page, unzip it in Files and import the folder (052); its licence is
   shown and correct.
3. As a squad writing tests (052, 053), I load a real ML Program that honours the contract and gives a known answer.

## Deliverables

| Path | Purpose |
|---|---|
| `scripts/model-packs/make_fixture.py` | Builds `TinyBlend.opencutmodel` with the coremltools MIL builder (no PyTorch) |
| `app/OpenCutTests/Fixtures/ModelPacks/TinyBlend.opencutmodel/` | Committed fixture (≈3.4 KB) |
| `scripts/model-packs/convert_rife.py` | Weights download + SHA-256, wrap, trace, convert, write `RIFE.opencutmodel` |
| `scripts/model-packs/rife/ifnet_v4_6.py` + licences | Vendored RIFE 4.6 network (MIT) |
| `scripts/model-packs/packlib.py` | Pack writer (manifest with `sizeBytes`), model description printer |
| `scripts/model-packs/requirements.txt` | coremltools 9.0, torch 2.7.0, numpy 2.5.5 (Python 3.13) |
| `.github/workflows/model-packs.yml` | `workflow_dispatch` (inputs `tag`, `runner`) → artifact, optional release upload |
| `scripts/model-packs/README.md` | Maintainer notes |

## Contract honoured (charter 2026-12-08)

- `manifest.json`: `format` 1, `id`, `kind` `frameInterpolation`, `name`, `version`, `licence`, `licenceFile`
  `LICENSE.txt`, `source`, `model` `Model.mlpackage`, `sizeBytes` = total bytes of the files inside `Model.mlpackage`.
- Inputs `img0`, `img1` Float32 `[1, 3, H, W]` with H, W each a range 64…2048 (`shapeRange`) in the test pack, and an enumerated list of sizes in the RIFE pack (a flexible RIFE model failed to run at other sizes on macOS: BNNS reshape error); `timestep` Float32 `[1]`.
  Output `output` Float32 (rank not declared in the description, as coremltools leaves it for flexible outputs; at run
  time it is `[1, 3, H, W]`). Minimum deployment target iOS 17 for the test pack (spec version 8, opset CoreML7) and iOS 18 for RIFE (several enumerated-shape inputs).
- Fixture: id `tiny-blend`, name "Tiny Blend (test)", version 1.0.0, licence "MIT (test fixture)",
  `output = img0 + (img1 − img0) · t` (= `img0 · (1 − t) + img1 · t`), Float32 compute (exact).
- RIFE: id `rife-4.6`, name "RIFE 4.6", version 4.6.0, licence "MIT", source `https://github.com/hzwer/Practical-RIFE`.

## Design decisions

- **RIFE 4.6.** Matches the charter's example id, is small (≈10.8 MB FP16), and its network (4 IFBlocks, no feature
  encoder) converts cleanly. Later versions (4.7+) add a `Head` encoder and more blocks; the README says how to update.
- **Weights source.** Practical-RIFE publishes weights on Google Drive / Baidu only. vs-rife (MIT) mirrors the same
  `flownet.pkl` checkpoints as GitHub release assets, downloadable by a workflow:
  `https://github.com/HolyWu/vs-rife/releases/download/model/flownet_v4.6.pkl`,
  SHA-256 `008646e761f0e67cb77f0c6c44cfe3c3e5a05d9d9465311b9681ca650ce030db` (21 273 159 bytes). The script refuses
  any other file.
- **Flexible sizes from one trace.** The upstream network takes the warp grid as extra inputs; the vendored version
  builds it inside the graph from float tensors (cumulative sums of ones) so there is no integer shape arithmetic, and
  `F.interpolate` uses `recompute_scale_factor=True` (identical for H, W multiples of 32). The script traces at
  256×448 and checks the traced graph against eager PyTorch at 192×320 (difference 0). Layer names are unchanged; with
  the upstream grid it is bit-identical to vs-rife's module; with the in-graph grid it differs by float rounding only
  (max 0.008 on random input, far below the FP16 conversion error).
- **Precision.** FP16 compute, except the warp coordinate path and `resample` (Float32), since FP16 cannot hold
  sub-pixel positions past ~1000 px. Inputs and output stay Float32.
- **Wrapper.** `timestep [1]` is broadcast to `[1, 1, H, W]` inside the model; the output is clamped to 0…1.
- **Fixture without PyTorch.** Built with the MIL builder; flexible H/W via `ct.Shape` + two `ct.RangeDim`s passed to
  `ct.convert` (works for MIL programs in coremltools 9.0). The conversion date metadata is stripped so a rebuild
  changes only the mlpackage's internal UUIDs.
- **Workflow.** Manual only. Default runner `macos-26` (same as CI) so the scripts also compare Core ML predictions with
  PyTorch (RIFE at 256×448, 192×320, 704×1280: fails if the mean difference > 0.01) and check the fixture's blend;
  `ubuntu-latest` converts without the prediction check. The release upload needs an existing release (`--clobber`).

## Acceptance criteria

- `make_fixture.py` writes the fixture; coremltools reads it back as an `mlProgram` with the I/O above (done, Linux).
- `convert_rife.py` downloads, verifies, converts and writes `RIFE.opencutmodel` with a correct `sizeBytes` (done, Linux).
- On macOS (workflow), both prediction checks pass.
- Squad 052's validation accepts both packs; squad 053's tests get `img0·(1−t)+img1·t` from the fixture.

## Non-goals

- Other kinds (super resolution, style transfer, source separation); quantisation below FP16; ANE-specific tuning.
- Any download or URL handling in the app.

## Risks

- Mirror availability: if vs-rife's release disappears, the SHA-256 still pins the content; a maintainer can pass
  `--weights` with the Google Drive file (same checkpoint expected; unverified here because Drive is not reachable).
- Flexible-shape ML Programs may run on GPU/CPU rather than the Neural Engine; speed per frame at 1920×1088 is unknown.
- macOS runner queue (CI waits up to 15 min for one).
- `project.yml` must add the fixture as a folder reference **and** exclude it from the globbed test sources, or Xcode
  will compile `Model.mlpackage` and generate a Swift class `Model` in the test target.

## Device-only checks

- RIFE pack: compile time on device (`MLModel.compileModel`), memory and time per interpolated frame at 720p and 1080p,
  which compute units Core ML picks for flexible shapes, visible quality of the warp at 1920 px wide.
- Fixture: covered by host tests on the simulator (052, 053).

# 03 Development, Squad P (Conversion), cycle 2026-12-08

Spec: `specs/054-model-pack-builds/spec.md`. No Swift code, no `project.yml`, no `ci.yml` changes. Everything here was
run on Linux (Python 3.13.18, coremltools 9.0, torch 2.7.0, numpy 2.5.5) except Core ML prediction, which only runs on
macOS and is done by the workflow (and by squads N/O's simulator tests for the fixture).

## A. Test fixture: done, committed

`scripts/model-packs/make_fixture.py` → `app/OpenCutTests/Fixtures/ModelPacks/TinyBlend.opencutmodel/` (4 files, 3.4 KB):
`manifest.json`, `LICENSE.txt`, `Model.mlpackage/{Manifest.json, Data/com.apple.CoreML/model.mlmodel}` (no weights file).
Built with the MIL builder (no PyTorch): ops `reshape(timestep→[1,1,1,1])`, `sub`, `mul`, `add` named `output`, Float32
compute. Flexible H/W: two `ct.RangeDim(64, 2048, default 64)` in `ct.Shape` passed to `ct.convert` of the MIL program;
this works in coremltools 9.0, so no enumerated-shape fallback was needed.

Manifest (`sizeBytes` = bytes of all files in `Model.mlpackage`):
```json
{ "format": 1, "id": "tiny-blend", "kind": "frameInterpolation", "name": "Tiny Blend (test)", "version": "1.0.0",
  "licence": "MIT (test fixture)", "licenceFile": "LICENSE.txt",
  "source": "https://github.com/fortmea/opencut-ios/tree/main/scripts/model-packs", "model": "Model.mlpackage", "sizeBytes": 2000 }
```

As printed by coremltools (`ct.models.MLModel(..., skip_model_load=True)`):
```
spec type: mlProgram, specificationVersion: 8          (opset CoreML7 = iOS 17; ops: const, reshape, sub, mul, add)
input img0: FLOAT32 shape=[1, 3, 64, 64] range=[(1, 1), (3, 3), (64, 2048), (64, 2048)]
input img1: FLOAT32 shape=[1, 3, 64, 64] range=[(1, 1), (3, 3), (64, 2048), (64, 2048)]
input timestep: FLOAT32 shape=[1]
output output: FLOAT32 shape=[]
```
Notes for N/O: the default shape is 64×64; the flexibility is a `shapeRange` (in Swift:
`MLFeatureDescription.multiArrayConstraint.shapeConstraint.type == .range`, `sizeRangeForDimension`). The output
description has **no shape** (coremltools leaves it empty for flexible outputs), so validation must not require a
declared output shape; check the actual output's shape after a prediction instead. Data type Float32 everywhere.
On macOS `make_fixture.py` also predicts at 64×64 and 128×192 and checks the blend (max error ≤ 1e-5).

## B. RIFE conversion: done and run here

`scripts/model-packs/convert_rife.py` ran end to end on Linux, both with `--weights` and with the download path:
download → SHA-256 → IFNet 4.6 → wrapper → `torch.jit.trace` at 256×448 → traced-vs-eager check at 192×320 (max diff
0.00) → coremltools mlprogram, iOS 17, FP16 → `RIFE.opencutmodel/` in ~6 s. Result (not committed: built by the workflow):
```
manifest: id rife-4.6, kind frameInterpolation, name "RIFE 4.6", version 4.6.0, licence MIT,
          source https://github.com/hzwer/Practical-RIFE, sizeBytes 10774881
spec type: mlProgram, specificationVersion: 8
input img0: FLOAT32 shape=[1, 3, 256, 448] range=[(1, 1), (3, 3), (64, 2048), (64, 2048)]
input img1: FLOAT32 shape=[1, 3, 256, 448] range=[(1, 1), (3, 3), (64, 2048), (64, 2048)]
input timestep: FLOAT32 shape=[1]
output output: FLOAT32 shape=[]
```
- **RIFE version:** Practical-RIFE **4.6** (IFNet_HDv3 v4.6: 4 IFBlocks, scales 8/4/2/1, needs H, W multiples of 32;
  the contract's 64 satisfies it).
- **Weights:** `https://github.com/HolyWu/vs-rife/releases/download/model/flownet_v4.6.pkl`, 21 273 159 bytes,
  SHA-256 `008646e761f0e67cb77f0c6c44cfe3c3e5a05d9d9465311b9681ca650ce030db`. 120 tensors, all keys match IFNet 4.6.
- **Flexible shapes:** RangeDim 64…2048 for H and W. Two changes were needed for this: the warp grid is built from float
  tensors in the graph (an integer `2/(W−1)` produced an int32 `inverse` that coremltools rejects), and
  `F.interpolate(..., recompute_scale_factor=True)` (a float scale factor with dynamic size is not supported by the
  upsample converter). Equivalence: with the upstream grid the vendored network is bit-identical to vs-rife's module;
  with the in-graph grid the difference is float rounding (max 0.008 on random noise input).
- **Precision:** FP16 compute except the warp coordinate path, kept Float32 by an op selector: in the saved program
  `resample` ×8, `cumsum` ×16, `inverse` ×16, `transpose` ×8 are fp32; all 40 `conv`, 4 `conv_transpose`, 8
  `upsample_bilinear` are fp16. Reason: fp16 cannot represent sub-pixel positions past ~1000 px (upstream warps in fp32).
- **Not verified here:** Core ML prediction (Linux has no Core ML runtime). The workflow on `macos-26` compares Core ML
  with PyTorch at 256×448, 192×320 and 704×1280 and fails if the mean absolute difference exceeds 0.01.

## C. Workflow: done (not run)

`.github/workflows/model-packs.yml`: `workflow_dispatch` with `tag` (optional, existing release) and `runner`
(`macos-26` default, `ubuntu-latest`); `permissions: contents: write`. Steps: setup-python 3.13 (pip cache) → install
`scripts/model-packs/requirements.txt` (on Linux with the PyTorch CPU index) → `make_fixture.py` into
`build/model-packs/fixture` (check only) → `convert_rife.py` → zip `RIFE.opencutmodel.zip` + `.sha256` → artifact
`RIFE.opencutmodel` → if `tag`: `gh release upload --clobber` with `GITHUB_TOKEN` (fails clearly if the release does not
exist; the tag is passed through `env`, not interpolated into the script). Dispatch:
`gh api -X POST repos/fortmea/opencut-ios/actions/workflows/model-packs.yml/dispatches -f ref=main -f inputs[tag]=v0.6.0`
(the workflow file must be on the default branch to be dispatchable).

## D. Licence findings

- Practical-RIFE (`github.com/hzwer/Practical-RIFE`): code MIT, Copyright (c) 2021 hzwer. README: "The content of these
  links is under the same MIT license as this project" — i.e. the trained weights are MIT.
- vs-rife (`github.com/HolyWu/vs-rife`): MIT, Copyright (c) 2021 HolyWu. Its release `model` mirrors the Practical-RIFE
  checkpoints; I could not compare against the Google Drive original (Drive and Hugging Face are blocked here; github.com
  release assets and raw.githubusercontent.com are reachable), so the pin is to the mirror's content.
- Vendored: `scripts/model-packs/rife/ifnet_v4_6.py` (header names both sources and the changes),
  `rife/LICENSE-Practical-RIFE.txt`, `rife/LICENSE-vs-rife.txt`. The pack's `LICENSE.txt` contains a provenance header
  (version, weights URL, SHA-256) followed by both MIT texts. Fits constitution 1.1.0 (open licence, data only).

## E. Docs

`scripts/model-packs/README.md` (maintainers: build, contract, precision, updating RIFE, licences). User-facing guide /
Help text belong to squads N/O (where to download: Releases page, asset `RIFE.opencutmodel.zip`).
`.gitignore`: added `__pycache__/` and `build/model-packs/`.

## F. For leadership: `project.yml`

`OpenCutTests` uses `sources: [OpenCutTests]`, so the fixture must be **excluded** from the glob and added as a folder
reference, otherwise Xcode compiles `Model.mlpackage` and generates a Swift class `Model` in the test target. Suggested:
```yaml
    sources:
      - path: OpenCutTests
        excludes: ["Fixtures/ModelPacks/**"]
      - path: OpenCutTests/Fixtures/ModelPacks
        type: folder
        buildPhase: resources
```
Tests then find it at `Bundle(for: BundleAnchor.self).resourceURL!.appendingPathComponent("ModelPacks/TinyBlend.opencutmodel")`
(existing fixtures use `Bundle(for: BundleAnchor.self)`, see `ModelTests.swift:878`).

## Gaps / device-only unknowns

- Core ML vs PyTorch agreement for RIFE (first macOS workflow run); compute units chosen for a flexible-shape program
  (likely GPU, maybe not ANE); time and memory per frame at 720p/1080p on device; compile time of a 10.8 MB model.
- If the vs-rife mirror disappears, `--weights` accepts a local file but it must match the pinned SHA-256.

## APIs I was not 100 % sure about

No Swift. Python/workflow points first checked in the first workflow run:
- `scripts/model-packs/convert_rife.py:103-118` (`verify`) (`MLModel.predict` on macOS with flexible inputs, output dtype) — only
  runs on macOS, never executed here.
- `scripts/model-packs/make_fixture.py:95` `verify` (same, macOS only).
- `.github/workflows/model-packs.yml`: `runs-on: ${{ inputs.runner }}`, coremltools 9.0 / torch 2.7.0 / numpy 2.5.5
  cp313 wheels for macOS arm64 (installed fine on Linux x86_64 here).

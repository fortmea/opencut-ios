#!/usr/bin/env python3
"""Converts RIFE 4.6 (Practical-RIFE) to Core ML and writes the `RIFE.opencutmodel` model pack.

    python scripts/model-packs/convert_rife.py [--out build/model-packs] [--weights flownet_v4.6.pkl]

Runs on a maintainer's machine or in `.github/workflows/model-packs.yml`, never in the app. Steps:
1. downloads the pinned weights (unless --weights is given) and checks their SHA-256;
2. builds the IFNet 4.6 network (`rife/ifnet_v4_6.py`) and wraps it so that it honours the
   `frameInterpolation` contract: img0, img1 [1, 3, H, W] RGB 0...1, timestep [1] -> output [1, 3, H, W];
3. checks that the traced graph is size independent (traced at one size, compared with eager at another);
4. converts with coremltools to an ML Program (iOS 18+, FLOAT16 compute, Float32 inputs and output,
   H and W from an enumerated list of sizes, multiples of 64; the app picks the nearest);
5. writes `RIFE.opencutmodel/` (manifest.json, LICENSE.txt, Model.mlpackage).
"""

from __future__ import annotations

import argparse
import hashlib
import sys
import urllib.request
from pathlib import Path

import coremltools as ct
import numpy as np
import torch
import torch.nn as nn

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import packlib  # noqa: E402
from rife.ifnet_v4_6 import IFNet  # noqa: E402

RIFE_VERSION = "4.6"
# Practical-RIFE publishes its weights on Google Drive only; vs-rife (MIT) mirrors the same `flownet.pkl`
# files as GitHub release assets, which a workflow can download without a browser.
WEIGHTS_URL = "https://github.com/HolyWu/vs-rife/releases/download/model/flownet_v4.6.pkl"
WEIGHTS_SHA256 = "008646e761f0e67cb77f0c6c44cfe3c3e5a05d9d9465311b9681ca650ce030db"
SOURCE = "https://github.com/hzwer/Practical-RIFE"

TRACE_SIZE = (256, 448)  # H, W used for tracing
CHECK_SIZE = (192, 320)  # a second size, to prove the traced graph does not bake the size in
# Sizes (H, W) the Core ML model accepts. A flexible range (RangeDim) converts but fails at prediction time on macOS
# for any size but the default ("E5RT: Error(s) occurred reshaping a BNNS Op"), so the model enumerates the
# processing sizes instead; the app picks the nearest one and pads/scales (InterpolationPlan). All multiples of 64.
LANDSCAPE_SIZES = [(256, 448), (384, 640), (576, 1024), (704, 1280), (1088, 1920),  # about 16:9
                   (448, 576), (768, 1024),                                          # about 4:3
                   (512, 512), (768, 768), (1024, 1024)]                             # square
ENUMERATED_SIZES = list(dict.fromkeys(LANDSCAPE_SIZES + [(w, h) for h, w in LANDSCAPE_SIZES]))


class FrameInterpolation(nn.Module):
    """Adapts IFNet to the OpenCut `frameInterpolation` I/O contract."""

    def __init__(self, net: IFNet):
        super().__init__()
        self.net = net

    def forward(self, img0, img1, timestep):
        t = torch.ones_like(img0[:, :1]) * timestep.view(1, 1, 1, 1)
        return self.net(img0, img1, t).clamp(0.0, 1.0)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def fetch_weights(cache: Path) -> Path:
    cache.mkdir(parents=True, exist_ok=True)
    path = cache / WEIGHTS_URL.rsplit("/", 1)[-1]
    if not path.exists() or sha256(path) != WEIGHTS_SHA256:
        print(f"downloading {WEIGHTS_URL}")
        partial = path.with_suffix(".part")
        urllib.request.urlretrieve(WEIGHTS_URL, partial)
        partial.replace(path)
    return path


def load_network(weights: Path) -> IFNet:
    actual = sha256(weights)
    if actual != WEIGHTS_SHA256:
        raise SystemExit(f"weights SHA-256 mismatch: expected {WEIGHTS_SHA256}, got {actual}")
    state = torch.load(weights, map_location="cpu", weights_only=True)
    # Upstream checkpoints come from DataParallel ("module." prefix); keep only the IFNet layers.
    state = {k.replace("module.", ""): v for k, v in state.items() if k.startswith("module.")}
    net = IFNet()
    missing, unexpected = net.load_state_dict(state, strict=False)
    if missing:
        raise SystemExit(f"weights do not match IFNet {RIFE_VERSION}: missing {missing}")
    if unexpected:
        print(f"ignored checkpoint keys: {unexpected}")
    return net.eval()


def sample(height: int, width: int, seed: int):
    """A smooth random picture and the same picture moved by a few pixels (so the flow is not trivial)."""
    generator = torch.Generator().manual_seed(seed)
    coarse = torch.rand(1, 3, height // 16, width // 16, generator=generator)
    img0 = torch.nn.functional.interpolate(coarse, size=(height, width), mode="bilinear", align_corners=False)
    img1 = torch.roll(img0, shifts=(3, 5), dims=(2, 3))
    return img0, img1, torch.tensor([0.5])


def verify(mlmodel: ct.models.MLModel, model: nn.Module) -> None:
    """Compares Core ML predictions with PyTorch at several sizes. Core ML only runs on macOS."""
    if sys.platform != "darwin":
        print("Core ML prediction check skipped (needs macOS)")
        return
    for height, width in (TRACE_SIZE, (704, 1280), (1280, 704), (768, 768)):
        img0, img1, t = sample(height, width, seed=3)
        with torch.no_grad():
            expected = model(img0, img1, t).numpy()
        result = mlmodel.predict({"img0": img0.numpy(), "img1": img1.numpy(), "timestep": t.numpy()})["output"]
        if tuple(result.shape) != (1, 3, height, width):
            raise SystemExit(f"Core ML output shape {result.shape} at {height}x{width}")
        difference = np.abs(result.astype(np.float32) - expected)
        print(f"Core ML vs PyTorch at {height}x{width}: mean {difference.mean():.4f}, max {difference.max():.4f}")
        if difference.mean() > 0.01:
            raise SystemExit("Core ML output differs too much from PyTorch")


def trace(model: nn.Module) -> torch.jit.ScriptModule:
    with torch.no_grad():
        traced = torch.jit.trace(model, sample(*TRACE_SIZE, seed=1), check_trace=False)
        inputs = sample(*CHECK_SIZE, seed=2)
        difference = (traced(*inputs) - model(*inputs)).abs().max().item()
    print(f"traced vs eager at {CHECK_SIZE}: max abs difference {difference:.2e}")
    if difference > 1e-4:
        raise SystemExit("the traced graph depends on the trace size; flexible shapes would be wrong")
    return traced


# Ops that may sit between the pixel grid / flow and `resample`'s coordinates.
COORDINATE_OPS = {
    "add", "sub", "mul", "real_div", "inverse", "cumsum", "slice_by_index", "concat", "transpose", "reshape",
    "expand_dims", "squeeze", "fill", "tile", "cast",
}


_float32_memo: dict[int, bool] = {}


def keeps_float32(op) -> bool:
    """True for `resample` and for every op whose result reaches a `resample`'s coordinates through
    coordinate arithmetic only. Those run in Float32: Float16 has 11 significant bits, so pixel positions
    beyond ~1000 px would lose their sub-pixel part (upstream RIFE also warps in Float32)."""
    if op.op_type == "resample":
        return True
    if op.op_type not in COORDINATE_OPS:
        return False
    key = id(op)
    if key in _float32_memo:
        return _float32_memo[key]
    result = False
    for output in op.outputs:
        for child in output.child_ops:
            if child.op_type == "resample" and child.coordinates is output:
                result = True
            elif child.op_type in COORDINATE_OPS and keeps_float32(child):
                result = True
    _float32_memo[key] = result
    return result


def convert(traced: torch.jit.ScriptModule) -> ct.models.MLModel:
    _float32_memo.clear()
    assert TRACE_SIZE in ENUMERATED_SIZES
    image = ct.EnumeratedShapes(shapes=[(1, 3, h, w) for h, w in ENUMERATED_SIZES], default=(1, 3, *TRACE_SIZE))
    model = ct.convert(
        traced,
        source="pytorch",
        convert_to="mlprogram",
        minimum_deployment_target=ct.target.iOS18,  # several EnumeratedShapes inputs need iOS 18
        compute_precision=ct.transform.FP16ComputePrecision(op_selector=lambda op: not keeps_float32(op)),
        inputs=[
            ct.TensorType(name="img0", shape=image, dtype=np.float32),
            ct.TensorType(name="img1", shape=image, dtype=np.float32),
            ct.TensorType(name="timestep", shape=(1,), dtype=np.float32),
        ],
        outputs=[ct.TensorType(name="output", dtype=np.float32)],
    )
    model.short_description = (
        f"RIFE {RIFE_VERSION} frame interpolation (Practical-RIFE, MIT). H and W from an enumerated list of multiples of 64 (up to 1920x1088)."
    )
    model.author = "hzwer (Practical-RIFE); Core ML conversion: OpenCut"
    model.license = "MIT"
    model.version = f"{RIFE_VERSION}.0"
    model.input_description["img0"] = "First frame, RGB 0...1, [1, 3, H, W]"
    model.input_description["img1"] = "Second frame, RGB 0...1, [1, 3, H, W]"
    model.input_description["timestep"] = "Position between the frames, (0, 1)"
    model.output_description["output"] = "Interpolated frame, RGB 0...1, [1, 3, H, W]"
    packlib.strip_volatile_metadata(model)
    return model


def licence_text() -> str:
    parts = [
        f"RIFE {RIFE_VERSION} model pack for OpenCut",
        "",
        f"Model and weights: Practical-RIFE {RIFE_VERSION}, {SOURCE}",
        "The trained models are published under the same MIT licence as the project (Practical-RIFE README).",
        f"Weights file: {WEIGHTS_URL}",
        f"SHA-256: {WEIGHTS_SHA256}",
        "Network definition adapted from vs-rife (https://github.com/HolyWu/vs-rife, MIT).",
        "Converted to Core ML by OpenCut (scripts/model-packs/convert_rife.py).",
        "",
        "=" * 72,
        "Practical-RIFE",
        "=" * 72,
        (HERE / "rife" / "LICENSE-Practical-RIFE.txt").read_text(encoding="utf-8").strip(),
        "",
        "=" * 72,
        "vs-rife",
        "=" * 72,
        (HERE / "rife" / "LICENSE-vs-rife.txt").read_text(encoding="utf-8").strip(),
    ]
    return "\n".join(parts)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", type=Path, default=Path("build/model-packs"), help="folder that receives RIFE.opencutmodel")
    parser.add_argument("--weights", type=Path, help="local flownet_v4.6.pkl (checked against the pinned SHA-256)")
    parser.add_argument("--cache", type=Path, default=Path("build/model-packs/cache"), help="download folder")
    args = parser.parse_args()

    torch.manual_seed(0)
    weights = args.weights or fetch_weights(args.cache)
    model = FrameInterpolation(load_network(weights)).eval()
    mlmodel = convert(trace(model))
    verify(mlmodel, model)

    destination = args.out / "RIFE.opencutmodel"
    manifest = packlib.write_pack(
        destination,
        mlmodel,
        pack_id=f"rife-{RIFE_VERSION}",
        kind="frameInterpolation",
        name=f"RIFE {RIFE_VERSION}",
        version=f"{RIFE_VERSION}.0",
        licence="MIT",
        licence_text=licence_text(),
        source=SOURCE,
    )
    print(f"wrote {destination} ({manifest['sizeBytes']} bytes of model)")
    print(packlib.describe(destination / packlib.MODEL_NAME))


if __name__ == "__main__":
    main()

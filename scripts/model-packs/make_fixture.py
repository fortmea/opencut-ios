#!/usr/bin/env python3
"""Builds the tiny test model pack used by the host tests.

    python scripts/model-packs/make_fixture.py [--out app/OpenCutTests/Fixtures/ModelPacks]

Writes `TinyBlend.opencutmodel/`: a real ML Program that honours the `frameInterpolation` I/O contract
(img0, img1 Float32 [1, 3, H, W] with H, W flexible in 64...2048; timestep Float32 [1]) and returns
`output = img0 * (1 - timestep) + img1 * timestep`. Needs only coremltools (no PyTorch): the program is
written with the MIL builder. Core ML cannot run on Linux, so prediction is checked by the iOS tests.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import coremltools as ct
from coremltools.converters.mil import Builder as mb
from coremltools.converters.mil.mil import get_new_symbol

sys.path.insert(0, str(Path(__file__).resolve().parent))
import packlib  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
DEFAULT_OUT = REPO / "app" / "OpenCutTests" / "Fixtures" / "ModelPacks"

MIT_TEXT = """MIT License (test fixture)

Copyright (c) 2026 OpenCut contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
"""


def build_model() -> ct.models.MLModel:
    h = get_new_symbol()
    w = get_new_symbol()

    @mb.program(
        input_specs=[
            mb.TensorSpec(shape=(1, 3, h, w)),
            mb.TensorSpec(shape=(1, 3, h, w)),
            mb.TensorSpec(shape=(1,)),
        ],
        opset_version=ct.target.iOS17,
    )
    def blend(img0, img1, timestep):
        t = mb.reshape(x=timestep, shape=[1, 1, 1, 1])
        difference = mb.sub(x=img1, y=img0)
        return mb.add(x=img0, y=mb.mul(x=difference, y=t), name="output")

    # Separate RangeDims for H and W: a shared one would force square inputs.
    height = ct.RangeDim(lower_bound=64, upper_bound=2048, default=64)
    width = ct.RangeDim(lower_bound=64, upper_bound=2048, default=64)
    image = ct.Shape(shape=(1, 3, height, width))
    model = ct.convert(
        blend,
        convert_to="mlprogram",
        minimum_deployment_target=ct.target.iOS17,
        compute_precision=ct.precision.FLOAT32,
        inputs=[
            ct.TensorType(name="img0", shape=image),
            ct.TensorType(name="img1", shape=image),
            ct.TensorType(name="timestep", shape=(1,)),
        ],
    )
    model.short_description = "OpenCut test fixture: linear blend img0 * (1 - t) + img1 * t"
    model.author = "OpenCut"
    model.license = "MIT (test fixture)"
    model.input_description["img0"] = "First frame, RGB 0...1, [1, 3, H, W]"
    model.input_description["img1"] = "Second frame, RGB 0...1, [1, 3, H, W]"
    model.input_description["timestep"] = "Position between the frames, (0, 1)"
    model.output_description["output"] = "Blended frame, RGB 0...1, [1, 3, H, W]"
    packlib.strip_volatile_metadata(model)
    return model


def verify(model: ct.models.MLModel) -> None:
    """Checks the blend with Core ML at two sizes. Core ML only runs on macOS."""
    if sys.platform != "darwin":
        print("Core ML prediction check skipped (needs macOS)")
        return
    import numpy as np

    rng = np.random.default_rng(0)
    for height, width in ((64, 64), (128, 192)):
        img0 = rng.random((1, 3, height, width), dtype=np.float32)
        img1 = rng.random((1, 3, height, width), dtype=np.float32)
        t = np.array([0.25], dtype=np.float32)
        result = model.predict({"img0": img0, "img1": img1, "timestep": t})["output"]
        expected = img0 * 0.75 + img1 * 0.25
        error = float(np.abs(result - expected).max())
        print(f"Core ML blend at {height}x{width}: max error {error:.2e}")
        if result.shape != expected.shape or error > 1e-5:
            raise SystemExit("fixture prediction is wrong")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT, help="folder that receives TinyBlend.opencutmodel")
    args = parser.parse_args()

    destination = args.out / "TinyBlend.opencutmodel"
    model = build_model()
    verify(model)
    manifest = packlib.write_pack(
        destination,
        model,
        pack_id="tiny-blend",
        kind="frameInterpolation",
        name="Tiny Blend (test)",
        version="1.0.0",
        licence="MIT (test fixture)",
        licence_text=MIT_TEXT,
        source="https://github.com/fortmea/opencut-ios/tree/main/scripts/model-packs",
    )
    print(f"wrote {destination} ({manifest['sizeBytes']} bytes of model)")
    print(packlib.describe(destination / packlib.MODEL_NAME))


if __name__ == "__main__":
    main()

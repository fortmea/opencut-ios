#!/usr/bin/env python3
"""Builds the source-separation test fixtures used by the host tests (charter 2026-12-09, spec 057).

    python scripts/model-packs/make_separation_fixtures.py [--out app/OpenCutTests/Fixtures/ModelPacks]

Writes:
- `TinySeparator.opencutmodel/`: a real ML Program honouring the `sourceSeparation` I/O contract with
  `separation = {44100, nfft 256, hop 64, segment 4096, overlap 0.25, [drums, bass, other, vocals], cac}`:
  inputs spec [1, 4, 128, 64], wave [1, 2, 4096]; outputs spec_out [1, 16, 128, 64] = zeros for drums, bass, other and
  the input `spec` for vocals, wave_out [1, 8, 4096] = zeros. Built with the coremltools MIL builder (no PyTorch).
- `demucs-spec-golden.json`: a 1000-sample chirp and its spectrogram from the real demucs `HTDemucs._spec`
  (nfft 256, hop 64; bins x frames row-major), plus `inverse` = demucs `HTDemucs._ispec` of that spectrogram with
  length 1000 (demucs drops the Nyquist bin and the two outer frames on each side, so `inverse` equals `samples` only
  away from the first and last ~1.5 hops). Needs torch + demucs (`--skip-golden` to build only the pack).

Core ML cannot run on Linux; on macOS the pack's prediction is checked here, everywhere else by the iOS tests.
"""

from __future__ import annotations

import argparse
import json
import math
import sys
import types
from pathlib import Path

import coremltools as ct
import numpy as np
from coremltools.converters.mil import Builder as mb

sys.path.insert(0, str(Path(__file__).resolve().parent))
import packlib  # noqa: E402
from make_fixture import MIT_TEXT  # noqa: E402
from separation import hostdsp  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
DEFAULT_OUT = REPO / "app" / "OpenCutTests" / "Fixtures" / "ModelPacks"

SEPARATION = {"sampleRate": 44100, "nfft": 256, "hop": 64, "segment": 4096, "overlap": 0.25,
              "stems": ["drums", "bass", "other", "vocals"], "spectral": "cac"}
BINS = SEPARATION["nfft"] // 2
FRAMES = math.ceil(SEPARATION["segment"] / SEPARATION["hop"])
STEMS = len(SEPARATION["stems"])
VOCALS = SEPARATION["stems"].index("vocals")

GOLDEN_NFFT, GOLDEN_HOP, GOLDEN_LENGTH = 256, 64, 1000


def build_model() -> ct.models.MLModel:
    segment = SEPARATION["segment"]

    @mb.program(
        input_specs=[mb.TensorSpec(shape=(1, 4, BINS, FRAMES)), mb.TensorSpec(shape=(1, 2, segment))],
        opset_version=ct.target.iOS18,
    )
    def separator(spec, wave):
        silent_spec = mb.mul(x=spec, y=0.0)
        spec_parts = [silent_spec] * STEMS
        spec_parts[VOCALS] = spec
        silent_wave = mb.mul(x=wave, y=0.0)
        spec_out = mb.concat(values=spec_parts, axis=1, name="spec_out")
        wave_out = mb.concat(values=[silent_wave] * STEMS, axis=1, name="wave_out")
        return spec_out, wave_out

    model = ct.convert(
        separator,
        convert_to="mlprogram",
        minimum_deployment_target=ct.target.iOS18,
        compute_precision=ct.precision.FLOAT32,
        inputs=[
            ct.TensorType(name="spec", shape=(1, 4, BINS, FRAMES)),
            ct.TensorType(name="wave", shape=(1, 2, segment)),
        ],
    )
    model.short_description = "OpenCut test fixture: sourceSeparation contract; vocals = input spectrogram, the rest silent"
    model.author = "OpenCut"
    model.license = "MIT (test fixture)"
    model.input_description["spec"] = f"Normalised CaC spectrogram (L.re, L.im, R.re, R.im), [1, 4, {BINS}, {FRAMES}]"
    model.input_description["wave"] = f"Normalised chunk (L, R), [1, 2, {segment}]"
    model.output_description["spec_out"] = f"Per stem (drums, bass, other, vocals) spectrogram, [1, 16, {BINS}, {FRAMES}]"
    model.output_description["wave_out"] = f"Per stem (drums, bass, other, vocals) waveform, [1, 8, {segment}]"
    packlib.strip_volatile_metadata(model)
    return model


def numpy_predict(spec: np.ndarray, wave: np.ndarray):
    """What TinySeparator computes, for the host-pipeline self-check below."""
    spec_parts = [np.zeros_like(spec)] * STEMS
    spec_parts[VOCALS] = spec
    return np.concatenate(spec_parts, axis=1), np.zeros((1, 2 * STEMS, wave.shape[-1]))


def verify(model: ct.models.MLModel) -> None:
    """Checks the model with Core ML (macOS) and the host pipeline with the NumPy reference (everywhere)."""
    rng = np.random.default_rng(0)
    spec = rng.standard_normal((1, 4, BINS, FRAMES)).astype(np.float32)
    wave = rng.standard_normal((1, 2, SEPARATION["segment"])).astype(np.float32)
    if sys.platform == "darwin":
        out = model.predict({"spec": spec, "wave": wave})
        expected_spec, expected_wave = numpy_predict(spec, wave)
        spec_error = float(np.abs(out["spec_out"] - expected_spec).max())
        wave_error = float(np.abs(out["wave_out"] - expected_wave).max())
        print(f"Core ML TinySeparator: spec_out max error {spec_error:.2e}, wave_out max error {wave_error:.2e}")
        if out["spec_out"].shape != expected_spec.shape or out["wave_out"].shape != expected_wave.shape:
            raise SystemExit("fixture output shapes are wrong")
        if spec_error > 1e-6 or wave_error > 1e-6:
            raise SystemExit("fixture prediction is wrong")
    else:
        print("Core ML prediction check skipped (needs macOS)")

    # End to end with the host pipeline (what the app's tests assert): voice ~ mix, music ~ 0. demucs' _spec/_ispec
    # are not an exact round trip near each chunk's ends (outer frames and the Nyquist bin are dropped), so the error
    # concentrates there; print it so the Swift tests can pick tolerances.
    sr = SEPARATION["sampleRate"]
    length = 3 * SEPARATION["segment"] + 1000
    t = np.arange(length) / sr
    mix = np.stack([0.4 * np.sin(2 * np.pi * 440 * t) + 0.1 * np.sin(2 * np.pi * 3000 * t),
                    0.3 * np.sin(2 * np.pi * 660 * t + 0.5)])
    common = dict(nfft=SEPARATION["nfft"], hop=SEPARATION["hop"], segment=SEPARATION["segment"],
                  overlap=SEPARATION["overlap"])
    for padding in (False, True):
        stems = hostdsp.separate(numpy_predict, mix, demucs_padding=padding, **common)
        voice = stems[VOCALS]
        music = mix - voice
        edge = 2 * SEPARATION["hop"]
        label = "demucs padding" if padding else "zero padding"
        print(f"host pipeline ({label}): max |music| {np.abs(music).max():.4f}, "
              f"without the track's first/last {edge} samples {np.abs(music[:, edge:-edge]).max():.4f}, "
              f"SNR voice vs mix {hostdsp.snr_db(mix, voice):.1f} dB")


def chirp(length: int) -> np.ndarray:
    """0.5 * sin of a linear chirp from 200 Hz to 8 kHz at 44.1 kHz, rounded to Float32 and 7 significant digits."""
    sr = 44100
    t = np.arange(length) / sr
    duration = length / sr
    x = 0.5 * np.sin(2 * np.pi * (200 * t + (8000 - 200) * t * t / (2 * duration)))
    return np.array([float(f"{v:.7g}") for v in x.astype(np.float32)])


def rounded(values) -> list[float]:
    return [float(f"{v:.7g}") for v in np.asarray(values, dtype=np.float64).ravel()]


def build_golden() -> dict:
    import torch
    from demucs.htdemucs import HTDemucs

    samples = chirp(GOLDEN_LENGTH)
    # HTDemucs._spec / _ispec only read `hop_length` and `nfft` from the model: call the real code on a stand-in.
    model = types.SimpleNamespace(hop_length=GOLDEN_HOP, nfft=GOLDEN_NFFT)
    x = torch.from_numpy(samples)[None]  # float64
    z = HTDemucs._spec(model, x)[0]  # [bins, frames]
    inverse = HTDemucs._ispec(model, z[None], GOLDEN_LENGTH)[0]
    bins, frames = z.shape
    assert (bins, frames) == (GOLDEN_NFFT // 2, math.ceil(GOLDEN_LENGTH / GOLDEN_HOP))

    # Cross-check with the independent NumPy port of the contract.
    reference = hostdsp.spec_forward(samples, GOLDEN_NFFT, GOLDEN_HOP)
    forward_error = float(np.abs(reference - z.numpy()).max())
    inverse_error = float(np.abs(hostdsp.spec_inverse(reference, GOLDEN_NFFT, GOLDEN_HOP, GOLDEN_LENGTH) - inverse.numpy()).max())
    print(f"golden: demucs vs NumPy port, forward max error {forward_error:.1e}, inverse {inverse_error:.1e}")
    if forward_error > 1e-5 or inverse_error > 1e-5:
        raise SystemExit("NumPy port of _spec/_ispec disagrees with demucs")
    edge = 2 * GOLDEN_HOP
    round_trip = np.abs(inverse.numpy() - samples)
    print(f"golden: |inverse - samples| max {round_trip.max():.2e}, "
          f"in samples {edge}..<{GOLDEN_LENGTH - edge} {round_trip[edge:-edge].max():.2e}")

    return {
        "nfft": GOLDEN_NFFT,
        "hop": GOLDEN_HOP,
        "length": GOLDEN_LENGTH,
        "bins": bins,
        "frames": frames,
        "source": "demucs 4.0.1 HTDemucs._spec / _ispec (scripts/model-packs/make_separation_fixtures.py)",
        "samples": rounded(samples),
        "re": rounded(z.real.numpy()),
        "im": rounded(z.imag.numpy()),
        "inverse": rounded(inverse.numpy()),
    }


def compare_golden(fresh: dict, committed: dict) -> None:
    """The committed golden must still match the installed demucs (catches a demucs or torch change)."""
    for key in ("nfft", "hop", "length", "bins", "frames"):
        if fresh[key] != committed[key]:
            raise SystemExit(f"golden {key}: committed {committed[key]}, now {fresh[key]}")
    for key in ("samples", "re", "im", "inverse"):
        error = float(np.abs(np.array(fresh[key]) - np.array(committed[key])).max())
        print(f"golden {key}: max difference from the committed file {error:.1e}")
        if error > 1e-5:
            raise SystemExit(f"committed demucs-spec-golden.json is out of date ({key})")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT, help="folder that receives the fixtures")
    parser.add_argument("--skip-golden", action="store_true", help="do not write demucs-spec-golden.json (no torch)")
    parser.add_argument("--compare-golden", type=Path, help="committed demucs-spec-golden.json to compare with (CI)")
    args = parser.parse_args()

    destination = args.out / "TinySeparator.opencutmodel"
    model = build_model()
    verify(model)
    manifest = packlib.write_pack(
        destination,
        model,
        pack_id="tiny-separator",
        kind="sourceSeparation",
        name="Tiny Separator (test)",
        version="1.0.0",
        licence="MIT (test fixture)",
        licence_text=MIT_TEXT,
        source="https://github.com/fortmea/opencut-ios/tree/main/scripts/model-packs",
        extra={"separation": packlib.check_separation(SEPARATION)},
    )
    print(f"wrote {destination} ({manifest['sizeBytes']} bytes of model)")
    print(packlib.describe(destination / packlib.MODEL_NAME))

    if not args.skip_golden:
        golden = build_golden()
        path = args.out / "demucs-spec-golden.json"
        path.write_text(json.dumps(golden, separators=(",", ":")) + "\n", encoding="utf-8")
        print(f"wrote {path} ({path.stat().st_size} bytes)")
        if args.compare_golden:
            compare_golden(golden, json.loads(args.compare_golden.read_text(encoding="utf-8")))


if __name__ == "__main__":
    main()

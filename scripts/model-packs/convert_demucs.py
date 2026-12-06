#!/usr/bin/env python3
"""Converts the Demucs `htdemucs_ft` vocals specialist to Core ML and writes the `Demucs.opencutmodel` model pack.

    python scripts/model-packs/convert_demucs.py [--out build/model-packs] [--weights 04573f0d-f3cf25b2.th]
                                                  [--precision auto|fp16|fp32] [--random-init]

Runs on a maintainer's machine or in `.github/workflows/model-packs.yml`, never in the app. Steps:
1. reads the `htdemucs_ft` bag (demucs/remote/htdemucs_ft.yaml): four fine-tuned HTDemucs models, model i used only for
   source i (identity weight matrix). Picks the model whose weight row selects "vocals", downloads its weights from
   dl.fbaipublicfiles.com (unless --weights is given) and checks them as demucs does (SHA-256 prefix in the file name);
2. wraps it as `forward(spec, wave) -> (spec_out, wave_out)`: HTDemucs.forward between the input normalisation and
   `_mask`/`_ispec`, so STFT, iSTFT and the mean/std normalisation stay on the host (Swift, Float32; the statistics over
   ~2.75 M values overflow Float16). Fixed shapes [1, 4, 2048, 336] and [1, 2, 343980] (343980 = the training segment,
   so HTDemucs pads nothing);
3. checks in PyTorch that wrapper + the NumPy host reference (`separation/hostdsp.py`) reproduce HTDemucs.forward on one
   chunk and `demucs.apply.apply_model` on a whole test signal (SNR, must be > 40 dB);
4. converts with coremltools (ML Program, iOS 18+). `--precision fp16` computes in Float16 except normalisation-
   sensitive ops (layer/group norm statistics, softmax, reductions), `fp32` everything in Float32, `auto` (default)
   tries fp16 and falls back to fp32 when the Core ML check fails (the check only runs on macOS; on Linux `auto` = fp16);
5. on macOS compares Core ML with the PyTorch wrapper on one chunk (SNR per output and for the rebuilt vocals stem);
6. writes `Demucs.opencutmodel/` (manifest.json with the `separation` block, LICENSE.txt, Model.mlpackage).

`--random-init` skips the download and converts a randomly initialised HTDemucs with the htdemucs configuration
(for testing this script where dl.fbaipublicfiles.com is unreachable; never publish that pack).
"""

from __future__ import annotations

import argparse
import hashlib
import math
import shutil
import sys
import time
import urllib.request
from collections import Counter
from fractions import Fraction
from pathlib import Path

import coremltools as ct
import numpy as np
import torch
import torch.nn as nn
import yaml

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import packlib  # noqa: E402
from separation import hostdsp  # noqa: E402

import demucs  # noqa: E402
from demucs.apply import apply_model  # noqa: E402
from demucs.htdemucs import HTDemucs  # noqa: E402
from demucs.states import load_model  # noqa: E402

DEMUCS_VERSION = "4.0.1"
BAG = "htdemucs_ft"
ROOT_URL = "https://dl.fbaipublicfiles.com/demucs/"
SOURCE = "https://github.com/facebookresearch/demucs"
STEMS = ["drums", "bass", "other", "vocals"]
SEPARATION = {"sampleRate": 44100, "nfft": 4096, "hop": 1024, "segment": 343980, "overlap": 0.25,
              "stems": STEMS, "spectral": "cac"}
BINS = SEPARATION["nfft"] // 2
FRAMES = math.ceil(SEPARATION["segment"] / SEPARATION["hop"])
REFERENCE_SNR_DB = 40.0  # wrapper + host reference vs demucs, in PyTorch (Float32)
COREML_SNR_DB = 30.0  # Core ML vs the PyTorch wrapper, rebuilt vocals stem (see verify_coreml)


# ---------------------------------------------------------------------------------------------------------------------
# Weights

def vocals_specialist() -> tuple[str, str]:
    """(signature, file name) of the bag's model whose weight row selects only "vocals"."""
    remote = Path(demucs.__file__).resolve().parent / "remote"
    bag = yaml.safe_load((remote / f"{BAG}.yaml").read_text())
    vocals = STEMS.index("vocals")
    chosen = [sig for sig, row in zip(bag["models"], bag["weights"])
              if row[vocals] == 1 and sum(abs(w) for w in row) == 1]
    if len(chosen) != 1:
        raise SystemExit(f"{BAG}.yaml has no single vocals specialist: {bag}")
    signature = chosen[0]
    root = ""
    for line in (remote / "files.txt").read_text().splitlines():
        line = line.strip()
        if line.startswith("root:"):
            root = line.split(":", 1)[1].strip()
        elif line.startswith(signature + "-"):
            return signature, root + line
    raise SystemExit(f"{signature} is not listed in demucs/remote/files.txt")


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def check_weights(path: Path) -> str:
    """demucs names each file `<sig>-<first 8 hex of its SHA-256>.th` and checks that prefix; so do we."""
    expected = path.stem.split("-", 1)[1]
    actual = sha256(path)
    if not actual.startswith(expected):
        raise SystemExit(f"{path.name}: SHA-256 {actual} does not start with {expected}")
    return actual


def fetch_weights(cache: Path, relative: str) -> Path:
    cache.mkdir(parents=True, exist_ok=True)
    path = cache / relative.rsplit("/", 1)[-1]
    if path.exists():
        try:
            check_weights(path)
            return path
        except SystemExit:
            path.unlink()
    url = ROOT_URL + relative
    print(f"downloading {url}")
    partial = path.with_suffix(".part")
    urllib.request.urlretrieve(url, partial)
    partial.replace(path)
    return path


def load_vocals_model(weights: Path) -> HTDemucs:
    # A demucs package pickles the model class, its arguments (a Fraction among them) and the state, so it needs
    # weights_only=False, which torch >= 2.6 no longer defaults to (demucs 4.0.1's own loader predates that). The file
    # is checked against its SHA-256 prefix before this.
    package = torch.load(weights, map_location="cpu", weights_only=False)
    model = load_model(package)
    if not isinstance(model, HTDemucs):
        raise SystemExit(f"{weights.name} is a {type(model).__name__}, not HTDemucs")
    return model


def random_model() -> HTDemucs:
    """HTDemucs with the htdemucs/htdemucs_ft configuration (as printed from the released packages), random weights."""
    torch.manual_seed(0)
    return HTDemucs(sources=STEMS, segment=Fraction(39, 5), dconv_mode=3, bottom_channels=512)


def check_configuration(model: HTDemucs) -> None:
    segment = int(model.segment * model.samplerate)
    actual = {"sampleRate": model.samplerate, "nfft": model.nfft, "hop": model.hop_length, "segment": segment,
              "stems": list(model.sources), "cac": model.cac, "use_train_segment": model.use_train_segment,
              "audio_channels": model.audio_channels}
    expected = {"sampleRate": SEPARATION["sampleRate"], "nfft": SEPARATION["nfft"], "hop": SEPARATION["hop"],
                "segment": SEPARATION["segment"], "stems": STEMS, "cac": True, "use_train_segment": True,
                "audio_channels": 2}
    if actual != expected:
        raise SystemExit(f"unexpected model configuration: {actual}, expected {expected}")


# ---------------------------------------------------------------------------------------------------------------------
# Wrapper

class SeparationCore(nn.Module):
    """HTDemucs.forward between the input normalisation and `_mask`/`_ispec` (demucs 4.0.1, htdemucs.py).

    spec: [1, 4, 2048, 336] normalised CaC spectrogram (L.re, L.im, R.re, R.im); wave: [1, 2, 343980] normalised chunk.
    Returns spec_out [1, 4 * S, 2048, 336] (per stem L.re, L.im, R.re, R.im) and wave_out [1, 2 * S, 343980] (per stem
    L, R), both still normalised: the host multiplies by std and adds mean, as HTDemucs.forward does after the decoder.
    """

    def __init__(self, model: HTDemucs):
        super().__init__()
        self.model = model

    def forward(self, spec, wave):
        m = self.model
        x = spec
        xt = wave
        saved = []
        saved_t = []
        lengths = []
        lengths_t = []
        for idx, encode in enumerate(m.encoder):
            lengths.append(x.shape[-1])
            inject = None
            if idx < len(m.tencoder):
                lengths_t.append(xt.shape[-1])
                tenc = m.tencoder[idx]
                xt = tenc(xt)
                if not tenc.empty:
                    saved_t.append(xt)
                else:
                    inject = xt
            x = encode(x, inject)
            if idx == 0 and m.freq_emb is not None:
                frs = torch.arange(x.shape[-2], device=x.device)
                # demucs expands the embedding to x's shape; broadcasting gives the same sum and keeps the folded
                # constant at C x F values instead of C x F x T (16 MB of weights in Float16).
                emb = m.freq_emb(frs).t()[None, :, :, None]
                x = x + m.freq_emb_scale * emb
            saved.append(x)
        if m.crosstransformer:
            if m.bottom_channels:
                b, c, f, t = x.shape
                x = x.reshape(b, c, f * t)
                x = m.channel_upsampler(x)
                x = x.reshape(b, -1, f, t)
                xt = m.channel_upsampler_t(xt)
            x, xt = m.crosstransformer(x, xt)
            if m.bottom_channels:
                b, c, f, t = x.shape
                x = x.reshape(b, c, f * t)
                x = m.channel_downsampler(x)
                x = x.reshape(b, -1, f, t)
                xt = m.channel_downsampler_t(xt)
        for idx, decode in enumerate(m.decoder):
            skip = saved.pop(-1)
            x, pre = decode(x, skip, lengths.pop(-1))
            offset = m.depth - len(m.tdecoder)
            if idx >= offset:
                tdec = m.tdecoder[idx - offset]
                length_t = lengths_t.pop(-1)
                if tdec.empty:
                    pre = pre[:, :, 0]
                    xt, _ = tdec(pre, None, length_t)
                else:
                    skip = saved_t.pop(-1)
                    xt, _ = tdec(xt, skip, length_t)
        assert not saved and not saved_t and not lengths_t
        return x, xt


def torch_predict(core: nn.Module):
    def predict(spec: np.ndarray, wave: np.ndarray):
        with torch.no_grad():
            spec_out, wave_out = core(torch.from_numpy(spec.astype(np.float32)), torch.from_numpy(wave.astype(np.float32)))
        return spec_out.numpy(), wave_out.numpy()
    return predict


def test_signal(length: int, seed: int = 0) -> np.ndarray:
    """Deterministic stereo "song": a sung-like vibrato melody, a bass line, chords, hi-hat noise bursts and kicks."""
    rng = np.random.default_rng(seed)
    sr = SEPARATION["sampleRate"]
    t = np.arange(length) / sr
    beat = 60 / 110
    melody_hz = 220 * 2 ** (np.array([0, 2, 4, 7, 9, 7, 4, 2]) / 12)
    note = melody_hz[(t // beat).astype(int) % len(melody_hz)]
    phase = 2 * np.pi * np.cumsum(note * (1 + 0.01 * np.sin(2 * np.pi * 5.5 * t))) / sr
    voice = sum(np.sin(k * phase) / k ** 1.5 for k in range(1, 9)) * (0.6 + 0.4 * np.sin(np.pi * t / beat) ** 2)
    bass = 0.5 * np.sin(2 * np.pi * 55 * 2 ** (((t // (2 * beat)) % 4) * 5 / 12) * t)
    chords = 0.15 * sum(np.sin(2 * np.pi * f * t) for f in (261.6, 329.6, 392.0))
    hats = 0.2 * rng.standard_normal(length) * (np.mod(t, beat / 2) < 0.03)
    kicks = 0.8 * np.sin(2 * np.pi * 60 * np.mod(t, beat)) * np.exp(-np.mod(t, beat) * 30)
    left = 0.35 * voice + bass + chords * 1.1 + hats + kicks
    right = 0.35 * voice + bass + chords * 0.9 + np.roll(hats, 50) + kicks
    return (0.3 * np.stack([left, right])).astype(np.float32)


def check_reference(model: HTDemucs, core: nn.Module) -> dict:
    """Wrapper + host reference vs demucs in PyTorch. Returns the measured SNRs (dB)."""
    model.eval()
    segment = SEPARATION["segment"]
    nfft, hop = SEPARATION["nfft"], SEPARATION["hop"]
    vocals = STEMS.index("vocals")
    results = {}

    # One chunk: HTDemucs.forward vs host STFT + wrapper + host iSTFT.
    chunk = test_signal(segment, seed=1)
    with torch.no_grad():
        expected = model(torch.from_numpy(chunk)[None])[0].numpy()
    actual = hostdsp.separate_chunk(torch_predict(core), chunk.astype(np.float64), nfft, hop)
    for s, stem in enumerate(STEMS):
        results[f"chunk {stem}"] = hostdsp.snr_db(expected[s], actual[s])

    # Whole track: demucs `separate` (track normalisation + apply_model, no shifts) vs the host pipeline.
    length = 2 * segment + 123457  # four chunks, the last two short
    wav = torch.from_numpy(test_signal(length, seed=2))
    ref = wav.mean(0)
    normalised = (wav - ref.mean()) / ref.std()
    start = time.time()
    with torch.no_grad():
        sources = apply_model(model, normalised[None], shifts=0, split=True, overlap=SEPARATION["overlap"])[0]
    sources = (sources * ref.std() + ref.mean()).numpy()
    print(f"apply_model on {length / 44100:.1f} s: {time.time() - start:.1f} s")
    for padding in (True, False):
        estimate = hostdsp.separate(torch_predict(core), wav.numpy(), nfft=nfft, hop=hop, segment=segment,
                                    overlap=SEPARATION["overlap"], demucs_padding=padding)
        label = "demucs padding" if padding else "zero padding (charter)"
        results[f"track vocals, {label}"] = hostdsp.snr_db(sources[vocals], estimate[vocals])
        if not padding:
            # Up to the first chunk shorter than `segment`, both pipelines run the model on the same windows.
            first_short = min(s for s in hostdsp.chunk_starts(length, segment, SEPARATION["overlap"])
                              if s + segment > length)
            results["track vocals, zero padding, before the first short chunk"] = hostdsp.snr_db(
                sources[vocals][..., :first_short], estimate[vocals][..., :first_short])
    for key, value in results.items():
        print(f"PyTorch reference, {key}: SNR {value:.1f} dB")
    for key in [k for k in results if k.startswith("chunk") or "demucs padding" in k]:
        if results[key] < REFERENCE_SNR_DB:
            raise SystemExit(f"wrapper + host reference differ from demucs: {key} {results[key]:.1f} dB")
    return results


# ---------------------------------------------------------------------------------------------------------------------
# Conversion

def trace(core: nn.Module) -> torch.jit.ScriptModule:
    torch.manual_seed(1)
    spec = torch.randn(1, 4, BINS, FRAMES)
    wave = torch.randn(1, 2, SEPARATION["segment"])
    # nn.MultiheadAttention's inference fast path traces into `_native_multi_head_attention`, which coremltools cannot
    # convert; the regular path gives matmul + softmax.
    torch.backends.mha.set_fastpath_enabled(False)
    with torch.no_grad():
        traced = torch.jit.trace(core, (spec, wave), check_trace=False)
        expected = core(spec, wave)
        actual = traced(spec, wave)
    difference = max((a - e).abs().max().item() for a, e in zip(actual, expected))
    print(f"traced vs eager: max abs difference {difference:.2e}")
    if difference > 1e-3:
        raise SystemExit("the traced graph differs from the eager wrapper")
    return traced


# Ops kept in Float32 in the fp16 build: the norms (LayerNorm, and GroupNorm, which converts to reduce_mean / sub /
# square / sqrt / real_div), the attention (scaled_dot_product_attention holds the softmax) and the ops that build them.
# Everything else (convolutions, linear layers, GELU, GLU) runs in Float16.
FLOAT32_OPS = {
    "layer_norm", "instance_norm", "batch_norm", "l2_norm", "local_response_norm",
    "softmax", "scaled_dot_product_attention",
    "reduce_mean", "reduce_sum", "reduce_l2_norm", "reduce_sum_square", "reduce_log_sum_exp",
    "square", "rsqrt", "sqrt", "pow", "real_div", "inverse", "exp", "log",
}
# Elementwise ops that are part of a normalisation when one of their inputs is a statistic (x - mean, var + eps, ...).
STATISTIC_PRODUCERS = {"reduce_mean", "reduce_sum", "square", "sqrt", "rsqrt", "pow"}


def keeps_float32(op) -> bool:
    if op.op_type in FLOAT32_OPS:
        return True
    if op.op_type in {"sub", "add", "mul"}:
        for value in op.inputs.values():
            for var in value if isinstance(value, (list, tuple)) else (value,):
                producer = getattr(var, "op", None)
                if producer is not None and producer.op_type in STATISTIC_PRODUCERS:
                    return True
    return False


def patch_coremltools_cast() -> None:
    """coremltools 9.0 converts `aten::Int` of a constant 1-element tensor with `int(array)`, which NumPy >= 2.5 refuses
    for arrays of 1 dimension ("only 0-dimensional arrays can be converted to Python scalars"). HTDemucs' shape
    arithmetic (time-branch padding, einops) traces into such nodes; fold them with `.item()` instead."""
    from coremltools.converters.mil import Builder as mb
    from coremltools.converters.mil.frontend.torch import ops

    original = ops._cast
    if getattr(original, "opencut_patched", False):
        return

    def cast(context, node, dtype, dtype_name):
        x = ops._get_inputs(context, node, expected=1)[0]
        if x.can_be_folded_to_const() and isinstance(x.val, np.ndarray) and x.val.ndim > 0 and x.val.size == 1:
            context.add(mb.const(val=dtype(x.val.item()), name=node.name), node.name)
            return
        original(context, node, dtype, dtype_name)

    cast.opencut_patched = True
    ops._cast = cast


def convert(traced: torch.jit.ScriptModule, precision: str) -> ct.models.MLModel:
    patch_coremltools_cast()
    kept: Counter = Counter()

    def selector(op) -> bool:
        if keeps_float32(op):
            kept[op.op_type] += 1
            return False
        return True

    if precision == "fp16":
        compute_precision = ct.transform.FP16ComputePrecision(op_selector=selector)
    else:
        compute_precision = ct.precision.FLOAT32
    model = ct.convert(
        traced,
        source="pytorch",
        convert_to="mlprogram",
        minimum_deployment_target=ct.target.iOS18,
        compute_precision=compute_precision,
        inputs=[
            ct.TensorType(name="spec", shape=(1, 4, BINS, FRAMES), dtype=np.float32),
            ct.TensorType(name="wave", shape=(1, 2, SEPARATION["segment"]), dtype=np.float32),
        ],
        outputs=[ct.TensorType(name="spec_out", dtype=np.float32), ct.TensorType(name="wave_out", dtype=np.float32)],
        skip_model_load=True,  # loaded by verify_coreml with the app's compute units (no ANE compile here)
    )
    model.short_description = (
        "Demucs v4 (HTDemucs, htdemucs_ft vocals specialist, MIT) source separation core. STFT, iSTFT and the input "
        f"normalisation run on the host (OpenCut sourceSeparation contract). Compute precision: {precision}."
    )
    model.author = "Meta Platforms (Demucs); Core ML conversion: OpenCut"
    model.license = "MIT"
    model.version = DEMUCS_VERSION
    model.input_description["spec"] = "Normalised CaC spectrogram of the chunk (L.re, L.im, R.re, R.im), [1, 4, 2048, 336]"
    model.input_description["wave"] = "Normalised chunk (L, R), [1, 2, 343980] at 44.1 kHz"
    model.output_description["spec_out"] = "Normalised spectrogram per stem (drums, bass, other, vocals), [1, 16, 2048, 336]"
    model.output_description["wave_out"] = "Normalised waveform per stem (drums, bass, other, vocals), [1, 8, 343980]"
    packlib.strip_volatile_metadata(model)
    if kept:
        print(f"ops kept in Float32: {dict(sorted(kept.items()))}")
    return model


def verify_coreml(mlmodel: ct.models.MLModel, core: nn.Module, workdir: Path) -> dict | None:
    """Core ML (CPU and GPU, the app's default) vs the PyTorch wrapper on one chunk of the test signal. macOS only.

    Returns SNRs in dB per output and for the rebuilt vocals stem; None on other systems."""
    if sys.platform != "darwin":
        print("Core ML prediction check skipped (needs macOS)")
        return None
    nfft, hop, segment = SEPARATION["nfft"], SEPARATION["hop"], SEPARATION["segment"]
    path = workdir / "check.mlpackage"
    mlmodel.save(str(path))
    model = ct.models.MLModel(str(path), compute_units=ct.ComputeUnit.CPU_AND_GPU)
    chunk = test_signal(segment, seed=3).astype(np.float64)
    spec, wave, stats, stats_t = hostdsp.model_inputs(chunk, nfft, hop)
    expected_spec, expected_wave = torch_predict(core)(spec, wave)
    feed = {"spec": spec.astype(np.float32), "wave": wave.astype(np.float32)}
    model.predict(feed)  # warm up (first prediction compiles for the device)
    start = time.time()
    out = model.predict(feed)
    elapsed = time.time() - start
    spec_out = np.asarray(out["spec_out"], dtype=np.float32).reshape(expected_spec.shape)
    wave_out = np.asarray(out["wave_out"], dtype=np.float32).reshape(expected_wave.shape)
    vocals = STEMS.index("vocals")
    expected_stems = hostdsp.model_outputs(expected_spec, expected_wave, stats, stats_t, nfft, hop, segment)
    stems = hostdsp.model_outputs(spec_out, wave_out, stats, stats_t, nfft, hop, segment)
    results = {
        "spec_out": hostdsp.snr_db(expected_spec, spec_out),
        "wave_out": hostdsp.snr_db(expected_wave, wave_out),
        "vocals stem": hostdsp.snr_db(expected_stems[vocals], stems[vocals]),
        "seconds per chunk": elapsed,
    }
    for key, value in results.items():
        unit = "s" if key.startswith("seconds") else "dB SNR"
        print(f"Core ML vs PyTorch, {key}: {value:.2f} {unit}")
    if not np.isfinite(spec_out).all() or not np.isfinite(wave_out).all():
        results["vocals stem"] = -math.inf
        print("Core ML output has NaN or infinite values")
    del model
    shutil.rmtree(path, ignore_errors=True)
    return results


def licence_text(weights_name: str, weights_sha: str, signature: str) -> str:
    parts = [
        "Demucs (voz) model pack for OpenCut",
        "",
        f"Model and weights: Demucs v4 (Hybrid Transformer Demucs), {SOURCE}",
        f"Bag `{BAG}`, sub-model {signature}: the fine-tuned vocals specialist (the bag uses it for vocals only).",
        "Demucs is released under the MIT licence (README: \"Demucs is released under the MIT license as found in the",
        "LICENSE file\"); the weights are distributed by the same project and carry no separate terms.",
        f"Weights file: {ROOT_URL}hybrid_transformer/{weights_name}",
        f"SHA-256: {weights_sha}",
        "",
        "Training data (provenance, per the Demucs README): the MUSDB18-HQ dataset plus an extra training set of",
        "800 songs (not public). MUSDB18-HQ is distributed for research use; the Demucs authors place no use restriction",
        "on the trained weights.",
        "",
        "Converted to Core ML by OpenCut (scripts/model-packs/convert_demucs.py): STFT, iSTFT and normalisation run in",
        "the app; the model keeps the network between them.",
        "",
        "=" * 72,
        "Demucs",
        "=" * 72,
        (HERE / "separation" / "LICENSE-demucs.txt").read_text(encoding="utf-8").strip(),
    ]
    return "\n".join(parts)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", type=Path, default=Path("build/model-packs"), help="folder that receives Demucs.opencutmodel")
    parser.add_argument("--weights", type=Path, help="local 04573f0d-*.th (checked like demucs does)")
    parser.add_argument("--cache", type=Path, default=Path("build/model-packs/cache"), help="download folder")
    parser.add_argument("--precision", choices=["auto", "fp16", "fp32"], default="auto")
    parser.add_argument("--random-init", action="store_true", help="random weights (tests only, never publish)")
    parser.add_argument("--skip-reference", action="store_true", help="skip the PyTorch reference check (slow on CPU)")
    args = parser.parse_args()

    signature, relative = vocals_specialist()
    if args.random_init:
        model = random_model()
        weights_name, weights_sha = "(random initialisation: test build)", "-"
    else:
        weights = args.weights or fetch_weights(args.cache, relative)
        if weights.name != relative.rsplit("/", 1)[-1]:
            raise SystemExit(f"expected {relative.rsplit('/', 1)[-1]} (the {BAG} vocals specialist), got {weights.name}")
        weights_sha = check_weights(weights)
        weights_name = weights.name
        print(f"{weights_name}: SHA-256 {weights_sha}")
        model = load_vocals_model(weights)
    model.eval()
    check_configuration(model)
    parameters = sum(p.numel() for p in model.parameters())
    print(f"{BAG} vocals specialist {signature}: {parameters / 1e6:.1f} M parameters")

    core = SeparationCore(model).eval()
    if not args.skip_reference:
        check_reference(model, core)
    traced = trace(core)

    args.out.mkdir(parents=True, exist_ok=True)
    precisions = ["fp16", "fp32"] if args.precision == "auto" else [args.precision]
    mlmodel = None
    for precision in precisions:
        start = time.time()
        mlmodel = convert(traced, precision)
        print(f"converted ({precision}) in {time.time() - start:.0f} s")
        results = verify_coreml(mlmodel, core, args.out)
        if results is None or results["vocals stem"] >= COREML_SNR_DB:
            break
        print(f"{precision}: vocals stem SNR {results['vocals stem']:.1f} dB < {COREML_SNR_DB} dB")
        mlmodel = None
    if mlmodel is None:
        raise SystemExit("Core ML output differs too much from PyTorch")

    destination = args.out / "Demucs.opencutmodel"
    manifest = packlib.write_pack(
        destination,
        mlmodel,
        pack_id="htdemucs-ft-vocals",
        kind="sourceSeparation",
        name="Demucs (voz)",
        version=DEMUCS_VERSION,
        licence="MIT",
        licence_text=licence_text(weights_name, weights_sha, signature),
        source=SOURCE,
        extra={"separation": packlib.check_separation(SEPARATION)},
    )
    print(f"wrote {destination} ({manifest['sizeBytes']} bytes of model)")
    print(packlib.describe(destination / packlib.MODEL_NAME))


if __name__ == "__main__":
    main()

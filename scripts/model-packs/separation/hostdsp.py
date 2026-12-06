"""NumPy reference of the host side of the `sourceSeparation` contract (charter 2026-12-09).

This is what the app does in Swift around the Core ML model (`DemucsSpectrogram`, `SeparationMath`, `SourceSeparator`),
written without PyTorch so that it is an independent check of the contract:

- `spec_forward` / `spec_inverse`: exact ports of demucs `HTDemucs._spec` / `_ispec` (reflect padding by 3/4 hop plus the
  remainder, `torch.stft(center=True, normalized=True)` with a periodic Hann window, last bin dropped, frames 2...2+le).
- `mean_std`: mean and unbiased standard deviation (torch.std).
- `chunk_starts`, `weights`: demucs `apply_model` chunking (stride `int((1 - overlap) * segment)`, triangular weights).
- `separate`: the whole track pipeline (track normalisation, chunks, model, overlap-add) with a `predict` callable that
  takes and returns the normalised model tensors (`spec`, `wave` -> `spec_out`, `wave_out`).

Float64 throughout; the Swift port works in Float32.
"""

from __future__ import annotations

import math
from typing import Callable

import numpy as np


def hann_periodic(n: int) -> np.ndarray:
    return 0.5 - 0.5 * np.cos(2.0 * np.pi * np.arange(n) / n)


def spec_forward(samples: np.ndarray, nfft: int, hop: int) -> np.ndarray:
    """One channel of `length` samples -> complex [nfft / 2, ceil(length / hop)]."""
    assert hop == nfft // 4, "demucs requires hop == nfft / 4"
    x = np.asarray(samples, dtype=np.float64)
    length = x.shape[-1]
    le = int(math.ceil(length / hop))
    pad = hop // 2 * 3
    x = np.pad(x, (pad, pad + le * hop - length), mode="reflect")
    # torch.stft(center=True, pad_mode="reflect")
    x = np.pad(x, (nfft // 2, nfft // 2), mode="reflect")
    frames = 1 + (x.shape[-1] - nfft) // hop
    assert frames == le + 4, (frames, le)
    window = hann_periodic(nfft)
    index = np.arange(nfft)[None, :] + hop * np.arange(frames)[:, None]
    spectrum = np.fft.rfft(x[index] * window, axis=-1) / math.sqrt(nfft)  # [frames, nfft / 2 + 1], normalized=True
    return spectrum[2:2 + le, :-1].T.copy()  # [bins, le]


def spec_inverse(z: np.ndarray, nfft: int, hop: int, length: int) -> np.ndarray:
    """Inverse of `spec_forward`: complex [nfft / 2, frames] -> `length` samples."""
    bins, le = z.shape
    assert bins == nfft // 2
    full = np.zeros((le + 4, bins + 1), dtype=np.complex128)
    full[2:2 + le, :bins] = z.T
    window = hann_periodic(nfft)
    frames = np.fft.irfft(full * math.sqrt(nfft), n=nfft, axis=-1) * window  # normalized=True
    total = nfft + hop * (le + 3)
    signal = np.zeros(total)
    envelope = np.zeros(total)
    for t in range(le + 4):
        signal[t * hop:t * hop + nfft] += frames[t]
        envelope[t * hop:t * hop + nfft] += window ** 2
    pad = hop // 2 * 3
    padded_length = hop * int(math.ceil(length / hop)) + 2 * pad
    start = nfft // 2  # center=True
    signal = signal[start:start + padded_length] / envelope[start:start + padded_length]
    return signal[pad:pad + length]


def mean_std(values: np.ndarray) -> tuple[float, float]:
    values = np.asarray(values, dtype=np.float64)
    return float(values.mean()), float(values.std(ddof=1))


def chunk_starts(length: int, segment: int, overlap: float) -> list[int]:
    stride = int((1 - overlap) * segment)
    return list(range(0, length, stride))


def weights(segment: int) -> np.ndarray:
    w = np.concatenate([np.arange(1, segment // 2 + 1), np.arange(segment - segment // 2, 0, -1)]).astype(np.float64)
    return w / w.max()


def model_inputs(chunk: np.ndarray, nfft: int, hop: int) -> tuple[np.ndarray, np.ndarray, tuple[float, float], tuple[float, float]]:
    """chunk [2, segment] -> (spec [1, 4, bins, frames], wave [1, 2, segment], (mean, std), (meant, stdt))."""
    channels = []
    for c in range(chunk.shape[0]):
        z = spec_forward(chunk[c], nfft, hop)
        channels += [z.real, z.imag]
    spec = np.stack(channels)[None]
    mean, std = mean_std(spec)
    spec = (spec - mean) / (1e-5 + std)
    meant, stdt = mean_std(chunk)
    wave = ((chunk - meant) / (1e-5 + stdt))[None]
    return spec, wave, (mean, std), (meant, stdt)


def model_outputs(spec_out: np.ndarray, wave_out: np.ndarray, stats, stats_t, nfft: int, hop: int, segment: int) -> np.ndarray:
    """Model outputs -> stems [S, 2, segment] (inverse spectrogram + waveform branch)."""
    mean, std = stats
    meant, stdt = stats_t
    spec_out = np.asarray(spec_out, dtype=np.float64)[0] * std + mean
    wave_out = np.asarray(wave_out, dtype=np.float64)[0] * stdt + meant
    stems = spec_out.shape[0] // 4
    result = np.zeros((stems, 2, segment))
    for s in range(stems):
        for c in range(2):
            z = spec_out[4 * s + 2 * c] + 1j * spec_out[4 * s + 2 * c + 1]
            result[s, c] = spec_inverse(z, nfft, hop, segment) + wave_out[2 * s + c]
    return result


Predict = Callable[[np.ndarray, np.ndarray], tuple[np.ndarray, np.ndarray]]


def separate_chunk(predict: Predict, chunk: np.ndarray, nfft: int, hop: int) -> np.ndarray:
    spec, wave, stats, stats_t = model_inputs(chunk, nfft, hop)
    spec_out, wave_out = predict(spec, wave)
    return model_outputs(spec_out, wave_out, stats, stats_t, nfft, hop, chunk.shape[-1])


def separate(predict: Predict, wav: np.ndarray, *, nfft: int, hop: int, segment: int, overlap: float,
             demucs_padding: bool = False) -> np.ndarray:
    """Whole track [2, length] -> stems [S, 2, length].

    `demucs_padding=False` is the charter rule (a short last chunk is zero-padded on the right). `True` copies demucs
    `TensorChunk.padded`: the window is centred on the short chunk and filled with the neighbouring samples of the track
    (zeros only past the track's ends), then the output is centre-trimmed."""
    wav = np.asarray(wav, dtype=np.float64)
    length = wav.shape[-1]
    ref = wav.mean(axis=0)
    ref_mean, ref_std = float(ref.mean()), float(ref.std(ddof=1))
    wav = (wav - ref_mean) / ref_std
    w = weights(segment)
    out = None
    total = np.zeros(length)
    for start in chunk_starts(length, segment, overlap):
        chunk_length = min(segment, length - start)
        if demucs_padding:
            delta = segment - chunk_length
            window_start = start - delta // 2
        else:
            window_start = start
        window = np.zeros((2, segment))
        lo, hi = max(0, window_start), min(length, window_start + segment)
        window[:, lo - window_start:hi - window_start] = wav[:, lo:hi]
        stems = separate_chunk(predict, window, nfft, hop)
        offset = start - window_start
        stems = stems[..., offset:offset + chunk_length]
        if out is None:
            out = np.zeros((stems.shape[0], 2, length))
        out[..., start:start + chunk_length] += w[:chunk_length] * stems
        total[start:start + chunk_length] += w[:chunk_length]
    assert out is not None and total.min() > 0
    return out / total * ref_std + ref_mean


def snr_db(reference: np.ndarray, estimate: np.ndarray) -> float:
    reference = np.asarray(reference, dtype=np.float64)
    noise = np.asarray(estimate, dtype=np.float64) - reference
    return float(10 * np.log10((reference ** 2).sum() / max((noise ** 2).sum(), 1e-30)))

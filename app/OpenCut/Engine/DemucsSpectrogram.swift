import Accelerate
import Foundation

/// The spectrogram of HTDemucs, ported line by line from demucs (MIT, `facebookresearch/demucs`, branch `main`):
/// `htdemucs.py` `HTDemucs._spec` / `_ispec`, `spec.py` `spectro` / `ispectro` (`torch.stft` / `torch.istft`) and
/// `hdemucs.py` `pad1d`. Float32 with vDSP real FFTs; see `specs/055-separation-packs/spec.md`.
///
/// Layout: one channel, `bins = nfft / 2` rows (the Nyquist bin is dropped) × `frames = ceil(length / hop)` columns,
/// row-major (`index = bin * frames + frame`), real and imaginary parts in separate arrays.
///
/// A plain value: the window and the FFT setup are made once and only read afterwards, so one instance can serve
/// several threads.
struct DemucsSpectrogram: Sendable {
    let nfft: Int
    let hop: Int
    /// `torch.hann_window(nfft)`: periodic Hann, `0.5 − 0.5 cos(2πn / nfft)`.
    let window: [Float]
    private let fft: RealFFT

    init(nfft: Int, hop: Int) {
        precondition(nfft >= 4 && nfft & (nfft - 1) == 0, "nfft must be a power of two")
        // `_spec` needs the reflect padding (hop // 2 * 3) to cover half a hop on each side of the kept frames.
        precondition(hop >= 2 && hop <= nfft && nfft % hop == 0, "hop must divide nfft")
        self.nfft = nfft
        self.hop = hop
        window = (0..<nfft).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(nfft))) }
        fft = RealFFT(size: nfft)
    }

    /// Frequency bins per frame (`_spec` drops the last of the `nfft / 2 + 1` one-sided bins).
    var bins: Int { nfft / 2 }

    /// Frames for `length` samples: `le = int(math.ceil(x.shape[-1] / hl))` (`htdemucs.py` `_spec`).
    func frames(length: Int) -> Int { (length + hop - 1) / hop }

    /// One channel of `length` samples → bins × frames complex values, row-major (index = bin * frames + frame).
    func forward(_ samples: [Float]) -> (re: [Float], im: [Float]) {
        let length = samples.count
        guard length > 0 else { return ([], []) }
        // htdemucs.py _spec: `le = int(math.ceil(x.shape[-1] / hl))`, `pad = hl // 2 * 3`,
        // `x = pad1d(x, (pad, pad + le * hl - x.shape[-1]), mode="reflect")`.
        let frames = self.frames(length: length)
        let pad = hop / 2 * 3
        let padded = Self.pad1dReflect(samples, left: pad, right: pad + frames * hop - length)
        // spec.py spectro → torch.stft(center=True, pad_mode='reflect'): the signal is reflect-padded by n_fft // 2
        // on both sides; frame t covers centred[t * hop ..< t * hop + nfft].
        let half = nfft / 2
        let centred = Self.reflectPad(padded, left: half, right: half)
        let bins = self.bins
        var re = [Float](repeating: 0, count: bins * frames)
        var im = [Float](repeating: 0, count: bins * frames)
        // torch.stft(normalized=True) multiplies by n_fft ** -0.5; vDSP's forward real FFT returns 2 × the DFT.
        let scale = Float(0.5 / Double(nfft).squareRoot())
        var even = [Float](repeating: 0, count: half)
        var odd = [Float](repeating: 0, count: half)
        for frame in 0..<frames {
            // htdemucs.py _spec: `z = z[..., 2: 2 + le]` keeps torch frames 2 ..< 2 + le (the others are never computed).
            let start = (frame + 2) * hop
            // window=th.hann_window(n_fft), win_length=n_fft: the whole frame is windowed. vDSP's packed real input:
            // even samples in the real part, odd samples in the imaginary part.
            for k in 0..<half {
                even[k] = centred[start + 2 * k] * window[2 * k]
                odd[k] = centred[start + 2 * k + 1] * window[2 * k + 1]
            }
            fft.transform(real: &even, imaginary: &odd, inverse: false)
            // Packed output: even[0] = DC, odd[0] = Nyquist (dropped: `spectro(x, nfft, hl)[..., :-1, :]`),
            // even[k] + i odd[k] = bin k for 1 ≤ k < nfft / 2. torch.stft uses e^(−2πikn/N), as vDSP does.
            re[frame] = even[0] * scale
            im[frame] = 0
            for k in 1..<bins {
                re[k * frames + frame] = even[k] * scale
                im[k * frames + frame] = odd[k] * scale
            }
        }
        return (re, im)
    }

    /// Inverse of `forward`: bins × frames → `length` samples.
    func inverse(re: [Float], im: [Float], length: Int) -> [Float] {
        let bins = self.bins
        precondition(re.count == im.count && re.count % bins == 0, "re and im must be bins × frames")
        guard length > 0 else { return [] }
        let frames = re.count / bins
        // htdemucs.py _ispec: `z = F.pad(z, (0, 0, 0, 1))` adds a zero Nyquist bin, `z = F.pad(z, (2, 2))` two zero
        // frames on each side, so torch.istft sees frames + 4 frames; input frame f is torch frame f + 2.
        let torchFrames = frames + 4
        // `pad = hl // 2 * 3`, `le = hl * int(math.ceil(length / hl)) + 2 * pad`, `x = ispectro(z, hl, length=le)`.
        let pad = hop / 2 * 3
        let requested = hop * ((length + hop - 1) / hop) + 2 * pad
        // torch.istft: overlap-add of every windowed frame, and the envelope Σ window² at the same places
        // (`window_envelop`), over `n_fft + hop * (n_frames - 1)` samples.
        let total = nfft + hop * (torchFrames - 1)
        var sum = [Float](repeating: 0, count: total)
        var envelope = [Float](repeating: 0, count: total)
        let squared = window.map { $0 * $0 }
        for frame in 0..<torchFrames {
            let start = frame * hop
            for n in 0..<nfft { envelope[start + n] += squared[n] }
        }
        // torch.istft(normalized=True) multiplies the spectrum by sqrt(n_fft), then irfft divides by n_fft; vDSP's
        // inverse real FFT returns n_fft × that irfft, so the frame is scaled by 1 / sqrt(n_fft) in all.
        let scale = Float(1 / Double(nfft).squareRoot())
        let half = nfft / 2
        var even = [Float](repeating: 0, count: half)
        var odd = [Float](repeating: 0, count: half)
        for frame in 0..<frames {
            // irfft ignores the imaginary parts of DC and Nyquist; the Nyquist bin is the zero added by `_ispec`.
            even[0] = re[frame] * scale
            odd[0] = 0
            for k in 1..<bins {
                even[k] = re[k * frames + frame] * scale
                odd[k] = im[k * frames + frame] * scale
            }
            fft.transform(real: &even, imaginary: &odd, inverse: true)
            let start = (frame + 2) * hop
            for k in 0..<half {
                sum[start + 2 * k] += even[k] * window[2 * k]
                sum[start + 2 * k + 1] += odd[k] * window[2 * k + 1]
            }
        }
        // torch.istft(center=True, length=le): keeps sum[n_fft // 2 ..< n_fft // 2 + le] divided by the envelope
        // (samples past the overlap-add are zeros); htdemucs.py _ispec then crops `x[..., pad: pad + length]`.
        let offset = half + pad
        var output = [Float](repeating: 0, count: length)
        for index in 0..<min(length, requested - pad) {
            let source = offset + index
            guard source < total else { break }
            let weight = envelope[source]
            if weight > 1e-11 { output[index] = sum[source] / weight }
        }
        return output
    }

    // MARK: Padding

    /// hdemucs.py `pad1d(x, (left, right), mode="reflect")`: reflect padding that also works when the input is not
    /// longer than the padding, by first adding zeros on the right (then the left) as demucs does.
    static func pad1dReflect(_ samples: [Float], left: Int, right: Int) -> [Float] {
        var source = samples
        var paddingLeft = left
        var paddingRight = right
        let length = samples.count
        let maxPad = max(left, right)
        if length <= maxPad {
            // `extra_pad = max_pad - length + 1`, `extra_pad_right = min(padding_right, extra_pad)`,
            // `extra_pad_left = extra_pad - extra_pad_right`, then `F.pad(x, (extra_pad_left, extra_pad_right))`.
            let extra = maxPad - length + 1
            let extraRight = min(right, extra)
            let extraLeft = extra - extraRight
            paddingLeft = left - extraLeft
            paddingRight = right - extraRight
            source = [Float](repeating: 0, count: extraLeft) + samples + [Float](repeating: 0, count: extraRight)
        }
        return reflectPad(source, left: paddingLeft, right: paddingRight)
    }

    /// `F.pad(x, (left, right), mode="reflect")`: mirror around the first and last samples without repeating them.
    /// torch requires each padding to be shorter than the input; longer paddings keep mirroring back and forth.
    static func reflectPad(_ samples: [Float], left: Int, right: Int) -> [Float] {
        let length = samples.count
        guard length > 0 else { return [Float](repeating: 0, count: max(0, left + right)) }
        guard length > 1 else { return [Float](repeating: samples[0], count: left + 1 + right) }
        let period = 2 * (length - 1)
        var output = [Float]()
        output.reserveCapacity(left + length + right)
        for index in -left..<(length + right) {
            var position = index % period
            if position < 0 { position += period }
            if position >= length { position = period - position }
            output.append(samples[position])
        }
        return output
    }
}

/// A vDSP radix-2 real FFT setup (`vDSP_fft_zrip`), destroyed with its owner. The setup is only read by the
/// transforms, which Apple documents as safe to share between threads.
private final class RealFFT: @unchecked Sendable {
    let size: Int
    private let log2Size: vDSP_Length
    private let setup: FFTSetup

    init(size: Int) {
        self.size = size
        var log2 = 0
        while (1 << log2) < size { log2 += 1 }
        log2Size = vDSP_Length(log2)
        guard let setup = vDSP_create_fftsetup(vDSP_Length(log2), FFTRadix(kFFTRadix2)) else {
            preconditionFailure("vDSP_create_fftsetup failed for size \(size)")
        }
        self.setup = setup
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
    }

    /// In-place packed real FFT of `size` samples held as `real[k] = x[2k]`, `imaginary[k] = x[2k + 1]`.
    /// Forward: `real[0]` = 2·X[0], `imaginary[0]` = 2·X[N/2], `real[k] + i·imaginary[k]` = 2·X[k] (vDSP's scaling).
    /// Inverse: from that layout holding X (not 2·X), the samples times N, in the same even/odd layout.
    func transform(real: inout [Float], imaginary: inout [Float], inverse: Bool) {
        precondition(real.count == size / 2 && imaginary.count == size / 2)
        let direction = inverse ? FFTDirection(kFFTDirection_Inverse) : FFTDirection(kFFTDirection_Forward)
        real.withUnsafeMutableBufferPointer { realBuffer in
            imaginary.withUnsafeMutableBufferPointer { imaginaryBuffer in
                guard let realBase = realBuffer.baseAddress, let imaginaryBase = imaginaryBuffer.baseAddress else { return }
                let split = DSPSplitComplex(realp: realBase, imagp: imaginaryBase)
                withUnsafePointer(to: split) { pointer in
                    vDSP_fft_zrip(setup, pointer, 1, log2Size, direction)
                }
            }
        }
    }
}

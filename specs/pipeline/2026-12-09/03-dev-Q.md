# 03 Development, Squad Q (DSP + packs), cycle 2026-12-09

Spec: `specs/055-separation-packs/spec.md`. No compiler here (Linux): nothing was built or run in Swift. The DSP was
checked by transcribing the Swift code line by line to Python (vDSP packing emulated with numpy) and comparing it with
torch 2.7 running the real demucs functions (see "Verification").

## Done
- **Kind**: `ModelKind.sourceSeparation`, title "Separação de áudio" (en "Audio separation"). The only `switch`es on
  `ModelKind` were in `ModelPackManifest.swift` (title, `ModelContract.validate(_:for:)`); both handle it. `ModelPacksView`
  only shows `kind.title`: unchanged.
- **Manifest**: `SeparationParameters` (charter names; plus `static let complexAsChannels` and `validate()`),
  `ModelPackManifest.separation: SeparationParameters?`. `decode` reads the block through a private lenient
  `RawSeparation` (a mistyped field never turns the whole manifest into `notAPack`). Errors: block absent/null/not an
  object → `missingField("separation")`; field absent or mistyped → `missingField("separation.<field>")`; rule broken →
  same per field; `spectral != "cac"` → `unsupportedModel(value)`. Ignored (nil, unvalidated) for other kinds.
  One addition to the charter: `sampleRate > 0`.
- **Contract**: `ModelContract.validate(_:manifest:)` dispatches on kind; source separation checks `spec`/`wave` inputs
  (exact shape via fixed, enumerated or ranges; Float32/Float16; no extra input), `spec_out`/`wave_out` outputs (same,
  empty shape accepted, extra outputs ignored). `ModelPackStore.install` uses it. `validate(_:for:)` kept (tests and
  `ZipExtractorTests` call it); for `.sourceSeparation` it throws `missingField("separation")`.
- **`Engine/DemucsSpectrogram.swift`**: charter API (`init(nfft:hop:)`, `forward`, `inverse`) plus `bins`,
  `frames(length:)`, `window`, and static `pad1dReflect`/`reflectPad` (tested). `vDSP_fft_zrip` radix 2 in a private
  `@unchecked Sendable` class (setup created once, destroyed in `deinit`). Every step cites the demucs line it mirrors.
- **`Model/SeparationMath.swift`**: `meanStd` (Double accumulation, n − 1), `chunkStarts`, `weights` as in `apply.py`.
- **Strings**: 3 keys in `Localizable.xcstrings` ("Separação de áudio", "%@ deve ser uma matriz decimal %@.",
  "falta a saída %@."); existing "falta a entrada %@." / "entrada desconhecida %@." reused.

## Important finding for squad R and leadership
demucs's own `_ispec(_spec(x))` is **not** an exact round trip at the edges: `_spec` keeps only torch frames
`2 ..< 2 + le`, and `_ispec` puts zeros back in frames 0, 1, le+2, le+3 while `istft` still divides by the envelope of all
frames. In torch itself the error is up to 0.1–0.25 on a chirp in the first 1.5 hops and from `le·hop − 1.5·hop` on;
the interior round-trips within 2e-5. The port is faithful (as instructed), so:
- my round-trip tests check `[1.5·hop, le·hop − 1.5·hop)` (the charter's "within 1e-4" holds there, not on the whole
  signal);
- R's TinySeparator end-to-end test (`voice ≈ mix`, `music ≈ 0`) must skip the track's first ~1.5·hop (96 samples
  for hop 64) and its last samples (from `le·hop − 1.5·hop` of the last chunk), or use a looser tolerance there. Inside
  the track the chunk edges are covered by the neighbour chunk's triangular weight, so the error disappears.

## Verification (no Swift)
`check_spec.py` (scratch, not committed): Python transcription of `forward`/`inverse` vs torch demucs `_spec`/`_ispec`:
forward max error 2–5e-7, inverse of random spectra ≤ 1e-6, for 256/64 (lengths 1000, 37, 4096) and 4096/1024 (9000).
Torch also confirmed the expected values in the tests: constant signal bins 8 and −4 (nfft 256), reflect/pad1d outputs,
`std([1,2,3,4]) = 1.2910`, weights for segment 5, Python `int()` truncation cases.

## Tests (`app/OpenCutTests/SeparationPackTests.swift`, 5 suites, ~45 tests)
- `SeparationManifestTests`: decoding, derived values, Codable round trip, block required/ignored, each field missing and
  mistyped, every rule with valid edge cases, kind title.
- `SeparationContractTests`: Demucs + Tiny shapes in Float32/Float16, undeclared outputs, ranges/enumerated shapes,
  missing/extra features, wrong types/shapes, stem count, kind dispatch, `validate(_:for: .sourceSeparation)`.
- `SeparationMathTests`, `DemucsSpectrogramTests` (shapes, window, constant-signal bins, round trips 256/64 and
  4096/1024, padding, **golden** `demucs-spec-golden.json`).
- `SeparationPackStoreTests.tinySeparatorInstallsAndValidates` (needs S's `TinySeparator.opencutmodel`).
- The golden and TinySeparator tests fail with a clear `#require` message if S's fixtures are not merged yet. Fixtures are
  looked up like `TinyBlend` (`ModelPacks/`, `Fixtures/ModelPacks/`, bundle root, source tree). The golden JSON is
  expected as `{nfft, hop, samples, re, im}` with `re`/`im` bins × frames row-major.

## Files
- `app/OpenCut/Model/ModelPackManifest.swift` (kind, parameters, manifest field, decoding, contract)
- `app/OpenCut/Model/SeparationMath.swift` (new)
- `app/OpenCut/Engine/DemucsSpectrogram.swift` (new)
- `app/OpenCut/Engine/ModelPacks.swift` (one line: `validate(io, manifest:)`)
- `app/OpenCut/Resources/Localizable.xcstrings` (3 keys)
- `app/OpenCutTests/SeparationPackTests.swift` (new)
- `specs/055-separation-packs/spec.md`, this report

## Gaps
- No help/docs edits: the user-facing feature and the model-pack help topic are R's (charter).
- `ModelPackManifest`'s memberwise init gained `separation:` (a `let` without default, as the contract says); any code by
  R/S that builds a manifest by hand must pass it (none in the repo before).
- Spectrogram loops are scalar Swift (vDSP only for the FFT); fine in release builds, can be vectorised later.

## Device-only unknowns
- Real Demucs pack import (compile time, size) and spectrogram speed on 343 980-sample chunks.

## APIs I was not 100% sure about (check first when compiling)
- `app/OpenCut/Engine/DemucsSpectrogram.swift:188` `vDSP_create_fftsetup(vDSP_Length(log2), FFTRadix(kFFTRadix2))`
  returning `FFTSetup?` (and that it is not deprecated in the iOS 26 SDK).
- `DemucsSpectrogram.swift:195` `vDSP_destroy_fftsetup(setup)` in `deinit`.
- `DemucsSpectrogram.swift:203` `FFTDirection(kFFTDirection_Inverse)` / `FFTDirection(kFFTDirection_Forward)`.
- `DemucsSpectrogram.swift:207-209` `DSPSplitComplex(realp:imagp:)` + `withUnsafePointer(to: split)` passed to
  `vDSP_fft_zrip(setup, pointer, 1, log2Size, direction)`.
- vDSP scaling assumptions (forward packed = 2·DFT with Nyquist in `imagp[0]`; inverse = N·irfft): if the golden test
  is off by exactly a factor 2 or N, the `scale` constants at lines 53 and 102 are the place.
- `app/OpenCut/Model/ModelPackManifest.swift` `RawSeparation.init(from:)`: `try? decoder.container(keyedBy:)` failing for a
  non-object value, and `try? container.decodeIfPresent(...)` flattening to `T?` (Swift 5 `try?` flattening).
- `ModelPackManifest.swift` `checkTensor`: `zip(ranges, expected).allSatisfy({ $0.0.contains($0.1) })` inside a `guard`.

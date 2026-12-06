# Cycle 2026-12-09: charter (leadership): Separar voz (HTDemucs source separation pack)

**Goal:** the second model pack, chosen by the survey (`01-survey.md`): **separate a clip's voice from its music** on the
device with Demucs (HTDemucs `htdemucs_ft` vocals specialist, MIT code and weights). STFT/iSTFT and normalisation run in Swift
(vDSP, fp32); the Core ML model takes and returns normalised spectrogram + waveform chunks. Same rules as cycles 2026-12-07/08:
100 % on device, no networking code, Swift 6, warnings are errors, `EditorModel.edit` (one undo step), pt-BR keys + English in
`Localizable.xcstrings`, `LenientDecoding.swift` for project fields, docs + Help in sync. **No Mac:** leadership compiles in CI.
Mind the Swift Testing pitfalls in AGENTS.md "Facts learnt".

| Squad | Spec | Scope |
|---|---|---|
| Q DSP + packs | 055-separation-packs | `sourceSeparation` kind, manifest `separation` block, I/O contract validation, Demucs STFT/iSTFT in Swift, chunk plan + normalisation math |
| R Feature | 056-voice-separation | `SourceSeparator` engine (decode, chunks, model, overlap-add, write files), editor action, "Separar voz" panel, help/docs |
| S Conversion | 057-separation-pack-build | `convert_demucs.py`, `TinySeparator` fixture pack, STFT golden fixture, `model-packs.yml` builds `Demucs.opencutmodel.zip` |

## Contract (authoritative; all squads code against it)

### Manifest (format stays 1; new optional block, required for this kind)
```json
{ "format": 1, "id": "htdemucs-ft-vocals", "kind": "sourceSeparation", "name": "Demucs (voz)", "version": "4.0.1",
  "licence": "MIT", "licenceFile": "LICENSE.txt", "source": "https://github.com/facebookresearch/demucs",
  "model": "Model.mlpackage", "sizeBytes": 85000000,
  "separation": { "sampleRate": 44100, "nfft": 4096, "hop": 1024, "segment": 343980, "overlap": 0.25,
                  "stems": ["drums", "bass", "other", "vocals"], "spectral": "cac" } }
```
Rules: `separation` is required when `kind == sourceSeparation` (else `missingField("separation")`), ignored otherwise.
`nfft` a power of two ≥ 64; `hop > 0` and `nfft % hop == 0`; `segment > 0`; `0 ≤ overlap < 1`;
`stems` non-empty, unique, contains `"vocals"`; `spectral == "cac"` (only value now; others → `unsupportedModel`).
Derived: `bins = nfft / 2`, `frames = ceil(segment / hop)`, `S = stems.count`.

### Swift API (squad Q provides; R and S consume)
```swift
// Model/ModelPackManifest.swift
enum ModelKind: String, Codable, Sendable, CaseIterable { case frameInterpolation, sourceSeparation }   // title: "Separação de áudio"
struct SeparationParameters: Codable, Sendable, Equatable {
    let sampleRate: Int; let nfft: Int; let hop: Int; let segment: Int; let overlap: Double
    let stems: [String]; let spectral: String
    var bins: Int { nfft / 2 }
    var frames: Int { (segment + hop - 1) / hop }
    var vocalsIndex: Int { stems.firstIndex(of: "vocals")! }   // validated
}
// ModelPackManifest gains:  let separation: SeparationParameters?   (decoded leniently: absent → nil)
// ModelContract gains:      static func validate(_ io: ModelIODescription, manifest: ModelPackManifest) throws
//                           (dispatches on kind; frameInterpolation keeps the existing checks). ModelPackStore.install uses it.

// Engine/DemucsSpectrogram.swift  (vDSP, plain Sendable struct; exact port of demucs htdemucs._spec / _ispec)
struct DemucsSpectrogram: Sendable {
    init(nfft: Int, hop: Int)
    /// One channel of `length` samples → bins × frames complex values, row-major (index = bin * frames + frame).
    func forward(_ samples: [Float]) -> (re: [Float], im: [Float])
    /// Inverse of `forward`: bins × frames → `length` samples.
    func inverse(re: [Float], im: [Float], length: Int) -> [Float]
}

// Model/SeparationMath.swift  (pure)
enum SeparationMath {
    /// Mean and unbiased standard deviation (torch.std) over all values.
    static func meanStd(_ values: [Float]) -> (mean: Float, std: Float)
    /// demucs apply_model chunking: chunk starts (stride = Int((1 - overlap) * segment)), triangular weights of length
    /// `segment` (transition_power 1, max-normalised); the caller sums weight * chunk and divides by the summed weights.
    static func chunkStarts(length: Int, segment: Int, overlap: Double) -> [Int]
    static func weights(segment: Int) -> [Float]
}
```

### `sourceSeparation` I/O contract (S produces, R consumes, Q validates)
Shapes use the manifest's derived values. Float32 (Float16 accepted for every feature).
- input `spec`: `[1, 4, bins, frames]` — complex-as-channels L.re, L.im, R.re, R.im of `DemucsSpectrogram.forward` on the
  (track-normalised) chunk, then normalised `(z − mean) / (1e-5 + std)` with `meanStd` over all its values.
- input `wave`: `[1, 2, segment]` — the chunk (L, R), normalised `(x − meant) / (1e-5 + stdt)` over all its values.
- output `spec_out`: `[1, 4·S, bins, frames]` — per stem (in `stems` order) L.re, L.im, R.re, R.im, normalised: host does
  `× std + mean`, then `inverse` per channel with `length = segment`.
- output `wave_out`: `[1, 2·S, segment]` — per stem L, R, normalised: host does `× stdt + meant`.
- stem = inverse(spec part) + wave part. Output shapes may be left undeclared by the model (accept empty shape, as RIFE).

**Track normalisation** (demucs `separate`): before chunking, `ref = mean of L and R` per sample; `wav = (wav − mean(ref)) /
std(ref)`; after overlap-add, `stems = stems × std(ref) + mean(ref)`. Two-stem output: `voice = vocals`, `music = mix − vocals`.
Chunks: `chunkStarts` + `weights`, padded as demucs `apply_model` / `TensorChunk.padded` (amended after squad S measured
10.9 dB vs demucs with right zero-padding, 135 dB with this rule): for a chunk start `s`, `chunkLength = min(segment,
length − s)` and `windowStart = s − (segment − chunkLength) / 2` (integer division); the model window `[windowStart,
windowStart + segment)` holds the track-normalised track samples, zeros only outside `[0, length)`; the output samples
`[s − windowStart, s − windowStart + chunkLength)` are overlap-added at `s` with `weights[0..<chunkLength]`. Reference:
`scripts/model-packs/separation/hostdsp.py` `separate(..., demucs_padding=True)`.

### Fixtures (S provides; Q and R test with them)
- `app/OpenCutTests/Fixtures/ModelPacks/TinySeparator.opencutmodel/`: real tiny ML Program honouring the contract with
  `separation = {44100, nfft 256, hop 64, segment 4096, overlap 0.25, stems [drums, bass, other, vocals], cac}`:
  `spec_out` = zeros for drums/bass/other and **the input `spec` for vocals**; `wave_out` = zeros. So the pipeline must give
  `voice ≈ mix` and `music ≈ 0` (tests assert this end to end; it also proves STFT/iSTFT round-trip and normalisation).
- `app/OpenCutTests/Fixtures/ModelPacks/demucs-spec-golden.json`: `{ "nfft": 256, "hop": 64, "samples": [...1000 floats...],
  "re": [...], "im": [...] }` from the real demucs `_spec` (bins × frames row-major). Q's test: `forward` within 1e-4;
  `inverse(forward(x)) ≈ x` within 1e-4.
The fixtures folder is already a folder reference in `project.yml` (copied as is under `ModelPacks/` in the test bundle).

### Feature (R)
- Tool **"Separar voz"** for the selected main/overlay video clip with sound, or an audio item → panel `.voiceSeparation`
  (listed in `Panel.follows`) with three choices: **Voz e música** (default), **Só a voz**, **Só a música**, and a button
  **Separar**. Without the pack: buttons off and "Instale o pacote Demucs em Ajustes → Modelos de IA, na tela de projetos."
- Busy overlay with progress and cancel (`setBusy`), background work, constant memory (stream decode/write per chunk group).
- Result (one undo step): new audio files (AAC `.m4a`, 44.1 kHz stereo) for the clip's used source range at speed 1, added as
  audio items named "Voz"/"Música" at the clip's timeline start with the clip's speed, on free audio lanes; the original's
  sound is muted (clip `muted = true`, or audio item muted/volume 0, following what `extractAudio` does).
- Help topic text and guide (pt/en) updated; the model pack topic lists both packs.

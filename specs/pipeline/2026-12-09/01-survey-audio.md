# Model pack survey: AUDIO (source separation, speech enhancement, speech recognition)

Date: 2026-12-06. Scope: optional `<Name>.opencutmodel` packs (manifest.json + LICENSE.txt + `Model.mlpackage`), built in CI
with coremltools 9 + PyTorch. Licences below were read from the repositories' LICENSE / README files (fetched raw from
GitHub). **huggingface.co could not be opened from this session** (proxy refused it), so HF model-card licences are
taken from search-result snippets and marked as such.

Current app state (relevant): `AudioEffects.swift` already has a "Reduzir ruído" effect (noise gate + high-pass, offline
`AVAudioEngine`); `ModelKind` only has `frameInterpolation`; the manifest names exactly one `model` file. Roadmap lists
"voice/music separation" as deferred pending model packs.

Caveat common to all music separators: the public benchmark set MUSDB18(-HQ) is distributed for research use, and
"extra" training sets are private/commercial music. None of the authors below place a use restriction on the *weights*
because of it (except Open-Unmix `umxl`, see below), but the provenance note belongs in each pack's LICENSE.txt.

---

## 1. Apple built-ins first (may make a pack unnecessary)

| API | What it gives | Usable for OpenCut? |
|---|---|---|
| `AUSoundIsolation` (AudioToolbox effect subtype, iOS 16+, macOS 13+) | Apple's ML voice isolation (the engine behind Final Cut Pro / Logic "Voice Isolation"), wet/dry mix parameter | **Very likely yes for "isolate voice / remove background noise" on speech.** It is a normal effect AU, so it should run inside the existing offline `AVAudioEngine` manual-rendering path in `AudioEffects.swift`. Offline use is **unverified** (docs list the constant without description; forum replies recommend it). Test on device first. Not a music/vocal separator: it keeps speech, drops everything else. |
| WWDC25 "Audio Mix" (Cinematic framework, `CNAssetSpatialAudioInfo` + `AUAudioMix`, iOS 26) | Speech-vs-ambience balance, speech-only or ambience-only stems | Only for clips recorded with **spatial audio (FOA) capture on recent iPhones**; does nothing for imported music or ordinary stereo. Worth exposing as a bonus when metadata is present. Class names from a third-party write-up, check headers. |
| Voice Processing I/O / mic modes | Live mic voice isolation | Live capture only (voiceover feature 007 could ask for it), not for files. |
| `SpeechAnalyzer` / `SpeechTranscriber` / `DictationTranscriber` (iOS 26) | On-device ASR, system-managed language assets | Already the app's choice. Apple publishes no fixed language list (use `supportedLocales` at runtime); `DictationTranscriber` covers more locales/devices. Whisper only adds value for languages missing there. |

Sources: [AU effect subtypes](https://developer.apple.com/documentation/audiotoolbox/1584154-effect_audio_unit_subtypes),
[forum: voice isolation programmatically](https://developer.apple.com/forums/thread/844448),
[WWDC25 251](https://developer.apple.com/videos/play/wwdc2025/251/),
[Editing spatial audio with an audio mix](https://developer.apple.com/documentation/cinematic/editing-spatial-audio-with-an-audio-mix),
[MacRumors on Audio Mix API](https://www.macrumors.com/2025/06/21/ios-26-audio-mix-beyond-photos-app/),
[SpeechTranscriber docs](https://developer.apple.com/documentation/speech/speechtranscriber),
[DictationTranscriber docs](https://developer.apple.com/documentation/speech/dictationtranscriber).

**Conclusion:** speech denoising should be done with `AUSoundIsolation` (no pack) if the device test passes. The real gap
that only a pack can fill is **music/vocal source separation** (karaoke, remove music under speech, extract vocals).

---

## 2. Source separation candidates

### 2.1 HTDemucs (Demucs v4) — `htdemucs`, `htdemucs_ft` (vocals sub-model), `htdemucs_6s`
- Task: 4 stems (drums, bass, other, vocals) from stereo 44.1 kHz; 6s adds guitar, piano. Two-stem "voice / music" =
  vocals vs sum of the other three.
- Code licence: MIT — https://github.com/facebookresearch/demucs/blob/main/LICENSE ("Copyright (c) Meta Platforms").
- Weights licence: README: "Demucs is released under the MIT license"; weights are downloaded by the same code from
  `dl.fbaipublicfiles.com`, no separate weights terms → **MIT (no separate weights licence stated)**.
  Training: MUSDB-HQ + 800 private songs (README). Repo is archived at Meta; maintained fork: https://github.com/adefossez/demucs.
- Params / size: paper reports ~42 M params for HT Demucs; john-rocky's fp32 Core ML package is 80 MB (zipped), so an fp16
  pack is roughly **40–85 MB**. `htdemucs_ft` is a bag of 4 fine-tuned models, each used for one source only (weight matrix
  is the identity), so **the vocals specialist alone costs the same as `htdemucs` and gives better vocals** — ship that
  sub-model, not the bag (≈4× cost, README). `hdemucs_mmi` (v3, retrained) is bigger/slower and worse; skip.
- Core ML status (strong evidence):
  - john-rocky/CoreML-Models: `HTDemucs_SourceSeparation_F32.mlpackage`, input `[1,2,343980]` 44.1 kHz, output 4 stereo
    stems, STFT/iSTFT inside the graph, **fp32**, via `torch.onnx.export` → `ct.convert(onnx)` (repo licence Apache-2.0;
    the ONNX frontend was removed from coremltools ≥6, so the script needs an old coremltools or rewriting).
    https://github.com/john-rocky/CoreML-Models#htdemucs ,
    https://github.com/john-rocky/CoreML-Models/blob/master/conversion_scripts/convert_htdemucs.py .
    xLights (macOS) ships it in production for stem splitting (README).
  - HF ports with the DSP frontend **outside** the graph (search snippets): `schism-audio/htdemucs-coreml` (fp16 for ANE +
    fp32), `schism-audio/htdemucs-ft-coreml`, `schism-audio/htdemucs-6s-coreml`, `jenila-ai/htdemucs-coreml`
    (fixed-shape spectrogram + waveform inputs, host STFT/iSTFT), `tlfares/htdemucs-vocals-coreml` (notes fp16 overflow in
    normalisation; normalises on host; ANE overflowed). A desktop DJ app reports network fp16 + STFT/normalisation fp32.
  - MLX port: https://huggingface.co/ssmall256/demucs-mlx (7-min song in ~12 s on Apple silicon Mac, per the author).
- Problem ops: `torch.stft/istft` + complex (avoid: do in Swift, see §5); mean/std normalisation over ~2.7 M values
  overflows fp16 (do on host in fp32); cross-domain transformer at the bottleneck (freq branch 2048/4⁴ = 8 bins × 336
  frames = 2688 tokens; time branch ≈1344 tokens) — fine on GPU, may not map well to ANE; keep LayerNorm/softmax in fp32
  (`ct.transform.FP16ComputePrecision(op_selector=…)`) and default to `.cpuAndGPU`.
- On-device cost (estimate, unverified): one 7.8 s chunk ≈ 1–2 s on A17/A18 GPU → a 3-min track (≈31 chunks at 25 %
  overlap) in ~0.5–1 min. Peak memory a few hundred MB (attention maps + 4 stems × 343980 × 2 ch fp32 ≈ 11 MB output).
  Run as a background job with progress, like reverse/proxy jobs.
- I/O contract: see §5.1.
- User feature: Audio > "Separar voz" on a clip/music track → creates new audio lanes "Voz" and "Música" (or 4 stems) as
  new files, original muted; uses: karaoke (keep music), remove music under dialogue (keep voice), stems remix.
- Risks: fp16 accuracy (validate SDR vs PyTorch in CI on a fixture), conversion of the patched forward, thermal on long
  songs, 44.1 kHz resampling of 48 kHz video audio (AVAudioConverter, fine).
- **Verdict: RECOMMEND** — MIT code and weights, best quality in its class, several working Core ML ports.

### 2.2 Open-Unmix — `umxhq`, `umxl`, `umx`
- Task: 4 stems via per-target BiLSTM masks on magnitude spectrogram (+ optional Wiener filter).
- Code: MIT — https://github.com/sigsep/open-unmix-pytorch/blob/master/LICENSE (Inria).
- Weights: **`umxl` (default) is CC BY-NC-SA 4.0, "only licensed for non-commercial use"** (README) → reject.
  `umxhq` (MUSDB18-HQ) and `umx`: no separate licence stated in README; Zenodo record 3370489 could not be opened →
  **unconfirmed** (likely repo MIT).
- Size: small (one LSTM model per target; vocals-only pack ≈ 20–35 MB fp16, estimate). Core ML: no known port; LSTM and
  magnitude in / mask out convert cleanly; magnitude-only input suits host STFT perfectly.
- Quality: clearly below HTDemucs (Demucs README table: UMX ~5.3 SDR vs HT Demucs ft 9.0).
- Contract: input `mag` [1, 2, 2049, T] (nfft 4096, hop 1024, 44.1 kHz), output `mask`/`mag_out` same shape; host applies
  mixture phase (or Wiener) and iSTFT.
- **Verdict: POSSIBLE (umxhq only, licence unconfirmed); REJECT umxl.** Simplest fallback if HTDemucs fails on ANE/GPU.

### 2.3 Spleeter (Deezer) — 2stems / 4stems / 5stems
- Code: MIT — https://github.com/deezer/spleeter/blob/master/LICENSE. Weights: published on the repo's GitHub Releases
  (`2stems.tar.gz` 73 MB); README states only "The code of Spleeter is MIT-licensed" → weights licence **unconfirmed (no
  separate terms; repo MIT)**. (The README also asks automated agents not to contact maintainers about weight licensing.)
- Model: TF1 U-Nets on magnitude (nfft 4096, hop 1024, 44.1 kHz; default cuts at 11 kHz, "-16kHz" variants exist),
  ≈2 × 9.8 M params for 2stems → ~40 MB fp16. Conversion needs TF1 → PyTorch port (community ports exist) → Core ML; pure
  convs, ANE-friendly. Quality ~5.9 SDR (Demucs README), audible artefacts.
- **Verdict: POSSIBLE but dated**; only if a fully conv, fast, ANE-only separator is required.

### 2.4 MDX-Net / UVR community models (UVR-MDX-NET Inst HQ, Kim_Vocal_2, MDX23C…)
- Code: kuielab/mdx-net MIT (https://github.com/kuielab/mdx-net/blob/main/LICENSE); UVR GUI code MIT
  (https://github.com/Anjok07/ultimatevocalremovergui, README: "please honor the MIT license by providing credit to UVR").
- Weights: hosted in `TRvlvr/model_repo` releases; trained by various community members on undisclosed datasets. The UVR
  README implies MIT-with-credit for "our models" but there is no per-model licence file → **unconfirmed / provenance
  unclear**; Kim_Vocal_* are by KimberleyJensen (her Mel-RoFormer is GPL-3.0, see below).
- Tech: TFC-TDF U-Net on complex spectrogram input `[1, 4, dim_f, 256]` (nfft 6144–7680, hop 1024) — exactly the shape we
  want (already ONNX, conv-only, ~30 MB fp16). Convert via onnx2torch → coremltools.
- **Verdict: POSSIBLE technically, REJECT for now on licence clarity.**

### 2.5 BS-RoFormer / Mel-Band RoFormer
- Code: lucidrains/BS-RoFormer MIT (https://github.com/lucidrains/BS-RoFormer/blob/main/LICENSE); training framework
  ZFTurbo/Music-Source-Separation-Training MIT (https://github.com/ZFTurbo/Music-Source-Separation-Training/blob/main/LICENSE).
- Weights:
  - KimberleyJensen Mel-Band RoFormer vocals (HF `KimberleyJSN/melbandroformer`): repo header tag **GPL-3.0** (search
    snippet; README on GitHub has no licence) → risky, reject.
  - viperx BS/Mel-RoFormer (`TRvlvr/model_repo`): **unconfirmed**.
  - ZFTurbo's own MUSDB-only BS-RoFormer / SCNet (release v1.0.12 / v1.0.24): under the MIT repo, but no explicit weights
    terms → unconfirmed-leaning-MIT.
  - aufr33 denoise / anvuew dereverb Mel-RoFormers: unconfirmed.
- Tech: SOTA quality (vocals SDR ~11), but 8 s chunks (352800 samples, nfft 2048, hop 441 → 801 frames), axial
  transformers over ~60 bands × 801 frames, 90–230 M params (ckpt hundreds of MB). Heavy for iPhone (pack 200–450 MB fp16,
  several s per chunk). STFT outside is natural (band-split input), but RoPE + per-band MLPs inflate the graph.
- **Verdict: REJECT for now** (licences unclear or GPL, too heavy). Revisit if a clearly MIT, small checkpoint appears.

---

## 3. Speech enhancement / noise removal

### 3.1 DeepFilterNet 2/3
- Code + weights: **dual MIT / Apache-2.0** — README: "All code and model weights in this repository are dual-licensed"
  (https://github.com/Rikorose/DeepFilterNet, LICENSE-MIT, LICENSE-APACHE). Training on DNS-Challenge style corpora.
- Size: DFN3 ≈ 2.1 M params (~4–8 MB fp16). 48 kHz full-band, window 960, hop 480 (10 ms), algorithmic delay 30 ms.
- Core ML: existing ports — `iky1e/DeepFilterNet3-Streaming-CoreML` (stateful fixed-shape graph, one 480-sample hop per
  call, explicit GRU state, correlation 0.999993 vs PyTorch, ~35× realtime on a Mac) and `aufklarer/DeepFilterNet3-CoreML`
  (fp16, ANE, used by soniqo/speech-swift). Model consumes ERB + complex-spectrum features; STFT and ERB feature
  extraction and the deep-filter application are host-side DSP (Swift ports exist in the DeepFilterNet-mlx runtime).
- Contract: per block of N hops (e.g. 100 hops = 1 s to amortise call cost): inputs `feat_erb` [1,1,N,32],
  `feat_spec` [1,2,N,96] (re/im of lowest 96 bins), recurrent `state_*`; outputs `erb_gains` [1,1,N,32],
  `df_coefs` [1,N,96,5,2], new state. Host: STFT 960/480 Hann (vorbis-style per DFN), apply gains + 5-tap deep filter,
  iSTFT. Attenuation limit (dB) as a slider is a host-side post-mix.
- Feature: "Isolar voz (IA)" with strength slider for vlogs / interviews; much better than the current gate.
- Risk: duplicate of `AUSoundIsolation` if Apple's AU works offline; host-side DSP is more code than separation.
- **Verdict: POSSIBLE (strong licence, tiny); build only if AUSoundIsolation fails the device test.**

### 3.2 RNNoise (Xiph)
- BSD-3-Clause (https://github.com/xiph/rnnoise/blob/main/COPYING). Tiny GRU, 48 kHz, weights compiled into C source.
- It is C code, not a Core ML model; a pack would be pointless and quality is below DFN3/Apple.
- **Verdict: REJECT** (not a pack candidate; inferior to built-in).

### 3.3 FullSubNet
- MIT per repo (search: "This repository Under the MIT license"; LICENSE file not fetchable at master/main raw paths →
  weights terms unconfirmed). 16 kHz only, ~5.6 M params, LSTM over full/sub-band; non-causal sub-band unfolding
  is awkward to convert. 16 kHz output is wrong for video audio.
- **Verdict: REJECT** (16 kHz, superseded by DFN3).

---

## 4. Speech recognition for languages Apple lacks — Whisper

- OpenAI Whisper: code **and weights MIT** (https://github.com/openai/whisper/blob/main/LICENSE; weights served by the same
  code). Sizes: tiny 39 M, base 74 M, small 244 M params (fp16 ≈ 75 / 145 / 480 MB; 4–6-bit palettised much smaller).
- WhisperKit (Argmax): code MIT (https://github.com/argmaxinc/WhisperKit/blob/main/LICENSE); Core ML models on HF
  `argmaxinc/whisperkit-coreml` (tiny/base/small/large-v3 turbo, MIT per search snippet, page not openable here).
- Fit problems: (1) Whisper is **three models** (mel frontend, audio encoder, text decoder with KV cache) + tokenizer
  JSON + an autoregressive decoding loop with timestamp logic — our manifest supports a single `model`; (2) the WhisperKit
  Swift package contains Hub download/networking code, which conflicts with the "no network code" constitution, so we would
  write our own (small) decoder loop; (3) value only for languages missing from SpeechTranscriber/DictationTranscriber.
- Contract (if done): host computes log-mel in Swift (16 kHz mono, 25 ms Hann / 10 ms hop, 80 mels; 128 for v3) on 30 s
  windows → `encoder(melspectrogram [1,80,1,3000]) → encoder_output_embeds [1,384|512|768,1,1500]`; decoder
  `(input_ids [1,1], cache_length, key_cache, value_cache, encoder_output_embeds) → logits [1,1,51865]`.
- **Verdict: POSSIBLE later (base or small)**; needs manifest format 2 (multiple models + tokenizer) and a decoding loop.

---

## 5. STFT/iSTFT in Swift, model on spectrogram chunks (recommended architecture)

Why: `torch.stft/istft` and complex tensors are the main conversion pain (john-rocky had to go through ONNX and fp32);
STFT inside an fp16 graph loses precision; normalisation statistics overflow fp16; ANE runs fp16 only. vDSP does the FFT
exactly and cheaply in fp32 on the CPU, and the same Swift code serves every spectral pack.

Host pipeline (`Engine/SpectralSeparator.swift`, plain `Sendable` type, background task):
1. Decode with `AVAudioFile`, convert with `AVAudioConverter` to Float32 non-interleaved stereo at the pack's
   `sampleRate` (mono → duplicate).
2. Chunk with `segment` samples and `overlap` fraction; triangular (linear) crossfade weights, as Demucs `apply_model`
   (overlap 0.25, transition_power 1). Last chunk zero-padded, output cropped.
3. Per chunk: normalise waveform (mean/std over all samples, fp32), STFT with `vDSP.FFT` / `vDSP_DFT_zrop` (periodic
   Hann, `normalized=True` → scale by 1/√nfft, `center=True` reflect padding), pack as real/imag channels, normalise.
4. `MLModel.prediction` (MLMultiArray Float32 or Float16, preallocated, `.cpuAndGPU` default, `.all` opt-in).
5. Denormalise, iSTFT (inverse FFT + windowed overlap-add ÷ Σwindow², crop), add time-branch output, overlap-add into the
   output buffers, stream to `AVAudioFile` writers (constant memory).
6. Golden test: CI script exports a fixture (1 s chirp → torch spectrum, and model output on one chunk); a host unit test
   asserts the Swift STFT matches torch within 1e-4 and STFT→iSTFT round-trips within 1e-5.

### 5.1 Contract for the HTDemucs pack (`kind: sourceSeparation`)
Constants (from `demucs/htdemucs.py` `_spec`/`_ispec`): sampleRate 44100, nfft 4096, hop 1024, segment 343980 samples
(7.8 s, the training length, so no internal padding), frames = ceil(343980/1024) = 336, freq bins 2048 (Nyquist bin
dropped). Spectrum: pad input reflect by 1536 left and 1536 + (336·1024 − 343980) right, `torch.stft(center=True)`,
keep frames 2…337, drop last bin. Inverse: pad back one zero bin and 2 frames each side, iSTFT, crop 1536.

| Name | Shape | dtype | Meaning |
|---|---|---|---|
| in `spec` | [1, 4, 2048, 336] | fp32 (fp16 inside) | complex-as-channels, order L.re, L.im, R.re, R.im; `(z − mean)/(1e-5 + std)` over dims 1–3, host |
| in `wave` | [1, 2, 343980] | fp32 | stereo waveform `(x − meant)/(1e-5 + stdt)`, host |
| out `spec_out` | [1, 16, 2048, 336] | fp32 | per source (drums, bass, other, vocals) × (L.re, L.im, R.re, R.im), normalised; host multiplies by std, adds mean, iSTFT |
| out `wave_out` | [1, 8, 343980] | fp32 | per source × (L, R), normalised; host `× stdt + meant` |

Final stem = iSTFT(spec part) + wave part. For the `htdemucs_ft` vocals sub-model, outputs are still 4 sources but only
the vocals slice is used (music = mix − vocals, which is what Demucs `--two-stems` does). Converter: wrap
`HTDemucs.forward` from after normalisation to before `_ispec` (`torch.jit.trace` with fixed shapes, no ONNX), fp16 with
norm/softmax ops kept fp32, `minimum_deployment_target=iOS18`; validate SDR vs PyTorch on a CC-licensed fixture in CI.

Manifest additions (optional fields, add to LenientDecoding): `sampleRate`, `nfft`, `hop`, `segment`, `overlap`,
`stems` (["drums","bass","other","vocals"]), `spectralInput` ("cac"|"magnitude"). Open-Unmix/Spleeter would reuse the
same Swift STFT with `spectralInput: magnitude` (in `[1,2,2049,T]`, out mask, mixture phase).

---

## 6. Ranked recommendation (audio)

1. **HTDemucs `htdemucs_ft` vocals sub-model (or `htdemucs`)** — RECOMMEND. MIT code + weights, best open quality, proven
   Core ML ports (john-rocky, schism-audio, xLights in production), clear features (Separar voz / karaoke / remover música).
2. **`AUSoundIsolation` (no pack)** — for speech denoise/voice isolation; device test of offline rendering first.
3. **DeepFilterNet3** — POSSIBLE; MIT/Apache, 2 M params, existing Core ML ports; only if Apple's AU is unusable offline.
4. **Open-Unmix `umxhq`** — POSSIBLE fallback separator (licence of weights unconfirmed; `umxl` is NC → never).
5. **Whisper base/small** — POSSIBLE later; MIT, but multi-model + decoder loop + manifest v2; low priority given
   SpeechAnalyzer.
6. Spleeter — possible but dated. Rejected for now: MDX-Net/UVR and BS/Mel-RoFormer (licence provenance, GPL, size),
   RNNoise, FullSubNet.

**Build first: HTDemucs (htdemucs_ft vocals specialist) with host-side vDSP STFT.** It is the only audio capability that
iOS cannot provide, the licence is clean, conversion risk is low thanks to existing ports, and the Swift STFT/chunking
layer (§5) is reusable for every later spectral pack (Open-Unmix, Spleeter, DeepFilterNet's 960/480 STFT).

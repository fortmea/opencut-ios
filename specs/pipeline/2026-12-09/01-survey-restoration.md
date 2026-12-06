# Model pack survey: image / video restoration (OpenCut)

Area: super resolution / upscaling on export (main), plus face restoration, video denoise, colorization of old footage,
low-light enhancement. Date: 2026-12-06. Licences were read from each repository's LICENSE / README (raw.githubusercontent.com).
Hugging Face and Qualcomm AI Hub could not be fetched from this session (blocked host), so HF model cards are cited
from search results only and marked as such.

## 0. What Apple already ships on iOS 26 (read this first)

VideoToolbox `VTFrameProcessor` came to iOS 26 (WWDC25 session 300, https://developer.apple.com/videos/play/wwdc2025/300/:
"this API is now also available in iOS 26"). Availability and limits, from the documentation's own `.md` pages:

| Processor | iOS | Limits on iOS (documented) | Notes |
|---|---|---|---|
| `VTSuperResolutionScalerConfiguration` (https://developer.apple.com/documentation/videotoolbox/vtsuperresolutionscalerconfiguration) | 26.0 | input type `.video`: max **1440 × 1080** on iOS (1920 × 1080 on macOS); `.image`: max 1920 × 1080 on iOS. Integer `scaleFactor` from `supportedScaleFactors` (values not documented). One `qualityPrioritization` case (`.normal`). | "may require ML models which the framework needs to download": `configurationModelStatus`, `configurationModelPercentageAvailable`, `downloadConfigurationModel(completionHandler:)`. Two models: image and video (WWDC). Video mode uses optical flow (computed on the fly or precomputed) → temporally stable. |
| `VTLowLatencySuperResolutionScalerConfiguration` | 26.0 | `supportedScaleFactors(frameWidth:frameHeight:)`, `maximumDimensions`, `maximumPixelCount(forSpatialScaleFactor:)` | Real-time "lightweight super scaler" (WWDC). No model download mentioned. Lower quality, meant for conferencing/streaming. |
| `VTFrameRateConversionConfiguration` | 26.0 (macOS 15.4) | max **4096 × 2160** on iOS | High-quality frame interpolation for editing; arbitrary `interpolationPhase` (e.g. [0.25, 0.5, 0.75] for 4× slow-mo). One forum report says 640×480 is rejected (thread title seen in search; https://developer.apple.com/forums/tags/videotoolbox). |
| `VTLowLatencyFrameInterpolationConfiguration` | 26.0 | 2× spatial + one 0.5-phase frame when scaling | Real-time; crash reports on iOS 26.3 for live streams. |
| `VTTemporalNoiseFilterConfiguration` | 26.0 | `minimumDimensions`/`maximumDimensions` (runtime), uses past+future reference frames | Video denoise, built in. |
| `VTMotionBlurConfiguration` | 26.0 (macOS 15.4) | — | Strength 1–100. |
| MetalFX `MTLFXSpatialScaler` | 16.0 | — | Non-ML (FSR-like) spatial upscaler, real-time; fine for preview, not "restoration". |
| MetalFX `MTLFXFrameInterpolator` | 26.0 | needs motion vectors + depth from a renderer | Game-oriented, not usable for camera video. |

Every configuration has `isSupported`; there is no published per-device table, so gate the UI on `isSupported` at runtime.

Consequences for OpenCut:

1. **Frame interpolation**: `VTFrameRateConversion` covers 4K on iOS 26 with no pack. The RIFE pack (053) is still useful as a
   fallback where `isSupported` is false and as a deterministic, testable path, but the built-in processor should probably be the
   default when supported (owner decision; measure quality/speed on device).
2. **Super resolution**: the built-in scaler is the best first step **for sources ≤ 1440 × 1080** (old phone clips, 720p, 4:3 SD,
   1440×1080 HDV). It **cannot take a 1920 × 1080 video frame on iOS**, which is exactly the common "1080p → 4K export" case.
   That gap (and devices where `isSupported` is false, and the "repair compression/blur" look of Real-ESRGAN) is what a pack fills.
   Tiling the Apple video scaler (two 960-wide halves) is possible but untested and may show a seam where flow differs.
3. **Model download**: the full scaler's models are a system-managed download triggered by `downloadConfigurationModel`. This
   matches the 2026-12-07 owner decision (language packs / Apple Intelligence: system-managed assets, no app networking, clear
   message when missing), but it is an app-initiated download, so confirm with the owner that it counts the same as
   Translation's `prepareTranslation`. Never fall back to anything server-side.
4. **Video denoise**: `VTTemporalNoiseFilter` makes a denoise pack low priority.

## 1. Super resolution candidates

### 1.1 Real-ESRGAN `realesr-general-x4v3` (SRVGGNetCompact) — RECOMMEND (first pack)
- Task: 4× blind real-world SR (denoise + deblock + sharpen). Optional `-dn` denoise strength = weight interpolation with
  `realesr-general-wdn-x4v3` (could be baked as 2 packs or a converter flag).
- Code licence: BSD-3-Clause, https://github.com/xinntao/Real-ESRGAN/blob/master/LICENSE. Weights: GitHub release assets of the
  same repo (v0.2.5.0); no separate weights licence is stated, so they fall under the repository's BSD-3 (README lists them in
  the repo; confirm in the release notes when pinning SHA-256). Training data (DIV2K, Flickr2K, OST) is synthetic-degraded; no
  extra restriction stated by the authors.
- Size: ~1.2 M params → ~2.5 MB fp16 pack. 32 × (64→64 3×3 conv + PReLU), PixelShuffle ×4, plus bilinear-upsampled input residual.
- Core ML: only plain conv/PReLU/pixel_shuffle/interpolate: trivially convertible, ANE-friendly, no BatchNorm (tiles blend
  cleanly). Existing ports: MLX (https://huggingface.co/mlx-community/Real-ESRGAN-general-x4v3, search result), Qualcomm AI Hub
  ONNX/TFLite at 128×128 (https://huggingface.co/qualcomm/Real-ESRGAN-General-x4v3, search result), a CoreAI `.aimodel`
  (https://huggingface.co/coreai-community/Real-ESRGAN-CoreAI, search result). No confirmed Core ML `.mlpackage` of this exact
  variant, but the x4plus Core ML ports below prove the family converts.
- Cost (estimate, A17 Pro, ANE fp16, ~1.2 M MAC per input pixel ×1.31 tile overhead): 540p input → 4K ≈ 0.3–0.5 s/frame;
  720p → (2880p, downscale to 4K) ≈ 0.5–0.9 s; 1080p → (8K, downscale) ≈ 1.2–2 s. Memory < 100 MB.
- User feature: "Enhance / Upscale" toggle per clip (and an "Export at 4K with AI upscale" option) for clips whose source is
  smaller than the export size; also "Enhance photo" for still images (one-off, so even slow is fine).
- Risks: GAN flicker on video (no temporal model); over-smoothing of fine texture/faces; 1080p→4K is wasteful with a 4× model
  (prefer the built-in scaler or an x2 model where possible).
- Verdict: **recommend** — tiny, permissive, robust, cheapest path to a visible win.

### 1.2 Real-ESRGAN `realesr-animevideov3` — POSSIBLE (second variant, same converter)
- Same repo/licence (BSD-3). SRVGGNetCompact with 16 convs (~0.6 M params, ~1.2 MB fp16); trained for animation video, less
  flicker. Same contract; ~½ the cost of general-x4v3. Feature: "Anime / cartoon" style option of the upscaler.
  Verdict: possible — cheap to add once 1.1 exists, but niche for a CapCut-like audience.

### 1.3 Real-ESRGAN `RealESRGAN_x4plus` and `RealESRGAN_x2plus` (RRDBNet) — POSSIBLE ("High quality" mode)
- Licence: BSD-3 (same repo). ~16.7 M params → ~33 MB fp16.
- Core ML: already converted, e.g. https://huggingface.co/mlboydaisuke/Real-ESRGAN-x4-CoreML (BSD-3, iOS 17, 59 MB),
  https://huggingface.co/VincentGOURBIN/RealESRGAN-CoreML (fp16), john-rocky/CoreML-Models gallery
  (https://github.com/john-rocky/CoreML-Models, Real-ESRGAN/BSRGAN/ESRGAN 66.9 MB) — all from search results / the gallery
  README; strong evidence it converts (plain conv + LeakyReLU, dense concatenations, no BN).
- `x2plus` uses pixel-unshuffle so a 1080p input runs its trunk at 540p: right shape for 1080p → 4K.
- Cost (estimate, ~16.9 M MAC per trunk pixel): x2plus 1080p→4K or x4plus 540p→4K ≈ 4–7 s/frame on ANE. A 30 s 30 fps clip
  ≈ 1–1.5 h: photos and very short clips only, with progress + cancel + background-task warnings (heat).
- Verdict: possible — best general quality of the permissive models, but 10–15× slower than 1.1.

### 1.4 BSRGAN — POSSIBLE (alternative to 1.3)
- Code: Apache-2.0, https://github.com/cszn/BSRGAN/blob/master/LICENSE. Weights: linked from the repo (GitHub releases / Google
  Drive); no separate licence stated → under repo licence (unconfirmed for the weights file itself).
- Same RRDBNet architecture as ESRGAN (16.7 M, 33 MB fp16); Core ML port exists in john-rocky/CoreML-Models. Same cost as 1.3.
- Verdict: possible — interchangeable with x4plus; pick one, Real-ESRGAN has the better maintained release assets.

### 1.5 SwinIR (Real-SR x4, M/L) — REJECT for now
- Apache-2.0 code, https://github.com/JingyunLiang/SwinIR/blob/master/LICENSE; weights on GitHub releases (same licence, unconfirmed
  explicitly). ~11.9 M params (M). Shifted-window attention: window partition/roll/reshape + LayerNorm + softmax convert to Core ML
  but map poorly to the ANE; tiles must be multiples of the window (8). Estimated 3–10× slower than RRDBNet per pixel on device.
- Verdict: reject — quality gain over Real-ESRGAN on real footage is small relative to the cost.

### 1.6 HAT (Real-HAT-GAN) — REJECT
- Apache-2.0, https://github.com/XPixelGroup/HAT/blob/master/LICENSE. ~20.8 M params, channel attention + overlapping cross-attention
  windows: heavier than SwinIR. Verdict: reject — desktop-class.

### 1.7 RealBasicVSR — POSSIBLE later (temporal video SR)
- Apache-2.0, https://github.com/ckkelvinchan/RealBasicVSR/blob/master/LICENSE (BasicVSR++ also Apache, MMEditing). Weights on
  Dropbox/Google Drive from the README (no separate licence; needs a stable mirror for CI — risk).
- ~6.3 M params (~13 MB fp16). Cleaning module + bidirectional recurrent propagation with SPyNet flow and `flow_warp`
  (`grid_sample` → Core ML `resample`, GPU only, not ANE). Bidirectional recurrence needs the whole sequence: convert one
  recurrent step (frame, flow-warped hidden state in/out) and drive the propagation from Swift in chunks of ~15–30 frames with
  overlap, or use forward-only propagation.
- Cost (estimate): 2–6 s/frame at 540p input, plus the hidden-state memory per chunk. Temporal consistency is its whole point.
- Verdict: possible later — the built-in `VTSuperResolutionScaler` (.video, flow-based) covers temporal SR for ≤1440×1080 already;
  only worth it if device tests show unacceptable flicker from 1.1 on 1080p sources.

## 2. Face restoration

### 2.1 GFPGAN v1.4 (clean architecture) — POSSIBLE, licence-risky
- Code: Apache-2.0 "except for the third-party components listed below", https://github.com/TencentARC/GFPGAN/blob/master/LICENSE —
  the list includes **StyleGAN2 under the NVIDIA Source Code License** (non-commercial use limitation, section 3.3). The v1.3/1.4
  "clean" architecture avoids NVIDIA's custom CUDA ops but is a StyleGAN2-derived decoder; weights (GitHub release v1.3.4) are
  trained on **FFHQ**, which NVIDIA distributes under CC BY-NC-SA 4.0. Treat as **risky / needs owner review**.
- ~80 M params (~170 MB fp16; john-rocky's fp32 port is 337 MB). Input: aligned 512×512 face crop. Core ML port exists
  (john-rocky/CoreML-Models). Modulated conv uses per-sample weights (grouped conv trick) — converts, mostly GPU.
- Pipeline: Vision `VNDetectFaceLandmarksRequest` (already in the app for 044 face blur) → affine-align to the FFHQ template →
  model → inverse-warp + feathered paste. Cost ≈ 0.3–1 s per face per frame (estimate).
- Feature: "Restore faces" for old photos / low-res clips. Risk: identity drift, flicker on video (needs temporal smoothing of
  landmarks), licence.
- Verdict: possible — only after the owner accepts the StyleGAN2/FFHQ question; otherwise reject.

### 2.2 CodeFormer — REJECT
- **S-Lab License 1.0: "Redistribution and use for non-commercial purpose"**, https://github.com/sczhou/CodeFormer/blob/master/LICENSE.
  Non-commercial → fails requirement 1.

Other face models (GPEN, RestoreFormer++) not checked in depth: licences unconfirmed.

## 3. Video denoise

- **Built-in `VTTemporalNoiseFilter` (iOS 26)** — use first; temporal (past + future frames), no pack.
- **FastDVDnet** — POSSIBLE fallback. Licence now MIT-style ("Copyright 2024 Matias Tassano … Permission is hereby granted, free of
  charge…"), https://github.com/m-tassano/fastdvdnet/blob/master/LICENSE (older copies were GPL — pin a commit after the 2024 relicense).
  ~2.5 M params (~5 MB), 5 input frames + noise-level map, plain U-Net with pixel shuffle, no flow → easy Core ML, ANE-friendly.
  Trained on synthetic Gaussian noise, so it under-performs on real phone noise. ~0.2–0.5 s/frame at 1080p (estimate, tiled 512).
- **NAFNet (SIDD width32)** — POSSIBLE for stills. MIT, https://github.com/megvii-research/NAFNet/blob/master/LICENSE; weights
  linked from README (Google Drive / Baidu: CI download risk). ~17 M params (~35 MB). LayerNorm + SimpleGate + global-pool channel
  attention: global pooling makes small tiles inconsistent; use ≥512 tiles. Real-noise (SIDD) trained.
- **Restormer** — MIT (https://github.com/swz30/Restormer/blob/master/LICENSE.md), 26 M params, transposed attention; heavy. Reject.
- **SCUNet** — Apache-2.0 (https://github.com/cszn/SCUNet/blob/master/LICENSE), 9 M, Swin blocks; possible but slower than NAFNet.
- Verdict for the area: no pack needed now; revisit only if `VTTemporalNoiseFilter.isSupported` is false on target devices.

## 4. Colorization of old footage

### 4.1 DDColor (paper_tiny / modelscope) — RECOMMEND (best non-SR pack)
- Code: Apache-2.0, https://github.com/piddnad/DDColor/blob/master/LICENSE. Weights: HF `piddnad/DDColor-models`
  (https://huggingface.co/piddnad/DDColor-models) and ModelScope `damo/cv_ddcolor_image-colorization`; HF mirrors of the ModelScope
  checkpoint are tagged apache-2.0 (search results; card not readable here → **weights licence: likely Apache-2.0, confirm on the
  card when pinning**). Trained on ImageNet: one conversion notes an ImageNet-terms caveat (training data, not a redistribution ban).
- Size: tiny ≈ ConvNeXt-T encoder + multi-scale decoder, ~55 M params (~110 MB fp16, estimate); large ≈ ConvNeXt-L, ~230 M (reject on size).
- Core ML: ConvNeXt (depthwise conv, LayerNorm, GELU) + transformer decoder with learnable colour queries over small feature maps
  (attention sequence lengths are small at 512 input) — convertible; john-rocky/CoreML-Models lists "DDColor Tiny" (details not read).
- Contract: input `image` [1,3,512,512] grey RGB 0…1 (L channel replicated), output `ab` [1,2,512,512] in Lab ab range. The app
  upsamples ab to full resolution and recombines with the original full-res L → **no tiling, any output resolution**.
- Cost ≈ 0.15–0.4 s/frame (estimate). Flicker between frames: colour of objects can jump; mitigate by temporal smoothing of the ab
  map (EMA with scene-cut reset) — the app already has scene detection (049).
- Feature: "Colorize" effect for black-and-white clips/photos.
- Verdict: **recommend** — permissive, single-pass, resolution-independent, clear "wow" feature.

### 4.2 DeOldify — POSSIBLE (alternative)
- Code MIT, https://github.com/jantic/DeOldify/blob/master/LICENSE; README: "The model weights … are trained by ourselves and are
  released under the MIT license." Has a dedicated **video** model (more stable than artistic). ResNet-101/34 U-Net with
  self-attention and spectral norm, fastai — convert via a clean PyTorch re-implementation. ~250 MB fp16-class (large).
  Original weight host (data.deepai.org) has been unreliable; needs a stable mirror + SHA-256 for CI.
- Same ab/chroma trick (render at ~336–512 px, recombine with full-res luminance). Older, lower quality than DDColor.
- Verdict: possible — the cleanest licence statement for weights, but larger and older; fallback if DDColor's weights licence fails.

## 5. Low-light enhancement

- **Zero-DCE / Zero-DCE++** — REJECT: "for non-commercial use only … CC BY-NC 4.0", https://github.com/Li-Chongyi/Zero-DCE.
- **Retinexformer** — POSSIBLE. MIT, https://github.com/caiyuanhao1998/Retinexformer/blob/master/LICENSE.txt. ~1.6 M params (~3 MB),
  ~15.6 GFLOPs at 256² (paper). Channel-wise attention (no long sequences) → convertible. Trained on LOL/SID/etc. (dataset terms
  unconfirmed; LOL is research-released). Images trained on are tiny; on 1080p use 512 tiles with 32 px overlap or run at low res and
  apply as a gain map. ~0.1–0.3 s/frame (estimate). Weights on Google Drive/Baidu (CI download risk).
- **SCI (Self-Calibrated Illumination)** — licence unconfirmed (no LICENSE found at https://github.com/vis-opt-group/SCI) → reject until clarified.
- Built-in fallback: Core Image (`CIHighlightShadowAdjust`, auto-adjust filters) and the existing auto-color (048) already give a
  non-ML "brighten" path. Verdict: low priority.

## 6. Pack I/O contract for super resolution (proposed `superResolution` kind)

Modelled on the RIFE `frameInterpolation` contract (Float32 I/O, FLOAT16 compute, iOS 18 ML Program):
- manifest: `kind: "superResolution"`, `scale: 4` (or 2), `tileSize: 256`, `tilePad: 16`, `inputColor: "sRGB"`, `temporal: false`.
- input `image` [1, 3, 256, 256] RGB 0…1 (fixed shape: best for ANE; optionally an enumerated batch dim of 1/4 for batched tiles);
- output `output` [1, 3, 1024, 1024] RGB 0…1 (clamp in-model).
- Optional second input `denoise` [1] for general-x4v3's dn interpolation (or bake two packs).
- Converter self-check like RIFE: traced vs eager on a random tile, max abs diff < 1e-2 in fp16.

## 7. Tiling strategy (1080p / 4K)

- Fixed model input **256 × 256**, of which the **inner 224 × 224** is kept: **16 px pad (context) on every side** at input
  resolution (Real-ESRGAN's own `tile_pad` default is 10; 16 covers most of the effective receptive field of the compact net).
  For RRDBNet use 24–32 px pad (larger receptive field), i.e. inner 192–208.
- Tile grid with stride 224 (last row/column shifted inward so it ends at the edge, never padded with zeros inside the image);
  at the frame border use reflect padding for the 16 px context.
- Blending: these nets have no BatchNorm or global pooling, so a hard crop of the padded border is already almost seamless; to
  hide residual GAN texture differences, additionally keep **8 px (input) = 32 px (output) of overlap** and blend with a linear
  (or raised-cosine) feather weight, accumulating `sum(w·tile)` and `sum(w)` into Float16 Metal textures, then divide.
  Do the slicing, feathering and final resize with Core Image / Metal (no CPU copies); feed `MLMultiArray` backed by `IOSurface`
  or use `CVPixelBuffer` image inputs where possible.
- Counts (stride 224): 540p (960×540) → 5×3 = 15 tiles; 720p → 6×4 = 24; 1080p → 9×5 = 45; 1440×1080 → 7×5 = 35.
  Overhead (256/224)² ≈ 1.31× compute.
- Output size policy: SR only when the clip's source is smaller than the export size; 4× result is then resampled (Lanczos /
  `CILanczosScaleTransform`) to the exact placement size. For 1080p → 4K prefer, in order: built-in scaler (if source ≤ 1440×1080),
  x2plus pack, general-x4v3 on 1080p then downscale.
- Batching: submit 4–8 tiles per `predictions(fromBatch:)` call; run export SR as a separate pre-pass that writes an intermediate
  ProRes/HEVC file of the upscaled clip (cache keyed by asset + model + params) so preview and the AVComposition stay real-time,
  like the Reverse feature writes a new clip.
- 4K source: no SR (already at target). HDR clips: convert to SDR BT.709 for the model or skip SR (the models are sRGB-trained).

## 8. Seconds per frame, A17 Pro (estimates; measure in device batch)

Assumes ~4–6 TFLOPS effective fp16 on the ANE, tile overhead 1.31×. Real numbers can be 2× off either way.

| Model | 540p→4K | 720p→4K | 1080p→4K | 60 s clip @30 fps (720p) |
|---|---|---|---|---|
| Apple `VTSuperResolutionScaler` (.video) | unknown, likely fastest | unknown | not supported on iOS (>1440 wide) | — |
| realesr-animevideov3 | 0.15–0.25 s | 0.25–0.45 s | 0.6–1 s | ~8–14 min |
| realesr-general-x4v3 | 0.3–0.5 s | 0.5–0.9 s | 1.2–2 s | ~15–27 min |
| RealESRGAN x4plus / x2plus | 4–7 s | 7–12 s (x4) | 4–7 s (x2plus) | ~3.5–6 h |
| SwinIR-M real | 15–40 s | — | — | impractical |
| DDColor tiny (any res, 512 internal) | 0.15–0.4 s | same | same | ~5–12 min |
| GFPGAN v1.4 (per face) | 0.3–1 s | same | same | depends on faces |

Thermal throttling on long exports is likely (AGENTS.md lists heat as an unknown): show estimated time before starting, allow
cancel/resume, keep the device awake only with consent.

## 9. Ranked recommendation (best first)

1. **Built-in `VTSuperResolutionScaler` / `VTTemporalNoiseFilter` / `VTFrameRateConversion` (no pack)** — gate on `isSupported`;
   covers ≤1440×1080 SR, denoise and 4K interpolation with zero licence risk (confirm the system model download with the owner).
2. **Real-ESRGAN realesr-general-x4v3 pack** — build first: BSD-3, ~2.5 MB, trivial conversion (pure convs), ~0.5 s/frame for
   720p, fills the 1080p-source gap and devices without the built-in scaler, and gives "Enhance photo" for free.
3. **DDColor (tiny) colorization pack** — Apache-2.0 (confirm weights card), resolution-independent, distinctive feature.
4. **Real-ESRGAN x2plus / x4plus "High quality" pack** — same converter, slow; photos and short clips.
5. realesr-animevideov3 (cheap add-on); RealBasicVSR (only if flicker is a problem); Retinexformer, FastDVDnet, NAFNet (only
   where Apple's filters are missing); DeOldify (fallback if DDColor licence fails).
6. GFPGAN — only after owner review of StyleGAN2 (NVIDIA licence) + FFHQ (CC BY-NC-SA) provenance.
Rejected: CodeFormer (S-Lab non-commercial), Zero-DCE (CC BY-NC), SCI (licence unconfirmed), HAT/SwinIR/Restormer (too heavy).

**Build first: realesr-general-x4v3**, because it is the smallest, most permissive and lowest-risk conversion in the area, reuses
the RIFE pack pipeline almost unchanged (fixed-shape image-to-image), and is the only way to upscale 1080p sources on iOS 26,
where Apple's video super-resolution scaler stops at 1440 × 1080. The same converter then produces animevideov3 and x2plus/x4plus.

## Sources
- WWDC25 300: https://developer.apple.com/videos/play/wwdc2025/300/
- VideoToolbox docs (fetched as .md): vtsuperresolutionscalerconfiguration, …/init(frameWidth:frameHeight:scaleFactor:inputType:usePrecomputedFlow:qualityPrioritization:revision:),
  vtlowlatencysuperresolutionscalerconfiguration, vtframerateconversionconfiguration (+ init), vtlowlatencyframeinterpolationconfiguration (+ init),
  vttemporalnoisefilterconfiguration, vtmotionblurconfiguration — all under https://developer.apple.com/documentation/videotoolbox/
- MetalFX: https://developer.apple.com/documentation/metalfx/mtlfxspatialscalerdescriptor, …/mtlfxframeinterpolatordescriptor
- Forums: https://developer.apple.com/forums/thread/814646, https://developer.apple.com/forums/tags/videotoolbox
- Licences: Real-ESRGAN, SwinIR, HAT, BSRGAN, RealBasicVSR, BasicVSR_PlusPlus, GFPGAN, CodeFormer, DeOldify, DDColor, NAFNet, Restormer,
  fastdvdnet, Retinexformer, SCUNet, BasicSR LICENSE files on github.com (paths above); Zero-DCE README.
- Core ML ports: https://github.com/john-rocky/CoreML-Models, https://huggingface.co/mlboydaisuke/Real-ESRGAN-x4-CoreML,
  https://huggingface.co/VincentGOURBIN/RealESRGAN-CoreML (search results; HF not fetchable from this session).

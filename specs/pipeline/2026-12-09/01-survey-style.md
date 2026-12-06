# Survey: stylisation / artistic looks and depth (OpenCut model packs)

Area: neural style transfer (fixed and arbitrary style), cartoon/anime looks, temporal consistency for video,
and monocular depth for depth-of-field / 3D-photo effects. Date: 2026-12-06.

Access notes: GitHub repository files were read through `raw.githubusercontent.com` (LICENSE and README of each repo
below, quoted where it matters). **huggingface.co, kaggle.com, modelscope.cn and nonstrict.eu could not be reached from
this session**, so Hugging Face model cards (Apple's Core ML conversions, Depth Anything weights cards) and the Kaggle/TF Hub
Magenta card are marked "unconfirmed" where only they would settle a fact.

## TL;DR

1. **The best "style" option needs no third-party weights at all: Create ML `MLStyleTransfer` runs on iOS.** Apple documents
   it as available on iOS/iPadOS 15+ ([MLStyleTransfer](https://developer.apple.com/documentation/createml/mlstyletransfer),
   [init(trainingData:parameters:)](https://developer.apple.com/documentation/createml/mlstyletransfer/init(trainingdata:parameters:))),
   and WWDC21 demoed training a style filter **on an iPad** from one style image plus "a few tens of photos"
   ([WWDC21-10037](https://developer.apple.com/videos/play/wwdc2021/10037/)). OpenCut targets iOS 26, so the user can pick
   *any* picture as a style, OpenCut trains a small model on the device with frames of the user's own clip as the content set,
   and then applies it. No pack, no constitution question, no licence of weights (the user's own picture is the only input).
   Caveat: Create ML may download Apple training assets (`MLStyleTransfer.downloadAssets()` exists,
   [doc](https://developer.apple.com/documentation/createml/mlstyletransfer/downloadassets())); that is a system-managed
   asset like language packs (allowed by the 2026-12-07 decision), but it must be checked on a device (first-run download,
   offline behaviour, training time, memory).
2. **Built-in styles trained by OpenCut itself** (Create ML in CI, or `pytorch/examples` code, BSD-3) from **CC0 museum
   paintings** are feasible and avoid third-party weights, but CI training time on a GPU-less macOS runner is unknown.
3. **Reject every anime/cartoon GAN checked**: AnimeGANv2/v3 (non-commercial), White-box Cartoonization (CC BY-NC-SA),
   fast-neural-style by Johnson (personal/research only), AnimeGANv2-pytorch (weights derived from the non-commercial
   originals), CartoonGAN (weights trained on films, licence unconfirmed).
4. **Depth: Depth Anything V2 *Small* is Apache-2.0 (code and the Small weights; Base/Large/Giant are CC-BY-NC-4.0)** and Apple
   itself publishes a Core ML conversion (unconfirmed from here). Good pack for depth-of-field blur, focus pulls and 2.5D
   parallax. Apple has **no public iOS API for depth of arbitrary video** (only Portrait photo depth, LiDAR/dual-camera capture
   and Cinematic-mode videos).

## Candidates: style transfer

### 1. Create ML `MLStyleTransfer`, trained on the device (no pack)

- Task: per-image/per-frame style transfer from one style image. Algorithms `cnn` (quality) and `cnnLite` (speed, "video")
  ([ModelAlgorithmType](https://developer.apple.com/documentation/createml/mlstyletransfer/modelparameters/modelalgorithmtype)).
  Parameters: `maxIterations`, `styleStrength`, `textelDensity` (scale of style features), validation image
  ([ModelParameters](https://developer.apple.com/documentation/createml/mlstyletransfer/modelparameters)).
  Data: `.images(styleImage:contentDirectory:processingOption:)` ([DataSource](https://developer.apple.com/documentation/createml/mlstyletransfer/datasource)).
- Licence: Apple SDK framework; the trained model is the developer's/user's own. Inputs are the user's picture and frames.
- Size / speed (WWDC20-10642, [video](https://developer.apple.com/videos/play/wwdc2020/10642/)): "a few minutes" for 400
  iterations on a Mac; model "under one megabyte"; video-optimised model "up to 120 frames per second" on A13. A forum user
  reports 6.7 MB exported models ([forum 651825](https://developer.apple.com/forums/thread/651825)). Input size is fixed by the
  model (forum reports 512×512 for the video model, unconfirmed).
- On-device training cost: unknown (WWDC21 shows it live on an iPad, gives no duration). Expect minutes and high memory;
  must run as a cancellable background task with progress, `MLTrainingSession` checkpoints allow resume.
- Integration: `MLStyleTransfer.train(...)` → `write(to:)` → `MLModel.compileModel` → store the compiled model in the project
  folder (it is user data, like a LUT). Apply per frame in `FrameRenderer` (fast enough for live preview with `cnnLite`), with a
  strength slider done in the app (dissolve original ↔ stylised).
- User feature: "Estilo a partir de uma imagem" — pick a photo/painting, choose "Imagem" or "Vídeo", train once, then it is a
  look like any filter, reusable across projects.
- Risks: (a) iOS framework parity: WWDC21 says "most" Create ML templates train on iPhone/iPad; style transfer was the demo,
  so it should be in; (b) asset download on first use (needs a clear "precisa baixar recursos do sistema" message and an
  offline error); (c) does not run in the Simulator / CI host tests (probably), so only device-testable; (d) training time and
  heat on iPhone.
- **Verdict: recommend (first).** Zero third-party weights, arbitrary styles, tiny fast models, fits the constitution today.

### 2. OpenCut-trained built-in styles (CC0 paintings), Create ML or `pytorch/examples` in CI

- Idea: ship 6–10 ready styles (or publish them as an "OpenCut Styles" pack) trained by the project from public-domain art.
- Style images, CC0/public domain with clear terms: The Met Open Access (CC0,
  [policy](https://www.metmuseum.org/hubs/open-access)), Art Institute of Chicago (CC0,
  [open access](https://www.artic.edu/open-access/open-access-images)), Rijksmuseum (public domain/CC0,
  [Rijksstudio](https://www.rijksmuseum.nl/en/research/conduct-research/data/policy)), National Gallery of Art (CC0,
  [open access](https://www.nga.gov/open-access-images.html)). Examples: Hokusai "Great Wave" (Met), Van Gogh "Wheat Field with
  Cypresses" (Met), Monet water lilies and Seurat "La Grande Jatte" (AIC), Rembrandt/Vermeer (Rijksmuseum). Avoid the classic
  demo styles: `rain-princess` in pytorch/examples is a painting by Leonid Afremov (d. 2019, in copyright).
- Content images: training-only (never redistributed). Prefer a set with permissive terms, e.g. Open Images (CC BY images) or
  COCO; the Create ML app offers a downloadable set of "a few hundred natural images" (WWDC20), its terms for scripted use are
  unconfirmed.
- Route A, Create ML in CI: a Swift script on `macos-26` calling `MLStyleTransfer` (macOS 11+). Output < 1–7 MB per style.
  **Unknown: training time on GitHub's virtualised Apple-silicon runners, which reportedly expose no usable GPU/MPS**
  ([runner-images#9254](https://github.com/actions/runner-images/issues/9254),
  [pytorch#125197](https://github.com/pytorch/pytorch/issues/125197)); a one-style trial job is the first step. Also unknown
  whether Create ML accepts CPU-only training.
- Route B, `pytorch/examples/fast_neural_style` (BSD-3-Clause,
  [LICENSE](https://github.com/pytorch/examples/blob/main/LICENSE)): `TransformerNet` ~1.7 M params (~3.4 MB fp16), plain
  conv + InstanceNorm + nearest upsample, trivially convertible (many community Core ML conversions exist). Training needs VGG16
  (torchvision, BSD; VGG weights CC-BY-4.0 from Oxford) and ~2 epochs of COCO on a GPU in the original recipe; on a CPU-only
  runner that is days, so a reduced recipe (≈10k images, 256 px, a few thousand iterations, under the 6 h job limit) or a
  self-hosted Mac is needed. Advantage over Create ML: we control the loss, so we can add a temporal-stability term (see below).
- Constitution: these are not third-party weights; whether OpenCut-trained weights may be **bundled** in the app (≤ 1 MB each
  with Create ML) or must still be a pack is an owner decision.
- **Verdict: possible (second).** Clean licences; feasibility hinges on a CI trial.

### 3. Fast neural style, pretrained weights (pytorch/examples, jcjohnson/fast-neural-style)

- pytorch/examples code BSD-3; the four `saved_models.zip` weights come from a Dropbox link in the README
  ([README](https://github.com/pytorch/examples/tree/main/fast_neural_style)) with **no separate weights licence (unconfirmed;
  presumably BSD-3)**, and one style is a copyrighted painting (Afremov); `candy`/`mosaic` image provenance unknown.
- jcjohnson/fast-neural-style (Lua, the original): README "Free for personal or research use; for commercial use please contact
  me" ([README](https://github.com/jcjohnson/fast-neural-style)) → non-commercial.
- **Verdict: reject the pretrained weights** (unclear provenance/licence); reuse the BSD-3 *code* for route 2B.

### 4. AdaIN (arbitrary style in real time, Huang & Belongie 2017)

- Code: naoto0804/pytorch-AdaIN MIT ([LICENSE](https://github.com/naoto0804/pytorch-AdaIN/blob/master/LICENSE)); original
  xunhuang1995/AdaIN-style MIT ([LICENSE](https://github.com/xunhuang1995/AdaIN-style/blob/master/LICENSE)). Weights
  (`vgg_normalized.pth`, `decoder.pth`) are released in the same repos; no separate weights licence (treated as MIT,
  **weights terms unconfirmed**). Decoder trained on MS-COCO + WikiArt (WikiArt images are partly copyrighted; training data
  not redistributed, but flag).
- Size: VGG19 up to relu4_1 ~3.5 M + decoder ~3.5 M ≈ 7 M params, ~14 MB fp16. ~80 GMAC at 512² → tens of ms on ANE (estimate).
- Core ML: only conv/ReLU/reflection pad/nearest upsample/mean-std ops; converts cleanly. Ideal as a **multifunction** ML Program
  (coremltools 8+, iOS 18): `encodeStyle(style 512×512) → features` once, `stylize(content, features, alpha)` per frame.
- I/O: `content` float [1,3,H,W] 0–1 (H, W multiples of 8, enumerated sizes like RIFE), `style` float [1,3,512,512] 0–1,
  `alpha` float [1] → `output` float [1,3,H,W] 0–1.
- Quality: weaker than per-style models (washed textures), more flicker on video.
- **Verdict: possible**, but Create ML on-device training (1) covers "any style" with no third-party weights, so low priority.

### 5. Magenta arbitrary image stylization (Ghiasi et al. 2017)

- Code Apache-2.0 ([magenta LICENSE](https://github.com/magenta/magenta/blob/main/LICENSE)); checkpoint linked from the README
  on `storage.googleapis.com` ([README](https://github.com/magenta/magenta/tree/main/magenta/models/arbitrary_image_stylization))
  with no separate terms; the TF Hub/Kaggle card licence (believed Apache-2.0) is **unconfirmed** (Kaggle unreachable).
  Training data: Painter-by-Numbers (WikiArt, Kaggle competition data) + DTD + ImageNet → flag.
- Two nets: style predictor (Inception-v3, or a MobileNetV2 distillation in the TFLite release) → 100-d style vector; transfer net
  with conditional instance norm. TFLite fp16/int8 variants are a few MB.
- Core ML: TF1 graph; coremltools has no TFLite frontend; TF1 frontend support in coremltools 9 is uncertain → practical route is a
  PyTorch re-implementation with ported weights (no known maintained port; unconfirmed).
- **Verdict: reject for now**: conversion effort and dataset provenance, for a result similar to AdaIN.

### 6. AnimeGANv2 / AnimeGANv3 (incl. bryandlee/animegan2-pytorch)

- AnimeGANv2 README: "freely available ... for non-commercial purposes ... Regarding the request for commercial use, please contact
  us" ([README](https://github.com/TachibanaYoshino/AnimeGANv2#license)); AnimeGANv3 same wording
  ([README](https://github.com/TachibanaYoshino/AnimeGANv3)).
- animegan2-pytorch code is MIT ([LICENSE](https://github.com/bryandlee/animegan2-pytorch/blob/main/LICENSE)), but `paprika`/
  `celeba_distill` weights are converted from the non-commercial originals; `face_paint_512_v1/v2` and the webtoon model are on
  Google Drive with no stated licence and are distilled from a Naver-webtoon model (copyrighted training art).
- Technically easy (small generator, ~2–8 MB) and popular, which makes the licence the only blocker.
- **Verdict: reject** (non-commercial / unclear weights).

### 7. White-box Cartoonization, CartoonGAN, DCT-Net

- White-box Cartoonization: "Licensed under the CC BY-NC-SA 4.0 ... Commercial application is prohibited"
  ([README](https://github.com/SystemErrorWang/White-box-Cartoonization#license)) → **reject**.
- CartoonGAN (Yijunmaverick/CartoonGAN-Test-Pytorch-Torch): test code MIT
  ([LICENSE](https://github.com/Yijunmaverick/CartoonGAN-Test-Pytorch-Torch/blob/master/LICENSE)); weights (Hayao, Hosoda,
  Shinkai, Paprika) converted from the CVPR 2018 authors' models trained on frames of commercial films, weights licence
  **unconfirmed** → **reject**.
- DCT-Net (Alibaba, portrait/full-image cartoon): code Apache-2.0
  ([LICENSE](https://github.com/menyifang/DCT-Net/blob/main/LICENSE)); weights on ModelScope, licence **unconfirmed**
  (unreachable); the authors themselves say they cannot share training exemplars "due to the copyright issues"; TF pipeline with
  face detection + compound models. **Possible later** only if ModelScope terms are confirmed Apache-2.0.

## Temporal consistency (flicker)

Per-frame feed-forward stylisers flicker: small input changes (sensor noise, compression, lighting) are amplified, and
InstanceNorm statistics change frame to frame. Options, cheapest first:

1. **App-side, no model** (works for Create ML models and any pack): denoise the input first (`CINoiseReduction` or a light
   temporal blend), stylise at a fixed internal resolution, then **flow-guided blending**: Vision `VNGenerateOpticalFlowRequest`
   (on device, iOS 14+) between frame t-1 and t, warp the previous *stylised* frame, and blend it with the current one
   (e.g. 0.6/0.4) where forward-backward flow agrees, using the current frame alone at occlusions (Bonneel et al. 2015-style
   blind consistency). Requires sequential processing → do it in a **bake** ("Estilizar clipe" writes a new file, like
   `SlowMotionRenderer`), keep live preview per-frame and approximate.
2. **Training-time**, for route 2B: add a stability loss (Gupta et al. 2017: perturb the input with noise, penalise output
   change, no flow needed) or a flow-based temporal loss (Ruder et al. 2016/2018; ReCoNet 2018). Create ML's `cnnLite`
   "video" option is pitched for real time; its flicker is unknown → device test.
3. **Learned post-processor**: Lai et al. 2018 "Learning Blind Video Temporal Consistency", code MIT
   ([LICENSE](https://github.com/phoenix104104/fast_blind_video_consistency/blob/master/LICENSE)), weights licence
   unconfirmed; a ConvLSTM taking (frame t, frame t-1, processed t, output t-1) → output t; convertible with the LSTM state as
   explicit inputs/outputs. Generic "stabilise any per-frame effect" pack (style, depth, auto colour). **Possible later.**

## Candidates: depth

### 8. Depth Anything V2 Small (relative depth)

- Code Apache-2.0 ([LICENSE](https://github.com/DepthAnything/Depth-Anything-V2/blob/main/LICENSE)). README: "Depth-Anything-V2-
  Small model is under the Apache-2.0 license. Depth-Anything-V2-Base/Large/Giant models are under the CC-BY-NC-4.0 license"
  ([README](https://github.com/DepthAnything/Depth-Anything-V2#license)). → only **Small** qualifies. Backbone DINOv2 is
  Apache-2.0. Training used synthetic data + pseudo-labelled real images (flag only).
- Size: ~24.8 M params, ~50 MB fp16.
- Core ML: **Apple publishes `apple/coreml-depth-anything-v2-small`** (F16/F32 ML Program, Hugging Face, Apache-2.0, used in
  Hugging Face's `coreml-examples` depth demo app) — strong evidence; card details (input 518×392, ~tens of ms per frame on
  recent iPhones) **unconfirmed** because huggingface.co was unreachable. Ops: ViT-S/14 + DPT head, bicubic resize of position
  embeddings (fine at fixed enumerated shapes). Our own conversion in `model-packs.yml` is straightforward (torch.jit.trace).
- Cost: estimate 20–50 ms per frame on A17/A18 ANE at 518×392; bake at 10–30 fps of the clip, upsample in the app.
- I/O contract (kind `depth`): `image` float [1,3,H,W] 0–1 (ImageNet mean/std baked into the model), H, W multiples of 14 from
  an enumerated list (518×294, 518×392, 392×518, 294×518, 518×518); `depth` float [1,1,H,W] relative inverse depth (bigger =
  nearer). App: per-frame percentile normalisation (2–98 %) with temporal smoothing of the scale/shift and an EMA on the map,
  edge-aware upsampling guided by the full-resolution frame, cache as a grey proxy video next to the clip.
- User features: **"Desfoque de profundidade"** (portrait-style blur for any clip: feed the map as disparity to `CIDepthBlurEffect`
  or as a mask to `CIMaskedVariableBlur`), keyframed **focus pull** (focal plane over time), depth fog / background darkening,
  **2.5D parallax "foto 3D"** for photos (displace by depth while panning), text "behind" the scene by depth threshold.
- Risks: per-frame flicker (mitigated above or by #9), edges around hair (blend with Vision person/foreground masks OpenCut
  already uses), 50 MB pack.
- **Verdict: recommend** (best depth candidate; build first in the depth area).

### 9. Video Depth Anything Small (temporally consistent depth)

- Code Apache-2.0 ([LICENSE](https://github.com/DepthAnything/Video-Depth-Anything/blob/main/LICENSE)); README: "Video-Depth-
  Anything-Small model is under the Apache-2.0 license. Video-Depth-Anything-Base/Large model is under the CC-BY-NC-4.0 license"
  ([README](https://github.com/DepthAnything/Video-Depth-Anything#license)). Small: 28.4 M params (~57 MB fp16).
- Adds temporal attention over windows of frames (offline mode) → large inputs [1, T, 3, H, W], heavy memory on iPhone; the
  experimental streaming mode caches attention states per frame (state as I/O is possible in Core ML, but the authors report a
  quality drop without fine-tuning). No known Core ML conversion.
- **Verdict: possible later** — try only if #8 + app-side smoothing flickers too much.

### 10. Apple Depth Pro (metric depth)

- Licence: Apple sample-code licence (use, reproduce, modify, redistribute; no non-commercial clause), and the README says "The
  model weights are released under the [LICENSE] terms" ([README](https://github.com/apple/ml-depth-pro#license),
  [LICENSE](https://github.com/apple/ml-depth-pro/blob/main/LICENSE)). So the licence is acceptable.
- Size: two DINOv2 ViT-L encoders (~950 M params, ~1.9 GB fp16), 1536×1536 input; "0.3 s on a standard GPU". Far too heavy
  per frame on an iPhone; borderline for single photos on an iPad Pro. Core ML conversion: unconfirmed.
- **Verdict: reject** (size), Depth Anything V2 Small covers the feature.

### Does Apple already give depth for arbitrary video?

No public API found. Depth exists only when captured: `AVDepthData` in Portrait photos, LiDAR/dual-camera capture
(`AVCaptureDepthDataOutput`), and **Cinematic-mode videos**, which third-party apps can re-focus with the Cinematic framework
(`CNAssetInfo`, `CNScript`, `CNRenderingSession`, iOS 17+) — worth supporting separately for iPhone-shot Cinematic clips. iOS 26
"Spatial Scenes" builds depth from a single photo but only in system UI (Photos, Lock Screen)
([9to5mac](https://9to5mac.com/2025/06/10/psa-spatial-scenes-will-work-on-any-iphone-running-ios-26/)); the WWDC26 Vision session
adds tap-to-segment, not depth ([WWDC26-237](https://developer.apple.com/videos/play/wwdc2026/237/)). Vision's person and
foreground-instance masks (already used by OpenCut 042) give a two-layer "blur background" without depth.

## Non-ML baseline (already possible, zero licence)

OpenCut's `FilterLibrary` already has `CIComicEffect`, `CICrystallize`, `CIPixellate`, `CIColorPosterize`. Cheap extra artistic
looks with Core Image/Metal kernels and no model: Kuwahara (oil paint), toon (bilateral smoothing + posterize + `CILineOverlay`
edges), `CIPointillize`, `CIEdgeWork`, halftone (`CIDotScreen`/`CICMYKHalftone`), watercolour (blur + edge darkening + paper
texture). These are flicker-free and real time; ship them regardless, they set the bar the ML styles must beat.

## Ranked recommendation

| Rank | Candidate | Weights licence | Size | Verdict |
|---|---|---|---|---|
| 1 | Create ML `MLStyleTransfer` trained **on device** from the user's image | none (user data) | < 1–7 MB per style | recommend |
| 2 | Depth Anything V2 Small pack (depth blur, focus pull, 2.5D photo) | Apache-2.0 (Small only) | ~50 MB fp16 | recommend |
| 3 | OpenCut-trained built-in styles from CC0 paintings (Create ML or pytorch/examples BSD-3 in CI) | OpenCut's own | 1–4 MB per style | possible (CI trial) |
| 4 | AdaIN arbitrary-style pack | MIT (weights unconfirmed) | ~14 MB | possible |
| 5 | Blind video temporal consistency pack (Lai 2018) | MIT code, weights unconfirmed | small | possible later |
| 6 | Video Depth Anything Small | Apache-2.0 | ~57 MB | possible later |
| 7 | DCT-Net | code Apache-2.0, weights unconfirmed | — | possible if confirmed |
| — | Magenta arbitrary stylization | Apache-2.0 code, card unconfirmed; dataset flags | few MB | reject for now |
| — | AnimeGANv2/v3, animegan2-pytorch, White-box, CartoonGAN, Johnson pretrained, Depth Pro | NC / unclear / too big | — | reject |

**Build first: on-device Create ML style transfer (#1).** It delivers the headline CapCut-style "AI art" feature for *any*
style, needs no pack, no third-party weights and no constitution change, produces tiny fast models usable in live preview, and the
same per-frame + bake pipeline (strength blend, flow-guided temporal smoothing) is then reused for any later style pack. The
first task is a device spike: train from one image + ~30 frames of a clip with `cnnLite`, measure time/memory/heat, check the
asset download and offline error, and look at flicker. **In parallel, Depth Anything V2 Small is the best pack to build** with
the existing `model-packs.yml` route (Apache-2.0, Apple's own Core ML conversion proves it converts), new `ModelKind.depth`
with the contract above.

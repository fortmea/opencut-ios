# Survey: segmentation, matting, tracking, inpainting (model packs for OpenCut)

Date: 2026-12-06. Area: "tap an object and track it", better cutout/matting than Vision, object removal.

How this was checked: repository LICENSE files were read via raw.githubusercontent.com (all listed below were fetched
and the first lines quoted/confirmed). **huggingface.co could not be reached from this session** (DNS blocked), so
every Hugging Face model card statement below comes from web search snippets and is marked "(HF, via search)": re-check
those pages before building. Parameter counts come from the official READMEs unless marked unconfirmed.

## 0. Baseline: what OpenCut already gets from Apple (iOS 17–26, no pack)

| API | What it gives | Limits |
|---|---|---|
| `VNGenerateForegroundInstanceMaskRequest` (iOS 17) — already used | Salient-object instance masks, `allInstances`, instance id per pixel | Only "salient" things; no parts (a shirt, a sign), no background objects; per-frame, so no identity over time; soft edges limited |
| `VNGeneratePersonSegmentationRequest` (.accurate) / `VNGeneratePersonInstanceMaskRequest` (iOS 17, ≤4 people) | Person matte, per-person masks | People only |
| `VNTrackObjectRequest` / `VNTrackRectangleRequest` | Bounding box tracking frame to frame | Box only, no mask; drifts on occlusion |
| `VNGenerateOpticalFlowRequest`, `VNTrackOpticalFlowRequest` | Dense flow | Useful to warp masks / temporal smoothing |
| iOS 26 Vision additions (WWDC25 session 272: `RecognizeDocumentsRequest`, lens smudge detection, new hand pose) | Nothing for segmentation/inpainting | https://developer.apple.com/videos/play/wwdc2025/272/ |

Cheap win without a pack: the instance mask already supports "tap to choose" (look up the instance id under the tap in
`instanceMask`) and `VNTrackObjectRequest` can carry a box. No public Apple inpainting / "Clean Up" API was found for
iOS 26 (Clean Up is a Photos feature only; absence unconfirmed by documentation search). So **what packs add**:
(1) arbitrary-object promptable masks (any object or part, by tap/box), (2) temporal identity through a clip,
(3) object removal (inpainting), (4) possibly hair-level alpha mattes for non-person subjects.

## 1. Promptable segmentation and tracking

### 1.1 EdgeTAM (Meta, CVPR 2025) — **recommend**
- Task: SAM 2-style promptable image + video segmentation, designed for iPhone.
- Code licence: Apache-2.0 — https://github.com/facebookresearch/EdgeTAM/blob/main/LICENSE (confirmed).
- Weights licence: README "The EdgeTAM model checkpoints and code are licensed under Apache 2.0" (confirmed).
- Size: official Core ML export produces Image Encoder ~9.6 MB, Prompt Encoder ~2 MB, Mask Decoder ~8 MB (README);
  memory attention / memory encoder / 2D spatial perceiver are not in the official export (add ~ a few MB; unconfirmed).
- Speed (README, iPhone 15 Pro Max, no quantisation): **16 FPS** video tracking (VOS), **40.4 FPS** interactive
  image segmentation; SAM 2.1-B+ is 0.7 FPS on the same phone. Accuracy: SA-V test J&F 71.7 vs 77.0 for SAM 2.1-B+;
  DAVIS 87.7 vs 90.2.
- Core ML status: **official** `coreml/export_to_coreml.py` in the repo (iOS16 target). I/O read from the script:
  - encoder: `image` ImageType (1,3,1024,1024) → `vision_features`, `high_res_feat_0` (1,32,256,256), `high_res_feat_1` (1,64,128,128)
  - prompt encoder: `point_coords` (1,4,2), `point_labels` (1,4), `boxes` (1,4), `mask_input` (1,1,256,256) → `sparse_embeddings`, `dense_embeddings`
  - mask decoder: `image_embeddings` (1,256,64,64), `image_pe`, `sparse_prompt_embeddings` (1,1..10,256), `dense_prompt_embeddings`,
    `high_res_feat_0/1`, `multimask_output` → `masks` (low-res logits), `iou_pred`
- Community full video port (4 Core ML packages incl. memory propagation, app holds the memory bank, ~10 tracked FPS):
  https://huggingface.co/AhmadYarAI/EdgeTAM-CoreML-Video (HF, via search; licence tag unconfirmed, says converted from the Apache checkpoint).
  Strong evidence the memory path converts.
- Problem ops: none exotic for the image path (RepViT backbone, standard attention at 64×64 tokens). Memory attention uses
  RoPE (rotary weights precomputed as an input in the community port) — fine as static shapes.
- Feature: "Select object" — tap (+/− points) or drag a box on the preview → mask → track through the clip → use as
  cutout, blur/pixelate region, colour adjustment only on the object, spotlight/darken background, mask for removal.
- Risks: lower accuracy than SAM 2.1 on hard occlusions; the official export lacks the memory modules (we must write the
  export of memory attention + memory encoder ourselves, or start with the re-prompt tracker below).
- Verdict: **recommend** — Apache weights, built for iPhone, official Core ML export, tiny (~20 MB).

### 1.2 SAM 2.1 tiny / small (Meta) and Apple's Core ML conversions — **possible (fallback/"quality" pack)**
- Code + weights: Apache-2.0 — https://github.com/facebookresearch/sam2 (README: "The SAM 2 model checkpoints ... are licensed
  under Apache 2.0", confirmed). Training data SA-V/SA-1B are not redistributed.
- Params: tiny 38.9M, small 46M, base+ 80.8M, large 224.4M (README). fp16: tiny ~78 MB, small ~92 MB (estimate).
- Core ML: Apple publishes `apple/coreml-sam2.1-{tiny,small,baseplus,large}` (HF, via search: tag apache-2.0, files e.g.
  `SAM2_1SmallImageEncoderFLOAT16.mlpackage`, `SAM2_1SmallPromptEncoderFLOAT16.mlpackage`, mask decoder). Converted with
  https://github.com/huggingface/segment-anything-2/tree/coreml-conversion (I/O from its `coreml/export.py`: encoder
  `image` 1024² → `image_embedding`, `feats_s0`, `feats_s1`; prompt encoder `points` (1,1..16,2), `labels`; decoder
  `image_embedding`, `sparse_embedding`, `dense_embedding`, `feats_s0`, `feats_s1` → `low_res_masks`, `scores`).
  Demo app: https://github.com/huggingface/sam2-studio — **image only**; the fork says video is "in development".
  Note: that converter has no `mask_input`, so re-prompting with the previous mask is not possible as exported (box/points only).
- Cost: EdgeTAM paper reports SAM 2 (smallest) ≈1 FPS video / 1.3 FPS image mode on iPhone 15 Pro Max. Tiny encoder at
  1024² likely 100–300 ms on A17/A18 ANE (unmeasured).
- Pack options: we could redistribute Apple's mlpackages (Apache-2.0, include NOTICE) or convert ourselves in CI.
- Verdict: **possible** — same licence, better masks, but 4× bigger and ~10× slower than EdgeTAM; no video memory in the
  Core ML export. Keep as an optional "SAM 2.1 Small (higher quality, slower)" pack with the identical contract.

### 1.3 MobileSAM / EfficientSAM — **reject (superseded)**
- MobileSAM: Apache-2.0 (https://github.com/ChaoningZhang/MobileSAM/blob/master/LICENSE, confirmed); encoder 5M + decoder 3.9M
  params; Core ML conversion exists https://huggingface.co/mlboydaisuke/MobileSAM-CoreML (HF, via search: 19 MB, iOS 17, ~300 MB RAM).
- EfficientSAM: Apache-2.0 (https://github.com/yformer/EfficientSAM/blob/main/LICENSE, confirmed); ONNX encoder/decoder split exists.
- Both are SAM-1 image-only models; EdgeTAM has the same image cost class plus a video path. Reject.

### 1.4 SAM 3 / 3.1 (Meta, Nov 2025) — **reject for now**
- Licence: custom "SAM License" (https://github.com/facebookresearch/sam3/blob/main/LICENSE, read): royalty-free, allows
  redistribution with a copy of the agreement, but adds use bans (military, nuclear, espionage, weapons), a no-reverse-engineering
  clause and Trade Controls terms. Not an OSI licence → needs an owner decision under constitution 1.1.0.
- ~848M params (unconfirmed); community Core ML ports exist (HF, via search) but far too large for iPhone video. Reject.

### 1.5 Cutie (VOS), SAMURAI — **reject as packs, borrow ideas**
- Cutie: MIT code (https://github.com/hkchengrex/Cutie/blob/main/LICENSE, confirmed); weights in the same repo's releases
  (licence assumed MIT, unconfirmed; trained on datasets incl. MOSE/YouTube-VOS with research terms). No Core ML conversion found.
  EdgeTAM covers the same need with an official export.
- SAMURAI: Apache-2.0 (https://github.com/yangchris11/samurai/blob/master/LICENSE, confirmed), training-free SAM 2 + Kalman-filter
  motion selection. Idea to reuse in Swift: choose among the decoder's 3 masks by IoU score × agreement with a Kalman-predicted box.

### 1.6 Proposed tracking pipeline (two phases)
- **Phase 1 (3 models, official export only): "re-prompt tracker".** Frame 0: user points/box → mask. Frame t+1: encoder on the
  frame; prompt = box from mask(t) (expanded 10%, Kalman-predicted, optionally refined with `VNTrackObjectRequest`) +
  `mask_input` = low-res logits of mask(t); pick the best of 3 masks by `iou_pred` and overlap with mask(t). Stop/flag when
  score < threshold (object lost) so the user can add a correction point on that frame and re-run forward. Bidirectional pass
  from any corrected keyframe. Cost ≈ encoder + decoder ≈ 25–40 ms/frame on A17 Pro (from 40 FPS image mode).
- **Phase 2: true memory tracking** — add `MemoryEncoder.mlpackage` and `MemoryAttention.mlpackage` (fixed bank of N=7 frames
  + pointers, held in Swift as MLMultiArrays, as the AhmadYarAI port does). Robust to occlusion. Same pack kind, new version.
- Masks are computed **offline** (a "Tracking…" job with progress, like Reverse/captions), at ≤ 30 fps sampling, and stored per
  clip as a mask track (e.g. 8-bit 512-px-long-side HEVC monochrome or zlib'd PNG sequence in the project's media folder).
  The `Compositor` only reads cached masks (CIImage, bilinear up-scale + feather), so preview/export stay deterministic and
  fast. Masks are clip-time-relative so trim/speed changes reuse them.

## 2. Matting / background removal (beyond Vision)

### 2.1 BEN2 Base (Prama LLC) — **possible**
- Code: MIT — https://github.com/PramaLLC/BEN2/blob/main/LICENSE (confirmed). Weights: HF `PramaLLC/BEN2` tagged MIT (HF, via
  search); README: only the **Base** model is open, the full model is commercial/API. Training data: DIS5K + 22K proprietary set
  (third-party statement, unconfirmed); data not redistributed.
- Size: unconfirmed (Swin-based "Confidence Guided Matting"; ~95M params is a common figure, unconfirmed → ~190 MB fp16).
- Core ML: none found; official ONNX `BEN2_Base.onnx` exists. Swin window attention converts in coremltools but is heavy at 1024².
- Cost: estimated 300–800 ms/frame at 1024² on iPhone → offline only (~1 min per 10 s clip at 30 fps, or run at 10 fps + flow warp).
- Feature: "High-quality cutout" for any subject (hair, fur, products), video-aware helper exists upstream.
- Risks: size/heat; flicker per frame; gains over Vision's foreground mask unmeasured. Verdict: **possible**, after EdgeTAM.

### 2.2 BiRefNet / BiRefNet_lite / BiRefNet_HR-matting — **possible, hard conversion**
- Code: MIT — https://github.com/ZhengPeng7/BiRefNet/blob/main/LICENSE (confirmed). Weights: on HF/GDrive under the same repo
  (MIT assumed; HF cards not readable here). **Training-data caution**: the "general"/"matting" weights list P3M-10k, AM-2k,
  Distinctions-646, HIM2K etc. (README table), several of which are research-only datasets; the weights' MIT label does not
  resolve that. Flag for the owner.
- Size: lite = Swin-T backbone (~44M params est., ~90 MB fp16); default Swin-L (~220M) too big.
- Core ML: none found. **Problem op: `torchvision.ops.deform_conv2d`** in the ASPPDeformable decoder (models/modules/deform_conv.py) —
  not supported by coremltools; needs a custom MIL implementation (gather-based bilinear sampling, slow on ANE).
- Verdict: **possible** only if the deformable conv is reimplemented; BEN2 Base is simpler.

### 2.3 MODNet — **reject (not clearly better than Vision)**
- Code + models Apache-2.0 (README: "The code, models, and demos ... are released under the Apache License 2.0"; LICENSE confirmed).
  6.5M params, 512 px portrait matting, easy conversion (plain CNN; community Core ML ports exist).
- Person-only, per-frame flicker; Vision `.accurate` person segmentation is comparable. Reject unless device tests show otherwise.

### 2.4 RobustVideoMatting (RVM) — **reject (GPL-3.0)**
- Code GPL-3.0 (https://github.com/PeterL1n/RobustVideoMatting/blob/master/LICENSE, confirmed; README "re-released under GPL-3.0").
  Weights are released in the same repo (licence presumably GPL too, unconfirmed). Official Core ML export branch exists
  (fixed resolution, recurrent state as inputs/outputs; MobileNetV3 3.7M params) — technically ideal (temporal, real time).
- GPL weights shipped as a pack next to an MIT/proprietary app = licence risk. Reject per brief; revisit only with owner approval.

### 2.5 BRIA RMBG-1.4 / RMBG-2.0, MatAnyone — **reject (non-commercial)**
- RMBG-1.4: "bria-rmbg-1.4" licence, non-commercial, commercial agreement required (HF card, via search).
- RMBG-2.0: CC BY-NC 4.0 / BRIA agreement, gated, non-commercial (https://github.com/Bria-AI/RMBG-2.0; BiRefNet README also states
  "their weights are for only non-commercial use").
- MatAnyone (video matting, Core ML port exists on HF): S-Lab License 1.0, non-commercial
  (https://github.com/pq-yang/MatAnyone/blob/main/LICENSE, confirmed).

## 3. Object removal / inpainting

### 3.1 MI-GAN (Picsart, ICCV 2023) — **recommend**
- Code MIT — https://github.com/Picsart-AI-Research/MI-GAN/blob/main/LICENSE; **weights MIT** — LICENSE-WEIGHTS (both confirmed).
  Trained on Places2 / FFHQ (Places2 has research-use terms for the images; weights are explicitly MIT).
- Size: ~6M params (paper figure, exact value unconfirmed) → ~12 MB fp16. Models for 256 and 512, Places2 and FFHQ.
- Core ML: plain convolutional GAN generator, no FFT. Community converter + iOS app: tatsuya-ogawa/MI-GAN-CoreML (search result;
  not verified). README note: some ops are fixed-resolution (`filter_const`, `noise_const` buffers) → export at fixed 512×512.
  Official ONNX pipeline: `image` uint8 RGB + `mask` uint8 (255 = known, 0 = hole).
- Cost: designed for mobile; expect ~10–30 ms per 512² crop on A17 (unmeasured).
- Feature: "Remove object" — mask from EdgeTAM (or a brush) → fill. For video, see strategy 3.4.
- Verdict: **recommend** — MIT code and weights, tiny, simple conversion.

### 3.2 LaMa / Big-LaMa — **possible (quality option)**
- Code Apache-2.0 (https://github.com/advimman/lama/blob/main/LICENSE, confirmed). Weights: released by the authors via the repo's
  links (licence = repo licence, not separately stated; unconfirmed). Trained on Places2.
- Size: Big-LaMa ~51M params (commonly cited, unconfirmed) → ~100 MB fp16.
- Core ML: **problem op `torch.fft.rfftn`/`irfftn` + complex** in Fast Fourier Convolution (saicinpainting/.../ffc.py, read).
  Existing conversions: https://huggingface.co/mlboydaisuke/LaMa-CoreML (HF, via search: iOS 17, ~600 MB peak RAM) and
  https://github.com/mallman/CoreMLaMa (macOS; author reports fp16/ANE failures on iOS). Expect GPU-only fp32 FFT parts.
- Verdict: **possible** — better large-hole fill than MI-GAN, but 8× bigger and fragile on ANE.

### 3.3 ProPainter, E2FGVI (video inpainting) — **reject (non-commercial)**
- ProPainter: S-Lab License 1.0 ("non-commercial purpose", https://github.com/sczhou/ProPainter/blob/main/LICENSE, confirmed);
  also needs RAFT flow + deformable/flow-guided propagation, heavy.
- E2FGVI: CC BY-NC 4.0 (https://github.com/MCG-NKU/E2FGVI/blob/master/LICENSE, confirmed).

### 3.4 Video removal strategy with an image inpainter (no non-commercial model needed)
1. Masks from the tracker (dilated 8–16 px).
2. **Temporal fill first (no model):** align neighbour frames to frame t with `VNGenerateOpticalFlowRequest` (or a homography for
   static/panning shots) and copy pixels where the background is visible in another frame; this alone handles moving objects on a
   tripod shot.
3. MI-GAN only for pixels never revealed, on a 512×512 crop around the mask bbox (scaled), pasted back with feathering — so 4K costs
   the same as 720p.
4. Temporal stabilisation: reuse the previous frame's filled patch warped by flow where the hole moved little (reduces GAN flicker).
Offline job, cached as a rendered "cleaned" clip (like Reverse writes a new clip), so the compositor is untouched.

## 4. Multi-model pack format proposal

SAM-like models need 3–5 models in one pack. Proposal: manifest **format 2** (format-1 packs keep working):

```json
{
  "format": 2,
  "id": "edgetam-1.0",
  "kind": "promptableSegmentation",
  "name": "EdgeTAM",
  "version": "1.0",
  "licence": "Apache-2.0",
  "licenceFile": "LICENSE.txt",
  "source": "https://github.com/facebookresearch/EdgeTAM",
  "models": {
    "imageEncoder": "ImageEncoder.mlpackage",
    "promptEncoder": "PromptEncoder.mlpackage",
    "maskDecoder": "MaskDecoder.mlpackage"
  },
  "sizeBytes": 20500000,
  "contract": { "inputSize": 1024, "maskSize": 256, "maxPoints": 4, "pixelMean": [123.675,116.28,103.53], "pixelStd": [58.395,57.12,57.375] }
}
```
- `models` is a dictionary role → file name; each `kind` declares its required roles (Swift: `ModelKind.requiredRoles`),
  `checkContents` checks every entry with `isSafeFileName`; format 1 `model` maps to role `main`.
- Phase 2 adds optional roles `memoryEncoder`, `memoryAttention`; the app enables full tracking when present.
- `contract` carries constants the Swift side needs (normalisation, sizes) instead of hard-coding per pack, so SAM 2.1 Small can
  ship the same kind with different constants. `sizeBytes` = sum over all models. `packlib.write_pack` takes `{role: mlmodel}`.
- Kinds proposed: `promptableSegmentation`, `matting` (single `main`: `image` 1024² ImageType → `alpha` (1,1,1024,1024) 0…1),
  `inpainting` (single `main`: `image` (1,3,512,512) 0…1 + `mask` (1,1,512,512) 1 = hole → `output` (1,3,512,512) 0…1).

## 5. Ranked recommendation

1. **EdgeTAM (promptableSegmentation)** — Apache-2.0 code+weights, official Core ML export, ~20 MB, 16–40 FPS on iPhone 15 Pro Max;
   unlocks a whole family (select object, track, masked effects, blur, cutout of anything, input for removal). Clearly beats Vision
   (arbitrary objects/parts, identity over time).
2. **MI-GAN 512 (inpainting)** — MIT code+weights, ~12 MB, plain CNN. Pairs with #1 for "Remove object" (+ temporal fill).
3. **SAM 2.1 Small (same kind as #1)** — Apache-2.0, Apple's Core ML conversions exist; optional higher-quality, slower pack.
4. **LaMa (inpainting, quality)** — Apache-2.0, but FFT ops and ~600 MB RAM; only if MI-GAN quality is insufficient.
5. **BEN2 Base (matting)** — MIT; useful for hair-level cutouts of non-people, but large and unconverted; validate gain over Vision first.
6. BiRefNet_lite — MIT but deformable conv + dataset caveats.
Rejected: RVM (GPL-3.0), RMBG-1.4/2.0 (non-commercial), MatAnyone/ProPainter (S-Lab NC), E2FGVI (CC BY-NC), SAM 3 (custom licence,
too big), MobileSAM/EfficientSAM (superseded), MODNet (no clear gain).

**Build first: EdgeTAM**, phase 1 (three official-export models, re-prompt tracker with Kalman box + `mask_input`, offline cached
mask track). It needs the multi-model manifest (format 2), which every later SAM-like pack reuses, has the strongest licence and
Core ML evidence of all candidates, and its output (masks) is the prerequisite for object removal (MI-GAN, build second).

## Sources
- https://github.com/facebookresearch/EdgeTAM (README, LICENSE, coreml/export_to_coreml.py) · https://arxiv.org/abs/2501.07256
- https://huggingface.co/AhmadYarAI/EdgeTAM-CoreML-Video (via search)
- https://github.com/facebookresearch/sam2 · https://huggingface.co/apple/coreml-sam2.1-tiny · https://huggingface.co/apple/coreml-sam2.1-small (via search)
- https://github.com/huggingface/sam2-studio · https://github.com/huggingface/segment-anything-2/tree/coreml-conversion
- https://github.com/facebookresearch/sam3/blob/main/LICENSE
- https://github.com/ChaoningZhang/MobileSAM · https://huggingface.co/mlboydaisuke/MobileSAM-CoreML · https://github.com/yformer/EfficientSAM
- https://github.com/hkchengrex/Cutie · https://github.com/yangchris11/samurai
- https://github.com/PramaLLC/BEN2 · https://huggingface.co/PramaLLC/BEN2 (via search)
- https://github.com/ZhengPeng7/BiRefNet · https://github.com/ZHKKKe/MODNet · https://github.com/PeterL1n/RobustVideoMatting
- https://huggingface.co/briaai/RMBG-1.4 · https://huggingface.co/briaai/RMBG-2.0 · https://github.com/Bria-AI/RMBG-2.0 (via search)
- https://github.com/pq-yang/MatAnyone · https://huggingface.co/mlboydaisuke/MatAnyone-CoreML (via search)
- https://github.com/Picsart-AI-Research/MI-GAN (LICENSE, LICENSE-WEIGHTS) · https://github.com/tatsuya-ogawa/MI-GAN-CoreML (via search)
- https://github.com/advimman/lama · https://huggingface.co/mlboydaisuke/LaMa-CoreML · https://github.com/mallman/CoreMLaMa (via search)
- https://github.com/sczhou/ProPainter · https://github.com/MCG-NKU/E2FGVI
- https://developer.apple.com/videos/play/wwdc2025/272/

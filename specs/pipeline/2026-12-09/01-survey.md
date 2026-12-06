# Cycle 2026-12-09: model survey (leadership summary)

Four research squads surveyed models for future packs (constitution 1.1.0: user-imported `.opencutmodel` packs only). Each read
the repositories' LICENSE files and checked Core ML feasibility. Details and sources: `01-survey-audio.md`,
`01-survey-restoration.md`, `01-survey-style.md`, `01-survey-segmentation.md`. Caveat: huggingface.co was not reachable from the
research sessions, so Hugging Face model-card claims are from search snippets; **re-check each one when a pack is built**
(the converter pins the exact weights file and its licence).

## What iOS already offers (no pack; constitution principle I, system-managed assets)

| Capability | Apple API | Notes |
|---|---|---|
| Voice isolation / noise removal | `AUSoundIsolation` (iOS 16+) | Must be tried in the offline audio render; device test first |
| Frame rate conversion (slow motion) | VideoToolbox `VTFrameProcessor` (iOS 26), up to 4096×2160 | Could become the default when `isSupported`, RIFE the fallback (owner) |
| Super resolution | `VTFrameProcessor` super resolution | iOS input ≤ 1440×1080 and a system model download (owner: is that a system asset?) |
| Temporal noise filter, motion blur | `VTFrameProcessor` | Makes a denoise pack low priority |
| Style transfer trained on device | Create ML `MLStyleTransfer` (iOS 15+) | The user picks a style image; no third-party weights. Training time/heat unknown |
| Tap an object (still) | Vision foreground instance mask | Instance under the tap; no tracking of arbitrary objects |

## Pack candidates (ranked)

| # | Pack (kind) | Model | Licence (code / weights) | Size fp16 | Feature | Verdict |
|---|---|---|---|---|---|---|
| 1 | `sourceSeparation` | HTDemucs `htdemucs_ft` vocals | MIT / MIT | ~85 MB | Separar voz: voice / music (karaoke, remove music) | **Build now** |
| 2 | `superResolution` | Real-ESRGAN realesr-general-x4v3 | BSD-3 / BSD-3 (repo) | ~2.5 MB | Upscale on export, tiles 256 px | Next (small, easy) |
| 3 | `segmentationTracking` | EdgeTAM (encoder + prompt + decoder) | Apache-2.0 / Apache-2.0 | ~20 MB | Tap an object, track it, use the mask (blur, cutout, effects) | Next; needs multi-model packs (manifest format 2) |
| 4 | `depth` | Depth Anything V2 Small | Apache-2.0 / Apache-2.0 (Small only) | ~50 MB | Depth blur, focus pulls, 2.5D photos | Possible |
| 5 | `inpainting` | MI-GAN 512 | MIT / MIT (LICENSE-WEIGHTS) | ~12 MB | Remove an object (with 3) | Possible after 3 |
| 6 | `colorization` | DDColor tiny | Apache-2.0 / Apache (to confirm) | ~? | Colour old footage | Possible |
| 7 | `speechRecognition` | Whisper base/small | MIT / MIT | 75–250 MB | Captions in languages SpeechAnalyzer lacks | Later (multi-model, decoder loop) |
| 8 | `speechEnhancement` | DeepFilterNet3 | MIT+Apache | ~4 MB | Only if `AUSoundIsolation` fails | Fallback |

**Rejected (licence):** CodeFormer, ProPainter (S-Lab NC), E2FGVI, Zero-DCE, AnimeGAN v2/v3, White-box cartoon, RMBG (NC),
`umxl` (CC BY-NC-SA), Mel-RoFormer and RobustVideoMatting (GPL-3.0), SAM 3 (use bans), GFPGAN (NVIDIA NC component; owner
review). **Rejected (size/ops):** SwinIR, HAT, Depth Pro, BS-RoFormer, LaMa on ANE (FFT), BiRefNet (deformable conv).

## Format evolutions needed later

- **Kind parameters** (this cycle): optional per-kind block in the manifest (`separation` for item 1).
- **Several models per pack** (item 3, 7): manifest format 2, `"models": {"imageEncoder": …, "promptEncoder": …,
  "maskDecoder": …}`; a format-1 `model` maps to role `main`; each kind lists required/optional roles.

## Decision

Build **#1 Separar voz (HTDemucs)** this cycle: it is the only audio capability iOS cannot provide, MIT code and weights,
several working Core ML ports exist, and its Swift STFT/chunking layer serves every later spectral pack.
Owner decisions pending: Apple frame rate conversion as default slow motion; Apple super resolution's system model download.

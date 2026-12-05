---
layout: default
title: "Cut and adjust"
lang: en
layout_class: guide-layout
permalink: /en/guide/edit/
pt: /guide/edit/
---

<nav class="side"><a href="{{ '/en/guide/install/' | relative_url }}">Install</a><a href="{{ '/en/guide/start/' | relative_url }}">Getting started</a><a href="{{ '/en/guide/timeline/' | relative_url }}">Timeline</a><a href="{{ '/en/guide/layers/' | relative_url }}">Layers</a><a href="{{ '/en/guide/edit/' | relative_url }}" class="on">Cut and adjust</a><a href="{{ '/en/guide/text/' | relative_url }}">Text and captions</a><a href="{{ '/en/guide/audio/' | relative_url }}">Audio</a><a href="{{ '/en/guide/looks/' | relative_url }}">Filters, effects and transitions</a><a href="{{ '/en/guide/export/' | relative_url }}">Export</a><a href="{{ '/en/guide/keys/' | relative_url }}">Shortcuts and iPad</a><a href="{{ '/en/guide/troubleshooting/' | relative_url }}">Troubleshooting</a></nav>
<div class="guide-body" markdown="1">

# Cut and adjust

With a clip selected, the tool bar shows everything you can do with it.

| Tool | What it does |
|---|---|
| Split | Cuts the clip at the playhead |
| Trim start / Trim end | Removes what comes before / after the playhead (clips, overlays, texts and audio) |
| Speed | 0.1x to 10x keeping the pitch, curves such as Hero and Jump, and smooth slow motion |
| Volume | Volume and mute |
| Animation | In and out |
| Filters, Adjust, Effects | The look of the clip |
| Transform, Crop | Position, scale, rotation, opacity, crop, turn, flip |
| Blend | Blend modes (overlays only) |
| Mask | Circle, rectangle, linear and mirror, with feathering |
| Chroma key, Remove background | Removes a colour or the person's background |
| Isolate | Cuts people or any prominent object out of the background; tap the picture to choose which objects stay |
| Faces | Finds the clip's faces and blurs or pixelates them, following each one |
| Reframe | Main track only: zooms the video to fill the frame's shape and follows the subject |
| Stabilise, Freeze, Reverse | Takes a few seconds on long clips |
| Extract audio | Separates the sound from the video |
| Replace | Swaps the media keeping its place and settings |
| Copy, Duplicate, Delete | Work on any item |
| Delete and close gap (ripple delete) | Main track only: removes the clip and pulls everything after it earlier (clips, overlays, texts, audio and markers). Plain **Delete** leaves the space as it is |
| Insert gap | Adds a 1 s empty stretch to the main track at the playhead; it shows the canvas background and can be trimmed and split like a clip |

<img class="shot" src="{{ '/assets/shots/panel-speed-en.png' | relative_url }}" alt="panel-speed">

### Smooth slow motion

When a video is slowed down, frames repeat and the motion stutters. **Smooth slow motion**, in the **Speed** panel (video clips on the main track or overlays), makes the missing frames between each pair of original frames **on the device**, with the RIFE interpolation model. Choose **0.5x**, **0.25x** or **0.125x** (2, 4 or 8 times more frames).

The app writes a new video file (at most 1920 pixels on the long side) and puts it in place of the clip's media; the clip's speed is divided by the same factor. The sound follows the speed keeping its pitch, as on any slowed clip. A bar shows the progress and you can cancel; the result is **a single undo step**. The final speed cannot go below 0.1x, and a speed curve keeps working.

The RIFE model does not ship with the app: it is an optional **model pack**. Download `RIFE.opencutmodel.zip` from the repository's **Releases** page, open it in the Files app (it becomes the `RIFE.opencutmodel` folder) and install it in **Settings → AI models**, on the projects screen. Without the pack the buttons are off and the panel says where to install it. Long clips or 8× can take a few minutes.

### Cutout, faces and reframe

These features use the device's own image recognition; nothing is sent to the internet.

**Isolate** opens the **Remove background** options. With **People**, the background behind people disappears (as before). With **Object**, any prominent object stays, such as an animal, a product or a person. With several objects in the picture, tap **Pick on the picture** and tap the objects that should stay; tapping again next to a picked point unpicks it, and **Done** ends picking. **All** keeps every object again. If the object moves, the app keeps the object closest to the picked point.

**Faces** (video clips) looks for the faces in the whole clip and follows them. Choose **Blur** or **Pixels** and the **Intensity**; each face found has a switch to turn it on or off, and the arrow moves the playhead to where it shows. **Search again** runs the search again (for example after trimming the clip).

**Reframe** (video clips on the main track) is for when the clip's shape differs from the frame, such as a landscape video in a 9:16 frame. The app looks at the whole video (faces first, otherwise what draws the eye most), zooms the clip to fill the frame and creates position keyframes that follow the subject smoothly. A bar shows the progress and you can cancel; the result is a single undo step, and the keyframes can be adjusted later in the Transform panel.

### Cut silences

**Silences** (tool bar with nothing selected) analyses **on the device** the sound of the video clips on the main track and suggests stretches to cut:

- **Silences**: where the sound stays under the threshold (in dB) for at least the **Minimum silence**; the **Margin** keeps a little silence on each side so speech does not sound clipped.
- **Filler words** (optional): uses the device's speech recognition and looks for the words in the list, which you can edit (Portuguese: é, ãh, hum, tipo, né; English: um, uh, like, you know). Words that also have a meaning, such as "tipo" or "like", arrive deselected.

Review the list (tapping a stretch moves the playhead to it), deselect what you want to keep and tap **Cut**. The clips are split and the stretches removed as with **Delete and close gap**: what comes after (overlays, texts, audio and markers) is pulled back, and captions that were entirely inside a removed stretch are deleted. It is all **one undo step**. Photos, gaps, groups and clips without sound (or muted) are never cut.

### Copy and paste

**Copy** keeps the item and **Paste** (tool bar with nothing selected) puts it at the playhead. It works **between projects**: the media is copied along.

### Multi-select

**Select** opens multi-select. Tap clips to mark them and apply one action to all: speed, mute, copy the look of one onto the others, duplicate or delete.

<img class="shot" src="{{ '/assets/shots/multiselect-en.png' | relative_url }}" alt="multiselect">


### Clip groups

Group joins two or more adjacent main-track clips into one. Tap **Select**, mark the clips and tap **Group**; the group keeps the same length and stays in the same place.

| Tool | What it does |
|---|---|
| Group | Joins the marked clips (adjacent, on the main track) into a group |
| Open group | Shows only the clips inside; every clip tool works there and Undo only covers what was done inside |
| Exit group | Goes back to the project; everything done inside becomes one single undo step |
| Ungroup | Gives the clips back; the group's own look (filter, effects, animation, keyframes) is discarded |

With the group selected, Filters, Adjust, Effects, Animation, Transform, keyframes, Mask, Volume and Transition apply to the whole group. Split, Trim, Speed and Replace do not apply to a closed group: open it to edit. Texts, overlays and audio cannot go inside a group, and a group cannot be grouped inside another group.

### Automatic editing

Everything runs on the device, with no internet.

- **Auto** (in the **Adjust** panel): looks at a few frames of the clip and sets brightness, contrast, exposure, temperature, tint, vibrance, highlights and shadows in one go, with the panel's own sliders. Sharpen, vignette and fade stay as they were. Then fine-tune with the sliders; **Undo** brings back what was there.
- **Highlights** (tool bar with nothing selected): finds the best moments of the main track's videos (scene changes, faces, sharpness, motion and, where the device offers it, Vision's aesthetics score) and builds a **15, 30 or 60 s** video in place of the main track, in the original order. With a song's beats marked, **Cut on the music's beats** puts each cut on the nearest beat. Texts, overlays and audio stay where they are; photos, gaps and groups leave the track. **Undo** brings back the original.
- **Sounds** (tool bar with nothing selected): listens to the project and puts a **named marker** (Laughter, Applause, Music, Speech) where each sound starts. The marker buttons jump between them and show the name. **Delete sound markers** removes only those.

</div>

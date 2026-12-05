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
| Speed | 0.1x to 10x keeping the pitch, and curves such as Hero and Jump |
| Volume | Volume and mute |
| Animation | In and out |
| Filters, Adjust, Effects | The look of the clip |
| Transform, Crop | Position, scale, rotation, opacity, crop, turn, flip |
| Blend | Blend modes (overlays only) |
| Mask | Circle, rectangle, linear and mirror, with feathering |
| Chroma key, Remove background | Removes a colour or the person's background |
| Stabilise, Freeze, Reverse | Takes a few seconds on long clips |
| Extract audio | Separates the sound from the video |
| Replace | Swaps the media keeping its place and settings |
| Copy, Duplicate, Delete | Work on any item |
| Delete and close gap (ripple delete) | Main track only: removes the clip and pulls everything after it earlier (clips, overlays, texts, audio and markers). Plain **Delete** leaves the space as it is |
| Insert gap | Adds a 1 s empty stretch to the main track at the playhead; it shows the canvas background and can be trimmed and split like a clip |

<img class="shot" src="{{ '/assets/shots/panel-speed-en.png' | relative_url }}" alt="panel-speed">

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

</div>

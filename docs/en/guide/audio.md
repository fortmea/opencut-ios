---
layout: default
title: "Audio"
lang: en
layout_class: guide-layout
permalink: /en/guide/audio/
pt: /guide/audio/
---

<nav class="side"><a href="{{ '/en/guide/install/' | relative_url }}">Install</a><a href="{{ '/en/guide/start/' | relative_url }}">Getting started</a><a href="{{ '/en/guide/timeline/' | relative_url }}">Timeline</a><a href="{{ '/en/guide/layers/' | relative_url }}">Layers</a><a href="{{ '/en/guide/edit/' | relative_url }}">Cut and adjust</a><a href="{{ '/en/guide/text/' | relative_url }}">Text and captions</a><a href="{{ '/en/guide/audio/' | relative_url }}" class="on">Audio</a><a href="{{ '/en/guide/looks/' | relative_url }}">Filters, effects and transitions</a><a href="{{ '/en/guide/export/' | relative_url }}">Export</a><a href="{{ '/en/guide/keys/' | relative_url }}">Shortcuts and iPad</a><a href="{{ '/en/guide/troubleshooting/' | relative_url }}">Troubleshooting</a></nav>
<div class="guide-body" markdown="1">

# Audio

The **Audio** menu on the tool bar adds:

- **Music or sound** from Files;
- **Voice-over** recorded with the microphone;
- **Text to speech**, which becomes an audio item on the timeline.

With an audio item selected you change volume and speed, apply **voice effects** and use **Beats** to detect the rhythm; clip cuts can then be snapped to the beats. **Extract audio** from a video creates a separate audio item and mutes the clip.

### Split voice

**Split voice** separates the voice from the music (or the rest of the sound) of a video clip with sound or of an audio item. It uses the optional **Demucs** pack (see *AI models* in [Getting started]({{ '/en/guide/start/' | relative_url }})) and runs only on the device. Choose **Voice and music** (default), **Voice only** or **Music only** and tap **Separate**; the progress bar has **Cancel**. The parts become new audio items, **Voice** and **Music**, at the same point of the timeline and at the same speed as the original, covering only the part in use; the original sound is muted. It is all one undo step.

Uses: remove the background music under speech (keep the voice), make a karaoke track (keep the music) or set the volume of each part. Long sounds take a few minutes; the limit is 20 minutes at a time. Without the pack the button is off and the panel says where to install it.

On a **music** item, turn on **Lower under voice** in the volume panel: it goes down by itself while there is speech and comes back afterwards. **Lower under** picks the trigger: **Voice-over** (default: recorded voice and text to speech), **Speech** (voice-overs plus the speech the device finds in the clips' sound; the first time it analyses the clips, and **Analyse again** redoes it after clips are replaced or added) or **All sound** (also clips with sound and overlays). Old projects that already used ducking stay on **All sound**, so they sound as before. **Amount** sets how much it drops.

**Fades on the timeline:** with an audio item selected and wide enough, two round handles appear on top of the block, at the end of the dark fade wedge (with no fade they sit slightly inside the edges so they never get in the way of trimming). Drag the left one for the fade in and the right one for the fade out (up to 5 s; together they never exceed the duration). It is the same setting as the **Fade in** and **Fade out** sliders, in a single undo step.

The first recording asks for microphone access. If you denied it, turn it on in Settings > OpenCut or import an audio file.

Sound plays even with the device on silent, like any video player.


</div>

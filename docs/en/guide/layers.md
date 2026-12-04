---
layout: default
title: "Layers"
lang: en
layout_class: guide-layout
permalink: /en/guide/layers/
pt: /guide/layers/
---

<nav class="side"><a href="{{ '/en/guide/install/' | relative_url }}">Install</a><a href="{{ '/en/guide/start/' | relative_url }}">Getting started</a><a href="{{ '/en/guide/timeline/' | relative_url }}">Timeline</a><a href="{{ '/en/guide/layers/' | relative_url }}" class="on">Layers</a><a href="{{ '/en/guide/edit/' | relative_url }}">Cut and adjust</a><a href="{{ '/en/guide/text/' | relative_url }}">Text and captions</a><a href="{{ '/en/guide/audio/' | relative_url }}">Audio</a><a href="{{ '/en/guide/looks/' | relative_url }}">Filters, effects and transitions</a><a href="{{ '/en/guide/export/' | relative_url }}">Export</a><a href="{{ '/en/guide/keys/' | relative_url }}">Shortcuts and iPad</a><a href="{{ '/en/guide/troubleshooting/' | relative_url }}">Troubleshooting</a></nav>
<div class="guide-body" markdown="1">

# Layers

Overlays, texts and stickers sit on **layers** above the main track. The higher the layer, the closer to the front the item is drawn.

<img class="shot" src="{{ '/assets/shots/layers-en.png' | relative_url }}" alt="layers">

- **Press and drag up or down** to change layer.
- While you drag, the target row is highlighted, and a bar at the top or bottom shows that a new layer will be created there. The row comes from the real finger position, even when rows have different heights.
- If the item is already alone on the top (or bottom) layer, a message explains it cannot go further.
- Or use the **Layer** menu (**Layer up** / **Layer down**), pinned at the right of the tool bar next to **Delete**.
- Items that overlap in time never share a layer: the app opens a new layer when needed.

<video controls muted loop playsinline preload="metadata" src="{{ '/assets/video/layers.mp4' | relative_url }}" title="Changing layer by dragging"></video>

### Working on the picture

With an item selected, **drag** the picture to move it, **pinch** to resize and **rotate** with two fingers. It snaps to the centre and to right angles. Tapping the picture selects the item under your finger.

<video controls muted loop playsinline preload="metadata" src="{{ '/assets/video/preview.mp4' | relative_url }}" title="Move, pinch and rotate on the picture"></video>

The **diamond** adds a keyframe at the playhead: move, resize or change the opacity at another point and the item animates between them. With the playhead on a keyframe, the **Transform** panel shows the **Easing** of the segment that starts there: Smooth, Linear, Ease in, Ease out or Hold (no transition).

**Follow object** (Transform panel, on video clips) asks you to tap the object to follow on the picture (tracking runs from the playhead to the end of the clip; put the playhead at the start to cover all of it). A progress bar shows how far it is and you can cancel. The device's image recognition follows the object, honours speed curves, and creates position keyframes that keep it in the middle of the frame. The video is zoomed to fill the frame so no empty edges show; it also works as an automatic reframe of a landscape video into a portrait frame. You can adjust the keyframes afterwards.

Gestures on the picture only act on the selected item **while the playhead is inside it**; outside the item, the diamond and the gestures are disabled.


</div>

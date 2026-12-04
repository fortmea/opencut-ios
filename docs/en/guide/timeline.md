---
layout: default
title: "Timeline"
lang: en
layout_class: guide-layout
permalink: /en/guide/timeline/
pt: /guide/timeline/
---

<nav class="side"><a href="{{ '/en/guide/install/' | relative_url }}">Install</a><a href="{{ '/en/guide/start/' | relative_url }}">Getting started</a><a href="{{ '/en/guide/timeline/' | relative_url }}" class="on">Timeline</a><a href="{{ '/en/guide/layers/' | relative_url }}">Layers</a><a href="{{ '/en/guide/edit/' | relative_url }}">Cut and adjust</a><a href="{{ '/en/guide/text/' | relative_url }}">Text and captions</a><a href="{{ '/en/guide/audio/' | relative_url }}">Audio</a><a href="{{ '/en/guide/looks/' | relative_url }}">Filters, effects and transitions</a><a href="{{ '/en/guide/export/' | relative_url }}">Export</a><a href="{{ '/en/guide/keys/' | relative_url }}">Shortcuts and iPad</a><a href="{{ '/en/guide/troubleshooting/' | relative_url }}">Troubleshooting</a></nav>
<div class="guide-body" markdown="1">

# Timeline

The playhead always stays in the centre. **Swipe** the timeline to move the time and **pinch** to zoom.

<img class="shot" src="{{ '/assets/shots/markers-en.png' | relative_url }}" alt="markers">

- **Tapping** a block selects it; tapping again deselects. Tapping an empty spot deselects too.
- **Dragging the edges** of a selected block trims its start or end. A video cannot extend past the original file.
- **Press and drag** moves a block in time. On the main track it reorders the clips.
- The **marker** between two clips opens the transitions.

<video controls muted loop playsinline preload="metadata" src="{{ '/assets/video/timeline.mp4' | relative_url }}" title="Zoom, scroll and markers"></video>

### Height and many layers

The main track always stays in view: layers sit in a zone above it and audio in a zone below, and each zone scrolls by itself when there are more rows than room. Selecting an item (on the picture or on the timeline) scrolls its row into view. Drag the **grip** in the top-right corner of the timeline to give it more or less height (the choice is stored on the device).

### Dragging blocks

While you hold and drag a block, a **time badge** shows where it starts. If you take your finger to the left or right edge of the timeline and wait, it scrolls by itself (faster the closer to the edge) and the block follows. When you reorder clips on the main track, a **pink bar** shows where the clip will land.

### Snap

When you move or trim overlays, texts and audio, the edge is pulled (about 8 points on screen, at any zoom) to the playhead, the start of the timeline, markers, the edges of other items and music beats; a line shows where it snapped and the device gives a light tap. The **Snap** button turns this on and off (the choice is stored on the device, not in the project).

### Markers

The **Marker** button puts a flag on the ruler at the playhead (tap again at the same spot to remove it). When there are markers, **Previous marker** and **Next marker** appear to jump between them. Markers are part of undo and are saved with the project.

### Trim

<video controls muted loop playsinline preload="metadata" src="{{ '/assets/video/trim.mp4' | relative_url }}" title="Trimming a clip"></video>


</div>

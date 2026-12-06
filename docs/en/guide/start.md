---
layout: default
title: "Getting started"
lang: en
layout_class: guide-layout
permalink: /en/guide/start/
pt: /guide/start/
---

<nav class="side"><a href="{{ '/en/guide/install/' | relative_url }}">Install</a><a href="{{ '/en/guide/start/' | relative_url }}" class="on">Getting started</a><a href="{{ '/en/guide/timeline/' | relative_url }}">Timeline</a><a href="{{ '/en/guide/layers/' | relative_url }}">Layers</a><a href="{{ '/en/guide/edit/' | relative_url }}">Cut and adjust</a><a href="{{ '/en/guide/text/' | relative_url }}">Text and captions</a><a href="{{ '/en/guide/audio/' | relative_url }}">Audio</a><a href="{{ '/en/guide/looks/' | relative_url }}">Filters, effects and transitions</a><a href="{{ '/en/guide/export/' | relative_url }}">Export</a><a href="{{ '/en/guide/keys/' | relative_url }}">Shortcuts and iPad</a><a href="{{ '/en/guide/troubleshooting/' | relative_url }}">Troubleshooting</a></nav>
<div class="guide-body" markdown="1">

# Getting started

Tap **New project** and pick videos and photos from your library, or use **Empty** and add them later with the **+** button on the timeline. You can also import with the **Files** button in the editor.

<img class="shot" src="{{ '/assets/shots/library-en.png' | relative_url }}" alt="library">

Everything is saved automatically on your device. The **Continue** button opens the project you edited last. Press and hold a project to rename, duplicate or delete it.

To reuse a project, press and hold it and choose **Save as template**. Templates appear under **Templates**, right below New project: tap one to start a new project with the same structure and media (the template does not change); press and hold to delete it.

### AI models (optional)

Some features use a **model pack** you install if you want it: **smooth slow motion** uses RIFE (**RIFE.opencutmodel.zip**) and **Split voice** uses Demucs (**Demucs.opencutmodel.zip**, about 80 MB). OpenCut works without them and never downloads anything by itself; the model runs only on the device.

1. On a computer or on the device, open the **Releases** page of the OpenCut repository on GitHub and download the pack you want (**RIFE.opencutmodel.zip** or **Demucs.opencutmodel.zip**).
2. In the OpenCut library, tap the **gear** (Settings) > **AI models** > **Import pack** and choose the downloaded file (in the Files app, under **Downloads**). No need to unzip it; if you already did, choose the **.opencutmodel** folder.

The app checks the pack, prepares the model for the device (it takes a few seconds) and lists it with its name, version, kind, size and licence. Tap the licence to read the full text; **Remove** deletes the pack. If the folder is not a pack, if its format is newer than the app understands or if the model does not have the expected inputs, the app says why and nothing changes.

### The editor

- Top: close, project name, resolution and **Export**.
- Middle: the preview, with the time, the play button, the keyframe **diamond**, **undo** and **redo**.
- Bottom: the timeline and, below it, the tool bar, which changes with what is selected.

<img class="shot" src="{{ '/assets/shots/editor-en.png' | relative_url }}" alt="editor">


</div>

---
layout: default
title: "Install"
lang: en
layout_class: guide-layout
permalink: /en/guide/install/
pt: /guide/install/
---

<nav class="side"><a href="{{ '/en/guide/install/' | relative_url }}" class="on">Install</a><a href="{{ '/en/guide/start/' | relative_url }}">Getting started</a><a href="{{ '/en/guide/timeline/' | relative_url }}">Timeline</a><a href="{{ '/en/guide/layers/' | relative_url }}">Layers</a><a href="{{ '/en/guide/edit/' | relative_url }}">Cut and adjust</a><a href="{{ '/en/guide/text/' | relative_url }}">Text and captions</a><a href="{{ '/en/guide/audio/' | relative_url }}">Audio</a><a href="{{ '/en/guide/looks/' | relative_url }}">Filters, effects and transitions</a><a href="{{ '/en/guide/export/' | relative_url }}">Export</a><a href="{{ '/en/guide/keys/' | relative_url }}">Shortcuts and iPad</a><a href="{{ '/en/guide/troubleshooting/' | relative_url }}">Troubleshooting</a></nav>
<div class="guide-body" markdown="1">

# Install

OpenCut is not on the App Store. You install the unsigned `OpenCut.ipa` directly on your device.

1. Download `OpenCut.ipa` from the [latest release](https://github.com/fortmea/opencut-ios/releases/latest).
2. Install it with a sideloading tool: **LiveContainer**, **AltStore**, **Sideloadly** or similar. The tool signs the app with your Apple ID.
3. Open OpenCut. A quick tour shows up the first time; it stays available behind the help button.

<div class="note">Requires iOS 26. Works on iPhone and iPad. Apps signed with a free Apple ID must be re-signed every 7 days.</div>

### Model packs (optional)

Two features use a model you install only if you want: **smooth slow motion** (`RIFE.opencutmodel.zip`, 10 MB) and
**split voice** (`Demucs.opencutmodel.zip`, 102 MB). Download them from the same [release](https://github.com/fortmea/opencut-ios/releases/latest)
and import the `.zip` as it is in **Settings** (gear in the library) > **AI models** > **Import pack**. Details in
[Getting started]({{ '/en/guide/start/' | relative_url }}). The app works without them and never downloads anything by itself.

### Permissions

- **Photos**: to import from your library and save exported videos.
- **Microphone**: only to record voice-overs.
- **Speech recognition**: only for automatic captions, always on the device.


</div>

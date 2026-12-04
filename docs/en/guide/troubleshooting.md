---
layout: default
title: "Troubleshooting"
lang: en
layout_class: guide-layout
permalink: /en/guide/troubleshooting/
pt: /guide/troubleshooting/
---

<nav class="side"><a href="{{ '/en/guide/install/' | relative_url }}">Install</a><a href="{{ '/en/guide/start/' | relative_url }}">Getting started</a><a href="{{ '/en/guide/timeline/' | relative_url }}">Timeline</a><a href="{{ '/en/guide/layers/' | relative_url }}">Layers</a><a href="{{ '/en/guide/edit/' | relative_url }}">Cut and adjust</a><a href="{{ '/en/guide/text/' | relative_url }}">Text and captions</a><a href="{{ '/en/guide/audio/' | relative_url }}">Audio</a><a href="{{ '/en/guide/looks/' | relative_url }}">Filters, effects and transitions</a><a href="{{ '/en/guide/export/' | relative_url }}">Export</a><a href="{{ '/en/guide/keys/' | relative_url }}">Shortcuts and iPad</a><a href="{{ '/en/guide/troubleshooting/' | relative_url }}" class="on">Troubleshooting</a></nav>
<div class="guide-body" markdown="1">

# Troubleshooting

**I cannot pick files from Files.** Inside LiveContainer the standard picker fails; OpenCut uses its own picker that copies the file. Use the **Files** (or **Music**) button.

**Captions say the language is unavailable.** Speech recognition is always on the device. Download the language in Settings > General > Keyboard > Dictation, or use a language the device already has.

**The preview is heavy with 4K.** OpenCut builds a light copy in the background the first time. Wait a few seconds; the export still uses the original file.

**The device gets warm when exporting 4K.** That is normal: the export uses the processor and the video encoder for several minutes. Prefer 1080p for long videos.

**The microphone or captions ask for permission and I denied it.** Turn it on in Settings > OpenCut (Microphone, Speech Recognition). Without the microphone you can still import a recording as an audio file. Before asking for a permission, OpenCut saves the project.

**A project does not open or seems to have gone back a step.** On every save OpenCut keeps the previous version as a backup and uses it automatically if the project file is damaged. A project made by a newer version of OpenCut is neither opened nor changed.

**I want to start over.** Delete the project in the library (press and hold the card). The media copied into it is removed; the originals in your library do not change.


</div>

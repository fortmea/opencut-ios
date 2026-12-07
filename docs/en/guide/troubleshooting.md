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

**A project shows as “A project that will not open”.** The project file is damaged (and so is its backup), or it is gone. **Recover** rebuilds the project from the media left in its folder: it becomes clips on the main track, in name order, and the damaged file is kept next to it. **Delete** removes the folder and frees the space. A project made by a newer version of OpenCut can only be deleted; update the app to open it.

**Captions are slow or stuck.** Tap **Cancel** on the waiting screen. If the recognition does not answer, it stops by itself after a time that depends on the project length, and the app tells you.

**The voice-over was interrupted by a call.** What was recorded up to then is kept and added as a voice-over where the recording began. Closing the editor during a recording also keeps what was recorded.

**The export says there is not enough space.** The app estimates the file size before it starts. Free some space on the device or choose a lower resolution. If an export fails or is cancelled, the incomplete file is deleted.

**Some media was not imported.** When picking from the library, the app says how many files could not be read (for example, formats iOS does not deliver as video or photo). If none can be read, the project is not created. Try importing with the **Files** button.

**Exporting the project warns that files are missing.** Media the project uses that is no longer in its folder is left out of the package; the notice says how many. The temporary package is deleted after the share sheet closes.


**The model pack does not import.** Choose the downloaded `.zip` file (or the unzipped `.opencutmodel` folder); the app says why when a pack does not fit (damaged file, newer format, a different model). If the ZIP is damaged, download it again and check it against the `.sha256` on the releases page.

**Split voice is slow or warms the device.** Demucs processes the sound in 7.8 s chunks on the device; long songs take a few minutes. Tap **Cancel** to stop: nothing changes in the project. Separate only the part you will use (trim the clip first).

**The assistant says Apple Intelligence is not available.** It needs a compatible device with Apple Intelligence turned on in Settings; the app never uses a server instead.

</div>

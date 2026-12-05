---
layout: default
title: "Text and captions"
lang: en
layout_class: guide-layout
permalink: /en/guide/text/
pt: /guide/text/
---

<nav class="side"><a href="{{ '/en/guide/install/' | relative_url }}">Install</a><a href="{{ '/en/guide/start/' | relative_url }}">Getting started</a><a href="{{ '/en/guide/timeline/' | relative_url }}">Timeline</a><a href="{{ '/en/guide/layers/' | relative_url }}">Layers</a><a href="{{ '/en/guide/edit/' | relative_url }}">Cut and adjust</a><a href="{{ '/en/guide/text/' | relative_url }}" class="on">Text and captions</a><a href="{{ '/en/guide/audio/' | relative_url }}">Audio</a><a href="{{ '/en/guide/looks/' | relative_url }}">Filters, effects and transitions</a><a href="{{ '/en/guide/export/' | relative_url }}">Export</a><a href="{{ '/en/guide/keys/' | relative_url }}">Shortcuts and iPad</a><a href="{{ '/en/guide/troubleshooting/' | relative_url }}">Troubleshooting</a></nav>
<div class="guide-body" markdown="1">

# Text and captions

**Text** adds a text at the playhead. Tap **Edit** to change the content, the font (18 options), colours, outline, background, neon and shadow. **Stickers** are emojis that behave like text.

<img class="shot" src="{{ '/assets/shots/panel-text-en.png' | relative_url }}" alt="panel-text">

**Captions** creates automatic captions with the **device's own** speech recognition. If the language has no model on the device, the app says so and does not use the internet. In the captions panel, **Export SRT** shares the captions as an `.srt` file and **Import SRT** replaces the current captions with those of an `.srt` file. You can edit each caption afterwards, like any text.

The panel shows which recognition will be used for the chosen language: **iOS's new speech model** (more precise word timing) when it is installed, otherwise the device's older recognition. If the language has the new model but it is not installed, **Install the system speech model** asks iOS to install it (the system downloads it; the app does not use the internet).

**Translate captions** (in the captions panel) translates the captions **on the device** with Apple's Translation. Pick the language and tap **Replace the captions** (changes the text of each caption, keeping times, style and word-by-word highlight; **Undo** brings the original back) or **Export translated SRT** (makes a translated `.srt` without changing the project, for example to deliver captions in two languages). If a language is missing, the system asks to download it; if the language pair cannot be translated on the device, the app says so.

**Templates** (in the text panel) apply font, colours and in/out animations in one tap: Title, Neon, Typewriter, Lower third, Impact and Bouncy. **Save style** stores the look of the selected text as a template of your own; press and hold one of yours to delete it. Automatic captions have **Word-by-word highlight** (karaoke style): each word changes colour as it is spoken. The option is in the Captions panel and later in each caption's text panel. If you edit a caption's text, the highlight stops.


## Assistant

**Assistant** (in the tool bar, with nothing selected) uses the **device's own** language model (Apple Intelligence, on supported devices). Nothing is sent to the internet. If the device is not supported, Apple Intelligence is off in Settings or the system is still downloading the model, the panel says so.

- **Ask for an edit** in your own words: "make everything faster", "make the captions yellow", "add a marker here". The assistant lists what it will do and changes the project only when you tap **Apply**, in a single undo step. It can change speed, mute, volume, caption colour, format and filter, and add a marker; with nothing selected, it acts on the clip at the playhead.
- **From the captions** (generate them first in **Captions**):
  - **Title, description and hashtags** to copy into your post.
  - **Review caption punctuation** fixes punctuation, capitals and accents without changing the words or the timings; you review the list before applying it.
  - **Pick the best moments** suggests parts that add up to the chosen length (15 to 90 s). If you confirm with **Cut the video**, the rest of the main track and its captions are removed and the gaps close; texts, audio and markers follow the parts that stay.

</div>

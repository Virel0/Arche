<div align="center">

<img src="design/logo/arch.svg" width="128" alt="Arche's icon: a gold arch with the sun on the horizon, on night ink.">

# Arche

**An iPhone and iPad reader for books, manga and comics on your own Melete server, built so the story holds your attention and the app gets out of the way.**

[![iOS 26+](https://img.shields.io/badge/iOS-26%2B-b08a4a)](#requirements)
[![Swift 6](https://img.shields.io/badge/Swift-6-b08a4a)](https://www.swift.org)
[![Licence: GPL-3.0-or-later](https://img.shields.io/badge/licence-GPL--3.0--or--later-b08a4a)](LICENSE)

[Features](#features) · [Requirements](#requirements) · [Building](#building) · [Privacy](#privacy) · [Security](SECURITY.md) · [Changelog](CHANGELOG.md)

</div>

Arche reads the books and manga on your [Melete](https://github.com/Virel0/Melete)
server. It aims for the immersive reading planned in Melete's issue #624: full
screen, controls that appear only when you tap, pacing that feels like a
player rather than a page counter, and sound, light and haptics that follow
the story.

It is early. Melete doesn't serve books yet, so the app runs against a
stand-in server (`design/tools/serve.py`) that reads them from files on disk.

## Features

**Books**
- Pages that turn by curl or slide, or one continuous scroll. Two pages side
  by side in landscape on iPad, as a setting.
- Paper, Day, Dusk and Night themes; type, size and spacing; Line Guide, which
  lights the line you're on and steps through the page.
- The book's own chapter art at each chapter break, and "where you left off"
  with the last lines you read.
- Time left in the chapter, learned from your own reading speed, instead of
  page numbers.
- Read aloud with a word highlight, using the best voice installed on the
  device, a narrator you choose and an optional second voice for dialogue.
  Play and pause from the Lock Screen and the Dynamic Island.

**Manga and comics**
- Pages (whole pages, right to left, two at a time where they fit), Panels (one
  panel at a time, filling the screen, with auto-advance) and Strip (one
  vertical scroll, with auto-scroll; printed pages stop at their edges).
- Margins trimmed, or matched to the page so they melt into the screen. Warm
  and dim tints; Dim follows the Night theme.
- Gaps in a series shown as missing volumes.

**Atmosphere**
- Ambient sound and a light tint that follow the mood of each chapter or page,
  and haptics on splash panels. Each can be turned off.
- A Reading Focus filter: while a Focus you choose is on, Arche uses the
  theme and ambient sound you set for it.

## The family

- **Arche** (this repository): the reader for books, manga and comics.
- **[Melete](https://github.com/Virel0/Melete)**: the media server it reads from.
- **[Aoide](https://github.com/Virel0/Aoide)**: the music player for the same server.

Arche (AR-kee) was one of the four Muses Cicero lists; the name means
"beginning", the first page of every book.

## Requirements

- An iPhone or iPad on iOS 26 or later.
- A Melete server with books, once Melete serves them (see Melete's
  `docs/BOOKS.md`); until then, the stand-in server in `design/tools/`.

## Building

The app isn't on the App Store; you build it with Xcode 26.

```sh
python3 -I design/tools/prepare.py /path/to/folder/with/epubs   # once
python3 -I design/tools/serve.py                                  # leave running
open Arche.xcodeproj
```

Run the Arche scheme on a simulator; the simulator reaches the stand-in server
at `127.0.0.1`. For a device, choose your own team in Signing & Capabilities
and set `MeleteServerURL` in `Arche/Resources/Info.plist` to your Mac's
address. [CONTRIBUTING.md](CONTRIBUTING.md) has the tests and lint.

### Design notes

[design/DESIGN.md](design/DESIGN.md) records each design decision and its
reason, what the app needs from Melete, and what has been checked.
[design/RESEARCH.md](design/RESEARCH.md) is the research behind it: what
other readers do and what readers say about it. `design/prototype/` is the
HTML prototype the app started from.

## Privacy

Arche has no account of its own, no analytics and no crash reporting, and no
servers run for it.

| Where | What is sent | When |
|---|---|---|
| Your Melete server | Requests for the library, manifests, chapters, pages and covers | Always |

Read aloud uses the voices on the device; the text doesn't leave it. Reading
positions, settings and your reading speed are kept on the device.
[SECURITY.md](SECURITY.md) lists what is stored where.

## Licence

GPL-3.0-or-later; see [LICENSE](LICENSE).

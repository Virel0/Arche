# Arche design

Arche is the iPhone and iPad reader for [Melete](https://github.com/Virel0/Melete): ebooks,
audiobooks, manga and comics, built for the immersive reading described in Melete's issue #624
and designed against the server plan in `docs/BOOKS.md` (PR #625). This file records the design
decisions and the reasons, newest last, in the same form as Mneme's `docs/DESIGN.md`.

**The name.** Cicero lists four muses: Thelxinoe, Aoide, Arche and Melete. Melete is the server
and Aoide the music player; Arche (AR-kee) means "beginning", the first page of every book. The
app was first called Thelxinoe ("charmer of the mind"), dropped because it is hard to say.
Castalia, the Muses' spring at Delphi, is the fallback if Arche turns out to be taken. Calliope was
the obvious choice but "Calliope Stories" is already in the App Store's Books category.

## Brief

- **What:** a native iOS app (SwiftUI) that reads what Melete holds: EPUB, PDF, CBZ/CBR/CB7,
  audiobooks.
- **Who and where:** one person reading in bed, on the couch or on a train, phone or iPad, often
  in the dark, often for an hour at a time.
- **The one job:** keep the reader in the story. Everything else (library, settings, requests)
  gets out of the way.

## Decisions

| # | Decision | Because | Date |
|---|---|---|---|
| 1 | Native iOS in SwiftUI, iPhone and iPad from the start. The HTML in `prototype/` is a design tool only | Same stack as Aoide and Mneme; Readium's Swift toolkit (BSD-3) opens the manifests Melete will serve | 2026-12-10 |
| 2 | Talks only to Melete's `/api/v1`, through the same `MeleteKit` approach as Mneme | One server, one set of types (Mneme decision 1 and 4) | 2026-12-10 |
| 3 | Reading opens with no interface at all. Controls appear on a tap in the middle third and hide again on another tap or on a page turn. Nothing appears or hides on its own: no auto-hide (decided 2026-12-11) | #624: controls "only reappear on deliberate gesture" | 2026-12-10 |
| 4 | Manga taps: left third goes forward, right third goes back (right to left), swipe right goes forward. Reversed for left-to-right comics from ComicInfo's `Manga` field | Matches how the page turns in a printed manga | 2026-12-10 |
| 5 | Three manga modes in one control: **Pages**, **Panels** (one panel at a time, full bleed, neighbours and gutters hidden) and **Strip** (one vertical scroll). Panels and Strip have a play button that advances on its own | #624's panel-by-panel and webtoon flow "with controlled timing". Strip is the default for series Melete marks as long-strip | 2026-12-10 |
| 6 | ~~Panel moves are a camera move with a slow push-in while a panel holds~~ Superseded by 22 | #624's "slow pans, gentle zooms" without animating the art itself | 2026-12-10 |
| 7 | Progress is shown as time ("6 min left in chapter"); turning it off shows page numbers (see 18). The book-edge line is on (see 19) | #624: "a player, not a page counter". Melete's reading speed per person feeds it | 2026-12-10 |
| 8 | Prose in Charter by default (New York, Iowan Old Style and San Francisco offered), 19 pt, 1.5 leading, lines capped near 65 characters, indented paragraphs, hyphenation on, small-caps lead-ins (see 17) | Literary rather than "app-like" (#624). Charter is freely licensed and ships on Apple devices | 2026-12-10 |
| 9 | Four page themes: Paper, Day, Dusk and Night (true black for OLED, text kept off pure white). Night is the default | Most long reading is in the dark | 2026-12-10 |
| 10 | ~~Prose scrolls continuously; a 2.6 s full-screen chapter moment~~ Superseded by 16 and 20 | #624's chapter-break art, using what the book already has (a fantasy novel's chapter ornaments, for example) | 2026-12-10 |
| 11 | Atmosphere only on Night and Dusk: a slow (3 s) shift in vignette and warmth per mood (calm, warm, tense, dark). Never on Paper or Day, where a tint would look like a display fault | #624's adaptive atmosphere, kept below the threshold of noticing | 2026-12-10 |
| 12 | Ambient sound is off by default, one tap from the reader. Beds are mixed to the mood and cross-fade between scenes | #624 marks it "optional, but high impact". The app plays Melete's CC0 sound set; the prototype makes rain and wind in the browser | 2026-12-10 |
| 13 | The accent colour comes from the cover of what's open, as Aoide takes it from album art. Its lightness is fixed so text on it stays readable | One family with Aoide; each book feels like itself | 2026-12-10 |
| 14 | A manga series shows the volumes you don't have as gaps, each with **Request** | BOOKS.md: requesting from the app from the first version. Gaps are clearer than a count | 2026-12-10 |
| 15 | **Listen** is always in the reader. With an audiobook linked it switches at the same sentence; without one it says so and offers a read-along preview with the device's voice | The ebook-audiobook link is the feature; an empty button would hide it | 2026-12-10 |
| 16 | Books are paged by default with a real page curl (UIPageViewController, TextKit 1: one text container per page, one layout manager per chapter). Slide and Scroll are settings | Paging gave better integrated understanding in a 2022 study; readers missed the curl when Apple removed it. Native, not a web view, so it runs at the screen's frame rate (RESEARCH.md) | 2026-12-11 |
| 17 | Ragged right by default on iPhone, justified on iPad. Small-caps lead-ins are synthesised (capitals at 80%, spaced) because Charter has no true small caps | A justified 35-character column opens wide gaps between words; the synthetic small caps match the printed book's lead-in | 2026-12-11 |
| 18 | Time left learns from the reader: each page's words over the seconds spent (skims and pauses ignored, 10% per page). Turning "Show time left" off shows page numbers | Kindle does this and it's liked; a poll still favours page numbers, so both are offered | 2026-12-11 |
| 19 | A one-point book-edge line at the foot of every page shows the place in the whole book; a jump from contents or the scrubber offers "Back to …" | E-readers lose the sense of place a printed book's thickness gives; Kindle's Page Flip keeps your place while you browse | 2026-12-11 |
| 20 | Each chapter starts on an opener page that turns like any other: the chapter's own art printed in the page's ink colour, its number, its subtitle and epigraph, and its length in minutes. Front matter has none | A printed chapter opening, using what the EPUB already has. Turning a page, not waiting on a timed card, keeps the reader in charge of pace | 2026-12-11 |
| 21 | On a resume, a card shows the last lines read before the saved position ("…they had come to the fields") until the first page turn | A non-AI, always-correct version of "story so far" | 2026-12-11 |
| 22 | Manga Panels mode shows each page whole first, then moves panel to panel (Glide, Fade or Cut), with neighbours dimmed to 6%, not hidden. Double-tap in the middle returns to the whole page. No push-in, no motion the reader didn't ask for | Guided views are loved but criticised for losing page context and taking pacing away (RESEARCH.md) | 2026-12-11 |
| 23 | Panels come from an on-device XY cutter that writes Readium Guided Navigation (`guided.json`) objects, so Melete's detector (Magi) can replace it with no app change | Readium already specifies this; on JJK vol. 4 the cutter gives 2–7 panels on 36 of 60 pages and falls back to the whole page on the rest | 2026-12-11 |
| 24 | Edge taps always turn at once, however fast; double-tap zoom and double-tap whole-page exist only in the middle third. Taps during a turn are dropped so the page count never runs ahead | Found in testing: quick taps read as double-taps and zoomed | 2026-12-11 |
| 25 | Two-page spreads whenever the screen is wide (iPad or phone landscape), cover alone, double pages alone, right page first for right-to-left, with "Shift spreads by one page" | The most requested manga-reader feature; misaligned spreads are the most common complaint | 2026-12-11 |
| 26 | A page whose edges are clearly paper-white gets a white surround ("blend margins"); anything else stays black | The page loses its rectangle. A mixed edge gave a grey surround in testing, which looked broken | 2026-12-11 |
| 27 | Off by default: trim margins, page tint (Warm, Dim), haptics on splash panels. The artwork as drawn comes first | Purists object most to changes to the art; the evidence for haptics is thin | 2026-12-11 |
| 28 | Ambient sound is generated on the device (room tone, wind, rain, fire, drone), plays in the `.ambient` session (honours the silent switch), and changes only at chapter breaks over about 4 s. No music, no words | Booktrack's synced soundtracks failed; background music measurably hurts reading | 2026-12-11 |
| 29 | Until Melete's mood model exists, a book chapter's mood is guessed from its own words (small lexicon), and a manga chapter's from how dark its first pages are. The settings say so | Honest placeholders that respond to the content, rather than a fixed cycle | 2026-12-11 |
| 30 | "Story so far" and a who's who are designed into Contents but say they need Melete's local model and use only pages already read | Kindle's versions drew criticism for accuracy, AI disclosure and author opt-out; a local, spoiler-safe version avoids all three | 2026-12-11 |
| 31 | Light themes use a bronze accent (#7F5F24, 5.0:1 on Paper) instead of the gold (about 2:1 there) | Found in testing: gold rows in Contents were unreadable on Paper | 2026-12-11 |
| 32 | The app is called **Arche** (AR-kee, "beginning"), the fourth muse in Cicero's list with Melete, Aoide and Thelxinoe. Bundle id `app.arche.reader`, link scheme `arche://`. Castalia is the fallback | Thelxinoe was hard to say. No reading app called Arche was found on the App Store (2026-12-11); trademark registers not searched | 2026-12-11 |
| 33 | **Two pages in landscape** on iPad, a setting that is on by default. Curl turns on a middle spine like a printed book; Slide moves the pair as one; blank pages fill the ends; Scroll stays one column | Apple Books does this and wide single columns waste the screen; some readers prefer one page, so it's a choice | 2026-12-11 |
| 34 | **Line Guide**, off by default: everything but one line is shaded in the page's own colour. The side taps move the line; after the last line they turn the page. A facing page is shaded whole | Apple Books' reading-focus aid, for readers who lose their line | 2026-12-11 |
| 35 | **Dim pages with the Night theme**, on by default: manga pages get the Dim tint whenever books use Night and no other tint is chosen | A white page glares in the dark; the reader who wants the art untouched can turn it off | 2026-12-11 |
| 36 | Strip mode **stops at page edges** for printed manga while a whole page fits on screen. Webtoons (median page width under 0.45 of its height), pages taller than the screen and auto-scroll always move freely | Snapping makes printed pages read like pages; on a tall page it would hide the bottom half | 2026-12-11 |
| 37 | Speech-balloon and sound-effect translation comes from Melete: it finds the text regions and translates them; the app draws the result over the art | Melete already processes every page; doing it once on the server saves each device the work | 2026-12-11 |
| 38 | A **Focus filter**: while a chosen Focus is on, Arche uses the page theme and ambient sound picked for it, and puts back the reader's own when it ends | Lets a "Reading" Focus set the mood without a trip to settings | 2026-12-11 |
| 39 | A **Live Activity** for Listen: the book, chapter, progress and play/pause on the Lock Screen and in the Dynamic Island. Melete's audiobooks will use the same one | Listening goes on with the screen off; the controls should too | 2026-12-11 |
| 40 | Read-aloud uses the best voice installed for the language (Premium, then Enhanced), with a choice of narrator and an optional second voice for speech in quotes. One voice per character waits for Melete's speaker labels; a truly human voice for Melete's narration | The default voices sound robotic; a second voice for dialogue is the step the device can take alone | 2026-12-11 |
| 41 | Text on accent-filled buttons is dark ink on gold (9:1) and white on bronze (5.9:1) | Found in testing: white on gold was about 2:1 on "Try again", "Back to library", "Start" and "Continue to" | 2026-12-11 |
| 42 | At accessibility text sizes, shelves become one row per volume and toolbar icons stop growing at the largest standard size | Found in testing: titles broke mid-word under covers and toolbar icons overlapped | 2026-12-11 |
| 43 | The logo is **Arch at dawn** (`design/logo/arch.svg`): a gold arch with the sun on the horizon, on night ink. It is the app icon (`AppIcon`, one 1024 px image rendered from the SVG) | A doorway into the story at the start of the day: Arche means beginning. Chosen from three drafts | 2026-12-11 |

## Screens and their states

| Screen | Shows | States designed |
|---|---|---|
| Home | One large "Continue" with the art full width and time left; a shelf per series | First run ("New in your library", Start reading); returning (Continue); library didn't load |
| Series | Cover, author or reading direction, volumes in order with gaps | Owned with progress; missing with Request; requested |
| Manga reader | The page or panel only | Controls shown/hidden; page loading (space kept from the manifest's sizes, so nothing jumps); page failed with Try again; end of volume with the next one; volume not downloaded |
| Book reader | The text only | Chapter break; controls; settings; contents with minutes per chapter; Listen without an audiobook; read-along playing |
| Sheets | Settings, chapters, contents, listen | Focus moves in and returns, Escape closes |

## What the app needs from Melete

Most of this is already in `docs/BOOKS.md`. Items marked **new** are asks for that design.

- Manifests per edition (Divina, WebPub/EPUB, Audiobook) with page sizes, chapters, word counts:
  `tools/prepare.py` writes these shapes from files on disk, and the prototype reads only them.
- Panels per page in reading order, served in the manifest (step 5). The prototype runs the same
  rule-based cutter in the browser to show it works: on a printed manga volume it finds 4–5 panels on
  ordinary pages and falls back to the whole page on diagonal layouts, as BOOKS.md expects.
- **New:** the series' total volume count (from MangaUpdates), so gaps after the last owned volume
  show too. The prototype only knows gaps between owned volumes.
- **New:** a "requested" state on a missing volume, readable by the app, so Request turns into
  Requested and later into the volume.
- **New:** panels as Readium Guided Navigation, a `guided.json` linked from the Divina manifest
  (`imgref: "p012.jpg#xywh=percent:…"`, role `panel`), rather than a field of Melete's own. The
  app's cutter already writes this shape (`PageAnalysis.guidedObjects`).
- **New:** sound-effect or impact tags per panel, if the detector can give them, so haptics fire on
  real hits rather than on large panels.
- Moods per chapter and scene, time per panel, chapter-break art: as planned (steps 4, 5, 7).
- Progress as a Locator, and "another device is further on" when opening.
- **New:** text regions for speech balloons and sound effects per page, with their translation,
  so the app can draw them over the art (decision 37).
- **New:** who speaks each line of dialogue in a book, so read-aloud can give each character a
  voice (decision 40), and narration from a natural neural voice when no audiobook exists.
- **New:** the EPUB's landmarks (where the story starts), so a new book never opens on
  acknowledgments. The app skips common front-matter titles until then.

## What is simulated (prototype and app)

- **The data.** `tools/prepare.py` stands in for Melete: two volumes of one manga series in full, the
  other volumes as covers, and a three-book fantasy series.
- **Moods.** The app guesses them from the chapter's words or the pages' darkness (decision 29).
  The HTML prototype still cycles them.
- **Panels.** They come from the on-device cutter (decision 23), not a model. Time per panel is
  guessed from the panel's size.
- **Reading speed.** It starts at 250 words a minute and 20 seconds a page, then learns
  (decision 18).
- **Ambient sound.** It is generated noise, not Melete's recorded set.
- **Read along.** It uses the device's voice, one page at a time, not an aligned audiobook.
- **Request.** It is stored on the device and sends nothing.
- **Back matter.** `prepare.py` keeps a list of chapter numbers at the end of one novel as if it
  were text; Melete's real import should drop it.

## Assumptions to check with real readers

- That controls hidden by default don't strand first-time readers. A one-time hint ("tap the
  middle for controls") may be needed.
- That a chapter-break moment of 2.6 s feels like pacing, not a delay, on a book's 60th chapter.
- That panel mode is liked on a phone for whole volumes, and not only for action scenes.
- That time left is trusted once it's learned from the person's own speed.

## To decide

- Whether "Two pages in landscape" and "Dim pages with the Night theme" should stay on by default.

## Running it

The data, once (CBZ files are read from the project folder):

```
python3 -I design/tools/prepare.py /path/to/folder/with/epubs
```

The stand-in server, which both the prototype and the app read:

```
python3 -I design/tools/serve.py
```

- **HTML prototype:** open http://127.0.0.1:4173/prototype/.
- **iOS app:** open `Arche.xcodeproj`, run the Arche scheme on a simulator. The app reads
  `MeleteServerURL` from `Arche/Resources/Info.plist` (default `http://127.0.0.1:4173/`), and
  the simulator reaches the Mac at localhost. On a real device, change that address to the Mac's.
- `arche://read/<id>` opens a publication directly, where `<id>` is the
  publication's id in the library.
- **Tests:** `xcodebuild test -project Arche.xcodeproj -scheme Arche -destination 'platform=iOS Simulator,name=iPhone 17 Pro'`.
  They cover the panel cutter (on drawn pages, no copyrighted art), spreads, pagination,
  positions, resume snippets, the dialogue splitter and the sound generator's levels.

`design/media/` holds images and text taken from books on disk. Keep it out of any repository;
`.gitignore` excludes it.

### The app's layout

| Folder | What's in it |
|---|---|
| `App/` | Entry point, design tokens (`Theme.swift`, the same values as `prototype/tokens.css`), settings and progress |
| `Melete/` | Manifest types (Divina, WebPub, Locator) and the client. It moves to a `MeleteKit` package when Melete's book API exists, as in Mneme |
| `Features/Home` | Library, Continue, series with gaps |
| `Features/Book` | Typesetting, TextKit pagination, page curl, scroll mode, chapter openers, sheets |
| `Features/Manga` | Panel cutter, Pages (spreads, zoom), Panels (camera), Strip |
| `Immersion/` | Moods, generated ambience, haptics, read-aloud, voices, the Listen Live Activity |
| `Shared/` | The Live Activity's data and play/pause intent, compiled into the app and the widget |
| `ArcheWidgets/` | The widget extension that draws the Live Activity |
| `ArcheTests/` | Unit tests (Swift Testing) |

### Checked in the iOS simulator (iPhone 17 Pro, iOS 26), 2026-12-11

- **Home.** First run and Continue, a cover-coloured accent, progress on tiles.
- **Book reader.**
  - Chapter openers with ink-printed art and an epigraph.
  - Paged text with hyphenation and the small-caps lead-in.
  - Night and Paper themes, with a relayout that keeps your place.
  - Contents with read marks and "Back to …".
  - Time left, and the book-edge line.
  - Read-aloud with the moving word highlight.
- **Manga.**
  - Pages, right to left, with fast taps.
  - Black title pages that blend into the screen.
  - Panels with the camera and dimming.
  - Two-page spreads in phone landscape, in the right order.
  - Chapters, the right-to-left slider and the "Preparing" tile.

### Checked on the iPad simulator (iPad A16, iOS 26), 2026-12-11

- **Home** in portrait and landscape.
- **Book reader** in portrait and landscape, and turning the iPad mid-page.
- **Manga.**
  - Landscape spreads: the cover alone, then pages in right-to-left order.
  - Turning to portrait shows one page.
  - Panels: the camera on a page with clean gutters.
  - Strip: scrolling, resuming and the scrubber.
- **Fixed during the check.**
  - The page on screen kept its old size after a rotation. The pager now rebuilds it once
    the rotation ends.
  - The scrubber label could stick after release. On iOS 26 a second editing session starts
    and never ends, so the jump now happens on release or once the value rests.
  - A panel tap did nothing on pages whose only "panel" is the whole page (slanted or missing
    gutters). Such pages now have no panel stops.
  - Strip mode reported the volume's first pages before its scroll landed. That showed a wrong
    chapter banner and saved the wrong page for a moment.
  - The Continue card's progress bar stretched across the whole iPad width.

### Checked in the simulators, second pass, 2026-12-11

- **Books.** Two pages in landscape with Curl (middle spine) and Slide; Line Guide stepping and
  starting on the last line when paging back; Scroll mode and "Continue to"; the end-of-book page
  and opening the next book; the voice menu; the Listen Live Activity on the Lock Screen,
  including pause from there.
- **Manga.** Night dimming in Strip; page-edge snapping on iPhone; auto-scroll at about 55 points
  a second (60 intended: the loop's sleeps run long).
- **Large text** (the largest accessibility size) on the library and the reader's controls.
- **Ambient sound.** Turning it on no longer crashes; the app keeps running with it on.
- **Unit tests:** 23 pass.
- **Fixed during the check.**
  - Ambient sound crashed the app: its render callback was main-actor code running on the audio
    thread. The haptics reset handler had the same flaw.
  - The sound generator clipped above full scale on wind-heavy moods (found by a test).
  - The end page's buttons never got taps; Start didn't open the next book; a tap during the
    book's opening could block page turns for good.
  - Auto-scroll stood still in Strip because snapping pulled it back.
  - The next book opened on its acknowledgments.
  - Chapter art from an upscaled bitmap looked stepped; it is now smoothed when inked.
  - The resume snippet cut a word at a page break, then (after the first fix) took the next
    page's first word.
  - A latent memory-safety bug in the panel cutter: its drawing buffer pointer was used after it
    stopped being guaranteed.

### Not checked yet

- The Focus filter end to end: it is registered with iOS (`Metadata.appintents`), but setting up a
  Focus means changing the device's settings. Whether iOS calls it with empty values when the
  Focus ends, which the restore relies on, is unverified.
- iPad Split View and Stage Manager sizes. They use the same resize path as rotation.
- VoiceOver. Labels exist on the controls but no one has listened through.
- Ambient sound and haptics by ear and hand: the simulator plays neither audibly to me, nor does
  it vibrate.
- The dialogue voice by ear.
- A real device: the page curl's feel, ProMotion, battery, Premium voices.

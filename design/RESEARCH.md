# What makes reading immersive: research notes

Collected 2026-12-11 to decide what Arche builds. Sources are linked. Items marked
**unverified** had no solid source. The decisions that came out of this are in `DESIGN.md`
(rows 16–31).

## Books

### What the big apps do

- **Apple Books.**
  - Page turns: curl (removed in iOS 16, restored in 16.4 after complaints
    ([MacRumors](https://www.macrumors.com/2023/02/28/ios-16-4-apple-books-page-turning-animation)))
    and vertical scroll.
  - Customize: themes, bold text, line/character/word spacing, margins and justification.
  - **Line Guide**: dims everything except the line you are on.
  - Reading goals and streaks, and a yearly Year in Review
    ([Apple](https://support.apple.com/guide/iphone/read-books-iphc1af7c57/ios)).
  - The iOS 27.2 beta adds in-book progress bars
    ([9to5Mac](https://9to5mac.com/2026/10/06/ios-27-2-gives-apple-books-new-design-updates-as-iphone-duo-nears/)).
  - Ebook and audiobook stay separate items, with no read-along between them (likely; **unverified**).
- **Kindle.**
  - **Time left in chapter**, learned from your own speed: well liked. But in a poll of 829 readers,
    36% preferred page numbers and 10.6% "minutes left in chapter"
    ([Good e-Reader](https://goodereader.com/blog/?p=98851)).
  - **Page Flip**: browse elsewhere while your place stays pinned.
  - **X-Ray**: characters and terms.
  - **Recaps** (2025) and **Story So Far** (2026): AI catch-ups, criticised for accuracy and for not
    saying they were AI
    ([TechCrunch](https://techcrunch.com/2025/04/03/amazon-kindles-new-feature-uses-ai-to-generate-recaps-for-books-in-a-series),
    [9to5Mac](https://9to5mac.com/2026/06/11/amazons-story-so-far-feature-rolling-out-to-us-kindles-and-iphone-app/)).
  - **Ask this Book**: answers only from text before your position. Authors couldn't opt out, which
    drew a backlash ([MacRumors](https://www.macrumors.com/2025/12/15/kindle-app-ios-gains-in-book-ai-chatbot/)).
  - **Read & Listen / Immersion Reading**: switch between reading and listening and keep your place,
    with the text highlighted. Needs both editions bought
    ([Audible](https://www.audible.com/ep/read-listen)).
- **Others.**
  - Kobo: time left since 2012, thin stats.
  - KOReader: deep stats, but its options overwhelm people.
  - Bookly: timer, streaks and ambient sounds.
  - StoryGraph: mood and pace tags, which readers like.
  - Spotify **Page Match** jumps the audiobook to a printed page you scan, and is one of its most
    successful launches ([Spotify](https://newsroom.spotify.com/2026-02-05/bookshop-partnership-page-match-announcement/)).

### What failed: soundtracks synced to the text

- Booktrack timed music and effects to your reading speed. It was panned as distracting and too
  loud, and closed its ebook platform in 2019
  ([Booktrack](https://www.booktrack.com/booktrack-ebook-shutdown),
  [Common Sense](https://www.commonsensemedia.org/website-reviews/booktrack)).
- Background music slightly hurts reading (d = −0.19); music with lyrics hurts much more
  ([meta-analysis](https://pmc.ncbi.nlm.nih.gov/articles/PMC6139986)).
- What the app takes from this: sound only off by default, no words, low, and changing only at
  chapter breaks.

### Comfort and sense of place

- E-readers lose some of a book's **sense of place**. Kindle readers were worse at ordering plot
  events than paper readers, probably for lack of physical cues
  ([study](https://pmc.ncbi.nlm.nih.gov/articles/PMC6384527)).
- Paging beat scrolling for integrated understanding in one study
  ([2022](https://link.springer.com/10.1007/s11145-022-10328-9)); other results are mixed.
- Lines of about 55 characters are rated easiest, while about 100 read faster
  ([Visible Language](https://journals.uc.edu/index.php/vl/article/view/5765)).
- An unanswered notification still breaks attention
  ([ScienceDaily](https://www.sciencedaily.com/releases/2015/07/150709133044.htm)).
- iOS details:
  - Hiding the home indicator is only a request.
  - A Focus filter lets a "Reading" Focus change the app.
  - Custom animation at 120 Hz needs `CADisableMinimumFrameDurationOnPhone`.
  - A web-view page curl may be capped at 60 fps ([WebKit](https://bugs.webkit.org/show_bug.cgi?id=294338)).

## Manga and comics

### Guided reading

- **comiXology Guided View / Kindle Panel View.**
  - Loved ("magical").
  - Criticised for clipping non-rectangular panels, wide panels shrinking on a portrait phone, and
    the lost page context ([Book Riot](https://bookriot.com/2017/12/05/new-ways-reading-comics/)).
  - The 2022 Kindle merge broke it and readers protested.
- **Marvel's Smart Panel** cuts off text and gives no full-page preview first
  ([Comic Book Herald](https://www.comicbookherald.com/hows-the-new-marvel-unlimited-desktop-reader)).
- **Panels** (iOS) detects panels with a downloaded model and caches the results. It also does
  on-device translation over the original balloons.
- **Readium already has a format for this**: Guided Navigation. A Divina manifest links a
  `guided.json` that lists panels as `page.jpg#xywh=percent:…`, with roles and text
  ([spec](https://readium.org/guided-navigation)). Melete's detector should write this, not a format
  of its own.
- Purists: guided views "tear the temporal map" of the page (McCloud), and fixed-length animation
  takes pacing away from the reader
  ([Timeframing](https://scalar.usc.edu/works/timeframing/comixologys-guided-view)).
- What the app takes from this:
  - The reader sets the pace.
  - Show the whole page first.
  - One tap back to the whole page.
  - Never animate the art.

### Webtoon effects

- Naver's effects editor (2015) does scroll-triggered parallax, vibration on a gunshot and moving
  elements. Parallax was used most, and readers found the vibration "very cool"
  ([JoongAng](https://www.koreajoongangdaily.com/lifestyle/webtoon-artists-get-special-effects-help-from-naver/10463021)).
- Horror shorts (Oksu Station Ghost, Bongcheon-dong Ghost) made the jump scare the point
  ([Wikipedia](https://en.wikipedia.org/wiki/Bongcheon-Dong_Ghost)).
- Background music since 2009 "didn't go mainstream"
  ([Korea Times](https://www.koreatimes.co.kr/entertainment/music/20230103/webtoons-embrace-original-soundtracks-to-appeal-to-wider-audience)).

### What manga readers ask for

Most-upvoted requests in Mihon, Komga, Kavita and Aidoku:

- Double-page spreads, with an offset for misaligned volumes.
- Spreads detected and shown whole.
- Margin cropping.
- A reading mode per series.
- Auto-scroll.
- Tap zones that follow the reading direction.

Spreads coming out in the wrong order are a recurring complaint
([Mihon](https://mihon.app/docs/guides/reader-settings),
[Komga](https://github.com/gotson/komga/issues/126),
[Kavita](https://github.com/Kareadita/Kavita/discussions/2750)).

### Models Melete could run later

- **Panels, text and characters, with reading order:** Magi (CVPR 2024, open weights)
  ([arXiv](https://arxiv.org/abs/2401.10224)).
- **Sound-effect detection:** COO dataset ([arXiv](https://arxiv.org/abs/2207.04675)).
- **Depth and layers for parallax:** [arXiv](https://arxiv.org/abs/2110.03575).
- **Left out on purpose:** colourisation and animation models. They are heavy, carry copyright
  risk, and are what purists object to most.
- **Haptics on impact:** the evidence is thin
  ([Frontiers](https://www.frontiersin.org/journals/virtual-reality/articles/10.3389/frvir.2025.1528675/pdf)),
  so they ship opt-in and need testing.

## The ideas, ranked by impact against effort

| Idea | Where it runs | In the app now |
|---|---|---|
| Typography: line length capped near 65 characters, leading, hyphenation, small-caps lead-ins | Device | Yes |
| No interface while reading; status bar and home indicator hidden; screen stays awake | Device | Yes |
| Time left, learned from your own speed, or page numbers | Device | Yes |
| Real page curl (native, not a web view), Slide and Scroll | Device | Yes |
| Chapter openers with the book's own art and epigraph | Device | Yes |
| A sense of place: a book-edge line, and Back after a jump | Device | Yes |
| "Where you left off" with the last lines read | Device | Yes |
| Read along with word highlight | Device now; Melete's Whisper alignment later | Device voice only; best installed voice, narrator choice, a second voice for dialogue |
| A voice per character | Melete's speaker labels | No (waits for Melete) |
| Line Guide | Device | Yes, opt-in |
| Two pages in landscape for books | Device | Yes, a setting |
| Spoiler-safe "Story so far" and who's who | Melete's local model | Designed, says it's coming |
| Atmosphere and ambience per chapter mood, changing only at chapter breaks | Melete's mood tags; on-device guess for now | Yes, with the guess |
| Manga: spreads with offset, right-to-left tap zones and slider, margins that blend in | Device | Yes |
| Manga: guided panels, whole page first, double-tap back | Melete's detector; on-device cutter for now | Yes, with the cutter |
| Manga: strip mode with auto-scroll; auto-advance in panels | Device | Yes; strip stops at page edges for printed manga |
| Manga: trim margins, warm and dim tints | Device | Yes; Dim follows the Night theme |
| Haptics on splash panels | Device; Melete's sound-effect tags later | Yes, opt-in, untested on hardware |
| Sound-effect and balloon translation overlay | Melete (decided 2026-12-11); the app draws it | No (waits for Melete) |
| Parallax on splash pages | Melete's depth model | No |
| "Reading" Focus filter; Live Activity for audiobooks | Device | Yes; the Live Activity runs for read-aloud now |

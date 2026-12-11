# Contributing

Bug reports, fixes and features are welcome. For anything larger than a fix,
open an issue first, so the change can be agreed before the work. What the app
needs from the server is planned in Melete's `docs/BOOKS.md`; a change to what
the two exchange starts there.

## Build and run

You need Xcode 26 and an iPhone or iPad on iOS 26, or the iOS Simulator.

The app reads from a Melete server. Until Melete serves books, a stand-in
server reads them from files on disk:

```sh
python3 -I design/tools/prepare.py /path/to/folder/with/epubs   # once
python3 -I design/tools/serve.py                                  # leave running
open Arche.xcodeproj
```

Run the Arche scheme on a simulator. `design/DESIGN.md` ("Running it") has the
details. To run on a device, choose your own team in Signing & Capabilities and
don't commit that change.

## Tests

```sh
xcodebuild test -project Arche.xcodeproj -scheme Arche \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

CI runs them (`.github/workflows/ci.yml`) and SwiftLint (`lint.yml`) on every
pull request; run them before you push anyway, it's faster.

## Lint

```sh
swiftlint lint                            # from the repository root
```

`.swiftlint.yml` holds the limits: files under 500 lines (1,000 at most),
functions under 50 (100 at most), types under 300 (600 at most), and no
force-unwraps or `try!` outside tests. Errors fail CI; warnings are worth
fixing when you touch the code anyway.

## Making a change

- Keep a pull request to one change. Tests come with the code they cover.
- Design decisions go in the table in `design/DESIGN.md`, with the reason.
- Interface text follows the app's existing words; errors say what happened
  and what to do next.
- Tests, screenshots and examples never use pages, covers or text from real
  books: draw test pages in code and make up the text. `design/media/` is
  gitignored for this reason; keep it that way.
- Never a real server address, library, token or name.

## Commit messages

The subject is one plain sentence in the imperative, sentence case, no prefix
and no full stop:

```
Keep the reading position when the theme changes
```

The body says why, what was measured or tested, and anything left undone.

## Licence

By contributing you agree that your work is released under the project's
licence, GPL-3.0-or-later.

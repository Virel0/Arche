# Security

## Reporting a vulnerability

Please report security problems privately, through GitHub's private
vulnerability reporting: open the repository's **Security** tab and choose
**Report a vulnerability**, or go straight to
<https://github.com/Virel0/Arche/security/advisories/new>. Don't open a public
issue for them.

Say what you found, the commit you built, the iOS version and device, and the
steps that show it. Replies come in the advisory thread; the aim is to fix the
problem before the advisory is published.

Problems in Melete, the server, belong in
[Virel0/Melete](https://github.com/Virel0/Melete).

## Supported versions

There are no tagged releases yet. Fixes go to `main`.

## What the app stores, and where

| What | Where |
|---|---|
| Reader settings, reading positions, reading speed, requested volumes | `UserDefaults` |
| Pages, covers and chapters already fetched | A URL cache (up to 512 MB) in the app's caches folder, and memory |

The app has no account and keeps no token yet; signing in to Melete comes with
Melete's reading API. Deleting the app removes everything on the phone.

## What the app sends, and to whom

Only requests to the Melete server set in `MeleteServerURL`
(`Arche/Resources/Info.plist`), for the library, manifests, chapters and
images. App Transport Security allows plain HTTP only to local addresses
(`NSAllowsLocalNetworking`). Read aloud uses the voices installed on the
device. Nothing else leaves the device: no analytics, no crash reporting.

## Secrets in the repository

Nothing personal is committed: no team ID, no server address other than
`127.0.0.1`. The images and text `design/tools/prepare.py` takes from books go
to `design/media/`, which is gitignored, and tests use drawn pages and made-up
text only.

# Trope

One living plain-text note, with its whole history on a timeline.

In the spirit of Karpathy's [append-and-review note](https://karpathy.bearblog.dev/the-append-and-review-note/),
shaped by how the note actually gets used: short lines added at the bottom,
deleted when done, and moved to a fresh page now and then. Because done
things are deleted, the note stays small; the past lives in its versions,
not further down the page.

- **Write.** The app opens at the end of the note, cursor ready. Plain text, no Markdown.
- **Look back.** The rail on the right has a tick for every day the note changed, oldest at the top, now at the bottom. Hover for the date, click or drag to see the note as it was that evening: lines new that day are dotted, lines done since are struck through. Hover a struck line and press **Bring back** to put it back at the end. `⌘[` and `⌘]` step a day; `Esc` returns to now.
- **Search everything.** `⌘F` searches the note and every version it ever had. Each result says when the line lived (`Nov 10 – Nov 29`, or `since 14 Nov`); the rail marks the days they were written. Open one to jump there.

## Storage and sync

The note is `note.txt` in a git repository (default `~/Trope`; **File → Change Notes Folder…**).
Every pause of 30 seconds, switching away from the app, and `⌘S` commit a
version. If the repository has an `origin` remote, the same moments pull,
merge and push. `.gitattributes` merges `note.txt` as a union, so lines
added on two devices at once both survive.

```sh
git -C ~/Trope remote add origin git@github.com:<you>/notes.git
```

Sync uses your own git and SSH setup.

## Run

```sh
scripts/build-app.sh     # builds build/Trope.app
open build/Trope.app
```

Or `swift run Trope` while developing. `swift test` runs the tests.

## Bring your Obsidian history

```sh
scripts/import-obsidian.py ~/path/to/vault ~/Trope
```

This replays the vault's git history of daily notes into a new folder. The
living note at each moment is the newest daily note with any text in it.
The vault is only read; the target must be empty, so run it before opening
the app for the first time.

## Layout

- `Sources/TropeCore`: history, search and git. No UI; the iOS app will reuse it.
- `Sources/Trope`: the macOS app (SwiftUI, with an AppKit text view).
- `scripts/`: building the app bundle, importing from Obsidian.

For checking UI changes without clicking, `Sources/Trope/Debug.swift`
puts the app in a state and saves a picture of the window:

```sh
TROPE_DIR=/tmp/notes TROPE_STATE="search:flat" TROPE_SNAPSHOT=/tmp/shot.png TROPE_SNAPSHOT_EXIT=1 swift run Trope
```

## Next

- iOS: the same note, synced through the GitHub API (no git on iOS), with the rail under the thumb.
- A global hotkey on the Mac to add a line without switching apps.

# Trope

A plain-text note, a timeline, search, and sync.

- **Note.** One text file. The app opens at its end.
- **Timeline.** A column of short dashes on the right, shown when you point at it: one per day the note changed, the last one now, the day on screen darker. Hover for the date; click or drag to see the note as it was that day. Back to now at the bottom, or `Esc`, returns.
- **Search.** `⌘F` searches the note and every earlier version of it. Click a result to open it.
- **Sync.** The note is `note.txt` in `~/Trope`, written as you type; `.trope/` beside it keeps every version (for the timeline and search) and where sync stands. In **Settings (`⌘,`)**: log in with a code typed on github.com, then pick a repository from your list or create a private one; the status shows when it last synced, whether changes are waiting, and has **Sync Now**. An empty repository gets this note and its history; otherwise the repository's note replaces this one.
  - **Push** — a version is saved and sent at launch, on quit, on `⌘S`, and every 3 hours while open (changeable in Settings). Not on every pause or app switch.
  - **Pull** — while Trope is in front it looks for changes from other devices every 10 minutes and whenever you come back to it. Looking costs nothing when there are none; pulling never commits.
  - **Merging** — line by line against the last version both devices agreed on: lines added anywhere are kept, a line deleted on one device and untouched on the other is deleted, and if both changed the same line differently both versions stay.
  - Everything goes through the GitHub REST API, the same code on the Mac and the iPhone. A Mac that kept its notes in git sends that history once with git on first connect.

**Settings → Appearance** keeps Trope light or dark, or follows the system.

## Run

```sh
scripts/build-app.sh && open build/Trope.app
```

`swift test` runs the tests. The icon is drawn in `Resources/icon-source.png` (light) and `icon-source-dark.png`; `swift scripts/make-icon.swift` turns them into `AppIcon.icns` and the dark Dock icon.

## Import from Obsidian

```sh
scripts/import-obsidian.py ~/path/to/vault ~/Trope
```

Replays the vault's daily-note history into an empty folder, so the timeline starts where the vault started.

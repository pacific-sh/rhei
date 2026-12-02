# Trope

A plain-text note, a timeline, search, and sync.

- **Note.** One text file. The app opens at its end.
- **Timeline.** A column of short dashes on the right, shown when you point at it: one per day the note changed, the last one now, the day on screen darker. Hover for the date; click or drag to see the note as it was that day. `Esc` or Back to Now in the toolbar returns.
- **Search.** The search field in the toolbar (`⌘F`) searches the note and every earlier version of it. Pick a result to open it.
- **Sync.** The note is `~/Trope/note.txt` in a git repository. It is committed 30 seconds after you stop typing, when you switch away, and on `⌘S`. If the repository has an `origin` remote, the same moments pull and push:

  ```sh
  git -C ~/Trope remote add origin git@github.com:<you>/notes.git
  ```

## Run

```sh
scripts/build-app.sh && open build/Trope.app
```

`swift test` runs the tests. Needs macOS 15. `swift scripts/make-icon.swift` redraws the icon.

## Import from Obsidian

```sh
scripts/import-obsidian.py ~/path/to/vault ~/Trope
```

Replays the vault's daily-note history into an empty folder, so the timeline starts where the vault started.

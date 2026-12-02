# Trope

A plain-text note, a timeline, search, and sync.

- **Note.** One text file. The app opens at its end.
- **Timeline.** A column of short dashes on the right, shown when you point at it: one per day the note changed, the last one now, the day on screen darker. Hover for the date; click or drag to see the note as it was that day. Back to now at the bottom, or `Esc`, returns.
- **Search.** `⌘F` searches the note and every earlier version of it. Click a result to open it.
- **Sync.** The note is `~/Trope/note.txt` in a git repository. It is committed 30 seconds after you stop typing, when you switch away, and on `⌘S`. **File → Sync with GitHub…** connects a repository once: with the GitHub CLI (`gh`) signed in, a name is enough and a missing repository is created private; otherwise paste any git address. From then on the same moments pull and push, over your own SSH key. Lines added on two devices at once both survive (`note.txt merge=union`).

  The repository holds `note.txt` on `main` and nothing Mac-specific, so the iPhone app can sync the same file through the GitHub API.

**View → Appearance** keeps Trope light or dark, or follows the system.

## Run

```sh
scripts/build-app.sh && open build/Trope.app
```

`swift test` runs the tests.

## Import from Obsidian

```sh
scripts/import-obsidian.py ~/path/to/vault ~/Trope
```

Replays the vault's daily-note history into an empty folder, so the timeline starts where the vault started.

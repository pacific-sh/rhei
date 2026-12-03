Rules:

- **Never launch the app.** It opens `~/Rhei`, the author's real note, and pushes it to GitHub. Check with tests.
- Build only what was asked, in its plainest form.
- Say it in names, not comments. A comment is for why.
- Give the code air: blank lines between steps.
- One type per file. No `// MARK:`: split instead.
- A module imports only the ones before it: `RheiNote`, `RheiSync`, `RheiGitHub`, `Rhei`. The app is laid out by feature.
- Keep `note.txt`, `.rhei/history.json` and `.rhei/sync.json` readable by the version before.
- Keep the look as it is.
- `swift test` passes before handing off.
- Title commits and PRs `type(scope): summary`. No PR body, no co-author lines.

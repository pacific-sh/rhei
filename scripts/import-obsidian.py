#!/usr/bin/env python3
"""Replay an Obsidian vault's daily-note history into a new Trope folder.

Trope keeps one living note. In a daily-notes vault the living note is the
newest-dated daily note that has any text in it (empty notes Obsidian
creates on startup are skipped). For every vault commit that touched the
daily-notes folder, this finds that note, and each time its text changed
makes a commit to note.txt in the target with the original timestamp. The
result: Trope's timeline starts where your vault's history starts.

The vault is only read. The target must be a new or empty folder.

    scripts/import-obsidian.py ~/self/obsidian-vault ~/Trope
"""
import argparse
import os
import re
import subprocess
import sys


def git(repo, *args, env=None):
    return subprocess.run(["git", "-C", repo, *args], capture_output=True, check=True, env=env).stdout


class Blobs:
    """Reads `<commit>:<path>` contents through one `git cat-file --batch`."""

    def __init__(self, repo):
        self.process = subprocess.Popen(
            ["git", "-C", repo, "cat-file", "--batch"], stdin=subprocess.PIPE, stdout=subprocess.PIPE
        )

    def read(self, commit, path):
        self.process.stdin.write(f"{commit}:{path}\n".encode())
        self.process.stdin.flush()
        header = self.process.stdout.readline().decode().split()
        if len(header) != 3:
            return None
        data = self.process.stdout.read(int(header[2]))
        self.process.stdout.read(1)
        return data.decode("utf-8", errors="replace")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("vault")
    parser.add_argument("target")
    parser.add_argument("--folder", default="Daily Notes", help="daily notes folder inside the vault")
    args = parser.parse_args()
    vault, target = os.path.expanduser(args.vault), os.path.expanduser(args.target)

    if os.path.exists(target) and os.listdir(target):
        sys.exit(f"{target} is not empty; pick a new folder")
    os.makedirs(target, exist_ok=True)
    git(target, "init", "-q", "-b", "main")
    with open(os.path.join(target, ".gitattributes"), "w") as f:
        f.write("note.txt merge=union\n")

    # Daily notes in the folder, or in the vault root where Obsidian puts them by default.
    daily = re.compile(r"^(?:" + re.escape(args.folder) + r"/)?(\d{4}-\d{2}-\d{2})\.md$")
    log = git(vault, "log", "--reverse", "--format=C %H %ct", "--name-status", "--no-renames")
    blobs = Blobs(vault)
    existing = set()
    last_text = None
    count = 0
    first_date = last_date = None

    def commit(text, timestamp, label):
        nonlocal last_text, count, first_date, last_date
        if text == last_text:
            return
        with open(os.path.join(target, "note.txt"), "w") as f:
            f.write(text)
        env = dict(os.environ, GIT_AUTHOR_DATE=f"{timestamp} +0000", GIT_COMMITTER_DATE=f"{timestamp} +0000")
        git(target, "add", "-A")
        git(target, "commit", "-q", "--no-verify", "-m", f"import: {label}", env=env)
        last_text = text
        count += 1
        first_date = first_date or label
        last_date = label

    sha = timestamp = None
    lines = log.decode().splitlines() + ["C end 0"]
    for line in lines:
        if line.startswith("C "):
            if sha:
                for path in sorted(existing, key=lambda p: daily.match(p).group(1), reverse=True):
                    text = blobs.read(sha, path)
                    if text and text.strip():
                        commit(text, timestamp, daily.match(path).group(1))
                        break
            _, sha, timestamp = line.split()
            sha = None if sha == "end" else sha
            continue
        parts = line.split("\t")
        if len(parts) != 2:
            continue
        match = daily.match(parts[1])
        if not match:
            continue
        if parts[0].startswith("D"):
            existing.discard(parts[1])
        else:
            existing.add(parts[1])

    # Edits made since the vault's last commit.
    folder = os.path.join(vault, args.folder)
    for name in sorted(os.listdir(folder), reverse=True):
        if not re.match(r"^\d{4}-\d{2}-\d{2}\.md$", name):
            continue
        path = os.path.join(folder, name)
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read()
        if text.strip():
            commit(text, int(os.path.getmtime(path)), name[:-3])
            break

    if count == 0:
        with open(os.path.join(target, "note.txt"), "w") as f:
            f.write("")
        git(target, "add", "-A")
        git(target, "commit", "-q", "-m", "trope: start")
    print(f"Imported {count} versions of the living note ({first_date} to {last_date}) into {target}")


if __name__ == "__main__":
    main()

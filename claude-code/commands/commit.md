---
description: Generate a commit message for the staged changes and commit them
allowed-tools: Bash(~/.claude/commands/commit.sh:*)
---

Run `~/.claude/commands/commit.sh` with the Bash tool, once, and nothing else.

- The script checks that something is staged, has Claude write the message from the
  staged diff, and commits (GPG-signed when the repo requires it).
- Don't stage files or run git yourself. The user stages; `git add` and `git commit`
  are denied on purpose, and this script is the one sanctioned way to commit.
- Use the absolute path: it's a global command that works in any repo.
- If it fails, show the user its error (it says what to do) and stop.
- If it succeeds, report the commit it printed.

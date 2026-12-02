---
name: commit
description: Write a conventional commit message for the staged changes, or propose how to split work into commits, for the user to commit.
---

# Commit

1. Run `git diff --cached --stat` and `git diff --cached`. If nothing is
   staged, say so and show `git status --short`; do not stage files yourself
   unless asked.
2. Write the message: `type(scope): summary` in the imperative, under 72
   characters, type one of `feat`, `fix`, `refactor`, `docs`, `chore`. Add a
   short body only when the why is not obvious from the summary.
3. If the staged changes mix unrelated concerns, propose a split instead: one
   line per commit with its files and message.
4. Show the message and the exact `git commit` command for the user to run.
   You cannot commit here: commits need the user's signing key and hooks.

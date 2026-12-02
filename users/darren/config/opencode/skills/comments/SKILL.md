---
name: comments
description: Comment-hygiene pass — delete comments that narrate the change or conversation, describe old code, restate the line below, or have gone stale, and delete commented-out code. Changes comments only, never code.
---

# Comments

Apply the Comments section of the global AGENTS.md.

1. **Scope**: comments you added or changed in this session, unless the user
   names a path or asks for all changed files (`git diff --name-only HEAD`).
   Skip lockfiles and generated files.
2. For each comment decide:
   - **Delete**: narration ("as requested", "switched to X"), descriptions of
     what the code used to do, restatements of the line below, "NEW:" markers,
     commented-out code.
   - **Rewrite**: a comment that no longer matches its code, or real rationale
     buried in narration — keep the rationale only.
   - **Keep**: why a non-obvious choice was made, invariants, spec or issue
     links, public API docs.
3. Do not change executable code. If a comment exists only because the code is
   unclear, keep it and report the location.
4. Verify with `git diff -U0`: every changed line must be a comment or blank.
   Revert any other hunk and say so. Report counts deleted / rewritten / kept
   per file.

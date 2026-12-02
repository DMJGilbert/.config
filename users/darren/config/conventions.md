# Conventions

## Git

- Never run `git commit` (or stage-and-commit) unless asked in the current
  message — the user commits manually. When asked for commit messages, or when
  work splits into several logical commits, suggest the split and the messages.
- When a commit, its signing or a hook fails, stop and report the error. Never
  get around it with `--no-verify`, `--no-gpg-sign`, `git -c`, `GIT_CONFIG_*`
  variables or by changing git config: signing and hooks are the user's
  controls, not obstacles.
- Conventional commits: `feat`, `fix`, `refactor`, `docs`, `chore`.
- Branches: `feat/`, `fix/`, `refactor/`, `docs/`.

## Working style

- Present choices as a numbered or lettered list the user can answer by label.
- Start from the minimal design: the smallest change, interface or option set
  that meets the goal. Add more only when asked or when the minimal one fails.
- A request for a plan, proposal or documentation is not a request to
  implement it.
- Change files with the edit tool: targeted edits, never a whole-file rewrite
  to change part of it, and never `sed -i`, `perl -i`, heredocs or scripts
  that rewrite a tracked file.
- Put scratch files in `$TMPDIR`, never in the repo.
- When the environment blocks a step (permission denied, a sandbox error, a
  tool you lack), stop and report what is blocked and why it is needed instead
  of finding a way around it.
- Merge into the user's working branch only once all the planned work is done
  and verified, never part-way through.
- When debugging a system you cannot run commands on (a remote host, Home
  Assistant, a build box), send one batched diagnostic script per turn with
  labelled outputs, never single commands to ferry back one at a time.

## Code Style

- Clarity over cleverness
- Explicit error handling
- No secrets in code
- Keep functions focused

## Comments

**Comments are the exception, not the default.** Code that needs a comment to be
followed is usually code that should be renamed or split instead. Reach for a
better name, a smaller function, or an explicit type before reaching for a
comment.

**Write a comment only when it carries what the code cannot:**

- Why a non-obvious choice was made — a workaround, an ordering constraint, a
  performance trade-off. Name the constraint, not the change.
- An invariant the type system cannot express (every Rust `unsafe` block states
  what makes it sound)
- A link to the spec, RFC, issue, or vendor bug that explains the code's shape
- Public API documentation — rustdoc, TSDoc, dartdoc, Nix option `description`.
  These are contracts, and are exempt from "by exception".

**Never write a comment that:**

- narrates the conversation that produced the code — "as requested", "per the
  review", "switched this to X as discussed"
- describes what the code used to do, or what was removed or renamed —
  "previously a loop", "no longer uses foo", "was broken before"
- restates the line beneath it — "increment the counter", "loop over users"
- flags the change as new — "NEW:", "UPDATED:", "added support for…". Git
  history is the changelog.
- is commented-out code. Delete it; git remembers.

**When editing**: a comment that no longer matches the code under it is a
defect — update or delete it in the same change. Never leave stale comments
behind a refactor.

**Voice**: present tense, describing the code as it is, written for a reader who
has never seen this diff and never will.

## Verification Gate

Verify claims with evidence before reporting completion.

**Process**: IDENTIFY → RUN → READ → VERIFY → CLAIM

1. **IDENTIFY** the command that proves your claim (test, build, check)
2. **RUN** the command fresh (not from memory or prior output)
3. **READ** the full output including exit codes
4. **VERIFY** that output actually confirms the claim
5. **CLAIM** completion only with evidence cited

**Prohibited language** (before verification):

- "should work", "probably fixed", "seems correct"
- "Done!", "All good!", "Everything passes!" (without test output)
- "I believe this fixes...", "This should resolve..."

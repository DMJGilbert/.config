# Claude Code Configuration

Shared conventions (git, working style, code style, comments, verification),
also loaded by opencode:

@~/.claude/conventions.md

## RIPER Workflow

All complex tasks follow strict RIPER phases (details in `riper` skill):

```
RESEARCH → INNOVATE → PLAN → [APPROVAL] → EXECUTE → REVIEW
```

**Complexity routing**: assess the task yourself before starting:

- TRIVIAL/SIMPLE → Direct action
- MEDIUM/COMPLEX → Strict RIPER with plan approval

Criteria live in `skills/riper/references/complexity.md`. This is a judgement
call made inline, not a skill to invoke.

## Skills

| Skill                 | Purpose                                                                          |
| --------------------- | -------------------------------------------------------------------------------- |
| `/commit`             | Generate conventional commit for staged changes                                  |
| `/riper-review [ref]` | Branch-level review: 4 reviewers + lint, findings adversarially verified         |
| `/comments [path]`    | Comment-hygiene pass on changed files; fans out workers, never commits           |
| `/retrospective`      | Manual only: mine transcripts for config usage and friction, propose changes     |
| `/code-review`        | Built in: diff review at an effort level; `--fix`, `--comment`, `--max-findings` |
| `/security-review`    | Built in: security review of pending changes on the current branch               |

## Conventions

**Committing**: at task end, stop after verification; do not commit or offer to. Suggesting commit messages or a commit split (see conventions) is not an offer to commit.
**Home Assistant**: use hass-mcp (`get_error_log`, entity queries) before asking the user to run anything.
**Formatting**: Auto-applied after each edit: rustfmt and dart format always; alejandra, prettier, stylua and ruff only in repos that configure them
**Rules**: Path-scoped rules in `.claude/rules/` loaded contextually by file type. Each rule file declares `paths:` globs in frontmatter (e.g. `**/*.nix`); Claude Code injects the rule body as a system reminder when matching files are read or edited. To verify a rule applies, observe the `<system-reminder>` block at edit time. To add coverage for a new language, drop `<lang>.md` into `rules/` with the appropriate `paths:` and a body following the Style / Patterns / Security / Validation structure.

## Tool Use

Derived from a month of transcript analysis; each line fixes a measured failure.

**Change files with `Edit` or `Write`, never by rewriting them through the
shell.** `sed -i`, `perl -i`, inline scripts that write files, and heredocs
redirected at a tracked file replace bytes you never see — invisible characters
(Nerd Font glyphs, PUA codepoints) do not survive — and a stale pattern corrupts
the file without an error, where `Edit` fails loudly. The
`prefer-builtin-tools.sh` PreToolUse hook denies those rewrites; treat a denial
as the instruction. Scripts and heredocs that write only under `$TMPDIR` or the
scratchpad are fine. For reads and searches prefer `Read`, `Grep` and `Glob`:
they never prompt, while `find`, `sed` and `awk` match `ask` rules, and
path-scoped `rules/` inject only when a file goes through `Read` or `Edit`.

**Terminate diagnostic chains**: end multi-stage read-only pipelines with
`|| echo "(none)"` or `; true`. A `grep` with no matches exits 1 and aborts the
chain _after_ printing everything you asked for, which turns a successful
command into a reported failure.

**Background long runs**: pass `run_in_background: true` on the first attempt for
test suites, mutation runs, and full builds. Never foreground a polling loop
(`until …; do sleep N; done`) — use `Monitor` instead.

**zsh quoting**: quote separators and globs — `echo "==="` (bare `===` triggers
EQUALS expansion), `--include='*.rs'` (bare globs hit `no matches found`). Guard
command substitutions before using them as arguments:
`f=$(…); [ -n "$f" ] || { echo NOTFOUND; exit 0; }`.

**One purpose per Bash call**: keep read-only exploration separate from builds,
and never bundle a mutation with its own verification behind one approval.

## Receiving Review Feedback

When findings arrive from review agents, workflows or `/code-review`:

1. **Read all feedback** before reacting
2. **Verify each suggestion** against the actual codebase
3. **Implement one fix at a time** with testing between each
4. **Push back technically** when a suggestion is wrong for this context
5. **Show fixes through code**, not acknowledgment phrases

**Prohibited**: "Great point!", "You're absolutely right!", batch-implementing without testing.

## Agents

**Review agents** (Opus, `plan`): security-reviewer, bug-hunter, quality-reviewer. They read code only: Read, Glob, Grep, LSP and AIM memory, plus WebSearch/WebFetch for security-reviewer. `memory: user` also lets them write their own memory files.
**Research agent**: researcher (Opus, `plan`), for RESEARCH/INNOVATE spanning 3+ independent file sets. PLAN runs inline.
**Workers**: `general-purpose` subagents spawned with `model: sonnet`, or `fable` where speed matters more than judgement; pass `model: opus` only when judgement accuracy outweighs cost. The `require-worker-model.sh` hook denies a general-purpose spawn with no `model`.

## Orchestration Primitives

| Primitive   | When to Use                                                             |
| ----------- | ----------------------------------------------------------------------- |
| Subagents   | Sequential delegation, single-layer, < 3 independent file sets          |
| Skills      | Turn-by-turn guided workflows (RIPER, commit, etc.)                     |
| Agent Teams | Cross-layer work or 3+ independent file sets in parallel                |
| Workflows   | Score ≥ 8 AND highly parallelisable; orchestration codified as a script |

The `ultracode` keyword in a prompt triggers dynamic workflow mode. Saved workflows live in `~/.claude/workflows/`. See `skills/riper/references/complexity.md` for routing criteria.

## MCP Servers

**Core**: memory, obsidian
**Project** (.mcp.json): hass-mcp for Home Assistant repos

## Storage

- **Specs/Plans**: Obsidian vault (`claude/specs/`)
- **Agent Memory**: `~/.claude/agent-memory/{agent}/MEMORY.md` → Obsidian vault
- **Decisions**: AIM memory graph (project-scoped)
- **Memory strategy**: See `riper` skill supporting files

The Obsidian legs above went unnoticed-broken for a month (`mcp-obsidian`
defaults `OBSIDIAN_PROTOCOL` to `https` while the vault's REST API serves HTTP
on 27123), degrading silently to a repo-local fallback. `mcp.json` now pins the
protocol. If vault writes start failing again, check that first — and say so in
the turn rather than falling back quietly.

## Reasoning Effort

| Tier      | Trigger                        | Use When                                                    |
| --------- | ------------------------------ | ----------------------------------------------------------- |
| Medium    | Always-on baseline             | EXECUTE, PLAN, standard tasks                               |
| High      | `ultrathink` keyword in prompt | RESEARCH/INNOVATE on COMPLEX tasks, security review         |
| XHigh     | `/effort xhigh`                | Architectural decisions, multi-system reasoning             |
| Ultracode | `ultracode` keyword in prompt  | Highly parallelisable COMPLEX tasks; triggers workflow mode |
| Max       | `/effort max`                  | One-off deep analysis                                       |

The session model is the `opus` alias (Opus 5.5, `claude-opus-5-5`), as are the review and research agents. Workers use `sonnet` (`claude-sonnet-5-5`) or `fable` (`claude-fable-5-1`).

## Build Commands

```bash
nh darwin switch .#ryukyu                  # macOS (shows diff, cleaner output)
nh os switch .#rubecula                    # NixOS (shows diff, cleaner output)
# Fallback without nh:
darwin-rebuild switch --flake .#ryukyu
sudo nixos-rebuild switch --flake .#rubecula
```

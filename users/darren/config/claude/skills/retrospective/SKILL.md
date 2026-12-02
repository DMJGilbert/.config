---
name: retrospective
description: Config retrospective — mine Claude Code transcripts for what the config uses, what it doesn't, and where sessions hit friction, then propose and record improvements
disable-model-invocation: true
---

# Retrospective

Evidence-driven review of the Claude Code config (`users/darren/config/claude`
in `~/Developer/config`) against how sessions actually went. Transcripts are
kept for about 30 days, so this covers the last month only.

## 1. Load what was already decided

Read the auto-memory note `project_claude_2026_update.md` (config history,
items skipped with reasons) and `feedback_working_style.md`. Do not re-propose
a skipped item without new evidence.

## 2. Mine the transcripts

```bash
python3 -I ~/.claude/skills/retrospective/scripts/mine.py "$TMPDIR/retro"
```

It prints usage and friction counters and writes `counts.json` and
`samples.json` (example tool results per friction pattern, user corrections)
to the output directory. Counters count records, not events: compare them, do
not quote them as exact totals.

For a pattern the script does not cover, write a one-off Python script into
the scratchpad and run that. Keep matched strings out of inline heredocs: the
`prefer-builtin-tools.sh` hook cannot tell a pattern from a command.

## 3. Read it against the config

- **Unused**: the "configured but unused directly" line. Reviewer agents run
  inside the `riper-review` workflow, so check `workflows/*.js` for
  `agentType` before calling one unused.
- **Hooks**: `stop_hook`, `hook_timeouts` and `pretooluse_denials`. A hook that
  fires far more often than it finds problems costs every turn.
- **Friction**: `friction`, `sandbox_denied_host`, `classifier_reason` and
  `polling`. Open `samples.json` and confirm each pattern is real before you
  report it. Counters match text, so tool output that mentions an error string
  counts too.
- **Workers**: in `agent_type|model`, a general-purpose spawn with a `None`
  model ran on the session model.
- **Corrections**: the user's own words in `samples.json` → `corrections`.
  A correction that keeps coming back means the config isn't enforcing it.

## 4. Report

Lead with a used vs. unused table, then the problems ranked by cost, each with
a number and a source. End with proposed changes as a lettered list the user
can answer by label. This is a report: change nothing until the user picks.

## 5. Record

Add a dated section to `project_claude_2026_update.md` with the findings and
which letters were chosen or skipped (with reasons), and update its line in
`MEMORY.md`. Write learnings that belong to a review agent into
`~/.claude/agent-memory/{agent}/MEMORY.md`, updating an existing entry rather
than appending a near-duplicate.

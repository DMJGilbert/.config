---
name: riper
description: Phased workflow for medium or complex changes (several files, a design decision, risky code) — research, options, plan, approval, execute in batches, review. Use when the user asks for /riper or a careful plan.
---

# RIPER

RESEARCH → INNOVATE → PLAN → approval → EXECUTE → REVIEW. Skip the ladder for a
one-file or obvious change and just do it.

1. **RESEARCH**: read the relevant code and config. Write back three bullets:
   the problem, the files involved, open questions. No solutions yet.
2. **INNOVATE**: 2–3 options as a lettered list (A, B, C) with pros, cons and
   risks. Option A is always the minimal one: the smallest change that meets
   the goal.
3. **PLAN**: pick an option and say why. List numbered tasks, the files each
   touches, and the command that will prove each one works. Save the plan to
   `docs/plans/<short-name>.md` in the project.
4. **Approval**: stop and wait for an explicit yes. If the user asked only for
   a plan or a proposal, stop here for good.
5. **EXECUTE**: up to 3 tasks per batch. After each batch run the proving
   commands, show their real output, and wait for feedback. Do not reverse an
   approved decision or add a dependency without asking first.
6. **REVIEW**: run `/review` (the `reviewer` subagent) on the changes, fix what
   it confirms one finding at a time, and end with a verdict: ready, needs
   fixes, or block.

Never commit; suggest commit messages instead.

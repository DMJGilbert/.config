---
description: Review uncommitted changes, or a ref or path, with the read-only reviewer
agent: reviewer
subtask: true
---

Review this change set: $ARGUMENTS

With no argument above, review the uncommitted changes (`git diff HEAD` plus
untracked files). A ref means `git diff <ref>...HEAD`; a path limits the review
to it.

Changed files:

!`git status --short`

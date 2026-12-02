#!/usr/bin/env bash
# PreToolUse hook on Agent: a general-purpose worker spawned without `model`
# silently inherits the session's Opus. Deny it so every worker's model is a
# choice. Named agents carry a model in their frontmatter and forks always
# inherit, so only general-purpose (or untyped) spawns are checked.
#
# Always exits 0 — exit 2 would block on a payload this script failed to parse.
set -uo pipefail

command -v jq >/dev/null 2>&1 || exit 0

payload=$(cat)
read -r agent_type model < <(
  printf '%s' "$payload" |
    jq -r '[(.tool_input.subagent_type // "general-purpose"), (.tool_input.model // "-")] | @tsv' 2>/dev/null
) || exit 0

[ "$agent_type" = "general-purpose" ] || exit 0
[ "$model" = "-" ] || exit 0

jq -n '{
  hookSpecificOutput: {
    hookEventName: "PreToolUse",
    permissionDecision: "deny",
    permissionDecisionReason: "Resend this Agent call with `model` set: \"sonnet\" for workers, \"fable\" where speed matters more than judgement, or \"opus\" only when judgement accuracy outweighs cost."
  }
}'
exit 0

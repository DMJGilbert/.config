#!/usr/bin/env bash
# PreToolUse hook: deny Bash rewrites of real files that corrupt them silently
# (sed -i, perl -i, inline scripts that write files, heredoc redirects) and
# point at Edit/Write, which fail loudly on a stale or ambiguous match.
# Reads and searches through the shell are left alone.
#
# There is deliberately no in-command escape marker: models learned to append
# one to every command, which disabled the hook. Every agent with Bash in this
# config also has Edit and Write.
# Set CLAUDE_ALLOW_BASH_FILE_TOOLS=1 to disable the hook entirely.
#
# Always exits 0 — exit 2 would block on a payload this script failed to parse.
set -uo pipefail

[ "${CLAUDE_ALLOW_BASH_FILE_TOOLS:-0}" = "1" ] && exit 0
command -v jq >/dev/null 2>&1 || exit 0

payload=$(cat)
cmd=$(printf '%s' "$payload" | jq -r '.tool_input.command // empty' 2>/dev/null)
[ -n "$cmd" ] || exit 0

deny() {
  jq -n --arg reason "$1" '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: $reason
    }
  }'
  exit 0
}

# Paths the model is expected to script against freely.
is_scratch() {
  case "$1" in
    /dev/* | /tmp/* | /private/tmp/* | "$TMPDIR"* | \$TMPDIR* | *scratchpad/*) return 0 ;;
    *) return 1 ;;
  esac
}

segment_is_scratch() {
  [[ $1 =~ (\$TMPDIR|\$\{TMPDIR|/tmp/|scratchpad) ]] || { [ -n "${TMPDIR:-}" ] && [[ $1 == *"$TMPDIR"* ]]; }
}

# Heredoc bodies are data (a script, a commit message, a pattern list), so the
# in-place checks below look only at the shell lines around them.
strip_heredoc_bodies() {
  local line delim=""
  while IFS= read -r line; do
    if [ -n "$delim" ]; then
      [ "${line#"${line%%[!$'\t']*}"}" = "$delim" ] && delim=""
      continue
    fi
    printf '%s\n' "$line"
    if [[ $line =~ (^|[^<])\<\<-?[[:space:]]*[\"\']?([A-Za-z_][A-Za-z0-9_]*) ]]; then
      delim="${BASH_REMATCH[2]}"
    fi
  done <<<"$1"
}
shell_lines=$(strip_heredoc_bodies "$cmd")

# An in-place rewrite is unreviewable and silently drops anything the pattern
# mangles, so it is denied wherever it appears, pipeline or not, unless its
# own segment names a scratch path. The flag must sit in the tool's own
# segment, not a later piped command's.
deny_in_place() {
  local tool="$1" flag_re="$2" rest="$shell_lines" segment
  local re="(^|[^[:alnum:]_/-])(${tool}[[:space:]]([^|;&]*[[:space:]])?${flag_re}([[:space:]]|\$|'|\\.)[^|;&]*)"
  while [[ $rest =~ $re ]]; do
    segment="${BASH_REMATCH[2]}"
    segment_is_scratch "$segment" ||
      deny "Use the Edit tool instead of '$tool -i'. Edit fails loudly on a stale or ambiguous match where an in-place rewrite corrupts the file silently, and Edit needs no permission prompt. In-place edits of files under \$TMPDIR or the scratchpad are fine."
    rest="${rest#*"$segment"}"
  done
}
deny_in_place sed '-i'
deny_in_place perl '-[a-zA-Z]*i'

# An inline interpreter script (python -c, node -e, or one fed a heredoc) that
# writes files is a whole-file rewrite the reviewer never sees. Scripts that
# only touch scratch paths are fine.
if [[ $cmd =~ (^|[^[:alnum:]_/-])(python3?|node|bun|deno|ruby)[[:space:]]+(-[ce][[:space:]]|-[[:space:]]|-?[[:space:]]*\<\<) ]] &&
  [[ $cmd =~ (writeFileSync|writeFile\(|appendFileSync|write_text|\.write\(|open\([^\)]*[\'\"][wa]\+?[\'\"]) ]] &&
  ! [[ $cmd =~ (\$TMPDIR|/tmp/|/private/tmp/|scratchpad/) ]]; then
  deny "Use the Edit or Write tool instead of an inline script that writes files. A scripted rewrite is unreviewable and drops anything it mangles without an error. Inline scripts that write only under \$TMPDIR or the scratchpad are fine."
fi

# A heredoc redirected at a tracked file retypes the whole file; anything not
# retyped (Nerd Font glyphs, PUA codepoints) is lost without an error. The
# redirect sits on the line that opens the heredoc; the lines after it are the
# body, whose `>` characters are data. A heredoc opener is `<<` or `<<-` then
# a delimiter word; `<<<` here-strings and runs of `<` in a pattern are not.
heredoc_open='(^|[^<])<<-?[[:space:]]*["'\'']?[A-Za-z_]'
if [[ $cmd =~ $heredoc_open ]]; then
  while IFS= read -r opening; do
    [[ $opening =~ $heredoc_open ]] || continue
    target=""
    if [[ $opening =~ \>+[[:space:]]*\"?\'?([^[:space:]\"\'\|\;\&\<\>\(]+) ]]; then
      target="${BASH_REMATCH[1]}"
    elif [[ $opening =~ (^|[^[:alnum:]_/-])tee[[:space:]]+(-a[[:space:]]+)?\"?\'?([^[:space:]\"\'\|\;\&\<\>-][^[:space:]\"\'\|\;\&\<\>]*) ]]; then
      target="${BASH_REMATCH[3]}"
    fi
    if [ -n "$target" ] && ! is_scratch "$target"; then
      deny "Use the Write tool (new file) or Edit (existing file) instead of a heredoc redirect to '$target'. A heredoc rewrite destroys every byte not retyped. Heredocs into \$TMPDIR or the scratchpad are fine."
    fi
  done <<<"$cmd"
fi

exit 0

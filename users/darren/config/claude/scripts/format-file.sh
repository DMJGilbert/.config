#!/usr/bin/env bash
# Format a file an agent just wrote, dispatching on its extension.
#
# Usage: format-file.sh <path>   (opencode formatter)
#        format-file.sh          (Claude Code PostToolUse hook; payload on stdin)
#
# rustfmt and dart format are their languages' standard and always run. The
# others reformat whole files to their own style, so they run only in a repo
# that names them in its own config; the global ~/treefmt.toml does not count.
#
# Always exits 0 — a formatter that is missing, or that fails on a file the
# model is midway through editing, must never block the tool call.
set -uo pipefail

if [ $# -gt 0 ]; then
  file="$1"
else
  payload=$(cat)
  file=$(printf '%s' "$payload" | jq -r '.tool_input.file_path // empty' 2>/dev/null)
fi

[ -n "$file" ] || exit 0
[ -f "$file" ] || exit 0

# Run only if the formatter is actually on PATH.
run() {
  command -v "$1" >/dev/null 2>&1 || return 0
  "$@" || true
}

# True when the repo holding the file names formatter $1 in one of its config
# files or has $1's own config file (listed after it) at the repo root.
repo_uses() {
  local tool="$1" root dir name
  shift
  dir=$(cd "$(dirname "$file")" && pwd) || return 1
  root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || return 1
  for name in "$@"; do
    [ -e "$root/$name" ] && return 0
  done
  for name in treefmt.toml .treefmt.toml flake.nix .pre-commit-config.yaml pyproject.toml; do
    [ -f "$root/$name" ] && grep -q "$tool" "$root/$name" 2>/dev/null && return 0
  done
  # Quoted, so eslint-config-prettier alone does not count as using prettier.
  [ -f "$root/package.json" ] && grep -q "\"$tool\"" "$root/package.json" 2>/dev/null
}

# Bare rustfmt defaults to edition 2015, which sorts imports differently from
# 2018+. Take the edition from the nearest Cargo.toml that sets one; walking
# up also reaches a workspace root's `[workspace.package]` edition.
rust_edition() {
  local dir edition
  dir=$(cd "$(dirname "$1")" && pwd) || return 0
  while [ "$dir" != "/" ]; do
    if [ -f "$dir/Cargo.toml" ]; then
      edition=$(sed -n 's/^edition *= *"\([0-9]*\)".*/\1/p' "$dir/Cargo.toml" | head -n 1)
      if [ -n "$edition" ]; then
        printf '%s' "$edition"
        return 0
      fi
    fi
    dir=$(dirname "$dir")
  done
}

case "$file" in
*.nix) repo_uses alejandra && run alejandra --quiet "$file" ;;
*.rs)
  rustfmt_args=()
  edition=$(rust_edition "$file")
  [ -n "$edition" ] && rustfmt_args=(--edition "$edition")
  run rustfmt ${rustfmt_args[@]+"${rustfmt_args[@]}"} "$file"
  ;;
*.ts | *.tsx | *.js | *.jsx | *.mjs | *.cjs | *.css | *.scss | *.html | *.json | *.jsonc | *.md | *.yaml | *.yml)
  repo_uses prettier .prettierrc .prettierrc.json .prettierrc.yaml .prettierrc.yml .prettierrc.js .prettierrc.cjs prettier.config.js prettier.config.cjs prettier.config.mjs &&
    run prettier --write "$file"
  ;;
*.dart) run dart format "$file" ;;
*.lua) repo_uses stylua stylua.toml .stylua.toml && run stylua "$file" ;;
*.py) repo_uses ruff ruff.toml .ruff.toml && run ruff format "$file" ;;
esac

exit 0

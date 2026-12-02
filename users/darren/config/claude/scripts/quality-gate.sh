#!/usr/bin/env bash
set -euo pipefail

# Quality Gate — runs on the Claude Code Stop event.
# Only runs checks if the working tree has changes, untracked files included.
# Failures exit 2, which blocks the stop and feeds stderr back to Claude.
# Set QUALITY_GATE_VERBOSE=1 to keep successful tool output (default: quiet on success).

# Claude Code delivers the hook payload as JSON on stdin. When a Stop hook
# blocks (exit 2), the next Stop carries stop_hook_active=true — if we block
# again on that one we loop until the harness force-quits the turn, which is
# exactly what happened the first time these hooks went live. Always succeed
# while the flag is set: the gate has already had its say this turn.
if [ ! -t 0 ]; then
  hook_input=$(cat 2>/dev/null || true)
  if [ -n "$hook_input" ] && command -v jq >/dev/null 2>&1; then
    if [ "$(printf '%s' "$hook_input" | jq -r '.stop_hook_active // false' 2>/dev/null)" = "true" ]; then
      exit 0
    fi
  fi
fi

VERBOSE="${QUALITY_GATE_VERBOSE:-0}"

if ! git rev-parse --git-dir &>/dev/null; then
  exit 0
fi

changed_files=$(
  git diff --name-only HEAD 2>/dev/null || true
  git ls-files --others --exclude-standard 2>/dev/null || true
)
if [[ -z $changed_files ]]; then
  exit 0
fi

# The gate fires on every Stop, so a tree left dirty across many turns would
# rebuild and retest on each reply. Fingerprint the working-tree state and skip
# when it matches the last completed run from this directory, pass or fail.
fingerprint=$(
  {
    git diff HEAD 2>/dev/null || true
    git ls-files --others --exclude-standard -z 2>/dev/null |
      xargs -0 git hash-object -- 2>/dev/null || true
  } | shasum | cut -d' ' -f1
)
state_dir="${TMPDIR:-/tmp}/claude-quality-gate"
state_file="$state_dir/$(printf '%s' "$PWD" | shasum | cut -d' ' -f1)"
if [[ -f $state_file && "$(cat "$state_file")" == "$fingerprint" ]]; then
  exit 0
fi
record_run() {
  mkdir -p "$state_dir" && printf '%s' "$fingerprint" >"$state_file"
}

# Failed tools accumulate here; each entry: "<tool> (exit <N>)"
declare -a failed_tools=()
declare -a logs=()

# Run `cmd args…`, label as `$1`. On non-zero exit, record the label + first
# lines of output for the summary; on zero exit, optionally echo when VERBOSE.
run_check() {
  local label="$1"
  shift
  local output rc
  output=$("$@" 2>&1) && rc=0 || rc=$?
  if [[ $rc -eq 0 ]]; then
    if [[ $VERBOSE == "1" && -n $output ]]; then
      printf '%s\n' "$output"
    fi
    return 0
  fi
  failed_tools+=("$label (exit $rc)")
  logs+=("--- $label ---" "$output" "")
  return 0 # don't propagate failure under set -e; summary handles final exit
}

echo "Running quality checks..."

# === Nix ===
if echo "$changed_files" | grep -q '\.nix$'; then
  echo "  Checking Nix..."
  # Only the repo's own treefmt config: without one, treefmt walks up to the
  # global ~/treefmt.toml and reformats repos that never opted in.
  repo_root=$(git rev-parse --show-toplevel)
  if command -v treefmt &>/dev/null && [[ -f $repo_root/treefmt.toml || -f $repo_root/.treefmt.toml ]]; then
    run_check "treefmt (formatting)" treefmt --fail-on-change
  fi
  if command -v statix &>/dev/null; then
    run_check "statix" statix check .
  fi
fi

# === Rust ===
# clippy runs a full `cargo check` build itself.
if echo "$changed_files" | grep -q '\.rs$'; then
  echo "  Checking Rust..."
  if command -v cargo &>/dev/null && [[ -f Cargo.toml ]]; then
    run_check "cargo clippy" cargo clippy --quiet -- -D warnings
  fi
fi

# === TypeScript ===
if echo "$changed_files" | grep -qE '\.(ts|tsx)$'; then
  echo "  Checking TypeScript..."
  if [[ -f package.json ]] && command -v npx &>/dev/null; then
    # ESLint 9+ refuses to run without a flat config, and `npx eslint` would
    # download it into a project that never chose it; lint only where configured.
    eslint_configs=(eslint.config.*)
    if [[ -e ${eslint_configs[0]} ]]; then
      run_check "eslint" npx eslint . --quiet
    fi
    # Only the project's own TypeScript: `npx tsc` in a project without it
    # fetches npm's unrelated `tsc` package and fails.
    if [[ -x node_modules/.bin/tsc ]]; then
      run_check "tsc" node_modules/.bin/tsc --noEmit
    fi
  fi
fi

# === Dart ===
if echo "$changed_files" | grep -q '\.dart$'; then
  echo "  Checking Dart..."
  if command -v dart &>/dev/null; then
    run_check "dart analyze" dart analyze
  fi
fi

echo "  Detecting tests..."

# Rust tests
if echo "$changed_files" | grep -q '\.rs$' && command -v cargo &>/dev/null && [[ -f Cargo.toml ]]; then
  run_check "cargo test" cargo test --quiet
fi

# TypeScript / JavaScript tests — use jq to detect a real `test` script
if echo "$changed_files" | grep -qE '\.(ts|tsx|js|jsx)$' && [[ -f package.json ]] && command -v jq &>/dev/null; then
  if jq -e '.scripts.test' package.json &>/dev/null; then
    run_check "npm test" npm test
  fi
fi

# Dart tests
if echo "$changed_files" | grep -q '\.dart$' && [[ -f pubspec.yaml ]]; then
  if command -v flutter &>/dev/null && grep -q "sdk: flutter" pubspec.yaml 2>/dev/null; then
    run_check "flutter test" flutter test
  elif command -v dart &>/dev/null; then
    run_check "dart test" dart test
  fi
fi

# === Report ===
record_run
if ((${#failed_tools[@]} > 0)); then
  {
    echo ""
    echo "============================================================"
    echo "Quality gate: ${#failed_tools[@]} failure(s)"
    echo "============================================================"
    for tool in "${failed_tools[@]}"; do
      echo "  ✗ $tool"
    done
    echo ""
    echo "--- detailed output ---"
    printf '%s\n' "${logs[@]}"
  } >&2
  exit 2
fi

echo "Quality gate passed"
exit 0

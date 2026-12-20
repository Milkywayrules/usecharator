#!/usr/bin/env bash
# shellcheck shell=bash
# Source-only helpers shared by bootstrap-repo, wire-hooks, doctor and detect-posture.
# All paths are relative to the repo root, which must be the current directory.

GOV_SCRIPT="verasic-governance"
GOV_REPO_HOOK=".github/verasic-governance/hooks/pre-push"

# Every main config name lefthook reads, so no script misses one the others accept.
gov_lefthook_config() {
  local base ext
  for base in lefthook .lefthook .config/lefthook; do
    for ext in yml yaml toml json jsonc; do
      [[ -f "$base.$ext" ]] && { echo "$base.$ext"; return 0; }
    done
  done
  return 1
}

gov_lefthook_bin() {
  local p
  for p in "${LEFTHOOK_BIN:-}" "$(command -v lefthook 2>/dev/null || true)" node_modules/.bin/lefthook; do
    [[ -n "$p" && -x "$p" ]] && { echo "$p"; return 0; }
  done
  return 1
}

# Config text without comment lines.
gov_config_text() { sed -E '/^[[:space:]]*(#|\/\/)/d' "$1"; }

# Does the config mention the governance pre-push at all (script or older command)?
gov_config_mentions_pre_push() {
  grep -qE "verasic-governance/hooks/pre-push|[\"']?${GOV_SCRIPT}[\"']?[[:space:]]*:|script:[[:space:]]*[\"']?${GOV_SCRIPT}|pre-push\.scripts\..*${GOV_SCRIPT}" <<<"$(gov_config_text "$1")"
}

# One top-level section of YAML read from stdin.
gov_yaml_section() {
  awk -v s="$1" '
    $0 ~ "^[\"\x27]?" s "[\"\x27]?:" { on = 1; print; next }
    on && /^[^[:space:]#]/ { on = 0 }
    on { print }'
}

gov_source_dir() {
  local d
  d="$(sed -nE 's/^source_dir:[[:space:]]*["'\'']?([^"'\''#]*[^"'\''#[:space:]]).*/\1/p' "$1" | head -n 1)"
  echo "${d:-.lefthook}"
}

gov_manual_snippet() {
  cat <<EOF
pre-push:
  scripts:
    "$GOV_SCRIPT":
      runner: bash
      use_stdin: true
EOF
}

# Lines of one entry (script, command or job) in a dumped section: the line that
# names it and everything indented deeper below it.
gov_entry_block() {
  awk -v n="$1" '
    { match($0, /^ */); ind = RLENGTH }
    inside && $0 ~ /[^[:space:]]/ && ind <= at && !($0 ~ /^ *- / && ind > at) { inside = 0 }
    inside { print; next }
    $0 ~ "^ *(- )?[\"\x27]?" n "[\"\x27]?:[[:space:]]*$" || $0 ~ "^ *(- )?(name|script):[[:space:]]*[\"\x27]?" n "[\"\x27]?[[:space:]]*$" {
      inside = 1; at = ind; print; next }'
}

# Feed one ref update to a pre-push program; true when it refuses a push to main.
gov_blocks_main() {
  local out rc=0
  out="$(printf 'refs/heads/x 1 refs/heads/main 2\n' | env -u VERASIC_GOVERNANCE_BYPASS "$@" origin governance-check 2>&1)" || rc=$?
  [[ "$rc" -ne 0 && "$out" == *"blocked"* ]]
}

# Prints why a push to the default branch would get through in this clone and
# returns 0, or prints how it is blocked and returns 1. Follows what git runs:
# the installed hook, then what lefthook would run. Config text alone proves nothing.
gov_pre_push_inactive() {
  local installed config bin dump section block entry
  if ! gov_blocks_main bash "$GOV_REPO_HOOK"; then
    echo "$GOV_REPO_HOOK does not block a push to main"; return 0
  fi
  installed="$(git rev-parse --git-path hooks/pre-push)"
  if [[ ! -f "$installed" ]]; then
    echo "no pre-push hook is installed in this clone (run wire-hooks.sh or 'lefthook install')"; return 0
  fi
  if [[ ! -x "$installed" ]]; then
    echo "$installed is not executable, so git ignores it"; return 0
  fi
  if [[ "$installed" -ef "$GOV_REPO_HOOK" ]]; then
    echo "core.hooksPath runs the governance pre-push"; return 1
  fi
  if grep -vE '^[[:space:]]*#' "$installed" | grep 'verasic-governance/hooks/pre-push' >/dev/null; then
    echo "$installed calls the governance pre-push"; return 1
  fi
  if ! grep 'call_lefthook' "$installed" >/dev/null; then
    echo "$installed is another hook that does not call $GOV_REPO_HOOK"; return 0
  fi
  if ! config="$(gov_lefthook_config)"; then
    echo "lefthook is installed as the hook, but this checkout has no lefthook config"; return 0
  fi
  if ! bin="$(gov_lefthook_bin)"; then
    echo "lefthook is not installed or not on PATH"; return 0
  fi
  if ! dump="$("$bin" dump 2>/dev/null)"; then
    echo "lefthook cannot read $config (run 'lefthook validate')"; return 0
  fi
  # the dump already merges lefthook-local, remotes and extends
  section="$(gov_yaml_section pre-push <<<"$dump")"
  block="$(gov_entry_block "$GOV_SCRIPT" <<<"$section")"
  if [[ -z "$block" ]] || grep -qE '^[[:space:]]+(- )?run:' <<<"$block"; then
    if grep -q 'verasic-governance/hooks/pre-push' <<<"$section"; then
      echo "$config runs governance as a lefthook command, which lefthook skips when it sees no changed files (run wire-hooks.sh)"
    else
      echo "$config does not run the governance pre-push as a lefthook script (run wire-hooks.sh)"
    fi
    return 0
  fi
  if grep -qE '^  (skip|only|exclude_tags):' <<<"$section" || grep -qE '^[[:space:]]+(skip|only|exclude_tags):' <<<"$block"; then
    echo "a skip, only or exclude_tags rule can turn off $GOV_SCRIPT (check $config and lefthook-local)"; return 0
  fi
  if grep -qi 'VERASIC_GOVERNANCE_BYPASS' <<<"$section"; then  # lefthook 1.6 dumps env keys in lower case
    echo "$config sets VERASIC_GOVERNANCE_BYPASS for pre-push, which turns the check off for every push"; return 0
  fi
  # lefthook runs the entry with this runner; anything but a shell never runs the check
  if ! grep -qE "^[[:space:]]+runner:[[:space:]]*[\"']?(bash|sh)[\"']?[[:space:]]*$" <<<"$block"; then
    echo "$GOV_SCRIPT must use runner: bash in $config"; return 0
  fi
  # lefthook 1.6 prints the key as usestdin
  if ! grep -qE '^[[:space:]]+(use_stdin|usestdin):[[:space:]]*true' <<<"$block"; then
    echo "$GOV_SCRIPT needs use_stdin: true in $config"; return 0
  fi
  entry="$(gov_source_dir "$config")/pre-push/$GOV_SCRIPT"
  if [[ ! -f "$entry" ]]; then
    echo "$entry is missing, so lefthook has nothing to run (run wire-hooks.sh)"; return 0
  fi
  if ! gov_blocks_main bash "$entry"; then
    echo "$entry does not block a push to main"; return 0
  fi
  echo "lefthook runs the governance pre-push ($config)"
  return 1
}

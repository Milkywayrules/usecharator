#!/usr/bin/env bash
set -euo pipefail

# Wire verasic-github-governance hooks into this repository.
# Exit codes: 0 = wired (or already wired), 3 = manual step required, 1 = error

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "wire-hooks: must run inside a git repository" >&2
  exit 1
fi
REPO_ROOT="$(git rev-parse --show-toplevel)"
cd "$REPO_ROOT"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lefthook-lib.sh
source "$SCRIPT_DIR/lefthook-lib.sh"

REPO_GOV_HOOKS=".github/verasic-governance/hooks"

for h in pre-push pre-commit; do
  if [[ ! -f "$REPO_GOV_HOOKS/$h" ]]; then
    echo "wire-hooks: $REPO_GOV_HOOKS/$h missing — run bootstrap-repo.sh" >&2
    exit 3
  fi
  chmod +x "$REPO_GOV_HOOKS/$h" 2>/dev/null || true
done

find_git_commits_hook() {
  local roots=(
    "$REPO_ROOT/.agents/skills/verasic-git-commits-convention/hooks/commit-msg"
    "$REPO_ROOT/.cursor/skills/verasic-git-commits-convention/hooks/commit-msg"
  )
  local p
  for p in "${roots[@]}"; do
    [[ -f "$p" ]] && { echo "$p"; return 0; }
  done
  return 1
}

relative_from_repo() {
  local abs="$1"
  if [[ "$abs" == "$REPO_ROOT/"* ]]; then
    echo "${abs#"$REPO_ROOT"/}"
  else
    echo "$abs"
  fi
}

# Insert block (stdin) under section > subkey of a 2-space YAML file, creating either.
yaml_insert() {
  local file="$1" section="$2" subkey="$3" block tmp
  block="$(cat)"
  tmp="$(mktemp)"
  if ! grep -qE "^[\"']?${section}[\"']?:" "$file"; then
    { cat "$file"; printf '\n%s:\n  %s:\n%s\n' "$section" "$subkey" "$block"; } >"$tmp"
  else
    local has_sub=0
    gov_yaml_section "$section" <"$file" | grep -qE "^  ${subkey}:[[:space:]]*(#.*)?$" && has_sub=1
    BLOCK="$block" awk -v s="$section" -v k="$subkey" -v has="$has_sub" '
      { print }
      $0 ~ "^[\"\x27]?" s "[\"\x27]?:" { on = 1; if (!has) print "  " k ":\n" ENVIRON["BLOCK"]; next }
      on && /^[^[:space:]#]/ { on = 0 }
      on && has && $0 ~ "^  " k ":" { print ENVIRON["BLOCK"]; has = 0 }' "$file" >"$tmp"
  fi
  cat "$tmp" >"$file"
  rm -f "$tmp"
}

# Drop the command form used before 0.3.0, and `commands:` if nothing else is in it.
remove_old_pre_push_command() {
  local file="$1" tmp
  tmp="$(mktemp)"
  awk '
    function flush() { if (held != "") { if (kept) printf "%s", held; held = "" } }
    /^["\x27]?pre-push["\x27]?:/ { on = 1; print; next }
    on && /^[^[:space:]#]/ { flush(); on = 0 }
    !on { print; next }
    /^  commands:[[:space:]]*$/ { flush(); held = $0 "\n"; kept = 0; next }
    held != "" && /^  [^[:space:]#]/ { flush() }
    /^    governance-pre-push:/ { drop = 1; next }
    drop && /^      / { next }
    { drop = 0 }
    held != "" { held = held $0 "\n"; if ($0 ~ /^    [^[:space:]#]/) kept = 1; next }
    { print }
    END { flush() }' "$file" >"$tmp"
  cat "$tmp" >"$file"
  rm -f "$tmp"
}

manual_pre_push() {
  echo "wire-hooks: $1"
  echo "wire-hooks: add this to $lefthook_file (YAML shown; merge with an existing pre-push), then re-run:"
  echo
  gov_manual_snippet
  exit 3
}

ensure_pre_push_in_lefthook() {
  local file="$1" section
  section="$(gov_config_text "$file" | gov_yaml_section pre-push)"
  if grep -qE "^[[:space:]]+(- )?([\"']?${GOV_SCRIPT}[\"']?:|(script|name):[[:space:]]*[\"']?${GOV_SCRIPT})" <<<"$section"; then
    return 0
  fi
  if [[ -n "$section" ]]; then
    grep -qE "^[\"']?pre-push[\"']?:[[:space:]]*\$" <<<"$(head -n 1 <<<"$section" | sed 's/#.*//')" \
      || manual_pre_push "pre-push in $file uses a layout this script does not edit"
    grep -qE '^(  [^[:space:]]|$)' <<<"$(tail -n +2 <<<"$section" | grep -m1 '[^[:space:]]' || true)" \
      || manual_pre_push "pre-push in $file is not indented with two spaces"
  fi
  if grep -qE '^  [a-z_]+:[[:space:]]*[[{]' <<<"$section"; then
    manual_pre_push "pre-push in $file uses inline YAML this script does not edit"
  fi
  remove_old_pre_push_command "$file"
  if grep -q 'verasic-governance/hooks/pre-push' <<<"$(gov_config_text "$file" | gov_yaml_section pre-push)"; then
    manual_pre_push "pre-push in $file runs governance in a custom way that lefthook can skip"
  fi
  if grep -qE '^  jobs:' <<<"$section"; then
    # list items may sit at the indent of `jobs:` or deeper; match the existing ones
    local item
    item="$(grep -m1 -oE '^ *- ' <<<"$(sed -n '/^  jobs:/,$p' <<<"$section" | tail -n +2)" || true)"
    item="${item%- }"
    [[ -n "$item" ]] || item="    "
    printf '%s- name: %s\n%s  script: %s\n%s  runner: bash\n%s  use_stdin: true\n' "$item" "$GOV_SCRIPT" "$item" "$GOV_SCRIPT" "$item" "$item" \
      | yaml_insert "$file" pre-push jobs
  else
    printf '    "%s":\n      runner: bash\n      use_stdin: true\n' "$GOV_SCRIPT" | yaml_insert "$file" pre-push scripts
  fi
  echo "wire-hooks: wired pre-push in $file as a lefthook script"
}

ensure_pre_commit_in_lefthook() {
  local file="$1"
  if [[ -z "$(gov_config_text "$file" | gov_yaml_section pre-commit)" ]]; then
    printf '    governance-pre-commit:\n      run: bash %s/pre-commit\n' "$REPO_GOV_HOOKS" | yaml_insert "$file" pre-commit commands
    echo "wire-hooks: wired pre-commit reminder in $file"
  fi
}

ensure_commit_msg_in_lefthook() {
  local lefthook_file="$1" hook_rel="$2" section
  section="$(gov_config_text "$lefthook_file" | gov_yaml_section commit-msg)"
  if grep -qE 'run: bash .*verasic-git-commits(-convention)?/hooks/commit-msg' <<<"$section"; then
    sed -i -E "s#run: bash .*verasic-git-commits(-convention)?/hooks/commit-msg \{1\}#run: bash ${hook_rel} {1}#" "$lefthook_file"
    return 0
  fi
  if grep -qE "^[[:space:]]+(- name:[[:space:]]*)?[\"']?verasic[\"']?:?[[:space:]]*$" <<<"$section"; then
    echo "wire-hooks: commit-msg in $lefthook_file already has a 'verasic' entry, left as is — it should run: bash $hook_rel {1}"
    return 0
  fi
  if [[ -n "$section" ]] && ! grep -qE '^commit-msg:[[:space:]]*(#.*)?$' "$lefthook_file"; then
    echo "wire-hooks: commit-msg in $lefthook_file uses a layout this script does not edit — add: bash $hook_rel {1}"
    return 0
  fi
  if grep -qE '^  jobs:' <<<"$section"; then
    printf '    - name: verasic\n      run: bash %s {1}\n' "$hook_rel" | yaml_insert "$lefthook_file" commit-msg jobs
  else
    printf '    verasic:\n      run: bash %s {1}\n' "$hook_rel" | yaml_insert "$lefthook_file" commit-msg commands
  fi
  echo "wire-hooks: wired commit-msg in $lefthook_file → $hook_rel"
}

# The hooks read the default branch from origin/HEAD, which only `git clone` sets.
ensure_remote_head() {
  git remote get-url origin >/dev/null 2>&1 || return 0
  git symbolic-ref --quiet refs/remotes/origin/HEAD >/dev/null 2>&1 && return 0
  local limit=()
  command -v timeout >/dev/null 2>&1 && limit=(timeout 10)
  GIT_TERMINAL_PROMPT=0 GCM_INTERACTIVE=never GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh -o BatchMode=yes -o ConnectTimeout=5}" \
    "${limit[@]}" git remote set-head origin -a </dev/null >/dev/null 2>&1 \
    || echo "wire-hooks: origin/HEAD not set — if the default branch is not main or master, run: git remote set-head origin -a"
}
ensure_remote_head

lefthook_file="$(gov_lefthook_config || true)"

if [[ -n "$lefthook_file" ]]; then
  case "$lefthook_file" in
    *.yml|*.yaml)
      # edit the target of a symlinked config, so the link and other users of it stay intact
      lefthook_file="$(readlink -f "$lefthook_file")"
      backup="$(mktemp)"
      cp "$lefthook_file" "$backup"
      # on a manual step (exit 3) put the file back exactly as it was
      trap 'rc=$?; if [[ $rc -eq 3 ]] && ! cmp -s "$backup" "$lefthook_file"; then cat "$backup" >"$lefthook_file"; echo "wire-hooks: $lefthook_file restored to its original content"; fi; rm -f "$backup"' EXIT
      # configs from the first releases pointed into the skill folder
      fixed="$(sed -E 's#[^[:space:]"]*verasic-github-governance/hooks/(pre-push|pre-commit)#.github/verasic-governance/hooks/\1#' "$lefthook_file")"
      printf '%s\n' "$fixed" >"$lefthook_file"
      ensure_pre_push_in_lefthook "$lefthook_file"
      ensure_pre_commit_in_lefthook "$lefthook_file"
      commit_hook="$(find_git_commits_hook || true)"
      if [[ -n "$commit_hook" ]]; then
        chmod +x "$commit_hook" 2>/dev/null || true
        ensure_commit_msg_in_lefthook "$lefthook_file" "$(relative_from_repo "$commit_hook")"
      else
        echo "wire-hooks: verasic-git-commits-convention not in repo — commit-msg skipped (install skill + re-run wire-hooks.sh)"
      fi
      ;;
    *)
      gov_config_mentions_pre_push "$lefthook_file" || manual_pre_push "$lefthook_file is not YAML"
      ;;
  esac

  entry="$(gov_source_dir "$lefthook_file")/pre-push/$GOV_SCRIPT"
  if [[ ! -f "$entry" ]]; then
    mkdir -p "$(dirname "$entry")"
    cp "$SCRIPT_DIR/../templates/.lefthook/pre-push/$GOV_SCRIPT" "$entry"
    chmod +x "$entry"
    echo "wire-hooks: wrote $entry"
  fi

  if ! lefthook_bin="$(gov_lefthook_bin)"; then
    echo "wire-hooks: lefthook not found — install it, then run 'lefthook install'; no hook is active until then"
    exit 3
  fi
  if ! err="$("$lefthook_bin" dump 2>&1 >/dev/null)" || ! err="$("$lefthook_bin" install 2>&1)"; then
    echo "wire-hooks: lefthook could not install the hooks — nothing is active yet:"
    printf '%s\n' "$err" | sed 's/^/  /'
    exit 3
  fi
  # prove it: run the same check doctor uses
  if reason="$(gov_pre_push_inactive)"; then
    echo "wire-hooks: hooks installed, but pushes to the default branch are still not blocked: $reason"
    [[ "$lefthook_file" == *.yml || "$lefthook_file" == *.yaml ]] || gov_manual_snippet
    exit 3
  fi
  echo "wire-hooks: $reason"
  exit 0
fi

# core.hooksPath fallback (governance hooks only — commit-msg needs separate wiring)
target="$REPO_GOV_HOOKS"

current="$(git config core.hooksPath 2>/dev/null || true)"
if [[ -n "$current" ]]; then
  if [[ "$current" == "$target" || "$current" == "$REPO_ROOT/$target" ]]; then
    echo "wire-hooks: already wired — core.hooksPath = $current"
    exit 0
  fi
  if [[ "$current" == *verasic-governance/hooks* || "$current" == *verasic-github-governance/hooks* ]]; then
    echo "wire-hooks: already wired via hooksPath — core.hooksPath = $current"
    exit 0
  fi
  scope="$(git config --show-scope core.hooksPath 2>/dev/null | awk '{print $1; exit}')"
  cat <<EOF
wire-hooks: core.hooksPath already set to '$current' (scope: ${scope:-unknown})
wire-hooks: prefer lefthook — run bootstrap-repo.sh and add lefthook.yml, then lefthook install
wire-hooks: or chain manually from existing hooks
EOF
  exit 3
fi

git_hooks_dir="$(git rev-parse --git-path hooks)"
existing=()
if [[ -d "$git_hooks_dir" ]]; then
  for h in "$git_hooks_dir"/*; do
    [[ -f "$h" && -x "$h" && "$h" != *.sample ]] && existing+=("$(basename "$h")")
  done
fi
if ((${#existing[@]} > 0)); then
  cat <<EOF
wire-hooks: existing git hooks (${existing[*]}) — use lefthook (bootstrap-repo.sh) instead of core.hooksPath
EOF
  exit 3
fi

cat <<EOF
wire-hooks: no lefthook.yml — run bootstrap-repo.sh first (recommended)
wire-hooks: fallback: git config core.hooksPath "$target"  (governance hooks only; wire commit-msg separately)
EOF
exit 3

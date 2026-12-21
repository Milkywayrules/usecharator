#!/usr/bin/env bash
set -euo pipefail

# Check soft-governance readiness for the current repo.
# Exit 0 = ready, 2 = missing items, 1 = error

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "doctor: must run inside a git repository" >&2
  exit 1
fi
REPO_ROOT="$(git rev-parse --show-toplevel)"
cd "$REPO_ROOT"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=lefthook-lib.sh
source "$SCRIPT_DIR/lefthook-lib.sh"

missing=()
warn=()

check_file() {
  local path="$1" label="$2"
  if [[ -f "$path" ]]; then
    echo "doctor: ok — $label"
  else
    echo "doctor: MISSING — $label ($path)"
    missing+=("$label")
  fi
}

check_file "CONTRIBUTING.md" "CONTRIBUTING.md"
check_file ".github/workflows/ci.yml" "CI workflow"
check_file ".github/verasic-governance/hooks/pre-push" "repo-local pre-push hook"
check_file ".github/verasic-governance/hooks/pre-commit" "repo-local pre-commit hook"

# The repo keeps its own hook copies, so a skill update alone leaves them behind.
# Warn only: a difference can also be an intentional local edit.
check_hook_copy() {
  local name="$1"
  local copy=".github/verasic-governance/hooks/$name"
  local shipped="${SKILL_ROOT#"$REPO_ROOT"/}/hooks/$name"
  [[ -f "$copy" && -f "$shipped" ]] || return 0
  if cmp -s "$copy" "$shipped"; then
    echo "doctor: ok — $name hook matches installed skill"
    return 0
  fi
  echo "doctor: WARN — $name hook differs from the installed skill (older copy or local edit)"
  printf 'doctor:   review: diff %q %q\n' "$copy" "$shipped"
  printf 'doctor:   update: cp %q %q\n' "$shipped" "$copy"
  warn+=("$name hook differs")
}

check_hook_copy pre-push
check_hook_copy pre-commit

if [[ -f ".github/workflows/ci.yml" ]]; then
  if grep -qE '^[[:space:]]{2}ci:[[:space:]]*$' .github/workflows/ci.yml; then
    echo "doctor: ok — CI job named 'ci'"
  else
    echo "doctor: MISSING — CI job must be named 'ci' (jobs.ci)"
    missing+=("ci job name")
  fi
fi

# Is a push to the default branch really blocked? Follow the path git takes: the
# installed hook, then what lefthook would run. Config text alone proves nothing.
not_active() {
  echo "doctor: MISSING — pushes to the default branch are not blocked: $1"
  missing+=("active pre-push hook")
}

if [[ -f "$GOV_REPO_HOOK" ]]; then
  if reason="$(gov_pre_push_inactive)"; then
    not_active "$reason"
  else
    echo "doctor: ok — $reason"
  fi
fi

if git remote get-url origin >/dev/null 2>&1 && ! git symbolic-ref --quiet refs/remotes/origin/HEAD >/dev/null; then
  echo "doctor: WARN — origin/HEAD is not set, so only main and master are protected (run: git remote set-head origin -a)"
  warn+=("origin/HEAD not set")
fi

# Plan-gated / hard apply (informational — detect-posture is source of truth)
echo "doctor: --- plan-gated (hard apply) ---"
if [[ -x "$SCRIPT_DIR/detect-posture.sh" ]] || [[ -f "$SCRIPT_DIR/detect-posture.sh" ]]; then
  posture_out="$(bash "$SCRIPT_DIR/detect-posture.sh" 2>/dev/null || true)"
  if [[ -n "$posture_out" ]]; then
    while IFS= read -r pline || [[ -n "$pline" ]]; do
      [[ "$pline" == "note:"* ]] && continue
      echo "doctor: $pline"
      if [[ "$pline" == posture_recommendation:* ]]; then
        warn+=("hard protection recommended")
      fi
    done <<< "$posture_out"
  else
    echo "doctor: posture: unknown"
    echo "doctor: posture_reason: detect-posture produced no output"
  fi
else
  echo "doctor: info — detect-posture.sh missing — broken install"
  missing+=("detect-posture")
fi

if ((${#warn[@]} > 0)); then
  echo "doctor: warnings: ${warn[*]}"
fi

if ((${#missing[@]} > 0)); then
  echo "doctor: FAIL — missing: ${missing[*]}"
  exit 2
fi

echo "doctor: PASS — soft governance ready"
exit 0

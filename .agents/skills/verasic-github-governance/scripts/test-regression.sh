#!/usr/bin/env bash
set -euo pipefail

unset GH_TOKEN GH_REPO GITHUB_TOKEN 2>/dev/null || true

SKILL_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_HOOKS=".github/verasic-governance/hooks"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

if ! command -v lefthook >/dev/null 2>&1; then
  echo "FAIL: lefthook is required — these tests push through the real hook path"
  exit 1
fi

pass=0
fail=0

# output checks: capture into a variable, then grep it. piping a live script into
# `grep -q` closes the pipe on the first match; under pipefail the writer can die
# with SIGPIPE (141) and fail the assert at random.
assert() {
  local name="$1" cmd="$2"
  if ( eval "$cmd" ); then
    echo "PASS: $name"
    pass=$((pass + 1))
  else
    echo "FAIL: $name"
    fail=$((fail + 1))
  fi
}

assert_fail() {
  local name="$1" cmd="$2"
  if ( eval "$cmd" ); then
    echo "FAIL (expected error): $name"
    fail=$((fail + 1))
  else
    echo "PASS: $name"
    pass=$((pass + 1))
  fi
}

setup_repo() {
  local dir="$1"
  mkdir -p "$dir/.cursor/skills"
  cp -r "$SKILL_ROOT" "$dir/.cursor/skills/verasic-github-governance"
  cp -r "$(dirname "$SKILL_ROOT")/verasic-git-commits-convention" "$dir/.cursor/skills/verasic-git-commits-convention" 2>/dev/null || true
  cd "$dir"
  git init -q -b main
  git remote add origin git@github.com:Milkywayrules/governance-test.git
  chmod +x .cursor/skills/verasic-github-governance/scripts/*.sh 2>/dev/null || true
  chmod +x .cursor/skills/verasic-github-governance/hooks/* 2>/dev/null || true
}

BOOT=".cursor/skills/verasic-github-governance/scripts/bootstrap-repo.sh"

mkdir -p "$TMP/repo"
setup_repo "$TMP/repo"

chmod +x .cursor/skills/verasic-github-governance/scripts/*.sh
chmod +x .cursor/skills/verasic-github-governance/hooks/*

assert "doctor fails before bootstrap" \
  "bash .cursor/skills/verasic-github-governance/scripts/doctor.sh >/dev/null 2>&1; rc=\$?; [[ \$rc -eq 2 ]]"

assert "bootstrap creates CONTRIBUTING" \
  "bash $BOOT >/dev/null && test -f CONTRIBUTING.md"

assert "bootstrap creates ci workflow" \
  "test -f .github/workflows/ci.yml"

assert "ci workflow has marker and jobs.ci" \
  "grep -q 'verasic-governance-ci: managed' .github/workflows/ci.yml && grep -qE '^[[:space:]]{2}ci:[[:space:]]*$' .github/workflows/ci.yml"

assert "bootstrap merges AGENTS.md block" \
  "test -f AGENTS.md && grep -q 'verasic-governance:start' AGENTS.md"

assert "bootstrap copies repo-local hooks" \
  "test -x $REPO_HOOKS/pre-push && test -x $REPO_HOOKS/pre-commit"

assert "bootstrap idempotent" \
  "bash $BOOT >/dev/null 2>&1; test \$(grep -c '^# Contributing' CONTRIBUTING.md) -eq 1"

assert "lefthook uses repo-local paths" \
  "grep -q '$REPO_HOOKS/pre-push' .lefthook/pre-push/verasic-governance && grep -q '$REPO_HOOKS/pre-commit' lefthook.yml"

assert "lefthook pre-push forwards stdin" \
  "grep -qE 'use_stdin:[[:space:]]*true' lefthook.yml"

assert "doctor fails before the hooks are installed" \
  "out=\$(bash .cursor/skills/verasic-github-governance/scripts/doctor.sh 2>&1); rc=\$?; [[ \$rc -eq 2 ]] && grep -q 'no pre-push hook is installed' <<<\"\$out\""

assert "wire-hooks installs the hooks" \
  "bash .cursor/skills/verasic-github-governance/scripts/wire-hooks.sh >/dev/null && test -x .git/hooks/pre-push"

assert "doctor passes with lefthook.yml" \
  "test -f lefthook.yml && bash .cursor/skills/verasic-github-governance/scripts/doctor.sh; rc=\$?; [[ \$rc -eq 0 ]]"

DOCTOR=".cursor/skills/verasic-github-governance/scripts/doctor.sh"
assert "doctor reports matching hook copies" \
  "out=\$(bash $DOCTOR 2>&1) && grep -q 'ok — pre-push hook matches' <<<\"\$out\" && grep -q 'ok — pre-commit hook matches' <<<\"\$out\" && ! grep -q 'hook differs' <<<\"\$out\""

for hook in pre-push pre-commit; do
  echo '# local edit' >> "$REPO_HOOKS/$hook"
  assert "doctor warns on changed $hook copy and still exits 0" \
    "out=\$(bash $DOCTOR 2>&1) && grep -q 'WARN — $hook hook differs' <<<\"\$out\" && grep -q 'doctor: PASS' <<<\"\$out\""
  assert "doctor update command restores $hook" \
    "eval \"\$(bash $DOCTOR 2>&1 | sed -n 's/^doctor:   update: //p')\" && cmp -s $REPO_HOOKS/$hook .cursor/skills/verasic-github-governance/hooks/$hook && test -x $REPO_HOOKS/$hook"
done

assert "wire-hooks wires commit-msg when skill present" \
  "bash .cursor/skills/verasic-github-governance/scripts/wire-hooks.sh >/dev/null && grep -q '.cursor/skills/verasic-git-commits-convention/hooks/commit-msg' lefthook.yml"

# CI conflict exit 2
mkdir -p "$TMP/conflict"
setup_repo "$TMP/conflict"
mkdir -p .github/workflows
printf 'name: foreign\non: push\njobs:\n  x:\n    runs-on: ubuntu-latest\n    steps:\n      - run: true\n' > .github/workflows/foreign.yml
assert "foreign CI exits 2 without strategy" \
  "bash $BOOT >/dev/null 2>&1; rc=\$?; [[ \$rc -eq 2 ]]"

assert "ci-strategy skip leaves foreign workflow" \
  "bash $BOOT --ci-strategy=skip >/dev/null && grep -q 'name: foreign' .github/workflows/foreign.yml && ! test -f .github/workflows/ci.yml"

mkdir -p "$TMP/replace"
setup_repo "$TMP/replace"
mkdir -p .github/workflows
printf 'name: foreign\non: push\njobs:\n  x:\n    runs-on: ubuntu-latest\n    steps:\n      - run: true\n' > .github/workflows/foreign.yml
assert "ci-strategy replace writes ci.yml" \
  "bash $BOOT --ci-strategy=replace >/dev/null && test -f .github/workflows/ci.yml && grep -q 'verasic-governance-ci: managed' .github/workflows/ci.yml"

# Turborepo detection
mkdir -p "$TMP/turbo"
setup_repo "$TMP/turbo"
printf '{}\n' > turbo.json
assert "turbo.json selects turborepo CI template" \
  "bash $BOOT >/dev/null && grep -q 'bunx turbo run lint' .github/workflows/ci.yml && grep -qE '^[[:space:]]{2}ci:[[:space:]]*$' .github/workflows/ci.yml"

# pre-push blocks main
git config user.email t@t
git config user.name t
echo ok > README.md
git add README.md
git commit -qm 'chore: seed'
assert_fail "pre-push blocks main" \
  "printf '%s\n' 'refs/heads/main abc refs/heads/main def' | bash $REPO_HOOKS/pre-push origin git@github.com:x/y.git"

assert "pre-push bypass allows main" \
  "VERASIC_GOVERNANCE_BYPASS=1 bash $REPO_HOOKS/pre-push origin git@github.com:x/y.git </dev/null"

git checkout -q -b feat/ok
echo x >> README.md
git add README.md
git commit -qm 'feat: change'
assert "pre-push allows feature branch" \
  "printf '%s\n' 'refs/heads/feat/ok abc refs/heads/feat/ok def' | bash $REPO_HOOKS/pre-push origin git@github.com:x/y.git"

assert "pre-commit exits 0 on feature branch" \
  "bash $REPO_HOOKS/pre-commit"

# real pushes through the hook: the destination decides, not the source branch
git init -q --bare "$TMP/remote.git"
hook_push() {
  git -c core.hooksPath="$REPO_HOOKS" push --dry-run "$TMP/remote.git" "$@" 2>&1
}
assert_blocked() {
  local name="$1"
  shift
  local out rc=0
  out="$(hook_push "$@")" || rc=$?
  assert "$name" "[[ $rc -ne 0 ]] && grep -q \"direct push to 'main' blocked\" <<<\"\$out\""
}

assert_blocked "pre-push blocks main:main" main:main
assert_blocked "pre-push blocks other branch to main via refspec" feat/ok:refs/heads/main
assert_blocked "pre-push blocks HEAD to main" HEAD:refs/heads/main
assert_blocked "pre-push blocks source expression with spaces" 'HEAD@{0 days ago}:refs/heads/main'
assert_blocked "pre-push blocks main among several refs" feat/ok:refs/heads/feat/ok feat/ok:refs/heads/main

assert "pre-push allows main to another branch" \
  "hook_push main:refs/heads/uji >/dev/null"

assert "pre-push allows branch name ending in main" \
  "hook_push feat/ok:refs/heads/feat/main >/dev/null"

assert "pre-push bypass allows refspec to main" \
  "VERASIC_GOVERNANCE_BYPASS=1 hook_push feat/ok:refs/heads/main >/dev/null"

# short destination resolves only once the remote has the branch
VERASIC_GOVERNANCE_BYPASS=1 git push -q "$TMP/remote.git" main:refs/heads/main
assert_blocked "pre-push blocks HEAD:main" HEAD:main
assert_blocked "pre-push blocks deleting main" :main

git checkout -q main
assert "pre-commit warns on main" \
  "out=\$(bash $REPO_HOOKS/pre-commit 2>&1) && grep -q 'prefer feature branches' <<<\"\$out\""

assert "templates integrity" \
  "test -f .cursor/skills/verasic-github-governance/templates/.github/workflows/ci-turborepo.yml"

assert "detect-posture fixture soft-incomplete" \
  "out=\$(VERASIC_GOVERNANCE_POSTURE_FIXTURE=soft-incomplete bash .cursor/skills/verasic-github-governance/scripts/detect-posture.sh) && grep -q '^posture: soft-incomplete' <<<\"\$out\""

assert "detect-posture fixture hard-eligible" \
  "out=\$(VERASIC_GOVERNANCE_POSTURE_FIXTURE=hard-eligible bash .cursor/skills/verasic-github-governance/scripts/detect-posture.sh) && grep -q '^posture: hard-eligible' <<<\"\$out\""

assert "detect-posture fixture hard-eligible recommends OpenTofu" \
  "out=\$(VERASIC_GOVERNANCE_POSTURE_FIXTURE=hard-eligible bash .cursor/skills/verasic-github-governance/scripts/detect-posture.sh) && grep -q 'posture_recommendation:' <<<\"\$out\""

assert "detect-posture emits tier after bootstrap" \
  "out=\$(env -u GH_TOKEN -u GITHUB_TOKEN -u GH_REPO bash .cursor/skills/verasic-github-governance/scripts/detect-posture.sh) && grep -q '^posture:' <<<\"\$out\""

assert "doctor includes posture after bootstrap" \
  "out=\$(env -u GH_TOKEN -u GITHUB_TOKEN -u GH_REPO bash .cursor/skills/verasic-github-governance/scripts/doctor.sh 2>&1); grep -q '^doctor: posture:' <<<\"\$out\" || { echo \"DEBUG doctor out:\"; echo \"\$out\"; false; }"

# --- enforcement: real `git push` through real lefthook ---
# each case is a config or repo state that once let a push to main through, or
# a push that must keep working
SK=".cursor/skills/verasic-github-governance/scripts"

# new_repo <name> <default branch> [setup fn]: bootstrapped and wired, one commit on origin
new_repo() {
  mkdir -p "$TMP/$1"
  setup_repo "$TMP/$1"
  git config user.email t@t
  git config user.name t
  git symbolic-ref HEAD "refs/heads/$2"
  printf '.cursor/\n' > .git/info/exclude
  git init -q --bare "$TMP/$1.git"
  git -C "$TMP/$1.git" symbolic-ref HEAD "refs/heads/$2"
  git remote set-url origin "$TMP/$1.git"
  [[ -z "${3:-}" ]] || "$3"
  bash "$SK/bootstrap-repo.sh" >/dev/null
  git add -A
  git commit -qm 'chore: seed' --no-verify
  git push -q origin "$2" --no-verify
  bash "$SK/wire-hooks.sh" >"$TMP/$1.wire" 2>&1
}
push() { timeout 20 git push --dry-run "$@" </dev/null 2>&1; }
blocked() { local out; out="$(push "$@")" && return 1; grep -q "direct push to '.*' blocked" <<<"$out"; }
allowed() { push "$@" >/dev/null; }
change() { echo "$RANDOM" >> change.txt; git add change.txt; git commit -qm 'chore: change' --no-verify; }
doctor_says() { local out rc=0; out="$(bash "$SK/doctor.sh" 2>&1)" || rc=$?; [[ "$rc" -eq "$1" ]] && grep -q "$2" <<<"$out"; }

new_repo enforce main
assert "doctor passes once wired" "doctor_says 0 'lefthook runs the governance pre-push'"
git checkout -q -b feat/x
change
git checkout -q main
assert "clean main: pushing a branch to main is blocked" "blocked origin feat/x:main"
assert "clean main: deleting main is blocked" "blocked origin :main"
git checkout -q feat/x
git branch -f main feat/x
assert "local main equal to the branch: push to main is blocked" "blocked origin feat/x:main"
git branch -f main origin/main
git checkout -q -b feat/empty origin/main
git commit -q --allow-empty -m 'chore: empty' --no-verify
assert "empty commit to main is blocked" "blocked origin HEAD:main"
assert "feature branch push is allowed" "allowed origin feat/x"
assert "tag push is allowed" "git tag t1 && allowed origin t1"
assert "push with nothing new is allowed" "git push -q origin feat/x </dev/null >/dev/null 2>&1; allowed origin feat/x"
git worktree add -q "$TMP/work tree" -b feat/wt
assert "worktree with a space in its path: main blocked, branch allowed" \
  "cd '$TMP/work tree' && echo a > a && git add a && git commit -qm 'chore: a' --no-verify && blocked origin HEAD:main && allowed origin HEAD"
assert "doctor passes inside a worktree" "cp -r .cursor '$TMP/work tree/' && cd '$TMP/work tree' && doctor_says 0 'lefthook runs the governance pre-push'"

# each state below leaves main unprotected, so doctor must not report ready
state() {
  eval "$2"
  assert "doctor fails: $1" "doctor_says 2 'are not blocked'"
  eval "$3"
}
cp lefthook.yml "$TMP/good.yml"
restore="cp '$TMP/good.yml' lefthook.yml"
state "hook not installed" "mv .git/hooks/pre-push '$TMP/h'" "mv '$TMP/h' .git/hooks/pre-push"
state "hook not executable" "chmod -x .git/hooks/pre-push" "chmod +x .git/hooks/pre-push"
state "foreign pre-push hook" "mv .git/hooks/pre-push '$TMP/h'; printf '#!/bin/sh\nexit 0\n' > .git/hooks/pre-push; chmod +x .git/hooks/pre-push" "mv '$TMP/h' .git/hooks/pre-push"
state "hooksPath elsewhere" "git config core.hooksPath .husky" "git config --unset core.hooksPath"
state "entry commented out" "sed -i '/verasic-governance\":/,\$ s/^/#/' lefthook.yml" "$restore"
state "skip on the entry" "sed -i 's/      use_stdin: true/&\n      skip: true/' lefthook.yml" "$restore"
state "skip on pre-push" "sed -i 's/^pre-push:/&\n  skip: true/' lefthook.yml" "$restore"
state "skip in lefthook-local" "printf 'pre-push:\n  scripts:\n    verasic-governance:\n      skip: true\n' > lefthook-local.yml" "rm lefthook-local.yml"
state "no use_stdin" "sed -i '/use_stdin/d' lefthook.yml" "$restore"
state "entry file missing" "mv .lefthook/pre-push/verasic-governance '$TMP/h'" "mv '$TMP/h' .lefthook/pre-push/verasic-governance"
state "invalid config" "printf 'pre-push: [\n' > lefthook.yml" "$restore"
state "entry file reduced to exit 0" "cp .lefthook/pre-push/verasic-governance '$TMP/h'; printf 'exit 0\n' > .lefthook/pre-push/verasic-governance" "cp '$TMP/h' .lefthook/pre-push/verasic-governance"
state "use_stdin only on a neighbouring script" "sed -i '/^      use_stdin: true/d; s/^    \"verasic-governance\":/&\n      runner: bash\n    other:\n      runner: bash\n      use_stdin: true/' lefthook.yml" "$restore"
state "runner overridden in lefthook-local" "printf 'pre-push:\n  scripts:\n    \"verasic-governance\":\n      runner: \"true\"\n' > lefthook-local.yml" "rm lefthook-local.yml"
state "excluded by tag in lefthook-local" "printf 'pre-push:\n  exclude_tags: [verasic-governance]\n' > lefthook-local.yml" "rm lefthook-local.yml"
state "bypass set through env" "printf 'pre-push:\n  scripts:\n    \"verasic-governance\":\n      env:\n        VERASIC_GOVERNANCE_BYPASS: \"1\"\n' > lefthook-local.yml" "rm lefthook-local.yml"
state "hook copy without the check" "cp $REPO_HOOKS/pre-push '$TMP/h'; printf 'exit 0\n' > $REPO_HOOKS/pre-push" "cp '$TMP/h' $REPO_HOOKS/pre-push"
printf 'pre-push:\n  commands:\n    lint:\n      skip: true\n      run: "true"\n' > lefthook-local.yml
assert "doctor ignores a skip on another command" "doctor_says 0 'lefthook runs the governance pre-push'"
rm lefthook-local.yml
git config core.hooksPath "$REPO_HOOKS"
assert "doctor accepts core.hooksPath at the governance hooks" "doctor_says 0 'core.hooksPath runs'"
git config --unset core.hooksPath

# default branch detection
new_repo dev develop
change
assert "default branch develop is blocked after wiring" "blocked origin develop"
new_repo renamed master
git remote set-head origin master
git checkout -q -b main
change
assert "stale origin/HEAD: main is still blocked" "blocked origin main"
assert "last ref without a newline is checked" \
  "! printf 'refs/heads/x 1 refs/heads/main 2' | bash $REPO_HOOKS/pre-push origin 2>/dev/null"

# migration and existing configs
old_config() {
  printf 'pre-commit:\n  commands:\n    governance-pre-commit:\n      run: bash .github/verasic-governance/hooks/pre-commit\n\npre-push:\n  commands:\n    governance-pre-push:\n      run: bash .github/verasic-governance/hooks/pre-push {1}\n      use_stdin: true\n%s' "${EXTRA:-}" > lefthook.yml
}
new_repo migrate main old_config
assert "wire-hooks migrates the old command form" "! grep -q 'governance-pre-push' lefthook.yml && blocked origin :main && doctor_says 0 'PASS'"
cp lefthook.yml "$TMP/once.yml"
assert "wire-hooks is idempotent" "bash $SK/wire-hooks.sh >/dev/null 2>&1 && cmp -s lefthook.yml '$TMP/once.yml'"
EXTRA=$'    unit:\n      run: touch unit-ran\n' new_repo migrate2 main old_config
assert "migration keeps other pre-push commands" "grep -q 'unit-ran' lefthook.yml && ! grep -q 'governance-pre-push' lefthook.yml && blocked origin :main"

custom_config() {
  printf 'pre-commit:\n  commands:\n    lint:\n      run: "true"\ncommit-msg:\n  commands:\n    commitlint:\n      run: "true"\n' > lefthook.yml
}
new_repo custom main custom_config
assert "wiring an existing config keeps its commands and stays valid" \
  "grep -q 'lint:' lefthook.yml && grep -q 'commitlint:' lefthook.yml && grep -q 'verasic-git-commits-convention' lefthook.yml && lefthook dump >/dev/null && blocked origin :main"
assert "bootstrap --force keeps an existing lefthook config" \
  "bash $SK/bootstrap-repo.sh --force >/dev/null && grep -q 'commitlint:' lefthook.yml"
yaml_config() { printf 'pre-commit:\n  commands:\n    lint:\n      run: "true"\n' > .lefthook.yaml; }
new_repo othername main yaml_config
assert "bootstrap does not shadow .lefthook.yaml" "test ! -f lefthook.yml && grep -q 'lint:' .lefthook.yaml && blocked origin :main && doctor_says 0 'PASS'"
# `jobs` needs lefthook 1.10 or later
lh_version="$(lefthook version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+' | head -n 1)"
if [[ "$(printf '%s\n' 1.10 "$lh_version" | sort -V | head -n 1)" == 1.10 ]]; then
  jobs_config() { printf 'pre-push:\n  jobs:\n    - name: unit\n      run: "true"\n' > lefthook.yml; }
  new_repo jobs main jobs_config
  assert "wiring a config that uses jobs" "grep -q 'name: unit' lefthook.yml && blocked origin :main && doctor_says 0 'PASS'"
fi
odd_config() { printf 'pre-push: {commands: {unit: {run: "true"}}}\n' > lefthook.yml; }
mkdir -p "$TMP/odd"
setup_repo "$TMP/odd"
odd_config
cp lefthook.yml "$TMP/odd.yml"
assert "unsupported layout: exit 3, file untouched, snippet shown" \
  "bash $SK/bootstrap-repo.sh >/dev/null; out=\$(bash $SK/wire-hooks.sh 2>&1); rc=\$?; [[ \$rc -eq 3 ]] && cmp -s lefthook.yml '$TMP/odd.yml' && grep -q 'use_stdin: true' <<<\"\$out\""
mkdir -p "$TMP/husky"
setup_repo "$TMP/husky"
git config user.email t@t
git config user.name t
git config core.hooksPath .husky
# lefthook 2 refuses to install over another hooksPath; older versions install into it
assert "custom core.hooksPath: wire-hooks reports a failure, or the hook really blocks" \
  "bash $SK/bootstrap-repo.sh >/dev/null; git add -A; git commit -qm 'chore: seed' --no-verify; git init -q --bare '$TMP/husky.git'; git remote set-url origin '$TMP/husky.git'; git push -q origin main --no-verify; out=\$(bash $SK/wire-hooks.sh 2>&1); rc=\$?; if [[ \$rc -eq 3 ]]; then grep -q 'nothing is active' <<<\"\$out\"; else [[ \$rc -eq 0 ]] && blocked origin :main && doctor_says 0 PASS; fi"

json_config() { printf '{"pre-push": {"commands": {"verasic-governance": {"run": "true"}}}}\n' > lefthook.json; }
mkdir -p "$TMP/json"
setup_repo "$TMP/json"
json_config
assert "JSON config that does not block: wire-hooks exits 3" \
  "bash $SK/bootstrap-repo.sh >/dev/null; bash $SK/wire-hooks.sh >/dev/null 2>&1; [[ \$? -eq 3 ]]"
link_config() { mkdir -p cfg; printf 'pre-push:\n  commands:\n    unit:\n      run: "true"\n' > cfg/lh.yml; ln -s cfg/lh.yml lefthook.yml; }
new_repo link main link_config
assert "symlinked config: the target is edited, the link kept" \
  "test -L lefthook.yml && grep -q verasic-governance cfg/lh.yml && blocked origin :main"
flatjobs_config() { printf 'pre-push:\n  jobs:\n  - name: unit\n    run: "true"\n' > lefthook.yml; }
if [[ "$(printf '%s\n' 1.10 "$lh_version" | sort -V | head -n 1)" == 1.10 ]]; then
  new_repo flatjobs main flatjobs_config
  assert "jobs listed at the indent of jobs:" "blocked origin :main && doctor_says 0 PASS"
fi
quoted_config() { printf '"pre-push":\n  commands:\n    unit:\n      run: "true"\ncommit-msg:\n  commands:\n    verasic:\n      run: bash old/path.sh {1}\n' > lefthook.yml; }
new_repo quoted main quoted_config
assert "quoted key and an existing verasic commit-msg entry" \
  "grep -q 'old/path.sh' lefthook.yml && blocked origin :main && doctor_says 0 PASS"

nostdin_config() { printf 'pre-push:\n  scripts:\n    "verasic-governance":\n      runner: bash\n' > lefthook.yml; }
mkdir -p "$TMP/nostdin"
setup_repo "$TMP/nostdin"
nostdin_config
cp lefthook.yml "$TMP/nostdin.yml"
assert "wire-hooks exit 3 leaves the config as it was" \
  "bash $SK/bootstrap-repo.sh >/dev/null; bash $SK/wire-hooks.sh >/dev/null 2>&1; [[ \$? -eq 3 ]] && cmp -s lefthook.yml '$TMP/nostdin.yml'"

cd "$TMP/repo"
printf '# my own job\n' >> .github/workflows/ci.yml
assert "re-running bootstrap keeps an edited ci.yml" "bash $BOOT >/dev/null 2>&1; grep -q 'my own job' .github/workflows/ci.yml"

echo "---"
echo "regression: $pass passed, $fail failed"
[[ "$fail" -eq 0 ]]

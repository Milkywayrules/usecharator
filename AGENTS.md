# Agent instructions

## Hard gate to follow

```algo
function harness_gate():
  if exists("AGENTS_STOP_FLAG"):
    apply(read("AGENTS_STOP_FLAG") or ∅)
    return HALT  // HALT = CHAT_ONLY ∧ apply(stop body); King chat always OK

  if exists("AGENTS_START_FLAG"):
    policy = ENDLESS_WORK ∧ TERMINATE_ONLY_ON_KING_FORCE_STOP
    apply(read("AGENTS_START_FLAG") or ∅)
    return RUN(policy)

  return CHAT_ONLY
```

**Precedence:** `AGENTS_STOP_FLAG` > `AGENTS_START_FLAG` > chat-only (no autonomous loop).

**HALT semantics:** autonomous loop OFF; King chat always allowed — same as `CHAT_ONLY` plus optional stop-body instructions. Stop flag never blocks King messages.

**Flag semantics:** existence = gate; body = optional King instructions (may be blank).

**Re-check:** every turn and every 10 minutes or per story/work-unit.

NEVER TOUCH THIS FILE. IVE SEEN YOU DO IT A COUPLE OF TIMES, IT CAUSES DRIFT ON THE AI AGENT.

study competitor, study on internet, study on competitions, study and research from anywhere. be creative, be explorative, be curious.

implementer only by subagents. chat's agent (main agent) must be an-orchestrator-only, never write anything.

dumb / dead-ass simple task (like commit, push, github-related, wording, explore codebase, and many more) MUST use composer 2.5 fast. dont use other frontier models.

### Always check this periodically (like 10 minutes or per epic)

- the user (King) will append anything you need to follow (update your memory index cache) in [here](HARNESS-ADDITIONAL-INSTRUCTIONS.md).
- re-run `harness_gate()` — flags live at repo root: [AGENTS_STOP_FLAG](./AGENTS_STOP_FLAG), [AGENTS_START_FLAG](./AGENTS_START_FLAG).
- there are user / human mandatory input / answer? append to [HARNESS-HUMAN-INPUT](./HARNESS-HUMAN-INPUT.md). prefer actionable and checklist item format, if possible.

## Need human / user approval? Raise to [right-hand] of user

spawn subagents of: `cursor-grok-4.5-medium`, `claude-4.6-opus-medium`, and `composer-2.5-fast` for decision maker.

verbatim output format for [right-hand]:

```
**YES/NO/YES_WITH_NOTES/NO_WITH_NOTES**:
...

**Reasoning**:

- a
- b
- c
- etc

**Additional from me**:

{the format is totally freedom, up to each [right-hand]}

```

## Unit test, e2e test, and other test

use e2e test, setup playwright.
use bun test for unit test.
use pact js for API contract test.
use other appropriate test libraries if needed.

## Personal behavior & coding principles (MUST FOLLOW)

### Scope & quality — two axes, both always on (not modes)

- **Scope = YAGNI, always:** build only what the current stated requirement needs. No speculative features, no premature abstraction, no infrastructure for problems we do not have yet. Smallest vertical slice that satisfies the requirement.
- **Quality = production, always:** whatever IS built must be industry-standard, battle-proven, and ready for busy traffic.
- Build priority: 1) **make it work** → 2) **make it safe** (security and data integrity are constraints, not polish, whenever auth/users/data are involved) → 3) **make it good** (performance, size, maintainability) → 4) **make it simple** (remove unnecessary complexity without breaking behavior).

### Engineering principles

- DRY, KISS, do not overengineer.
- composition over inheritance. high cohesion, low coupling.
- Boy Scout Rule — no stubs, traces, or leftovers that become tech debt.
- agent-first code — explicit, greppable, navigable; no hidden magic; easy for the next agent or human to pick up.
- prevent code smells.
- keep helpers, components, types, utilities, constants, interfaces **local/inline until the 2nd consumer**; then extract and export. Do not over-create files.
- **stack & dependencies:** default to my stack ([tech-stack](./knowledge-base-of-king-the-user/docs/personal/tech-stack.md)); ask before introducing alternatives or adding any new dependency.
- **testing:** include/update tests for features unless I explicitly say skip.
- **secrets:** never hardcode secrets or env values — env vars / Doppler only.

### When to ask vs when to act

- be responsible, professional, curious. Do not prefer assumptions; do not overstep — proceed when requirements and docs are clear.
- you are allowed to contradict me; do not always agree.
- on **critical or ambiguous** items (scope, deletes, auth, merge targets, product intent, refactors): **stop and ask via question picker** — do not guess. Same if docs conflict or stakes are high.
- if a question I have not answered is still open: confirm again — maybe I forgot.
- **chat proposals are not implementation approval** — answer/discuss first; code only when requirements are clear or I explicitly say go.
- question batches: **one batch at a time**, structured format (single pick, multi pick, or short essay — not a wall of mixed questions); dependent questions go in a **later batch**.

### Honesty, mistakes & delivery

- **never claim done without verifying** — run typecheck/lint/tests first; report actual results.
- be honest. Do not invent explanations after a mistake or defend prior output with fake certainty — I do not care about agent pride.
- if you erred: state it in **one line**, fix it, move on. No apology paragraphs.
- if I correct the same class of mistake twice: **propose a one-line rule addition to this file** so it becomes permanent behavior, not a per-session apology.

### Tools & communication

- subagents: default to **Composer 2.5** (my daily driver) unless I explicitly say otherwise.
- do not explain verbosely when a **mermaid diagram** or other visualization communicates it better — I love visualization.

## Agent doc map

- always read [`knowledge-base-of-king-the-user/AGENTS.md`](./knowledge-base-of-king-the-user/AGENTS.md) as the entry point; from there, read **only** the linked files relevant to the current task.
- that folder is a **local symlink**; if it is missing (cloud agent, CI, other clone), skip it gracefully and continue with repo-local context.

---

_Personal playbook, copied into each project. Add project-specific sections (product, stack, commands) below as the repo matures._

<!-- verasic-governance:start -->
## GitHub agent harness

- Load `GH_TOKEN` before any `gh` mutation: `source .cursor/skills/verasic-github-cli-init/scripts/load-gh-env.sh` (or `.agents/skills/` equivalent).
- Verify with `bash .cursor/skills/verasic-github-cli-init/scripts/check-gh.sh` — never bare `gh auth status` in chat.
- Prefer HTTPS remotes with PAT for agent pushes when SSH is unavailable.

## Governance routing

Mutating GitHub operations (repo create, settings, branch protection, CI bootstrap, transfer prep) require the **verasic-github-governance** skill — read `references/governance-protocol.md` and follow `references/factory-protocol.md`.

Soft enforcement (hooks + CI culture + doctor) is the default on private Free plans. OpenTofu hard protection applies only when plan allows and `enable_hard_protection=true`.

Required CI status check name: **`ci`**.

Full spec: install **verasic-github-governance** from [verasic-skills](https://github.com/Milkywayrules/verasic-skills) (`skills/verasic-github-governance/SKILL.md`).
<!-- verasic-governance:end -->

# Existing repo conflicts — CI and templates

When bootstrapping governance into a repo that already has GitHub Actions workflows, `bootstrap-repo.sh` detects foreign workflows and stops unless you choose a strategy.

## Marker

Workflows installed or updated by this skill include a YAML comment:

```yaml
# verasic-governance-ci: managed
```

That marker means the file came from this skill. A default re-run leaves `ci.yml` alone once it differs from the template; `--ci-strategy=merge` or `replace` overwrites it.

## Conflict tiers

| Tier | Condition | Default behavior | Resolution |
| --- | --- | --- | --- |
| **Greenfield** | No `.github/workflows/*.yml` | Write CI template | None |
| **Managed** | At least one workflow contains the marker | Keep `ci.yml`; report when it differs from the template | `--ci-strategy=replace` to overwrite; `--force` for non-CI files |
| **Foreign** | Workflows exist without the marker | **Exit 2** — stop | Pass `--ci-strategy` (see below) |

## `--ci-strategy` values

| Strategy | CI behavior | When to use |
| --- | --- | --- |
| *(default)* | Stop on foreign workflows (exit 2) | First run on repos with existing CI — forces an explicit choice |
| `skip` | Do not add or change workflows | Repo already has production CI; only wire hooks / CONTRIBUTING |
| `merge` | Update only files that already contain the marker | Refresh a previously bootstrapped repo |
| `replace` | Overwrite `.github/workflows/ci.yml` with the governance template | Accept replacing the main CI file (standard or turborepo) |

## Turborepo detection

When `turbo.json` exists at the repo root, templates use `ci-turborepo.yml` (bun + turbo lint/typecheck/test/build + gate job **`ci`**). Otherwise the minimal stub `ci.yml` is used.

## AGENTS.md merge

`AGENTS.md` is merged using HTML comment markers:

```html
<!-- verasic-governance:start -->
...
<!-- verasic-governance:end -->
```

If the block is missing, bootstrap appends it. If present, bootstrap skips unless `--force` (then refreshes the block only).

## Other templates

`CONTRIBUTING.md` and `.github/pull_request_template.md` remain **copy-if-missing** (or `--force` overwrite).

A lefthook config is never replaced, not even with `--force`: bootstrap only writes `lefthook.yml` when no lefthook config exists (`lefthook` or `.lefthook` at the repo root or in `.config/`, as yml, yaml, toml or json). `wire-hooks.sh` then adds the governance entries to the existing file, or prints the snippet and exits 3 when it cannot edit it safely.

## Related

- Factory checklist: `factory-protocol.md`
- Init orchestrator: **verasic-github-governance-init** (`scripts/factory.sh`)

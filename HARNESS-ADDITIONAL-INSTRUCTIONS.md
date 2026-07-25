<!-- AI AGENT MUST-FOLLOW INSTRUCTIONS: -->
<!-- ::START:: -->
<!-- not allowed to make any changes on this file. -->
<!-- except 1 thing: toggle checklist & move to `DONE` section for each item. -->
<!-- ::END:: -->

## default checklists

- [ ] : never use radix-ui. use base-ui. if any implemented, refactor then QA. if not using radix / base, skip this line.

- [ ] : add pricing tier. i propose 4 tier with 1 tier is the base for trying out. i dont have any payment gateway yet, so make a package and mock real interfaces for it.

- [ ] : if havent, make it multi-tenant using better-auth. our user can have multi workspaces (for each client / projects / workspaces / organization). no need for multiple teams (better auth), only multi tenant. each user must have 1 workspace, cannot proceed if not have it.

- [ ] : never work on main branch. use `{feat|bugfix|release|hotfix}/*}` branches. open gh PR to main (use actual industry flow).

- [ ] : make sure elysiajs setted up for:
  - [ ] : openapi + scalar plugin (technical documentation. you propose to my [right-hand] for approval, whether it for public, private, or hybrid).
  - [ ] : opentelemetry.
  - [ ] : evlog.
  - [ ] : standardized envelope.
  - [ ] : helmet.

you can set them up as monorepo / app packages if it is complex enough / reusability concern / other aspects (you decide) hit the criteria.
propose what you have & havent implemented from those points to my [right-hand] for review and approval.

- [ ] : always reindex @AGENTS.md periodically. (like 10 minutes or per epic).

- [ ] : force to fully setup & configured.

DONT handle empty / unconfigured (like github oauth, r2, and others), just STOP or CONTINUE. STOP = mandatory for user/human to provide it NOW. CONTINUE = can be defered without any extra temporary / stub implementation to make it pass.

- [ ] : use t3 env for runtime env validations.

- [ ] {confident_percentage} : DONT ADD ANOTHER EPIC. STOP RESEARCH. STOP EXPLORE. STOP MAKING NEW FEATURES / MODULES, FINISH WHAT ALREADY STARTED & PLANNED & AGREED. FINALIZED PROJECT END-TO-END. GET YOUR CONFIDENT FOR PUBLIC DEPLOYMENT TO ~100%. WORK ON IT. update on {confident_percentage} along the way.

## DONE (no need to read it except you need)

- [ ] : ...

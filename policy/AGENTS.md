# Hexcie policy: start here

This folder is the governance that Hexcie's skills and agent roles follow. It is
tool-neutral text; the executable side is [`../tooling/`](../tooling).

Load context in tiers. Read only the tier the task needs.

## Tier A: every task

1. [`guidelines/global.md`](guidelines/global.md): the hard rules, the change
   procedure and the rule-strength legend.

A read-only task (analysis, triage, a review that produces findings and edits
nothing) needs only Tier A.

## Tier B: a task that changes files

2. [`orchestration/routing.md`](orchestration/routing.md): the primary role and
   change class for the target repository.
3. The role's definition in [`agents/`](agents) (the custom agents in
   [`com.github.copilot/agents/`](../com.github.copilot/agents)), the target repository's
   [`guidelines/repo-types/<type>.md`](guidelines/repo-types), and the concern
   guidelines that repo type lists.
4. If `workspace.repositories[]` configures `codingStandards`, resolve and snapshot
   the applicable pinned documents using
   [`guidelines/coding-standards.md`](guidelines/coding-standards.md) before any
   outward write.
5. [`drift/KNOWN_DRIFT.md`](drift/KNOWN_DRIFT.md) for the target repository.

## Tier C: a gated change, or justifying a rule

6. [`security/`](security): approval gates, tool permissions, secret handling.
7. The ADR a rule cites, in [`adr/`](adr).

The security floor in `global.md` applies at every tier.

## Company-specific values

No organization, project, repository, group or account name is written in this
folder. Each comes from the Hexcie config at the time of use; the keys are in
[`../config.example.json`](../config.example.json).

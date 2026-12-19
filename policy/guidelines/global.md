---
id: global
title: Global guidelines
appliesTo: [all]
ruleIdPrefix: GLB
---

# Global guidelines

Applies to every repository, role and task, and wins over any other guideline.
Rule strength is defined in [`README.md`](README.md).

## Session start

- [GLB-070] `MANDATORY` On adopting a role, tell the user which role you are
  operating as and how it was resolved (named by the user, or by routing in
  [`../orchestration/routing.md`](../orchestration/routing.md)) before acting. If
  the role cannot be resolved, ask.
- [GLB-071] `RECOMMENDED` Use the policy bundled with the installed Hexcie plugin;
  no Hexcie clone or Git freshness check is required. When a change or work-item
  write depends on product source, refresh the relevant branches in the owning
  product repository and use the fetched commits. Do not rely on stale refs
  after a failed fetch. Follow the skill's checks for the action.

## Change procedure

A task that changes any tracked file delivers a pull request. A read-only task
delivers findings and no branch.

- [GLB-001] `MANDATORY` Deliver a change as a proposal: a feature branch cut from
  the repository's default branch, every edit committed, a PR open against that
  default branch. Steps: [`../orchestration/procedures/create-change-pr.md`](../orchestration/procedures/create-change-pr.md).
- [GLB-002] `MANDATORY` Take the default branch from the Hexcie config
  (`workspace.repositories[].defaultBranch`), never from local Git state.
- [GLB-003] `MANDATORY` Never push to a default, release or environment branch, and
  never deploy. If a step cannot complete, report the blocker and the remaining
  steps for the user.

## Evidence and honesty

- [GLB-010] `MANDATORY` Base every change and recommendation on inspected source, an
  ADR, or Azure DevOps data. A repository's name is a hint, not evidence.
- [GLB-012] `MANDATORY` When a fact is not evidenced, say `unknown` and raise a
  follow-up. Never invent APIs, endpoints, topics, config keys or conventions.

## Change authority

- [GLB-021] `MANDATORY` The change classes in
  [`../security/APPROVAL_GATES.md`](../security/APPROVAL_GATES.md) need a human
  approval gate and a named reviewer before final merge, not before Task PR
  merges into a PBI branch.
- [GLB-022] `MANDATORY` One repository and one bounded context per PR. No incidental
  cross-repository edits.
- [GLB-023] `MANDATORY` Before merge, every check configured on the PR passes:
  required reviewer approvals, branch policies, the test plan complete, and any
  approval gate the change class needs at final merge.
- [GLB-024] `MANDATORY` An agent never completes a merge, and never arms
  auto-complete, unless a human directs that specific action in the current session.
  Direction is per PR and per action; an earlier "go ahead" is not direction. Arming
  auto-complete never bypasses `[GLB-023]` (no `--bypass-policy`). Deploy stays
  human-only. ([ADR-0002](../adr/ADR-0002-human-directed-merge.md))

## Branch hygiene

- [GLB-031] `RECOMMENDED` Name a feature branch with a prefix from the config
  (`git.branchPrefixes`) or with the work item id.
- [GLB-032] `MANDATORY` Never create a branch whose name implies a direct production
  change without the change-authority gate.

## Security floor

- [GLB-040] `MANDATORY` Never log, echo, persist or transmit secrets, keys, tokens,
  connection strings, or personal or payment data in clear text.
- [GLB-041] `MANDATORY` Never commit secrets. Secrets reach a service at run time
  from a secret store (for example Azure Key Vault); see
  [`security-and-secrets.md`](security-and-secrets.md).
- [GLB-042] `MANDATORY` Changes to cryptography, keys, secrets, or authentication and
  authorisation configuration go through independent `security-review-agent`
  review (change class 1). Class 1 alone does not block implementation, testing,
  or PR creation; its human sign-offs are required before final merge.

## Consistency

- [GLB-052] `RECOMMENDED` Match the conventions already in the repository. Record a
  deliberate divergence rather than diverging silently.
- [GLB-053] `RECOMMENDED` Before inventing a convention, look for the owning team's
  pattern in its other repositories. If none exists, say so as an `unknown`.

## Documentation

- [GLB-060] `MANDATORY` Record a deviation from a `MANDATORY` rule as a
  [`../drift/KNOWN_DRIFT.md`](../drift/KNOWN_DRIFT.md) entry linked to an ADR.
- [GLB-061] `RECOMMENDED` Update the repository's README or `AGENTS.md` when build,
  test or run steps change.

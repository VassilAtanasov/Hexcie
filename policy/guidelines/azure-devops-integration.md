---
id: azure-devops-integration
title: Azure DevOps integration
appliesTo: [all]
ruleIdPrefix: ADO
---

# Azure DevOps integration

Work items live in the Azure DevOps organization and project named in the Hexcie
config (`ado.orgUrl`, `ado.project`). State names and work item
type names also come from the config (`ado.states`, `ado.processWorkItemTypes`),
because process templates differ. Repositories can be in Azure DevOps or on GitHub;
the pull request and tooling rules here apply to Azure DevOps repositories, and
[`github-integration.md`](github-integration.md) covers GitHub ones.

## Work items

- [ADO-001] `RECOMMENDED` Work with no tracked item gets a backlog item before
  implementation.
- [ADO-002] `RECOMMENDED` A backlog item is split into Tasks before implementation.
- [ADO-009] `RECOMMENDED` An agent moves a backlog item to the committed state only
  when work on it starts, and says so in a comment.
- [ADO-010] `RECOMMENDED` An agent moves a backlog item to done only when every
  acceptance criterion is met, every child Task is done or descoped with a reason,
  and every related PR is merged.
- [ADO-011] `RECOMMENDED` When an agent moves a Task to in progress, it assigns the
  Task to the user it works for in the same call.
- [ADO-012] `RECOMMENDED` Once a work item is found to be wrong or stale (a title, a
  field, a parent), say so to the user before relying on it; do not silently work
  around it.

## Pull requests

- [ADO-003] `RECOMMENDED` Every change-bearing PR is linked to its work items before
  it is complete.
- [ADO-004] `MANDATORY` A PR description follows
  [`../orchestration/procedures/create-change-pr.md`](../orchestration/procedures/create-change-pr.md):
  intent, changes, evidence, test plan.
- [ADO-013] `MANDATORY` Refer to a pull request as `PR !<id>` or by its URL, never as
  a bare `#<id>`, which Azure DevOps links to a work item.

## Tooling

- [ADO-005] `MANDATORY` Create, reply to and resolve PR threads only through the
  `ado/*` scripts in [`../../tooling/ado`](../../tooling/ado), not hand-built HTTP
  calls or a write-capable MCP server.
- [ADO-006] `MANDATORY` Read and move work items through the `ado/*` scripts, not
  ad hoc WIQL or `az boards` calls.
- [ADO-007] `MANDATORY` Resolve a script's name and parameters from
  [`../../tooling/README.md`](../../tooling/README.md) at the time of use; never from
  memory.

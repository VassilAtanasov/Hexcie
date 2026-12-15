---
id: github-integration
title: GitHub repositories and GitHub Actions
appliesTo: [all]
ruleIdPrefix: GH
---

# GitHub repositories and GitHub Actions

Work items always stay in Azure DevOps ([`azure-devops-integration.md`](azure-devops-integration.md)).
Code can live in Azure DevOps or on GitHub. The Hexcie config names each
repository's host (`workspace.repositories[].host`: `ado` or `github`, with
`github: <owner>/<name>` for GitHub). This file covers repositories whose host is
`github`; every other rule (review, merge direction, test plan, separation of duty)
applies to them unchanged.

## Choosing the tooling

- [GH-001] `MANDATORY` Pick the PR tooling by the repository's host in the config:
  `tooling/github/` scripts for a GitHub repository, `tooling/ado/` scripts for an
  Azure DevOps repository. Work item reads and writes always use `tooling/ado/`.
- [GH-002] `MANDATORY` Open, read, comment on, resolve and merge GitHub PRs only
  through the `github/*` scripts in [`../../tooling/github`](../../tooling/github),
  not hand-built `gh api` calls, `gh pr merge` or a write-capable MCP server.
  Resolve script names and parameters from
  [`../../tooling/README.md`](../../tooling/README.md) at the time of use.

## Linking to Azure Boards

- [GH-003] `MANDATORY` A GitHub PR names its work items as `AB#<id>` in the title or
  description, so Azure Boards links them. Verify the link with
  `github/Set-WorkItemPullRequestLink.ps1` before review. If the link does not
  appear, the repository is not connected to Azure Boards: tell the user and stop
  linking work rather than inventing another link.
- [GH-004] `MANDATORY` Commit subjects carry the Task's `AB#<id>` as on Azure DevOps.
- [GH-005] `RECOMMENDED` On GitHub, refer to a PR as `#<number>` in the same
  repository, or by URL. `AB#<id>` always means an Azure DevOps work item; never
  write a bare `#<id>` for a work item.

## Checks and merge

- [GH-006] `MANDATORY` The merge gate for a GitHub PR is
  `github/Get-PullRequest.ps1`'s verdict: open and not a draft, no conflicts,
  branch protection satisfied, no outstanding change request, and every check run
  (GitHub Actions jobs included) and commit status finished green. A running check
  is a blocker, not a pass.
- [GH-007] `MANDATORY` Merge only with `github/Complete-PullRequest.ps1
  -HumanDirected` under [GLB-024]. It merges at the head SHA the gate was checked
  against; never bypass branch protection or merge with admin rights.
- [GH-008] `RECOMMENDED` For a failed GitHub Actions job, read the failed log
  (`gh run view <run id> --log-failed`) and fix the root cause. Re-run a job at most
  once, and only with a stated reason; never skip or disable a test to get green.
- [GH-009] `MANDATORY` A change to `.github/workflows/`, `CODEOWNERS` or branch
  protection is change class 6 (repository governance) in
  [`../security/APPROVAL_GATES.md`](../security/APPROVAL_GATES.md). A workflow that
  deploys to production is class 4.

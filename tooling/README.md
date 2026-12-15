# Hexcie tooling

PowerShell 7 modules and scripts that Hexcie's skills call. Work items are always
in Azure DevOps; repositories can be in Azure DevOps or on GitHub. Every Azure
DevOps and GitHub read and write goes through these, never through hand-written
`az boards`, `az repos`, `gh pr` or REST calls.

Requirements: PowerShell 7 (`pwsh`), the Azure CLI with the `azure-devops`
extension and a signed-in `az login` session, the GitHub CLI (`gh auth login`)
when any repository is on GitHub, and a filled Hexcie config
(see [`../config.example.json`](../config.example.json)).

## Layout

| Folder | Holds |
| --- | --- |
| `shared/` | Modules: `Logging`, `Validation`, `Git`, `HexcieConfig`, `Ado`, `GitHub`. Never run directly. |
| `ado/` | Entry scripts for work items, and for branches, pull requests and PR threads in Azure DevOps repositories. Each supports `-DryRun` where it writes. |
| `github/` | Entry scripts for pull requests, threads and checks (GitHub Actions) in GitHub repositories, through `gh api`. Each supports `-DryRun` where it writes. |
| `tests/` | Pester 5 tests. |

## ado scripts

| Script | Does | Writes |
| --- | --- | --- |
| `Get-WorkItem.ps1` | Prints a work item | no |
| `Get-WorkItemChildren.ps1` | Lists the direct children of a work item | no |
| `New-Task.ps1` | Creates a Task under a backlog item | yes |
| `Set-WorkItemState.ps1` | Moves a work item's state (and optionally its assignee) | yes |
| `Set-WorkItemParent.ps1` | Re-parents a work item in one atomic patch | yes |
| `Add-WorkItemComment.ps1` | Adds a Discussion comment | yes |
| `New-Branch.ps1` | Creates a branch from a base ref | yes |
| `New-PullRequest.ps1` | Opens a PR, reads the description back and compares it | yes |
| `Get-PullRequest.ps1` | Prints status, votes, policies and the merge-gate verdict | no |
| `Set-PullRequestDescription.ps1` | Replaces a PR description and verifies it | yes |
| `Set-WorkItemPullRequestLink.ps1` | Links a work item to a PR | yes |
| `Get-PullRequestThreads.ps1` | Lists PR threads, filtered by author or content | no |
| `New-PullRequestThread.ps1` | Opens a PR thread (for example a review record) | yes |
| `Add-PullRequestThreadComment.ps1` | Replies in a PR thread | yes |
| `Set-PullRequestThreadStatus.ps1` | Resolves or closes a PR thread | yes |
| `Complete-PullRequest.ps1` | Merges a PR, only with `-HumanDirected` and a passing gate | yes |
| `Set-PullRequestAutoComplete.ps1` | Arms or disarms auto-complete, only with `-HumanDirected` | yes |

`Complete-PullRequest.ps1` does not check the PR's target branch. Callers that
must never merge into a protected branch (see `git.protectedBranches` in the
config) read the PR with `Get-PullRequest.ps1` first and refuse.

## github scripts

For repositories whose `host` is `github` in the config. `-Repo` is the config
name or `owner/name`. Work items still go through the `ado/` scripts.

| Script | Does | Writes |
| --- | --- | --- |
| `New-PullRequest.ps1` | Opens a PR, reads the description back and compares it | yes |
| `Get-PullRequest.ps1` | Prints state, reviews, checks, test plan and the merge-gate verdict | no |
| `Get-PullRequestChecks.ps1` | Lists check runs (GitHub Actions jobs) and commit statuses on the head commit | no |
| `Set-PullRequestDescription.ps1` | Replaces a PR description and verifies it | yes |
| `Set-WorkItemPullRequestLink.ps1` | Adds `AB#<id>` to the PR and verifies Azure Boards linked it | yes |
| `Get-PullRequestThreads.ps1` | Lists review threads (with resolved state) and conversation comments | no |
| `New-PullRequestThread.ps1` | Posts a conversation comment (for example a review record) | yes |
| `Add-PullRequestThreadComment.ps1` | Replies in a review thread, or quotes and answers a conversation comment | yes |
| `Set-PullRequestThreadStatus.ps1` | Resolves or reopens a review thread | yes |
| `Complete-PullRequest.ps1` | Merges at the checked head SHA, only with `-HumanDirected` and a passing gate | yes |

The GitHub merge gate blocks on: a closed or draft PR, conflicts, branch protection
(`mergeable_state` `blocked` or `behind`), an outstanding change request, and any
running or failed check. Like the ADO script, `Complete-PullRequest.ps1` does not
check the target branch.

## Azure DevOps and GitHub

| Step | Azure DevOps repository | GitHub repository |
| --- | --- | --- |
| Open a PR | `ado/New-PullRequest.ps1 -Repo -Source -Target -Title -Description` | `github/New-PullRequest.ps1` (same parameters) |
| Read a PR and its gate | `ado/Get-PullRequest.ps1 -Id` | `github/Get-PullRequest.ps1 -Repo -Id` |
| Pipeline results | policy evaluations in `ado/Get-PullRequest.ps1` | `github/Get-PullRequestChecks.ps1 -Repo -Id` |
| Link work items | `ado/Set-WorkItemPullRequestLink.ps1 -WorkItemId -PullRequestId` | `github/Set-WorkItemPullRequestLink.ps1 -Repo -PullRequestId -WorkItemId` |
| Review record | `ado/New-PullRequestThread.ps1 -Repo -PullRequestId -Comment` | `github/New-PullRequestThread.ps1` (same parameters) |
| Close a thread | `ado/Set-PullRequestThreadStatus.ps1 -Status fixed\|closed` | `github/Set-PullRequestThreadStatus.ps1 -Status resolved` (review threads only) |
| Merge | `ado/Complete-PullRequest.ps1 -Id -HumanDirected -Squash` | `github/Complete-PullRequest.ps1 -Repo -Id -HumanDirected -Squash` |
| Auto-complete | `ado/Set-PullRequestAutoComplete.ps1` | not offered |
| PR reference | `PR !<id>` | `#<number>` or URL |
| Done state | `completed` | `merged` |

## Hazard: the Azure CLI does not write UTF-8 on Windows

`az.cmd` runs the CLI as `python.exe -IBm azure.cli`. `-I` is isolated mode, which
throws away every `PYTHON*` variable, so with stdout redirected python falls back to
the ANSI code page (cp1252 on UK and US hosts). Characters that exist in cp1252
(an em dash) arrive as single bytes and decode as U+FFFD; characters that do not
are silently deleted, with only a stderr warning.

`Invoke-AzCli` (in `shared/Ado.psm1`) runs the CLI's own interpreter without `-I`
and with `PYTHONUTF8=1`, restoring the other isolation flags by hand, and falls back
to decoding plain `az` output as the ANSI code page when that interpreter cannot be
found. `Assert-AdoWritableText` refuses to write any value that contains U+FFFD, so a
damaged read can never become a permanent write.

Never call `az` directly from a script. A new write path calls
`Assert-AdoWritableText` itself and gets a test for it.

The GitHub CLI writes UTF-8, but PowerShell decodes a native command's output with
`[Console]::OutputEncoding`, which is not UTF-8 by default on Windows. `Invoke-GhCli`
(in `shared/GitHub.psm1`) sets UTF-8 for each call, and `Assert-GhWritableText`
refuses text that holds U+FFFD. Never call `gh` directly from a script.

## Tests and lint

```powershell
Invoke-Pester ./tooling/tests
Invoke-ScriptAnalyzer -Path ./tooling -Recurse -Settings ./PSScriptAnalyzerSettings.psd1
```

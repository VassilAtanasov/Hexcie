# Hexcie tooling

PowerShell 7 modules and scripts that Hexcie's skills call. Every Azure DevOps
read and write goes through these, never through hand-written `az boards`,
`az repos` or REST calls.

Requirements: PowerShell 7 (`pwsh`), the Azure CLI with the `azure-devops`
extension, a signed-in `az login` session, and a filled Hexcie config
(see [`../config.example.json`](../config.example.json)).

## Layout

| Folder | Holds |
| --- | --- |
| `shared/` | Modules: `Logging`, `Validation`, `Git`, `HexcieConfig`, `Ado`. Never run directly. |
| `ado/` | Entry scripts for work items, branches, pull requests and PR threads. Each supports `-DryRun` where it writes. |
| `hooks/` | The leak scan, its deny list (hashed) and the pre-commit hook installer. |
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

## Leak scan

```powershell
./tooling/hooks/Test-LeakScan.ps1              # every tracked file
./tooling/hooks/Install-PreCommitHook.ps1      # run it on staged files at each commit
'newword' | ./tooling/hooks/Add-LeakScanTerm.ps1
```

## Tests and lint

```powershell
Invoke-Pester ./tooling/tests
Invoke-ScriptAnalyzer -Path ./tooling -Recurse -Settings ./PSScriptAnalyzerSettings.psd1
```

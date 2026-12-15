#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Merge a GitHub pull request, after checking the [GLB-023] merge gate, and
    only when a human directed it ([GLB-024]).

.DESCRIPTION
    Refuses without -HumanDirected. Reads the PR, its reviews and its checks
    (GitHub Actions and other check runs), and refuses when the gate is blocked:
    closed or draft PR, conflicts, branch protection, a change request, or any
    running or failed check. Merges at the head SHA it checked, so a later push
    makes the merge fail instead of slipping in.

    Does not check the target branch. Callers that must never merge into a
    protected branch read the PR with Get-PullRequest.ps1 first and refuse.

.PARAMETER Repo
    A repository name from workspace.repositories in the Hexcie config (host
    github), or an explicit owner/name.

.PARAMETER Id
    The pull request number.

.PARAMETER HumanDirected
    Required. Asserts that a human directed this merge, in this session, now.

.PARAMETER Squash
    Squash merge (default is a merge commit).

.PARAMETER DeleteSourceBranch
    Delete the head branch after the merge (same-repository branches only).

.PARAMETER DryRun
    Check the gate and stop.

.EXAMPLE
    ./github/Complete-PullRequest.ps1 -Repo orders-api -Id 42 -HumanDirected -Squash -DeleteSourceBranch
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Repo,
    [Parameter(Mandatory)][int]$Id,
    [switch]$HumanDirected,
    [switch]$Squash,
    [switch]$DeleteSourceBranch,
    [switch]$DryRun,
    [ValidateSet('DEBUG', 'INFO', 'WARN', 'ERROR')][string]$LogLevel = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if ($LogLevel -ne '') { $env:LOG_LEVEL = $LogLevel }

$SharedDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'shared'
Import-Module (Join-Path $SharedDir 'Logging.psm1') -Force
Import-Module (Join-Path $SharedDir 'GitHub.psm1')  -Force

Assert-GhAuthenticated
$repository = Resolve-GhRepository -Repo $Repo

if (-not $HumanDirected) {
    throw "Refusing to merge PR #${Id}: -HumanDirected was not passed. [GLB-024] allows an agent merge only when a human directs it in-session. Use Get-PullRequest.ps1 to preview the gate."
}

$pr = Get-GhPullRequest -Repository $repository -Number $Id
$reviews = @(Get-GhPullRequestReviews -Repository $repository -Number $Id)
$checks = Get-GhCheckRuns -Repository $repository -Sha $pr.head.sha
$gate = Test-GhPullRequestMergeGate -PullRequest $pr -Reviews $reviews -CheckRuns $checks.CheckRuns -Statuses $checks.Statuses
if (-not $gate.Passed) {
    throw "Refusing to merge PR #${Id}: the GLB-023 merge gate is BLOCKED - $($gate.Blockers -join '; ')"
}
$method = if ($Squash) { 'squash' } else { 'merge' }
Write-LogInfo "Gate PASS for PR #$Id at $($pr.head.sha)."
if ($DryRun) { Write-LogInfo "DRY RUN: would $method-merge PR #$Id into $($pr.base.ref)"; return }

$result = Merge-GhPullRequest -Repository $repository -Number $Id -HeadSha $pr.head.sha -Method $method
if (-not $result.merged) { throw "GitHub did not merge PR #${Id}: $($result.message)" }
Write-LogInfo "PR #$Id merged as $($result.sha)"

if ($DeleteSourceBranch) {
    if ("$($pr.head.repo.full_name)" -eq $repository) {
        Remove-GhBranch -Repository $repository -Branch $pr.head.ref
        Write-LogInfo "Deleted branch $($pr.head.ref)"
    } else {
        Write-LogWarn "Head branch is in another repository ($($pr.head.repo.full_name)); not deleted."
    }
}
Write-Output $result.sha

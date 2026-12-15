#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Print a GitHub pull request: state, branches, reviews, checks, test plan and
    the [GLB-023] merge-gate verdict. Read-only.

.PARAMETER Repo
    A repository name from workspace.repositories in the Hexcie config (host
    github), or an explicit owner/name.

.PARAMETER Id
    The pull request number.

.EXAMPLE
    ./github/Get-PullRequest.ps1 -Repo orders-api -Id 42
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Repo,
    [Parameter(Mandatory)][int]$Id,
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

$pr = Get-GhPullRequest -Repository $repository -Number $Id
$reviews = @(Get-GhPullRequestReviews -Repository $repository -Number $Id)
$checks = Get-GhCheckRuns -Repository $repository -Sha $pr.head.sha
$gate = Test-GhPullRequestMergeGate -PullRequest $pr -Reviews $reviews -CheckRuns $checks.CheckRuns -Statuses $checks.Statuses
$summary = Get-GhCheckSummary -CheckRuns $checks.CheckRuns -Statuses $checks.Statuses
$testPlan = Test-GhPullRequestTestPlanComplete -Description "$($pr.body)"

Write-Host ''
Write-Host "Pull Request #$Id ($repository)"
Write-Host '-----------------------------------------'
Write-Host ('{0,-20} {1}' -f 'Title:', $pr.title)
Write-Host ('{0,-20} {1}' -f 'Status:', $(if ($pr.merged) { 'merged' } else { $pr.state }))
Write-Host ('{0,-20} {1}' -f 'Draft:', [bool]$pr.draft)
Write-Host ('{0,-20} {1}' -f 'Merge state:', $pr.mergeable_state)
Write-Host ('{0,-20} {1}' -f 'Source:', $pr.head.ref)
Write-Host ('{0,-20} {1}' -f 'Target:', $pr.base.ref)
Write-Host ('{0,-20} {1}' -f 'Head SHA:', $pr.head.sha)
Write-Host ('{0,-20} {1}' -f 'URL:', $pr.html_url)
Write-Host ''
Write-Host 'Reviews:'
if ($reviews.Count -eq 0) { Write-Host '  (none)' }
foreach ($rv in $reviews) { Write-Host "  - $($rv.user.login): $($rv.state)" }
Write-Host ''
Write-Host "Checks: $($summary.Passed.Count) passed, $($summary.Pending.Count) running, $($summary.Failed.Count) failed"
foreach ($f in $summary.Failed) { Write-Host "  - failed: $f" }
foreach ($p in $summary.Pending) { Write-Host "  - running: $p" }
Write-Host ''
Write-Host 'Test plan:'
if ($testPlan.Passed) { Write-Host '  complete (no unchecked - [ ] items under ## Test plan)' }
foreach ($b in $testPlan.Blockers) { Write-Host "  - $b" }
Write-Host ''
if ($gate.Passed) { Write-Host 'GATE: PASS (GitHub: state, mergeability, branch protection, reviews, checks)' }
else {
    Write-Host 'GATE: BLOCKED'
    foreach ($b in $gate.Blockers) { Write-Host "  - $b" }
}
Write-Host ''

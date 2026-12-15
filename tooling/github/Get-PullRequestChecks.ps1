#!/usr/bin/env pwsh

<#
.SYNOPSIS
    List the checks on a GitHub pull request's head commit: GitHub Actions jobs,
    other check runs and commit statuses. Read-only.

.DESCRIPTION
    For a failed GitHub Actions job, read its log with
    'gh run view <run id> --repo <owner/name> --log-failed'; the run id is in the
    job's details URL, after /actions/runs/.

.PARAMETER Repo
    A repository name from workspace.repositories in the Hexcie config (host
    github), or an explicit owner/name.

.PARAMETER Id
    The pull request number.

.EXAMPLE
    ./github/Get-PullRequestChecks.ps1 -Repo orders-api -Id 42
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
$checks = Get-GhCheckRuns -Repository $repository -Sha $pr.head.sha
$rows = @()
foreach ($r in $checks.CheckRuns) {
    $rows += [PSCustomObject]@{ Name = $r.name; App = "$($r.app.slug)"; Status = $r.status; Conclusion = "$($r.conclusion)"; Url = $r.details_url }
}
foreach ($s in $checks.Statuses) {
    $rows += [PSCustomObject]@{ Name = $s.context; App = 'status'; Status = $(if ($s.state -eq 'pending') { 'in_progress' } else { 'completed' }); Conclusion = $s.state; Url = $s.target_url }
}
if ($rows.Count -eq 0) { Write-Host "No checks on $($pr.head.sha)." }
$rows | Sort-Object Name | Format-Table -AutoSize | Out-String -Width 400 | Write-Host
$summary = Get-GhCheckSummary -CheckRuns $checks.CheckRuns -Statuses $checks.Statuses
Write-Host "Head $($pr.head.sha): $($summary.Passed.Count) passed, $($summary.Pending.Count) running, $($summary.Failed.Count) failed"

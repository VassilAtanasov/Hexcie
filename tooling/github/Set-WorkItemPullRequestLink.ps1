#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Link Azure DevOps work items to a GitHub pull request, and verify the link.

.DESCRIPTION
    Azure Boards links a GitHub PR to a work item when the PR title or
    description mentions AB#<id> and the Azure Boards app is connected to the
    repository. This script adds any missing AB#<id> to the end of the PR
    description, then reads each work item and checks for a GitHub pull
    request link. When none appears, the repository is probably not connected
    to Azure Boards: the script says so and exits non-zero.

.PARAMETER Repo
    A repository name from workspace.repositories in the Hexcie config (host
    github), or an explicit owner/name.

.PARAMETER PullRequestId
    The pull request number.

.PARAMETER WorkItemId
    One or more Azure DevOps work item ids.

.PARAMETER DryRun
    Print what would change and stop.

.EXAMPLE
    ./github/Set-WorkItemPullRequestLink.ps1 -Repo orders-api -PullRequestId 42 -WorkItemId 1234,1200
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Repo,
    [Parameter(Mandatory)][int]$PullRequestId,
    [Parameter(Mandatory)][int[]]$WorkItemId,
    [int]$WaitSeconds = 60,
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
Import-Module (Join-Path $SharedDir 'Ado.psm1') -Force
Assert-AdoAuthenticated

$pr = Get-GhPullRequest -Repository $repository -Number $PullRequestId
$text = "$($pr.title)`n$($pr.body)"
$missing = @($WorkItemId | Where-Object { $text -notmatch "(?i)\bAB#$_\b" })
if ($missing.Count -gt 0) {
    $line = ($missing | ForEach-Object { "AB#$_" }) -join ' '
    if ($DryRun) { Write-LogInfo "DRY RUN: would append '$line' to PR #$PullRequestId" ; return }
    $body = ("$($pr.body)".TrimEnd() + "`n`n" + $line)
    $null = Set-GhPullRequestBody -Repository $repository -Number $PullRequestId -Description $body
    Write-LogInfo "Added $line to PR #$PullRequestId"
} elseif ($DryRun) { Write-LogInfo 'DRY RUN: the PR already mentions every work item'; return }

$pattern = "(?i)GitHub/PullRequest/.*%2F$PullRequestId$"
$deadline = (Get-Date).AddSeconds($WaitSeconds)
$pending = @($WorkItemId)
do {
    $items = @(Get-AdoWorkItemsBatch -Id $pending -Expand relations)
    $pending = @($items | Where-Object {
        $rels = @($_.relations | Where-Object { $_ -and $_.rel -eq 'ArtifactLink' -and "$($_.url)" -match $pattern })
        $rels.Count -eq 0
    } | ForEach-Object { [int]$_.id })
    if ($pending.Count -eq 0) { break }
    Start-Sleep -Seconds 5
} while ((Get-Date) -lt $deadline)

if ($pending.Count -gt 0) {
    throw "No GitHub pull request link on work item(s) $($pending -join ', ') after $WaitSeconds s. Check that the Azure Boards app is connected to $repository (Project settings > GitHub connections)."
}
Write-LogInfo "Work item(s) $($WorkItemId -join ', ') link to PR #$PullRequestId"

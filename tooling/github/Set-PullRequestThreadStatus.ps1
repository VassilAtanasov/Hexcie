#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Resolve or reopen an inline review thread on a GitHub pull request.

.DESCRIPTION
    Only inline review threads can be resolved on GitHub. Conversation comments
    have no status; the script refuses them.

.PARAMETER Repo
    A repository name from workspace.repositories in the Hexcie config (host
    github), or an explicit owner/name.

.PARAMETER PullRequestId
    The pull request number.

.PARAMETER ThreadId
    The thread id from Get-PullRequestThreads.ps1 (its first comment's id).

.PARAMETER Status
    resolved (default) or unresolved.

.PARAMETER DryRun
    Print what would change and stop.

.EXAMPLE
    ./github/Set-PullRequestThreadStatus.ps1 -Repo orders-api -PullRequestId 42 -ThreadId 1882733
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Repo,
    [Parameter(Mandatory)][int]$PullRequestId,
    [Parameter(Mandatory)][long]$ThreadId,
    [ValidateSet('resolved', 'unresolved')][string]$Status = 'resolved',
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

$thread = @(Get-GhPullRequestThreads -Repository $repository -Number $PullRequestId) | Where-Object { $_.Id -eq $ThreadId } | Select-Object -First 1
if (-not $thread) { throw "PR #$PullRequestId has no thread $ThreadId." }
if ($thread.Kind -ne 'review' -or -not $thread.NodeId) {
    throw "Thread $ThreadId is a conversation comment; GitHub cannot resolve it. Reply instead."
}
if ($DryRun) { Write-LogInfo "DRY RUN: would mark thread $ThreadId $Status"; return }
$resolved = Set-GhReviewThreadResolved -ThreadNodeId $thread.NodeId -Unresolve:($Status -eq 'unresolved')
Write-LogInfo "Thread $ThreadId is now $(if ($resolved) { 'resolved' } else { 'unresolved' })"

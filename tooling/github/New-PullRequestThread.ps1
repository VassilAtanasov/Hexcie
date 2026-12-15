#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Post a conversation comment on a GitHub pull request (for example a review
    record) and return its id.

.PARAMETER Repo
    A repository name from workspace.repositories in the Hexcie config (host
    github), or an explicit owner/name.

.PARAMETER PullRequestId
    The pull request number.

.PARAMETER Comment
    The comment in Markdown.

.PARAMETER DryRun
    Print what would be posted and stop.

.EXAMPLE
    ./github/New-PullRequestThread.ps1 -Repo orders-api -PullRequestId 42 -Comment (Get-Content -Raw review.md)
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Repo,
    [Parameter(Mandatory)][int]$PullRequestId,
    [Parameter(Mandatory)][string]$Comment,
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

Assert-GhWritableText -Text $Comment -What 'the comment'
if ($DryRun) { Write-LogInfo "DRY RUN: would comment on PR #$PullRequestId ($($Comment.Length) chars)"; return }
$c = Add-GhPullRequestComment -Repository $repository -Number $PullRequestId -Body $Comment
Write-LogInfo "Comment $($c.id) posted: $($c.html_url)"
Write-Output $c.id

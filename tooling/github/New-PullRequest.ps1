#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Open a GitHub pull request, then read the description back and compare it.

.PARAMETER Repo
    A repository name from workspace.repositories in the Hexcie config (host
    github), or an explicit owner/name.

.PARAMETER Title
    PR title. Put the work item id in it as AB#<id> so Azure Boards links it.

.PARAMETER Source
    The head branch (already pushed).

.PARAMETER Target
    The base branch.

.PARAMETER Description
    The PR body in Markdown.

.PARAMETER Draft
    Open the PR as a draft.

.PARAMETER DryRun
    Print what would be sent and stop.

.EXAMPLE
    ./github/New-PullRequest.ps1 -Repo orders-api -Source feature/1234-x -Target main -Title "AB#1234 Add x" -Description (Get-Content -Raw pr.md)
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Repo,
    [Parameter(Mandatory)][string]$Title,
    [Parameter(Mandatory)][string]$Source,
    [Parameter(Mandatory)][string]$Target,
    [AllowEmptyString()][string]$Description = '',
    [switch]$Draft,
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

Assert-GhWritableText -Text $Title -What 'the PR title'
Assert-GhWritableText -Text $Description -What 'the PR description'
if ($DryRun) {
    Write-LogInfo "DRY RUN: would open '$Title' in $repository from $Source into $Target (draft: $([bool]$Draft), body $($Description.Length) chars)"
    return
}
$pr = New-GhPullRequest -Repository $repository -Title $Title -Source $Source -Target $Target -Description $Description -Draft:$Draft
$back = Get-GhPullRequest -Repository $repository -Number $pr.number
$norm = { param($t) ("$t" -replace "`r`n", "`n").TrimEnd() }
if ((& $norm $back.body) -ne (& $norm $Description)) {
    Write-LogWarn "PR #$($pr.number) opened, but the description read back differs from the one sent. Check it with Get-PullRequest.ps1."
}
Write-LogInfo "Opened PR #$($pr.number): $($pr.html_url)"
Write-Output $pr.number

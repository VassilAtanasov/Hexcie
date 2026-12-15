#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Replace a GitHub pull request's description and verify it.

.PARAMETER Repo
    A repository name from workspace.repositories in the Hexcie config (host
    github), or an explicit owner/name.

.PARAMETER Id
    The pull request number.

.PARAMETER Description
    The new body in Markdown.

.PARAMETER DryRun
    Print what would change and stop.

.EXAMPLE
    ./github/Set-PullRequestDescription.ps1 -Repo orders-api -Id 42 -Description (Get-Content -Raw pr.md)
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Repo,
    [Parameter(Mandatory)][int]$Id,
    [Parameter(Mandatory)][AllowEmptyString()][string]$Description,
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

Assert-GhWritableText -Text $Description -What 'the PR description'
if ($DryRun) { Write-LogInfo "DRY RUN: would replace the description of PR #$Id ($($Description.Length) chars)"; return }
$null = Set-GhPullRequestBody -Repository $repository -Number $Id -Description $Description
$back = Get-GhPullRequest -Repository $repository -Number $Id
if (("$($back.body)" -replace "`r`n", "`n").TrimEnd() -ne ($Description -replace "`r`n", "`n").TrimEnd()) {
    throw "PR #$Id description read back differs from the one sent."
}
Write-LogInfo "PR #$Id description updated and verified"

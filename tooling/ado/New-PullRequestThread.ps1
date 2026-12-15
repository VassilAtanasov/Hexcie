#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Open a new comment (review_record) thread on an Azure DevOps pull request.

.DESCRIPTION
    Uses `az devops invoke` (git/pullRequestThreads) with the host's current
    authenticated user (no PAT). Emits the created thread ID. Supports -DryRun.

.PARAMETER Repo
    ADO repository name (e.g. Orders.Api).

.PARAMETER PullRequestId
    The pull-request ID.

.PARAMETER Comment
    The thread's first comment content.

.PARAMETER Status
    Initial thread status (default: active).

.PARAMETER Organization
    Azure DevOps organization URL. Defaults to ado.orgUrl in the Hexcie config.

.PARAMETER Project
    Azure DevOps project. Defaults to ado.project in the Hexcie config.

.PARAMETER DryRun
    Print the az command without executing it.

.PARAMETER LogLevel
    Minimum log severity: DEBUG, INFO, WARN, ERROR. Defaults to INFO.

.EXAMPLE
    ./ado/New-PullRequestThread.ps1 -Repo Orders.Api -PullRequestId 123 -Comment "review_record: ..."

.NOTES
    Requires the Azure CLI with the azure-devops extension and a logged-in session
    (az login) with Pull Requests: Contribute.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Repo,
    [Parameter(Mandatory)][int]$PullRequestId,
    [Parameter(Mandatory)][string]$Comment,
    [ValidateSet('active', 'fixed', 'wontFix', 'closed', 'byDesign', 'pending')][string]$Status = 'active',
    [string]$Organization = '',
    [string]$Project = '',
    [switch]$DryRun,
    [ValidateSet('DEBUG', 'INFO', 'WARN', 'ERROR')][string]$LogLevel = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if ($LogLevel -ne '') { $env:LOG_LEVEL = $LogLevel }

$SharedDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'shared'
Import-Module (Join-Path $SharedDir 'Logging.psm1')    -Force
Import-Module (Join-Path $SharedDir 'Validation.psm1') -Force
Import-Module (Join-Path $SharedDir 'Ado.psm1')        -Force

Assert-AdoAuthenticated

Write-LogInfo "Opening thread on PR #$PullRequestId in $Repo"
$thread = New-AdoPullRequestThread -Repository $Repo -PullRequestId $PullRequestId -Content $Comment -Status $Status -Organization $Organization -Project $Project -DryRun:$DryRun
if ($DryRun) { return }

$threadId = Get-AdoResponseId -Response $thread -Context 'New-PullRequestThread'
if (-not $threadId) { throw "Failed to open thread (no thread id returned)" }
Write-LogInfo "Thread #$threadId created on PR #$PullRequestId"
Write-Output $threadId

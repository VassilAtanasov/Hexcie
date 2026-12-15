#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Set the status of an Azure DevOps pull-request thread (resolve/close).

.DESCRIPTION
    Uses `az devops invoke` (PATCH git/pullRequestThreads) with the host's current
    authenticated user (no PAT) to resolve/close a review_record thread as part of
    the merge-gate close-out. Supports -DryRun.

.PARAMETER Repo
    ADO repository name (e.g. Orders.Api).

.PARAMETER PullRequestId
    The pull-request ID.

.PARAMETER ThreadId
    The thread ID whose status to set.

.PARAMETER Status
    Target thread status: active, fixed, wontFix, closed, byDesign, pending.
    Defaults to closed.

.PARAMETER Organization
    Azure DevOps organization URL. Defaults to ado.orgUrl in the Hexcie config.

.PARAMETER Project
    Azure DevOps project. Defaults to ado.project in the Hexcie config.

.PARAMETER DryRun
    Print the az command without executing it.

.PARAMETER LogLevel
    Minimum log severity: DEBUG, INFO, WARN, ERROR. Defaults to INFO.

.EXAMPLE
    ./ado/Set-PullRequestThreadStatus.ps1 -Repo Orders.Api -PullRequestId 123 -ThreadId 55 -Status closed

.NOTES
    Requires the Azure CLI with the azure-devops extension and a logged-in session
    (az login) with Pull Requests: Contribute.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Repo,
    [Parameter(Mandatory)][int]$PullRequestId,
    [Parameter(Mandatory)][int]$ThreadId,
    [ValidateSet('active', 'fixed', 'wontFix', 'closed', 'byDesign', 'pending')][string]$Status = 'closed',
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

Write-LogInfo "Setting thread #$ThreadId on PR #$PullRequestId to status '$Status'"
$null = Set-AdoPullRequestThreadStatus -Repository $Repo -PullRequestId $PullRequestId -ThreadId $ThreadId -Status $Status -Organization $Organization -Project $Project -DryRun:$DryRun
if ($DryRun) { return }
Write-LogInfo "Thread #$ThreadId status set to '$Status'"

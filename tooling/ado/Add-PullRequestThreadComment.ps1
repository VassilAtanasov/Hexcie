#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Reply within an existing Azure DevOps pull-request thread (via the Azure CLI).

.DESCRIPTION
    Uses `az devops invoke` (git/pullRequestThreadComments) with the host's current
    authenticated user (no PAT), keeping thread lineage intact.
    Supports -DryRun.

.PARAMETER Repo
    ADO repository name (e.g. Orders.Api).

.PARAMETER PullRequestId
    The pull-request ID.

.PARAMETER ThreadId
    The thread ID to reply within.

.PARAMETER Comment
    The reply content.

.PARAMETER ParentCommentId
    Optional parent comment ID to thread the reply under.

.PARAMETER Organization
    Azure DevOps organization URL. Defaults to ado.orgUrl in the Hexcie config.

.PARAMETER Project
    Azure DevOps project. Defaults to ado.project in the Hexcie config.

.PARAMETER DryRun
    Print the az command without executing it.

.PARAMETER LogLevel
    Minimum log severity: DEBUG, INFO, WARN, ERROR. Defaults to INFO.

.EXAMPLE
    ./ado/Add-PullRequestThreadComment.ps1 -Repo Orders.Api -PullRequestId 123 -ThreadId 55 -Comment "Addressed."

.NOTES
    Requires the Azure CLI with the azure-devops extension and a logged-in session
    (az login) with Pull Requests: Contribute.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Repo,
    [Parameter(Mandatory)][int]$PullRequestId,
    [Parameter(Mandatory)][int]$ThreadId,
    [Parameter(Mandatory)][string]$Comment,
    [int]$ParentCommentId = 0,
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

Write-LogInfo "Replying in thread #$ThreadId on PR #$PullRequestId in $Repo"
# Do not name this $comment / $commentResponse -> $Comment: PowerShell variables are
# case-insensitive, so it would collide with the [string]$Comment parameter above and
# silently coerce the returned response object to a string via .ToString() under
# Set-StrictMode, breaking Get-AdoResponseId below on every real (non-DryRun) invocation
# even though the underlying az call succeeds server-side.
$response = Add-AdoPullRequestThreadComment -Repository $Repo -PullRequestId $PullRequestId -ThreadId $ThreadId -Content $Comment -ParentCommentId $ParentCommentId -Organization $Organization -Project $Project -DryRun:$DryRun
if ($DryRun) { return }

$commentId = Get-AdoResponseId -Response $response -Context 'Add-PullRequestThreadComment'
if (-not $commentId) { throw "Failed to add reply (no comment id returned)" }
Write-LogInfo "Comment #$commentId added to thread #$ThreadId"
Write-Output $commentId

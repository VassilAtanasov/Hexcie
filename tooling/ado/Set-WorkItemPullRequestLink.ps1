#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Link an Azure DevOps work item to a pull request (via the Azure CLI).

.DESCRIPTION
    Executes the link-task-to-pull-request procedure (ADO-003) using
    `az repos pr work-item add`, which creates the durable work-item<->PR
    ArtifactLink. Uses the host's current authenticated user (no PAT). The
    `AB#<id>` convention in the PR description is the lighter alternative.
    Supports -DryRun.

.PARAMETER WorkItemId
    The work-item ID(s) to link (space-separated for multiple).

.PARAMETER PullRequestId
    The pull-request ID to link to.

.PARAMETER Organization
    Azure DevOps organization URL. Defaults to ado.orgUrl in the Hexcie config.

.PARAMETER DryRun
    Print the az command without executing it.

.PARAMETER LogLevel
    Minimum log severity: DEBUG, INFO, WARN, ERROR. Defaults to INFO.

.EXAMPLE
    ./ado/Set-WorkItemPullRequestLink.ps1 -WorkItemId 4321 -PullRequestId 123 -DryRun

.NOTES
    Requires the Azure CLI with the azure-devops extension and a logged-in session
    (az login) with Work Items: Read & Write and Code: Read & Write.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][int[]]$WorkItemId,
    [Parameter(Mandatory)][int]$PullRequestId,
    [string]$Organization = '',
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

# The az call itself lives in Ado.psm1 so every caller that links a PR and this
# script share one code path rather than two that can drift.
$linkArgs = @{ PullRequestId = $PullRequestId; WorkItemId = $WorkItemId; DryRun = $DryRun }
if ($Organization) { $linkArgs['Organization'] = $Organization }

if (-not $DryRun) { Write-LogInfo "Linking work item(s) $($WorkItemId -join ', ') to PR #$PullRequestId" }
$null = Add-AdoPullRequestWorkItemLink @linkArgs
if (-not $DryRun) { Write-LogInfo "Linked work item(s) $($WorkItemId -join ', ') to PR #$PullRequestId" }

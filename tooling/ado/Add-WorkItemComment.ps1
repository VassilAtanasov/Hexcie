#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Add a discussion comment to a work item via the Azure CLI.

.DESCRIPTION
    Uses the modern work-item comments REST resource (`_apis/wit/workItems/{id}/comments`,
    the ADO UI's "Discussion" panel) - not the legacy System.History field. Uses
    the host's current authenticated user (no PAT).

.PARAMETER Id
    The work-item ID to comment on.

.PARAMETER Comment
    The comment text (plain text or simple HTML).

.PARAMETER Organization
    Azure DevOps organization URL. Defaults to ado.orgUrl in the Hexcie config.

.PARAMETER Project
    Azure DevOps project. Defaults to ado.project in the Hexcie config.

.PARAMETER DryRun
    Print the az command without executing it.

.PARAMETER LogLevel
    Minimum log severity: DEBUG, INFO, WARN, ERROR. Defaults to INFO.

.EXAMPLE
    ./ado/Add-WorkItemComment.ps1 -Id 1234 -Comment "Started implementation; blocked on X."

.NOTES
    Requires the Azure CLI with the azure-devops extension and a logged-in session
    (az login) with Work Items: Read & Write on the project.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][int]$Id,
    [Parameter(Mandatory)][string]$Comment,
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

Write-LogInfo "Adding comment to work item #$Id"
$result = Add-AdoWorkItemComment -Id $Id -Comment $Comment -Organization $Organization -Project $Project -DryRun:$DryRun
if ($DryRun) { return }

if (-not $result.id) { throw "Comment creation failed (no id returned)" }
Write-LogInfo "Comment #$($result.id) added to work item #$Id"
Write-Output $result.id

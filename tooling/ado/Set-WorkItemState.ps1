#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Set a work item's state (e.g. To Do -> In Progress -> Done) via the Azure CLI.

.DESCRIPTION
    Executes the update-work-item-state procedure (ADO-006): keep a Task's/PBI's
    state current as work progresses, instead of leaving it at its creation-time
    default. Uses the host's current authenticated user (no PAT).

    State names are process- and type-specific, not a fixed set enforced by this
    script: live-validated on the customised Scrum process, Task states are
    'To Do' / 'In Progress' / 'Done'; Product Backlog Item and Bug states run
    'New' / 'Approved' / ... / 'Committed' / ... / 'Done'. Pass the exact state
    name; an invalid one surfaces the real `az` error rather than being silently
    coerced.

.PARAMETER Id
    The work-item ID to update.

.PARAMETER State
    The target state name, e.g. 'In Progress' or 'Done'.

.PARAMETER AssignedTo
    Optional. Sets System.AssignedTo (e.g. an email/UPN) in the same call as the
    state change - e.g. per [ADO-011], when moving a Task to 'In Progress', set
    this to the directing human's identity, not the agent's. Omit to leave the
    assignee unchanged.

.PARAMETER Organization
    Azure DevOps organization URL. Defaults to ado.orgUrl in the Hexcie config.

.PARAMETER DryRun
    Print the az command without executing it.

.PARAMETER LogLevel
    Minimum log severity: DEBUG, INFO, WARN, ERROR. Defaults to INFO.

.EXAMPLE
    ./ado/Set-WorkItemState.ps1 -Id 1234 -State "In Progress"

.EXAMPLE
    ./ado/Set-WorkItemState.ps1 -Id 1234 -State "In Progress" -AssignedTo "person@example.com"

.NOTES
    Requires the Azure CLI with the azure-devops extension and a logged-in session
    (az login) with Work Items: Read & Write on the project.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][int]$Id,
    [Parameter(Mandatory)][string]$State,
    [string]$AssignedTo = '',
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

$logSuffix = if ($AssignedTo) { " and assignee to '$AssignedTo'" } else { '' }
Write-LogInfo "Setting work item #$Id state to '$State'$logSuffix"
$wi = Set-AdoWorkItemState -Id $Id -State $State -AssignedTo $AssignedTo -Organization $Organization -DryRun:$DryRun
if ($DryRun) { return }

if (-not $wi.id) { throw "State update failed (no id returned)" }
Write-LogInfo "Work item #$Id is now '$State'$logSuffix"
Write-Output $wi.id

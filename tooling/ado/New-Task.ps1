#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Create a Task under a parent backlog item in Azure DevOps (via the Azure CLI).

.DESCRIPTION
    Executes the create-task procedure (ADO-002) through New-AdoWorkItem (one JSON-patch
    create via `az rest`) plus `az boards work-item relation add --relation-type parent` (validated: the
    'Parent' relation is System.LinkTypes.Hierarchy-Reverse). Uses the host's current
    authenticated user (no PAT). Requires -ParentId; never creates an orphan Task.

    Process-required fields are resolved live from the work-item-type definition and
    validated locally before the az call.

.PARAMETER Title
    Task title.

.PARAMETER ParentId
    The parent backlog item (PBI/User Story) work-item ID to link under.

.PARAMETER Description
    Task description (optional).

.PARAMETER Type
    Task work-item type. Defaults to 'Task'.

.PARAMETER AreaPath
    Team area path, e.g. 'Project\Team' (optional).

.PARAMETER IterationPath
    Team iteration/sprint path, e.g. 'Project\Sprint 26-15' (optional).

.PARAMETER Organization
    Azure DevOps organization URL. Defaults to ado.orgUrl in the Hexcie config.

.PARAMETER Project
    Azure DevOps project. Defaults to ado.project in the Hexcie config.

.PARAMETER DryRun
    Print the az commands without executing them.

.PARAMETER LogLevel
    Minimum log severity: DEBUG, INFO, WARN, ERROR. Defaults to INFO.

.EXAMPLE
    ./ado/New-Task.ps1 -Title "Port shared helpers" -ParentId 4321 -AreaPath "Project\Team" -DryRun

.OUTPUTS
    System.Int32. The new Task's id, as a bare integer - not an object. Pass it on
    as it is, never as $task.id: .id on an integer is $null, and a $null parent
    id must never bind silently as 0 and create an orphan.

.NOTES
    Requires the Azure CLI with the azure-devops extension and a logged-in session
    (az login) with Work Items: Read & Write on the project.
#>
[CmdletBinding()]
[OutputType([int])]
param(
    [Parameter(Mandatory)][string]$Title,
    [Parameter(Mandatory)][ValidateScript({ $_ -gt 0 }, ErrorMessage = "-ParentId must be the id of an existing backlog item, got '{0}'. A `$null or empty value binds as 0, which would create the Task with no parent. The New-*.ps1 scripts return a bare [int] id: pass it as it is, not .id on it.")][int]$ParentId,
    [string]$Description = '',
    [string]$Type = 'Task',
    [string]$AreaPath = '',
    [string]$IterationPath = '',
    [hashtable]$Fields = @{},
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

$mergedFields = @{}
foreach ($key in $Fields.Keys) { $mergedFields[$key] = $Fields[$key] }

Assert-AdoWorkItemRequiredFields -Type $Type -FieldValues $mergedFields -Title $Title -Description $Description -Organization $Organization -Project $Project

Write-LogInfo "Creating $Type under parent #${ParentId}: $Title"
# Create-and-link is atomic: New-AdoWorkItem rolls the Task back if the parent
# link fails, so a Task is never left orphaned.
$wi = New-AdoWorkItem -Type $Type -Title $Title -Description $Description -AreaPath $AreaPath -IterationPath $IterationPath -AdditionalFields $mergedFields -ParentId $ParentId -Organization $Organization -Project $Project -DryRun:$DryRun
if ($DryRun) { return }

$taskId = $wi.id
if (-not $taskId) { throw "Task creation failed (no id returned)" }
Write-LogInfo "$Type #$taskId created and linked to parent #$ParentId"
Write-Output ([int]$taskId)

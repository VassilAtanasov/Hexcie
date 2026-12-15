#!/usr/bin/env pwsh

<#
.SYNOPSIS
    List the direct children of a work item (e.g. all Tasks under a Story/PBI).

.DESCRIPTION
    Read-only. Answers "what tasks does story #1234 have" / "what's the status
    of story X" - deliberately NOT scoped to the current user (contrast with
    Get-MyWorkItems.ps1). Resolves children via the parent's
    System.LinkTypes.Hierarchy-Forward relations, then a single bulk WIQL
    lookup for display fields.

    Output is a bounded, structured table - never a full payload dump.

.PARAMETER Id
    The parent work item ID (typically a Story/PBI/Feature).

.PARAMETER MaxResults
    Maximum number of rows to display. Defaults to 25. Extra matches are reported
    as a count, not silently dropped or printed in full.

.PARAMETER Organization
    Azure DevOps organization URL. Defaults to ado.orgUrl in the Hexcie config.

.PARAMETER Project
    Azure DevOps project. Defaults to ado.project in the Hexcie config.

.PARAMETER LogLevel
    Minimum log severity: DEBUG, INFO, WARN, ERROR. Defaults to INFO.

.EXAMPLE
    ./ado/Get-WorkItemChildren.ps1 -Id 1200

.NOTES
    Requires the Azure CLI with the azure-devops extension and a logged-in session
    (az login) with Work Items: Read on the project.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory, Position = 0)][int]$Id,
    [int]$MaxResults = 25,
    [string]$Organization = '',
    [string]$Project = '',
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

Write-LogInfo "Fetching children of work item #$Id"
$childIds = @(Get-AdoWorkItemChildren -Id $Id -Organization $Organization)

if ($childIds.Count -eq 0) {
    Write-Host "Work item #$Id has no child work items."
    return
}

$idList = $childIds -join ','
$wiql = "SELECT [System.Id], [System.WorkItemType], [System.Title], [System.State], [System.AssignedTo] FROM WorkItems WHERE [System.Id] IN ($idList) ORDER BY [System.WorkItemType], [System.Id]"
$result = Find-AdoWorkItems -Wiql $wiql -Organization $Organization -Project $Project -MaxResults $MaxResults

function Get-FieldValue {
    param($Fields, [string]$Name, [string]$Default = 'n/a')
    $prop = $Fields.PSObject.Properties[$Name]
    if ($null -ne $prop -and $null -ne $prop.Value) { return $prop.Value }
    return $Default
}

Write-Host ''
Write-Host "Children of #$Id ($($childIds.Count) total):"
Write-Host ('{0,-8} {1,-22} {2,-16} {3,-20} {4}' -f 'ID', 'Type', 'State', 'AssignedTo', 'Title')
Write-Host ('-' * 120)
foreach ($item in $result.Items) {
    $fields = $item.fields
    $assignedToField = Get-FieldValue -Fields $fields -Name 'System.AssignedTo' -Default $null
    $assignedTo = if ($assignedToField -and $assignedToField.displayName) { $assignedToField.displayName } else { 'unassigned' }
    $title = [string](Get-FieldValue -Fields $fields -Name 'System.Title' -Default '')
    if ($title.Length -gt 60) { $title = $title.Substring(0, 59) + '…' }
    Write-Host ('{0,-8} {1,-22} {2,-16} {3,-20} {4}' -f `
        [int](Get-FieldValue -Fields $fields -Name 'System.Id' -Default '0'), `
        [string](Get-FieldValue -Fields $fields -Name 'System.WorkItemType'), `
        [string](Get-FieldValue -Fields $fields -Name 'System.State'), `
        $assignedTo, $title)
}
Write-Host ''

if ($result.Truncated) {
    Write-LogWarn "Showing $MaxResults of $($result.TotalCount) children - raise -MaxResults to see more."
} else {
    Write-LogInfo "$($result.TotalCount) child work item(s)."
}

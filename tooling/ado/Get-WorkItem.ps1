#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Fetch and pretty-print an Azure DevOps work item (via the Azure CLI).

.DESCRIPTION
    Read-only. Uses `az boards work-item show` with the host's current
    authenticated user (no PAT).

.PARAMETER Id
    The work-item ID to fetch.

.PARAMETER Organization
    Azure DevOps organization URL. Defaults to ado.orgUrl in the Hexcie config.

.PARAMETER LogLevel
    Minimum log severity: DEBUG, INFO, WARN, ERROR. Defaults to INFO.

.EXAMPLE
    ./ado/Get-WorkItem.ps1 -Id 42

.NOTES
    Requires the Azure CLI with the azure-devops extension and a logged-in
    session (az login) with access to the project.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory, Position = 0)][int]$Id,
    [string]$Organization = '',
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

Write-LogInfo "Fetching work item #$Id"
# az boards work-item show is org-scoped by work-item id (no --project).
$orgVal = if ($Organization) { $Organization } else { Get-AdoDefaultOrganization }
$azArgs = @('boards', 'work-item', 'show', '--id', "$Id", '--org', $orgVal, '--output', 'json')
$wi = Invoke-AzCli $azArgs | ConvertFrom-Json

function Get-Field {
    param($Fields, [string]$Name, [string]$Default = 'n/a')
    $prop = $Fields.PSObject.Properties[$Name]
    if ($null -ne $prop -and $null -ne $prop.Value) { return $prop.Value }
    return $Default
}

$fields = $wi.fields
$assigned = 'unassigned'
$assignedProp = $fields.PSObject.Properties['System.AssignedTo']
if ($null -ne $assignedProp -and $null -ne $assignedProp.Value) { $assigned = $assignedProp.Value.displayName }

Write-Host ''
Write-Host "Work Item #$Id"
Write-Host '-----------------------------------------'
Write-Host ('{0,-20} {1}' -f 'Type:',        (Get-Field -Fields $fields -Name 'System.WorkItemType'))
Write-Host ('{0,-20} {1}' -f 'Title:',       (Get-Field -Fields $fields -Name 'System.Title'))
Write-Host ('{0,-20} {1}' -f 'State:',       (Get-Field -Fields $fields -Name 'System.State'))
Write-Host ('{0,-20} {1}' -f 'Assigned to:', $assigned)
Write-Host ('{0,-20} {1}' -f 'Area:',        (Get-Field -Fields $fields -Name 'System.AreaPath'))
Write-Host ('{0,-20} {1}' -f 'Iteration:',   (Get-Field -Fields $fields -Name 'System.IterationPath'))
Write-Host ('{0,-20} {1}' -f 'Created:',     (Get-Field -Fields $fields -Name 'System.CreatedDate'))
Write-Host ''

$description = Get-Field -Fields $fields -Name 'System.Description' -Default ''
if ($description) {
    Write-Host 'Description:'
    $plain = ($description -replace '<[^>]*>', '')
    ($plain -split "`r?`n" | Select-Object -First 20) | ForEach-Object { Write-Host $_ }
}

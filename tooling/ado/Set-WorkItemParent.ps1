#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Re-parent a work item to a different parent (via the Azure CLI).

.DESCRIPTION
    The sanctioned way to move a work item under a new parent, so a reorg never
    needs a write-capable Azure DevOps MCP.

    Replaces the item's System.LinkTypes.Hierarchy-Reverse ("Parent") relation with
    one to -NewParentId through Set-AdoWorkItemParent: ONE JSON-patch document via
    `az rest` (test /rev; remove the old relation; add the new one), the transport
    Update-AdoWorkItem uses for every field set. The patch is applied whole or not at
    all, so a failure leaves the item under its old parent - never parentless, as
    the earlier `az boards work-item relation remove` / `relation add` pair could.
    The current parent is read to find the relation to replace. -CurrentParentId,
    when given, is a safety check: the move is refused if the item is actually
    under anything else.

.PARAMETER Id
    The work item to re-parent.

.PARAMETER NewParentId
    The work item to link as the new parent.

.PARAMETER CurrentParentId
    Optional. The parent the item is expected to be under. When supplied, the move
    is refused unless the live parent matches; equal to -NewParentId, the call is a
    no-op with no read. When omitted, the item is moved from whatever parent the
    read finds (or, with none, only linked to the new one).
.PARAMETER Organization
    Azure DevOps organization URL. Defaults to ado.orgUrl in the Hexcie config.

.PARAMETER DryRun
    Print the move without executing it. With -CurrentParentId nothing is read;
    without it the item is read so the preview shows the exact patch.

.PARAMETER LogLevel
    Minimum log severity: DEBUG, INFO, WARN, ERROR. Defaults to INFO.

.EXAMPLE
    ./ado/Set-WorkItemParent.ps1 -Id 1234 -NewParentId 1200 -DryRun

.EXAMPLE
    ./ado/Set-WorkItemParent.ps1 -Id 1234 -NewParentId 1200 -CurrentParentId 1100

.NOTES
    Requires the Azure CLI with the azure-devops extension and a logged-in session
    (az login) with Work Items: Read & Write on the project.

    The move goes through
    `az rest` (PATCH _apis/wit/workitems/{id}, JSON patch), which authenticates with
    the `az login` session (--resource = the Azure DevOps application id). An `az
    login` identity with Azure DevOps access is REQUIRED: a configuration that has
    only a PAT for `az boards` (AZURE_DEVOPS_EXT_PAT / `az devops login`) fails here,
    as every Update-AdoWorkItem field write now does. -CurrentParentId is now a refuse-unless-
    matching check, no longer a way to skip the read. An item carrying two parent
    links is refused.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][int]$Id,
    [Parameter(Mandatory)][int]$NewParentId,
    [int]$CurrentParentId = 0,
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

if ($Id -eq $NewParentId) {
    throw "Refusing to re-parent work item #${Id} to itself."
}

Write-LogInfo "Re-parenting work item #$Id to #${NewParentId}"
$result = Set-AdoWorkItemParent -Id $Id -NewParentId $NewParentId -CurrentParentId $CurrentParentId -Organization $Organization -DryRun:$DryRun
if ($DryRun) { return }

if (-not $result.Changed) {
    Write-LogInfo "Work item #$Id was already a child of #$NewParentId; no change made."
} elseif ($result.PreviousParentId -gt 0) {
    Write-LogInfo "Work item #$Id re-parented from #$($result.PreviousParentId) to #$NewParentId"
} else {
    Write-LogInfo "Work item #$Id linked to new parent #$NewParentId (had no previous parent)"
}
Write-Output $Id

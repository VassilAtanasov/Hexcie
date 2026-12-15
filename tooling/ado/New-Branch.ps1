#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Create a branch in an Azure DevOps repository (via the Azure CLI).

.DESCRIPTION
    Uses `az repos ref` (list to resolve the base SHA, create to make the branch)
    with the host's current authenticated user (no PAT). Supports -DryRun.

.PARAMETER Repo
    ADO repository name (e.g. Orders.Api).

.PARAMETER Branch
    New branch name (without the refs/heads/ prefix).

.PARAMETER BaseRef
    Base branch name to branch from (e.g. development).

.PARAMETER Organization
    Azure DevOps organization URL. Defaults to ado.orgUrl in the Hexcie config.

.PARAMETER Project
    Azure DevOps project. Defaults to ado.project in the Hexcie config.

.PARAMETER DryRun
    Print the az command without executing it.

.PARAMETER LogLevel
    Minimum log severity: DEBUG, INFO, WARN, ERROR. Defaults to INFO.

.EXAMPLE
    ./ado/New-Branch.ps1 -Repo Orders.Api -Branch feature/my-feature -BaseRef development -DryRun

.NOTES
    Requires the Azure CLI with the azure-devops extension and a logged-in session
    (az login) with Code: Read & Write on the repository.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Repo,
    [Parameter(Mandatory)][string]$Branch,
    [Parameter(Mandatory)][string]$BaseRef,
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

$scope = Get-AdoScopeArgs -Organization $Organization -Project $Project

Write-LogInfo "Resolving base ref '$BaseRef' in $Repo"
# Wrap in @() so a single matching ref (ConvertFrom-Json returns a scalar) is still
# indexable as an array.
$refs = @(Invoke-AzCli (@('repos', 'ref', 'list', '--repository', $Repo, '--filter', "heads/$BaseRef") + $scope + @('--output', 'json')) | ConvertFrom-Json)
$baseSha = if ($refs.Count -gt 0) { $refs[0].objectId } else { $null }
if (-not $baseSha) { throw "Base ref '$BaseRef' not found in repository '$Repo'" }
Write-LogInfo "Base SHA: $baseSha"

$azArgs = @('repos', 'ref', 'create', '--name', "heads/$Branch", '--object-id', $baseSha, '--repository', $Repo) + $scope + @('--output', 'json')
if ($DryRun) {
    Write-LogDryRun "az $($azArgs -join ' ')"
    return
}

Write-LogInfo "Creating branch refs/heads/$Branch in $Repo"
$null = Invoke-AzCli $azArgs
Write-LogInfo "Branch refs/heads/$Branch created in $Repo"

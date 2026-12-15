#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Create a pull request in an Azure DevOps repository (via the Azure CLI).

.DESCRIPTION
    Creates the PR through New-AdoPullRequest (shared/Ado.psm1), which POSTs it over
    the Azure DevOps REST API with `az rest --resource <Azure DevOps app id>`: az
    acquires the token from the host's current `az login` session, so there is no
    PAT and no token on any command line. The description is stored exactly as
    given - any Unicode, any number of lines, a trailing newline included - and is
    read back and compared before the script reports success. Emits the PR URL to
    the pipeline for consumption by calling scripts. Supports -DryRun.

    Why not `az repos pr create --description @file` (this script's previous
    transport): az's '@file' loader edits the value. It strips trailing line breaks
    (a description ending in a newline was stored without it), and on one
    Windows host it decoded the file as cp1252 and crashed on
    U+FE0F. The create response was read from az's stdout, which drops characters
    cp1252 cannot encode when Invoke-AzCli cannot use its UTF-8 fast path, and a
    description over Azure DevOps' 4000-character limit was sent regardless. The
    same transport Set-PullRequestDescription.ps1 uses fixes all three.

.PARAMETER Repo
    ADO repository name (e.g. Orders.Api).

.PARAMETER Title
    Pull-request title.

.PARAMETER Source
    Source branch name (without the refs/heads/ prefix).

.PARAMETER Target
    Target branch name (without the refs/heads/ prefix).

.PARAMETER Description
    Pull-request description (optional). At most 4000 characters, Azure DevOps'
    limit; a longer one is refused before anything is sent, -DryRun included.

.PARAMETER Draft
    Create the PR as a draft.

.PARAMETER Organization
    Azure DevOps organization URL. Defaults to ado.orgUrl in the Hexcie config.

.PARAMETER Project
    Azure DevOps project. Defaults to ado.project in the Hexcie config.

.PARAMETER DryRun
    Print the az command without executing it.

.PARAMETER LogLevel
    Minimum log severity: DEBUG, INFO, WARN, ERROR. Defaults to INFO.

.EXAMPLE
    ./ado/New-PullRequest.ps1 -Repo Orders.Api -Title "My feature" -Source feature/x -Target development

.NOTES
    Requires the Azure CLI with the azure-devops extension and a logged-in session
    (az login) with Code: Read & Write and Pull Requests: Contribute.

    Behaviour change: the create goes through `az rest`, which authenticates with the
    `az login` session. A configuration that has only a PAT for the azure-devops
    extension (AZURE_DEVOPS_EXT_PAT / `az devops login`) fails here, as
    Set-PullRequestDescription.ps1 already does; `az repos pr create` honoured it.
    If the description reads back different from what was sent, the script throws
    AFTER the PR exists: the error names the PR id, and the fix is
    Set-PullRequestDescription.ps1, not a second create.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Repo,
    [Parameter(Mandatory)][string]$Title,
    [Parameter(Mandatory)][string]$Source,
    [Parameter(Mandatory)][string]$Target,
    [string]$Description = '',
    [switch]$Draft,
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

$orgVal = if ($Organization) { $Organization } else { Get-AdoDefaultOrganization }
$projVal = if ($Project) { $Project } else { Get-AdoDefaultProject }
# New-AdoPullRequest applies the U+FFFD guard, the 4000-character limit and the
# well-formed-Unicode check before anything else, so a dry run refuses what the real
# run would.
$prArgs = @{
    Repository   = $Repo
    Title        = $Title
    SourceBranch = $Source
    TargetBranch = $Target
    Description  = $Description
    Draft        = $Draft
    Organization = $orgVal
    Project      = $projVal
}

if ($DryRun) {
    $null = New-AdoPullRequest @prArgs -DryRun
    return
}

Write-LogInfo "Creating PR: [$Source] -> [$Target] in $Repo"
$pr = New-AdoPullRequest @prArgs
$prId = $pr.pullRequestId
if (-not $prId) { throw "PR creation failed (no pullRequestId returned)" }

$prUrl = "$($orgVal.TrimEnd('/'))/$projVal/_git/$Repo/pullrequest/$prId"
Write-LogInfo "PR #$prId created (description: $($Description.Length) chars read back identical)"
Write-LogInfo "URL: $prUrl"
Write-Output $prUrl

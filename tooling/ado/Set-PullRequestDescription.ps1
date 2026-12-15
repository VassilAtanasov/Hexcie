#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Update an existing pull request's description (via the Azure CLI).

.DESCRIPTION
    Replaces the description with -Description exactly - any Unicode (emoji, arrows,
    em dashes), any number of lines - and verifies it by reading it back.

    Goes through Set-AdoPullRequestDescription (shared/Ado.psm1), which PATCHes the
    pull request over the Azure DevOps REST API with `az rest --resource <Azure
    DevOps app id>`: az acquires the token from the host's current `az login`
    session, so there is no PAT and no token on any command line. The repository
    and project the PATCH needs are looked up from the PR id.

    Why not `az repos pr update --description @file` (this script's previous
    transport): its correctness rested on text codecs inside the Azure CLI that this
    script cannot see or control. On Windows az.cmd runs python in isolated mode,
    which ignores PYTHONUTF8, and az's output drops every character cp1252 cannot
    encode (confirmed live: `az repos pr show` on a PR whose description holds
    U+26A0 warns "Unable to encode the output with cp1252 encoding. Unsupported
    characters are discarded."), so the old script had no way to confirm what was
    stored, and its '@file' expansion could crash on a non-cp1252 byte such as
    U+FE0F.
    The fast path only applies when it finds the CLI's bundled python.exe; this
    path does not depend on either: the body is ASCII-escaped JSON and
    responses are read from a file as UTF-8 (see Invoke-AdoRestJson), and the
    stored description is read back and compared exactly - a mismatch throws, but
    the PATCH has already been applied and is not rolled back. Multi-line values stay
    safe because nothing free-text reaches the az.cmd command line.

.PARAMETER Id
    The pull-request ID to update.

.PARAMETER Description
    The new pull-request description (multi-line and Unicode safe).

.PARAMETER Organization
    Azure DevOps organization URL. Defaults to ado.orgUrl in the Hexcie config.

.PARAMETER DryRun
    Print the REST call that would be made, without executing it.

.PARAMETER LogLevel
    Minimum log severity: DEBUG, INFO, WARN, ERROR. Defaults to INFO.

.EXAMPLE
    ./ado/Set-PullRequestDescription.ps1 -Id 42 -Description "Updated intent...`n`n## Test plan`n- [x] done"

.NOTES
    Requires the Azure CLI with the azure-devops extension and a logged-in session
    (az login) whose identity has Code: Read & Write and Pull Requests: Contribute.

    The update goes through `az rest`,
    which authenticates with the `az login` session (--resource = the Azure DevOps
    application id). An `az login` identity with Azure DevOps access is REQUIRED: a
    configuration that has only a PAT for the azure-devops extension
    (AZURE_DEVOPS_EXT_PAT / `az devops login`) fails here, as Set-WorkItemParent.ps1
    and the System.Tags write already do. The previous `az repos pr update` path
    honoured that PAT.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][int]$Id,
    [Parameter(Mandatory)][AllowEmptyString()][string]$Description,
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

$orgVal = if ($Organization) { $Organization } else { Get-AdoDefaultOrganization }

if ($DryRun) {
    # Set-AdoPullRequestDescription applies the U+FFFD guard before printing, so a
    # damaged description is refused in a dry run too.
    $null = Set-AdoPullRequestDescription -Id $Id -Description $Description -Organization $orgVal -DryRun
    return
}

Write-LogInfo "Updating description of PR #$Id"
$pr = Set-AdoPullRequestDescription -Id $Id -Description $Description -Organization $orgVal

if (-not $pr.pullRequestId) { throw "PR description update failed (no pullRequestId returned)" }
Write-LogInfo "PR #$($pr.pullRequestId) description updated and verified ($($Description.Length) chars read back identical)"
Write-Output $pr.pullRequestId

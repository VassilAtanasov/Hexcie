#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Arm or disarm ADO's auto-complete flag on a pull request (deferred merge),
    via the Azure CLI.

.DESCRIPTION
    Fills the governance gap identified in Handoff Finding 1 (Medium,
    2026-07-17): ado/* had Complete-PullRequest.ps1 for immediate merge
    (refuses while the [GLB-023] gate is BLOCKED) but nothing for ADO's
    deferred-merge auto-complete flag — the policy engine completes the PR
    itself once required-reviewer votes and blocking branch/merge policies
    pass. Without this script, the only path was raw `az repos pr update
    --auto-complete true`, outside the sanctioned toolset.

    Arming auto-complete never bypasses [GLB-023]'s gate: this script does
    NOT pass --bypass-policy, so ADO's own required-reviewer and blocking
    branch/merge policies still gate the eventual merge exactly as they would
    for a manual completion. That is what distinguishes this from
    Complete-PullRequest.ps1, which requires the gate to already be green
    *before* running; this script may be used precisely when it is not yet
    green, to defer completion until it becomes so.

    Still requires -HumanDirected, mirroring Complete-PullRequest.ps1's
    [GLB-024] assertion: this script cannot itself verify that a human
    explicitly directed arming auto-complete in-session, so the caller must
    assert it. Never pass it speculatively.

.PARAMETER Id
    The pull-request ID to arm/disarm auto-complete on.

.PARAMETER HumanDirected
    Required. Assert that a human has explicitly directed this action, in
    this session, right now (GLB-024). The script refuses without it.

.PARAMETER Disable
    Disarm auto-complete instead of arming it (sets --auto-complete false).

.PARAMETER DeleteSourceBranch
    Delete the source branch once the deferred completion eventually happens.

.PARAMETER Squash
    Squash the source branch's commits when the deferred completion happens.

.PARAMETER Organization
    Azure DevOps organization URL. Defaults to ado.orgUrl in the Hexcie config.

.PARAMETER DryRun
    Print the az command without executing it.

.PARAMETER LogLevel
    Minimum log severity: DEBUG, INFO, WARN, ERROR. Defaults to INFO.

.EXAMPLE
    ./ado/Set-PullRequestAutoComplete.ps1 -Id 42 -HumanDirected

.EXAMPLE
    ./ado/Set-PullRequestAutoComplete.ps1 -Id 42 -HumanDirected -DeleteSourceBranch

.EXAMPLE
    ./ado/Set-PullRequestAutoComplete.ps1 -Id 42 -HumanDirected -Disable

.NOTES
    Requires the Azure CLI with the azure-devops extension and a logged-in
    session (az login) with Code: Read & Write and Pull Requests: Contribute.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][int]$Id,
    # Deliberately NOT [Parameter(Mandatory)]: a mandatory switch prompts
    # interactively when omitted (hangs any non-interactive caller) instead of
    # defaulting to $false. The refusal below enforces the requirement instead.
    [switch]$HumanDirected,
    [switch]$Disable,
    [switch]$DeleteSourceBranch,
    [switch]$Squash,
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

$verb = if ($Disable) { 'disarm' } else { 'arm' }
if (-not $HumanDirected) {
    throw "Refusing to $verb auto-complete on PR #${Id}: -HumanDirected was not passed. [GLB-024] requires an agent to take this action only when a human directs it in-session; this script cannot verify that itself, so it never assumes it."
}

if ($DryRun) {
    $null = Set-AdoPullRequestAutoComplete -Id $Id -Enabled:(-not $Disable) -DeleteSourceBranch:$DeleteSourceBranch -Squash:$Squash -Organization $Organization -DryRun
    return
}

Write-LogInfo "$(if ($Disable) { 'Disarming' } else { 'Arming' }) auto-complete on PR #$Id (human-directed)"
$result = Set-AdoPullRequestAutoComplete -Id $Id -Enabled:(-not $Disable) -DeleteSourceBranch:$DeleteSourceBranch -Squash:$Squash -Organization $Organization
if (-not $result.pullRequestId) { throw "Setting auto-complete failed (no pullRequestId returned)" }

# Confirm against a fresh read rather than trusting the `pr update` response,
# mirroring Complete-PullRequest.ps1's rationale: ADO's own PR-mutation
# responses have been observed to lag the authoritative state.
$current = Get-AdoPullRequestStatus -Id $Id -Organization $Organization
$autoCompleteSetBy = $null
if ($current.PSObject.Properties.Name -contains 'autoCompleteSetBy') { $autoCompleteSetBy = $current.autoCompleteSetBy }
$isArmed = $null -ne $autoCompleteSetBy

if ($Disable -and $isArmed) {
    throw "PR #${Id} disarm was requested but ADO still reports autoCompleteSetBy set. Check the PR directly before assuming it took effect."
}
if (-not $Disable -and -not $isArmed) {
    throw "PR #${Id} arm was requested but ADO does not report autoCompleteSetBy set. Check the PR directly before assuming it took effect."
}

if ($Disable) {
    Write-LogInfo "Auto-complete disarmed for PR #$Id"
} else {
    Write-LogInfo "Auto-complete armed for PR #$Id - it will complete automatically once required reviewers approve and blocking policies pass (gate not bypassed)."
}
Write-Output $Id

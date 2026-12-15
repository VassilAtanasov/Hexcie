#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Complete (merge) a pull request, after mechanically checking the current
    [GLB-023]/[GLB-024] merge gate (via the Azure CLI).

.DESCRIPTION
    Encodes's two-condition agent-executed-merge exception so an
    agent does not have to re-derive it by hand before every merge:

      1. [GLB-024] human direction - the caller MUST pass -HumanDirected. This
         script cannot itself verify that a human explicitly directed the
         merge in-session; -HumanDirected is the caller's explicit assertion
         that the condition is met. Never pass it speculatively or to "just
         check" - use Get-PullRequest.ps1 for a no-consequence preview.
      2. [GLB-023] checks before merge - required-reviewer votes and
         configured branch/merge-policy evaluations, fetched live and
         evaluated by the same Test-AdoPullRequestMergeGate helper
         Get-PullRequest.ps1 uses.

    Refuses (throws, no completion) if either condition is unmet, naming the
    specific blocker(s). On pass, runs `az repos pr update --status
    completed`. Never touches deploy or protected-branch pushes (GLB-003) -
    completion here is the PR-merge action only.

.PARAMETER Id
    The pull-request ID to complete.

.PARAMETER HumanDirected
    Required. Assert that a human has explicitly directed this merge, in this
    session, right now (GLB-024). The script refuses without it.

.PARAMETER DeleteSourceBranch
    Delete the source branch after completion.

.PARAMETER Squash
    Squash the source branch's commits when merging.

.PARAMETER Organization
    Azure DevOps organization URL. Defaults to ado.orgUrl in the Hexcie config.

.PARAMETER DryRun
    Fetch and print the gate check as usual, but do not execute the
    completion call, even if the gate passes.

.PARAMETER LogLevel
    Minimum log severity: DEBUG, INFO, WARN, ERROR. Defaults to INFO.

.EXAMPLE
    ./ado/Complete-PullRequest.ps1 -Id 42 -HumanDirected

.EXAMPLE
    ./ado/Complete-PullRequest.ps1 -Id 42 -HumanDirected -DeleteSourceBranch -DryRun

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

if (-not $HumanDirected) {
    throw "Refusing to complete PR #${Id}: -HumanDirected was not passed. [GLB-024] requires an agent to complete a merge only when a human directs it in-session; this script cannot verify that itself, so it never assumes it. Use Get-PullRequest.ps1 to preview the gate without this assertion."
}

Write-LogInfo "Checking the GLB-023 merge gate for PR #$Id"
$pr = Get-AdoPullRequestStatus -Id $Id -Organization $Organization
# @() at the call site: a PR with no policy evaluations comes back as $null, not
# an empty array (see Get-AdoPullRequestPolicyEvaluations), and the gate below
# refuses to bind $null. The rest of the gate (status, mergeStatus, required
# reviewer votes) still applies to such a PR.
$policyEvaluations = @(Get-AdoPullRequestPolicyEvaluations -Id $Id -Organization $Organization)
$gate = Test-AdoPullRequestMergeGate -PullRequest $pr -PolicyEvaluations $policyEvaluations

if (-not $gate.Passed) {
    $blockerList = $gate.Blockers -join '; '
    throw "Refusing to complete PR #${Id}: the GLB-023 merge gate is BLOCKED - $blockerList"
}
Write-LogInfo "Gate PASS for PR #$Id - required reviewers approved, blocking policies green."

if ($DryRun) {
    $null = Complete-AdoPullRequest -Id $Id -DeleteSourceBranch:$DeleteSourceBranch -Squash:$Squash -Organization $Organization -DryRun
    return
}

Write-LogInfo "Completing PR #$Id (human-directed, gate passed)"
$result = Complete-AdoPullRequest -Id $Id -DeleteSourceBranch:$DeleteSourceBranch -Squash:$Squash -Organization $Organization
if (-not $result.pullRequestId) { throw "PR completion failed (no pullRequestId returned)" }

# ADO completes a PR asynchronously: the `pr update` response above can still
# report the pre-completion status (e.g. 'active') even though the merge has
# actually been accepted - seen live, where the
# immediate response said 'active' but a re-fetch moments later showed
# 'completed'. Poll the authoritative read instead of trusting that response,
# so this never reports success/failure based on a stale snapshot.
$finalStatus = $result.status
for ($attempt = 1; $attempt -le 5; $attempt++) {
    $current = Get-AdoPullRequestStatus -Id $Id -Organization $Organization
    $finalStatus = $current.status
    if ($finalStatus -eq 'completed') { break }
    Start-Sleep -Seconds 2
}
if ($finalStatus -ne 'completed') {
    throw "PR #${Id} completion was requested but ADO has not confirmed 'completed' status after polling (last observed: '$finalStatus'). Check the PR directly before assuming it merged."
}
Write-LogInfo "PR #$Id status confirmed 'completed'"
Write-Output $Id

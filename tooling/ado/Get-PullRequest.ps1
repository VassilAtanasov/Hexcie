#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Fetch a pull request's status, reviewer votes, and policy evaluations, and
    compute the current [GLB-023] merge-gate verdict (via the Azure CLI).

.DESCRIPTION
    Read-only. Mechanically surfaces the ADO-reported merge gate
    ([GLB-023]/[GLB-024]): configured branch/merge-policy
    evaluations (`az repos pr policy list`) and required-reviewer votes
    (`az repos pr show`) — the real enforcement surface for the
    mechanical gate. Also prints an advisory test-plan checkbox read from the
    PR description; that is NOT part of GATE PASS/BLOCKED.
    Companion to `Complete-PullRequest.ps1`, which uses the same gate check
    before completing a PR.

.PARAMETER Id
    The pull-request ID to fetch.

.PARAMETER Organization
    Azure DevOps organization URL. Defaults to ado.orgUrl in the Hexcie config.

.PARAMETER LogLevel
    Minimum log severity: DEBUG, INFO, WARN, ERROR. Defaults to INFO.

.EXAMPLE
    ./ado/Get-PullRequest.ps1 -Id 42

.NOTES
    Requires the Azure CLI with the azure-devops extension and a logged-in
    session (az login) with Code: Read and Pull Requests: Read on the project.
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

Write-LogInfo "Fetching pull request #$Id"
$pr = Get-AdoPullRequestStatus -Id $Id -Organization $Organization
# @() at the call site: a PR with no policy evaluations comes back as $null, not
# an empty array (see Get-AdoPullRequestPolicyEvaluations), and the gate below
# refuses to bind $null. No policies is a legitimate state, not a blocker.
$policyEvaluations = @(Get-AdoPullRequestPolicyEvaluations -Id $Id -Organization $Organization)
$gate = Test-AdoPullRequestMergeGate -PullRequest $pr -PolicyEvaluations $policyEvaluations

function ConvertTo-VoteLabel {
    param([int]$Vote)
    switch ($Vote) {
        -10     { return 'rejected (-10)' }
        -5      { return 'waiting on author (-5)' }
        0       { return 'no vote (0)' }
        5       { return 'approved with suggestions (5)' }
        10      { return 'approved (10)' }
        default { return "vote $Vote" }
    }
}

Write-Host ''
Write-Host "Pull Request #$Id"
Write-Host '-----------------------------------------'
Write-Host ('{0,-20} {1}' -f 'Title:',       $pr.title)
Write-Host ('{0,-20} {1}' -f 'Status:',      $pr.status)
Write-Host ('{0,-20} {1}' -f 'Draft:',       [bool]$pr.isDraft)
Write-Host ('{0,-20} {1}' -f 'Merge status:', $pr.mergeStatus)
Write-Host ('{0,-20} {1}' -f 'Source:',      $pr.sourceRefName)
Write-Host ('{0,-20} {1}' -f 'Target:',      $pr.targetRefName)
Write-Host ''

Write-Host 'Reviewers:'
$reviewers = @($pr.reviewers)
if ($reviewers.Count -eq 0) {
    Write-Host '  (none)'
} else {
    foreach ($reviewer in $reviewers) {
        $requiredTag = if ($reviewer.isRequired) { 'required' } else { 'optional' }
        Write-Host "  - $($reviewer.displayName) [$requiredTag]: $(ConvertTo-VoteLabel -Vote $reviewer.vote)"
    }
}
Write-Host ''

Write-Host 'Policy evaluations:'
if ($policyEvaluations.Count -eq 0) {
    Write-Host '  (none configured)'
} else {
    foreach ($policyEval in $policyEvaluations) {
        $blockingTag = if ($policyEval.configuration.isBlocking) { 'blocking' } else { 'non-blocking' }
        Write-Host "  - $($policyEval.configuration.type.displayName) [$blockingTag]: $($policyEval.status)"
    }
}
Write-Host ''

$description = ''
if ($pr.PSObject.Properties.Name -contains 'description') { $description = [string]$pr.description }
$testPlan = Test-AdoPullRequestTestPlanComplete -Description $description
Write-Host 'Test plan:'
if ($testPlan.Passed) {
    Write-Host '  complete (no unchecked - [ ] items under ## Test plan)'
} else {
    foreach ($tpBlocker in $testPlan.Blockers) { Write-Host "  - $tpBlocker" }
}
Write-Host ''

if ($gate.Passed) {
    Write-Host 'GATE: PASS (ADO configured checks: reviewers, policies, mergeStatus)'
} else {
    Write-Host 'GATE: BLOCKED'
    foreach ($blocker in $gate.Blockers) { Write-Host "  - $blocker" }
}
Write-Host ''

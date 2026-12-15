#!/usr/bin/env pwsh

<#
.SYNOPSIS
    List the comment threads on an Azure DevOps pull request (read-only).

.DESCRIPTION
    GET git/pullRequestThreads through the Azure CLI with the host's current
    authenticated user (no PAT). Writes the threads as JSON to -OutFile, or to
    the pipeline when no file is given. Never posts, replies or changes a status.

.PARAMETER Repo
    ADO repository name (e.g. Orders.Api).

.PARAMETER PullRequestId
    The pull-request ID.

.PARAMETER AuthorLike
    Keep only threads whose first comment's author uniqueName matches this
    wildcard (e.g. the Sonar service account from review.analyzerBots).

.PARAMETER ContentLike
    Keep only threads whose first comment's content matches this wildcard
    (e.g. 'review_record:*').

.PARAMETER OutFile
    Write the threads, unedited, as JSON to this path.

.PARAMETER Organization
    Azure DevOps organization URL. Defaults to ado.orgUrl in the Hexcie config.

.PARAMETER Project
    Azure DevOps project. Defaults to ado.project in the Hexcie config.

.PARAMETER LogLevel
    Minimum log severity: DEBUG, INFO, WARN, ERROR. Defaults to INFO.

.EXAMPLE
    ./ado/Get-PullRequestThreads.ps1 -Repo Orders.Api -PullRequestId 42 -ContentLike 'review_record:*' -OutFile ./threads.json
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Repo,
    [Parameter(Mandatory)][int]$PullRequestId,
    [string]$AuthorLike = '',
    [string]$ContentLike = '',
    [string]$OutFile = '',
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

$threads = @(Get-AdoPullRequestThreads -Repository $Repo -PullRequestId $PullRequestId -AuthorLike $AuthorLike -ContentLike $ContentLike -Organization $Organization -Project $Project)
Write-LogInfo "PR #${PullRequestId} in ${Repo}: $($threads.Count) thread(s) after filters"
$json = ConvertTo-Json -InputObject $threads -Depth 10
if ($OutFile) {
    Set-Content -LiteralPath $OutFile -Value $json -Encoding utf8NoBOM
    Write-LogInfo "Wrote $OutFile"
} else {
    $json
}

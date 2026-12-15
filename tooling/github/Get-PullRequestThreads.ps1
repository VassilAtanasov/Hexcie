#!/usr/bin/env pwsh

<#
.SYNOPSIS
    List a GitHub pull request's comment threads: inline review threads (with
    whether they are resolved) and conversation comments. Read-only.

.PARAMETER Repo
    A repository name from workspace.repositories in the Hexcie config (host
    github), or an explicit owner/name.

.PARAMETER PullRequestId
    The pull request number.

.PARAMETER AuthorLike
    Keep threads whose first comment's author login matches this wildcard.

.PARAMETER ContentLike
    Keep threads whose first comment's body matches this wildcard.

.PARAMETER OutFile
    Also write the threads as JSON to this path.

.EXAMPLE
    ./github/Get-PullRequestThreads.ps1 -Repo orders-api -PullRequestId 42 -AuthorLike 'sonarqube*'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Repo,
    [Parameter(Mandatory)][int]$PullRequestId,
    [string]$AuthorLike = '',
    [string]$ContentLike = '',
    [string]$OutFile = '',
    [ValidateSet('DEBUG', 'INFO', 'WARN', 'ERROR')][string]$LogLevel = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if ($LogLevel -ne '') { $env:LOG_LEVEL = $LogLevel }

$SharedDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'shared'
Import-Module (Join-Path $SharedDir 'Logging.psm1') -Force
Import-Module (Join-Path $SharedDir 'GitHub.psm1')  -Force

Assert-GhAuthenticated
$repository = Resolve-GhRepository -Repo $Repo

$threads = @(Get-GhPullRequestThreads -Repository $repository -Number $PullRequestId)
$threads = @(Select-GhPullRequestThread -Thread $threads -AuthorLike $AuthorLike -ContentLike $ContentLike)
if ($OutFile) {
    $threads | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $OutFile -Encoding utf8NoBOM
    Write-LogInfo "Wrote $($threads.Count) thread(s) to $OutFile"
}
foreach ($t in $threads) {
    $first = @($t.Comments)[0]
    $where = if ($t.Path) { " $($t.Path):$($t.Line)" } else { '' }
    $state = if ($null -eq $t.IsResolved) { '' } elseif ($t.IsResolved) { ' [resolved]' } else { ' [open]' }
    $text = "$($first.Body)" -replace '\s+', ' '
    if ($text.Length -gt 120) { $text = $text.Substring(0, 120) + '...' }
    Write-Host ("{0} {1}{2}{3} by {4} ({5} comment(s)): {6}" -f $t.Kind, $t.Id, $where, $state, $first.Author, @($t.Comments).Count, $text)
}
Write-Output $threads

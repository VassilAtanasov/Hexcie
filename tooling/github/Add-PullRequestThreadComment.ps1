#!/usr/bin/env pwsh

<#
.SYNOPSIS
    Reply in a GitHub pull request thread.

.DESCRIPTION
    For an inline review thread, the reply goes into that thread. A conversation
    comment has no thread on GitHub, so the reply is a new conversation comment
    that quotes the start of the one it answers.

.PARAMETER Repo
    A repository name from workspace.repositories in the Hexcie config (host
    github), or an explicit owner/name.

.PARAMETER PullRequestId
    The pull request number.

.PARAMETER ThreadId
    The thread id from Get-PullRequestThreads.ps1 (its first comment's id).

.PARAMETER Comment
    The reply in Markdown.

.PARAMETER DryRun
    Print what would be posted and stop.

.EXAMPLE
    ./github/Add-PullRequestThreadComment.ps1 -Repo orders-api -PullRequestId 42 -ThreadId 1882733 -Comment 'Fixed in abc123.'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Repo,
    [Parameter(Mandatory)][int]$PullRequestId,
    [Parameter(Mandatory)][long]$ThreadId,
    [Parameter(Mandatory)][string]$Comment,
    [switch]$DryRun,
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

Assert-GhWritableText -Text $Comment -What 'the reply'
$thread = @(Get-GhPullRequestThreads -Repository $repository -Number $PullRequestId) | Where-Object { $_.Id -eq $ThreadId } | Select-Object -First 1
if (-not $thread) { throw "PR #$PullRequestId has no thread $ThreadId." }
if ($DryRun) { Write-LogInfo "DRY RUN: would reply in $($thread.Kind) thread $ThreadId ($($Comment.Length) chars)"; return }
if ($thread.Kind -eq 'review') {
    $c = Add-GhReviewCommentReply -Repository $repository -Number $PullRequestId -CommentId $ThreadId -Body $Comment
} else {
    $first = @($thread.Comments)[0]
    $quote = ("$($first.Body)" -split "`n" | Select-Object -First 3 | ForEach-Object { "> $_" }) -join "`n"
    $c = Add-GhPullRequestComment -Repository $repository -Number $PullRequestId -Body "@$($first.Author) replying to:`n$quote`n`n$Comment"
}
Write-LogInfo "Reply $($c.id) posted: $($c.html_url)"
Write-Output $c.id

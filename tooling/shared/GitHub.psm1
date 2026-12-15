<#
.SYNOPSIS
    GitHub pull requests, review threads and checks (GitHub Actions and other
    check runs) through the GitHub CLI's `gh api`.

.DESCRIPTION
    Hexcie keeps work items in Azure DevOps; repositories can live in Azure DevOps
    or on GitHub. This module covers the GitHub side. Every call goes through
    Invoke-GhApi or Invoke-GhGraphQL, which decode the CLI's output as UTF-8 and
    refuse to write text that holds U+FFFD (a sign of an earlier lossy read).

    Repositories are named as in the Hexcie config (workspace.repositories[].name,
    with host 'github' and github 'owner/name'), or directly as 'owner/name'.

    Pure functions (no network): ConvertTo-GhPullRequestThread,
    Select-GhPullRequestThread, Test-GhPullRequestMergeGate,
    Test-GhPullRequestTestPlanComplete, Get-GhCheckSummary.
#>

Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'Logging.psm1')      -Force
Import-Module (Join-Path $PSScriptRoot 'Validation.psm1')   -Force
Import-Module (Join-Path $PSScriptRoot 'HexcieConfig.psm1') -Force

# ---------------------------------------------------------------------------
# Calling the GitHub CLI
# ---------------------------------------------------------------------------

function Assert-GhAuthenticated {
    # Verifies gh is installed and signed in. Never prints a token.
    Assert-Command -Name 'gh' -Hint 'Install the GitHub CLI from https://cli.github.com'
    $null = & gh auth status 2>&1
    if ($LASTEXITCODE -ne 0) { throw 'The GitHub CLI is not signed in. Run: gh auth login' }
}

function Assert-GhWritableText {
    # Refuses to send text that already lost characters on an earlier read.
    param([AllowEmptyString()][string]$Text, [string]$What = 'text')
    if ($Text -and $Text.Contains([char]0xFFFD)) {
        throw "Refusing to write $What to GitHub: it contains U+FFFD (a character was lost on an earlier read). Re-read the source as UTF-8 and try again."
    }
}

function Invoke-GhCli {
    # Runs gh with UTF-8 decoding of its output and returns stdout as one string.
    # Throws with gh's stderr when it exits non-zero.
    param(
        [Parameter(Mandatory)][string[]]$Arguments,
        [AllowEmptyString()][string]$InputText = ''
    )
    $savedOut = [Console]::OutputEncoding
    $savedPipe = $OutputEncoding
    $errFile = [System.IO.Path]::GetTempFileName()
    try {
        [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
        $OutputEncoding = [System.Text.UTF8Encoding]::new($false)
        if ($InputText) {
            $out = $InputText | & gh @Arguments 2> $errFile
        } else {
            $out = & gh @Arguments 2> $errFile
        }
        $code = $LASTEXITCODE
        $stderr = Get-Content -Raw -LiteralPath $errFile -ErrorAction SilentlyContinue
    } finally {
        [Console]::OutputEncoding = $savedOut
        $OutputEncoding = $savedPipe
        Remove-Item -LiteralPath $errFile -ErrorAction SilentlyContinue
    }
    if ($code -ne 0) {
        throw "gh $($Arguments[0..([Math]::Min(2, $Arguments.Count - 1))] -join ' ') failed (exit $code): $("$stderr".Trim())"
    }
    return (@($out) -join "`n")
}

function Invoke-GhApi {
    # One REST call. -Body is sent as JSON. Returns the parsed response, or $null
    # for an empty body (for example 204 No Content).
    param(
        [Parameter(Mandatory)][string]$Path,
        [ValidateSet('GET', 'POST', 'PATCH', 'PUT', 'DELETE')][string]$Method = 'GET',
        [object]$Body = $null
    )
    $ghArgs = @('api', '--method', $Method, '-H', 'Accept: application/vnd.github+json', $Path)
    $json = ''
    if ($null -ne $Body) {
        $json = $Body | ConvertTo-Json -Depth 20 -Compress
        Assert-GhWritableText -Text $json -What "the body of $Method $Path"
        $ghArgs += @('--input', '-')
    }
    Write-LogDebug "gh api $Method $Path"
    $raw = Invoke-GhCli -Arguments $ghArgs -InputText $json
    if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
    return ($raw | ConvertFrom-Json -Depth 50)
}

function Get-GhApiList {
    # Reads every page of a list endpoint (100 a page). -ItemsProperty names the
    # array inside an object response, for example 'check_runs'.
    param(
        [Parameter(Mandatory)][string]$Path,
        [string]$ItemsProperty = '',
        [int]$MaxPages = 50
    )
    $sep = if ($Path.Contains('?')) { '&' } else { '?' }
    $all = @()
    for ($page = 1; $page -le $MaxPages; $page++) {
        $resp = Invoke-GhApi -Path "$Path${sep}per_page=100&page=$page"
        $items = if ($ItemsProperty) { @($resp.$ItemsProperty) } else { @($resp) }
        $items = @($items | Where-Object { $null -ne $_ })
        $all += $items
        if ($items.Count -lt 100) { break }
    }
    return $all
}

function Invoke-GhGraphQL {
    # One GraphQL call. Returns the response's data, or throws on errors.
    param(
        [Parameter(Mandatory)][string]$Query,
        [hashtable]$Variables = @{}
    )
    $body = @{ query = $Query; variables = $Variables } | ConvertTo-Json -Depth 20 -Compress
    Assert-GhWritableText -Text $body -What 'a GraphQL request'
    $raw = Invoke-GhCli -Arguments @('api', 'graphql', '--input', '-') -InputText $body
    $resp = $raw | ConvertFrom-Json -Depth 50
    if ($resp.PSObject.Properties.Name -contains 'errors' -and $resp.errors) {
        throw "GitHub GraphQL error: $(($resp.errors | ForEach-Object { $_.message }) -join '; ')"
    }
    return $resp.data
}

# ---------------------------------------------------------------------------
# Repositories
# ---------------------------------------------------------------------------

function Resolve-GhRepository {
    # 'owner/name' for a config repository name or an explicit 'owner/name'.
    param([Parameter(Mandatory)][string]$Repo)
    if ($Repo -match '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$') { return $Repo }
    $entry = Get-HexcieRepository -Name $Repo
    if ($entry.host -ne 'github') {
        throw "Repository '$Repo' is hosted in Azure DevOps in the Hexcie config; use the tooling/ado scripts for it."
    }
    if (-not $entry.Contains('github') -or "$($entry.github)" -notmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$') {
        throw "Repository '$Repo' has host 'github' but no 'github': '<owner>/<name>' value in the Hexcie config."
    }
    return [string]$entry.github
}

# ---------------------------------------------------------------------------
# Pull requests
# ---------------------------------------------------------------------------

function Get-GhPullRequest {
    param([Parameter(Mandatory)][string]$Repository, [Parameter(Mandatory)][int]$Number)
    return (Invoke-GhApi -Path "repos/$Repository/pulls/$Number")
}

function New-GhPullRequest {
    # Opens a PR and returns it. The caller compares the body it reads back.
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][string]$Source,
        [Parameter(Mandatory)][string]$Target,
        [AllowEmptyString()][string]$Description = '',
        [switch]$Draft
    )
    $body = @{ title = $Title; head = $Source; base = $Target; body = $Description; draft = [bool]$Draft }
    return (Invoke-GhApi -Method POST -Path "repos/$Repository/pulls" -Body $body)
}

function Set-GhPullRequestBody {
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][int]$Number,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Description
    )
    return (Invoke-GhApi -Method PATCH -Path "repos/$Repository/pulls/$Number" -Body @{ body = $Description })
}

function Get-GhPullRequestReviews {
    param([Parameter(Mandatory)][string]$Repository, [Parameter(Mandatory)][int]$Number)
    return @(Get-GhApiList -Path "repos/$Repository/pulls/$Number/reviews")
}

function Get-GhCheckRuns {
    # Check runs (GitHub Actions jobs and other apps) and the combined commit
    # status for one commit.
    param([Parameter(Mandatory)][string]$Repository, [Parameter(Mandatory)][string]$Sha)
    $runs = @(Get-GhApiList -Path "repos/$Repository/commits/$Sha/check-runs" -ItemsProperty 'check_runs')
    $status = Invoke-GhApi -Path "repos/$Repository/commits/$Sha/status"
    return [PSCustomObject]@{ CheckRuns = $runs; Statuses = @($status.statuses); CombinedState = $status.state }
}

function Get-GhCheckSummary {
    # Pure: sorts check runs and commit statuses into passed, pending and failed.
    param(
        [AllowEmptyCollection()][object[]]$CheckRuns = @(),
        [AllowEmptyCollection()][object[]]$Statuses = @()
    )
    $ok = @('success', 'neutral', 'skipped')
    $passed = @(); $pending = @(); $failed = @()
    foreach ($r in @($CheckRuns | Where-Object { $null -ne $_ })) {
        $name = "$($r.name)"
        if ("$($r.status)" -ne 'completed') { $pending += $name }
        elseif ($ok -contains "$($r.conclusion)") { $passed += $name }
        else { $failed += "$name ($($r.conclusion))" }
    }
    foreach ($s in @($Statuses | Where-Object { $null -ne $_ })) {
        $name = "$($s.context)"
        switch ("$($s.state)") {
            'success' { $passed += $name }
            'pending' { $pending += $name }
            default   { $failed += "$name ($($s.state))" }
        }
    }
    return [PSCustomObject]@{ Passed = $passed; Pending = $pending; Failed = $failed }
}

function Test-GhPullRequestMergeGate {
    # Pure: the GitHub form of the [GLB-023] gate. Blocks on a closed or draft PR,
    # merge conflicts, branch protection (required reviews or checks), an
    # outstanding change request, and any pending or failed check.
    param(
        [Parameter(Mandatory)][object]$PullRequest,
        [AllowEmptyCollection()][object[]]$Reviews = @(),
        [AllowEmptyCollection()][object[]]$CheckRuns = @(),
        [AllowEmptyCollection()][object[]]$Statuses = @()
    )
    $blockers = @()
    if ("$($PullRequest.state)" -ne 'open') { $blockers += "PR is $($PullRequest.state)" }
    if ($PullRequest.draft) { $blockers += 'PR is a draft' }
    $mergedProp = $PullRequest.PSObject.Properties['merged']
    if ($mergedProp -and $mergedProp.Value) { $blockers += 'PR is already merged' }

    $mstate = "$($PullRequest.mergeable_state)"
    switch ($mstate) {
        'dirty'   { $blockers += 'merge conflicts with the base branch' }
        'blocked' { $blockers += 'branch protection blocks the merge (required reviews or required checks)' }
        'behind'  { $blockers += 'head branch is behind the base branch (branch protection requires it to be up to date)' }
        'unknown' { $blockers += 'GitHub has not computed mergeability yet; read the PR again' }
        ''        { $blockers += 'GitHub has not computed mergeability yet; read the PR again' }
    }

    $latest = @{}
    foreach ($rv in @($Reviews | Where-Object { $null -ne $_ })) {
        $login = "$($rv.user.login)"
        if ("$($rv.state)" -in @('APPROVED', 'CHANGES_REQUESTED', 'DISMISSED')) { $latest[$login] = "$($rv.state)" }
    }
    foreach ($login in $latest.Keys) {
        if ($latest[$login] -eq 'CHANGES_REQUESTED') { $blockers += "$login requested changes" }
    }

    $checks = Get-GhCheckSummary -CheckRuns $CheckRuns -Statuses $Statuses
    foreach ($p in $checks.Pending) { $blockers += "check still running: $p" }
    foreach ($f in $checks.Failed) { $blockers += "check failed: $f" }

    return [PSCustomObject]@{ Passed = ($blockers.Count -eq 0); Blockers = $blockers }
}

function Test-GhPullRequestTestPlanComplete {
    # Pure: the PR body has a '## Test plan' section with no unchecked '- [ ]' item.
    param([AllowEmptyString()][AllowNull()][string]$Description)
    if ([string]::IsNullOrWhiteSpace($Description) -or $Description -notmatch '(?im)^##\s+Test plan\s*$') {
        return [PSCustomObject]@{ Passed = $false; Blockers = @('PR description has no ## Test plan section') }
    }
    $blockers = @()
    if ($Description -match '(?is)(?:^|\r?\n)##\s+Test plan\s*\r?\n(.*?)(?=\r?\n##\s|\z)' -and -not [string]::IsNullOrWhiteSpace($Matches[1])) {
        $unchecked = [regex]::Matches($Matches[1], '(?m)^\s*-\s*\[\s*\]\s*')
        if ($unchecked.Count -gt 0) {
            $blockers += "Test plan has $($unchecked.Count) unchecked item(s) (- [ ] remaining; complete per [HND-033] before merge)"
        }
    } else {
        $blockers += 'Test plan section is empty (no checklist items under ## Test plan)'
    }
    return [PSCustomObject]@{ Passed = ($blockers.Count -eq 0); Blockers = $blockers }
}

function Merge-GhPullRequest {
    # Merges at the head SHA the gate was checked against, so a later push
    # cannot slip in. Returns GitHub's merge response.
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][int]$Number,
        [Parameter(Mandatory)][string]$HeadSha,
        [ValidateSet('squash', 'merge', 'rebase')][string]$Method = 'squash'
    )
    return (Invoke-GhApi -Method PUT -Path "repos/$Repository/pulls/$Number/merge" -Body @{ sha = $HeadSha; merge_method = $Method })
}

function Remove-GhBranch {
    param([Parameter(Mandatory)][string]$Repository, [Parameter(Mandatory)][string]$Branch)
    $null = Invoke-GhApi -Method DELETE -Path "repos/$Repository/git/refs/heads/$Branch"
}

# ---------------------------------------------------------------------------
# Review threads and comments
# ---------------------------------------------------------------------------

function ConvertTo-GhPullRequestThread {
    # Pure: groups inline review comments into threads (by in_reply_to_id) and
    # turns each conversation comment into a one-comment thread. -ThreadState
    # maps a thread's first comment id to @{ Id = <node id>; IsResolved = <bool> }.
    param(
        [AllowEmptyCollection()][object[]]$ReviewComments = @(),
        [AllowEmptyCollection()][object[]]$IssueComments = @(),
        [hashtable]$ThreadState = @{}
    )
    $threads = [ordered]@{}
    foreach ($c in @($ReviewComments | Where-Object { $null -ne $_ } | Sort-Object { [long]$_.id })) {
        $replyTo = $c.PSObject.Properties['in_reply_to_id']
        $rootId = if ($replyTo -and $replyTo.Value) { [long]$replyTo.Value } else { [long]$c.id }
        if (-not $threads.Contains($rootId)) {
            $state = $ThreadState[$rootId]
            $threads[$rootId] = [PSCustomObject]@{
                Id         = $rootId
                Kind       = 'review'
                Path       = "$($c.path)"
                Line       = $c.PSObject.Properties['line'] ? $c.line : $null
                NodeId     = if ($state) { $state.Id } else { $null }
                IsResolved = if ($state) { [bool]$state.IsResolved } else { $null }
                Comments   = [System.Collections.Generic.List[object]]::new()
            }
        }
        $threads[$rootId].Comments.Add([PSCustomObject]@{ Id = [long]$c.id; Author = "$($c.user.login)"; Body = "$($c.body)"; CreatedAt = "$($c.created_at)" })
    }
    $out = @($threads.Values)
    foreach ($c in @($IssueComments | Where-Object { $null -ne $_ })) {
        $list = [System.Collections.Generic.List[object]]::new()
        $list.Add([PSCustomObject]@{ Id = [long]$c.id; Author = "$($c.user.login)"; Body = "$($c.body)"; CreatedAt = "$($c.created_at)" })
        $out += [PSCustomObject]@{ Id = [long]$c.id; Kind = 'conversation'; Path = ''; Line = $null; NodeId = $null; IsResolved = $null; Comments = $list }
    }
    return $out
}

function Select-GhPullRequestThread {
    # Pure filter by the first comment's author login and body (wildcards).
    param(
        [AllowEmptyCollection()][object[]]$Thread = @(),
        [string]$AuthorLike = '',
        [string]$ContentLike = ''
    )
    $out = foreach ($t in @($Thread | Where-Object { $null -ne $_ })) {
        $first = if (@($t.Comments).Count -gt 0) { @($t.Comments)[0] } else { $null }
        if ($AuthorLike -and ($null -eq $first -or $first.Author -notlike $AuthorLike)) { continue }
        if ($ContentLike -and ($null -eq $first -or $first.Body -notlike $ContentLike)) { continue }
        $t
    }
    return @($out)
}

function Get-GhReviewThreadState {
    # First-comment id -> @{ Id; IsResolved } for every inline review thread.
    param([Parameter(Mandatory)][string]$Repository, [Parameter(Mandatory)][int]$Number)
    $owner, $name = $Repository.Split('/')
    $query = 'query($owner:String!,$name:String!,$number:Int!,$after:String){repository(owner:$owner,name:$name){pullRequest(number:$number){reviewThreads(first:100,after:$after){pageInfo{hasNextPage endCursor} nodes{id isResolved comments(first:1){nodes{databaseId}}}}}}}'
    $map = @{}
    $after = $null
    do {
        $data = Invoke-GhGraphQL -Query $query -Variables @{ owner = $owner; name = $name; number = $Number; after = $after }
        $rt = $data.repository.pullRequest.reviewThreads
        foreach ($n in @($rt.nodes)) {
            $first = @($n.comments.nodes) | Select-Object -First 1
            if ($first) { $map[[long]$first.databaseId] = @{ Id = $n.id; IsResolved = [bool]$n.isResolved } }
        }
        $after = $rt.pageInfo.endCursor
    } while ($rt.pageInfo.hasNextPage)
    return $map
}

function Get-GhPullRequestThreads {
    param([Parameter(Mandatory)][string]$Repository, [Parameter(Mandatory)][int]$Number)
    $review = @(Get-GhApiList -Path "repos/$Repository/pulls/$Number/comments")
    $issue = @(Get-GhApiList -Path "repos/$Repository/issues/$Number/comments")
    $state = @{}
    try { $state = Get-GhReviewThreadState -Repository $Repository -Number $Number }
    catch { Write-LogWarn "Could not read which review threads are resolved: $($_.Exception.Message)" }
    return (ConvertTo-GhPullRequestThread -ReviewComments $review -IssueComments $issue -ThreadState $state)
}

function Add-GhPullRequestComment {
    # A conversation comment on the PR. Returns the new comment.
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][int]$Number,
        [Parameter(Mandatory)][string]$Body
    )
    return (Invoke-GhApi -Method POST -Path "repos/$Repository/issues/$Number/comments" -Body @{ body = $Body })
}

function Add-GhReviewCommentReply {
    # A reply inside an inline review thread. -CommentId is any comment in it.
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][int]$Number,
        [Parameter(Mandatory)][long]$CommentId,
        [Parameter(Mandatory)][string]$Body
    )
    return (Invoke-GhApi -Method POST -Path "repos/$Repository/pulls/$Number/comments/$CommentId/replies" -Body @{ body = $Body })
}

function Set-GhReviewThreadResolved {
    param([Parameter(Mandatory)][string]$ThreadNodeId, [switch]$Unresolve)
    $mutation = if ($Unresolve) {
        'mutation($id:ID!){unresolveReviewThread(input:{threadId:$id}){thread{id isResolved}}}'
    } else {
        'mutation($id:ID!){resolveReviewThread(input:{threadId:$id}){thread{id isResolved}}}'
    }
    $data = Invoke-GhGraphQL -Query $mutation -Variables @{ id = $ThreadNodeId }
    $key = if ($Unresolve) { 'unresolveReviewThread' } else { 'resolveReviewThread' }
    return [bool]$data.$key.thread.isResolved
}

Export-ModuleMember -Function `
    Assert-GhAuthenticated, Assert-GhWritableText, Invoke-GhCli, Invoke-GhApi, Get-GhApiList, Invoke-GhGraphQL, `
    Resolve-GhRepository, `
    Get-GhPullRequest, New-GhPullRequest, Set-GhPullRequestBody, Get-GhPullRequestReviews, `
    Get-GhCheckRuns, Get-GhCheckSummary, Test-GhPullRequestMergeGate, Test-GhPullRequestTestPlanComplete, `
    Merge-GhPullRequest, Remove-GhBranch, `
    ConvertTo-GhPullRequestThread, Select-GhPullRequestThread, Get-GhReviewThreadState, Get-GhPullRequestThreads, `
    Add-GhPullRequestComment, Add-GhReviewCommentReply, Set-GhReviewThreadResolved

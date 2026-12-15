<#
.SYNOPSIS
    Safe Git operation helpers for Hexcie tooling.

.DESCRIPTION
    All helpers operate on the current working directory unless a -Path is given.
    Mutating helpers return $true on success and $false on failure (logging the
    error) so callers control exit behaviour.
#>

Set-StrictMode -Version Latest

# Import dependencies WITHOUT -Force: a nested -Force would unload the caller's
# copy of Logging and strip Write-Log* from the session scope.
Import-Module (Join-Path $PSScriptRoot 'Logging.psm1')

function Get-GitCurrentBranch {
    param([string]$Path = '.')
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $branch = git -C $Path rev-parse --abbrev-ref HEAD 2>$null
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    $branch = ($branch -join "`n")
    if ($code -ne 0 -or [string]::IsNullOrWhiteSpace($branch)) {
        throw "Could not determine the current branch for '$Path' (git rev-parse failed)."
    }
    return $branch.Trim()
}


function Test-GitDirty {
    # Returns $true if there are uncommitted (staged or unstaged) changes.
    param([string]$Path = '.')
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    git -C $Path diff --quiet
    $unstaged = $LASTEXITCODE
    git -C $Path diff --cached --quiet
    $staged = $LASTEXITCODE
    $ErrorActionPreference = $prev
    return ($unstaged -ne 0 -or $staged -ne 0)
}

function Invoke-GitStashIfDirty {
    # Stashes local changes if the working directory is dirty. <RepoName> is
    # used in the stash message only.
    param(
        [Parameter(Mandatory)][string]$RepoName,
        [string]$Path = '.'
    )
    if (Test-GitDirty -Path $Path) {
        $ts = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
        Write-LogWarn "${RepoName}: local changes detected - stashing"
        $prev = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        git -C $Path stash push -m "auto-stash $ts" | Out-Null
        $code = $LASTEXITCODE
        $ErrorActionPreference = $prev
        if ($code -ne 0) {
            Write-LogError "${RepoName}: failed to stash changes"
            return $false
        }
    }
    return $true
}

function Invoke-GitSafeCheckout {
    # Checks out <Branch>. No-op (success) if already on <Branch>.
    param(
        [Parameter(Mandatory)][string]$RepoName,
        [Parameter(Mandatory)][string]$Branch,
        [string]$Path = '.'
    )
    if ((Get-GitCurrentBranch -Path $Path) -eq $Branch) { return $true }
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    git -C $Path checkout $Branch | Out-Null
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($code -ne 0) {
        Write-LogError "${RepoName}: failed to checkout branch '$Branch'"
        return $false
    }
    return $true
}

function Invoke-GitFastForwardUpdate {
    # Fetches origin and fast-forward merges origin/<Branch>. Stops (returns
    # $false) if the merge would not be fast-forward.
    param(
        [Parameter(Mandatory)][string]$RepoName,
        [Parameter(Mandatory)][string]$Branch,
        [string]$Path = '.'
    )
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    git -C $Path fetch origin | Out-Null
    $fetchCode = $LASTEXITCODE
    if ($fetchCode -ne 0) {
        $ErrorActionPreference = $prev
        Write-LogError "${RepoName}: fetch failed"
        return $false
    }
    git -C $Path merge --ff-only "origin/$Branch" | Out-Null
    $mergeCode = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($mergeCode -ne 0) {
        Write-LogError "${RepoName}: fast-forward merge failed - local branch has diverged"
        return $false
    }
    return $true
}

$script:FullFetchRefspec = '+refs/heads/*:refs/remotes/origin/*'

function Invoke-GitClone {
    # Clones <Url> into <Dest> with <Branch> checked out. git writes progress to
    # stderr; it is suppressed so the console is not coloured red, and success is
    # detected purely via the exit code.
    #
    # By DEFAULT every branch is fetched and reachable. `--branch` alone selects
    # only what is CHECKED OUT; it is `--single-branch` that narrows
    # remote.origin.fetch to that one ref, and a clone written that way cannot
    # see any other branch without rewriting the refspec by hand afterwards.
    # That is a real cost: some repositories keep a placeholder default branch
    # while the code lives on another branch, and environment repositories often
    # deploy from a branch that is not the default. A single-branch clone of
    # either reports success and exit 0 while hiding most of the repository.
    #
    # -SingleBranch restores the narrow behaviour for the one case that genuinely
    # wants it: a throwaway probe clone that is read once and deleted, where
    # fetching every other branch's history would be pure cost.
    param(
        [Parameter(Mandatory, Position = 0)][string]$Url,
        [Parameter(Mandatory, Position = 1)][string]$Branch,
        [Parameter(Mandatory, Position = 2)][string]$Dest,
        [Parameter(Position = 3)][int]$Depth = 0,
        [switch]$SingleBranch
    )
    $cloneArgs = @('clone', '--branch', $Branch)
    if ($SingleBranch) {
        $cloneArgs += '--single-branch'
    } elseif ($Depth -gt 0) {
        # --depth implies --single-branch unless this is passed, which would
        # silently reintroduce the defect on every shallow clone.
        $cloneArgs += '--no-single-branch'
    }
    if ($Depth -gt 0) { $cloneArgs += @('--depth', "$Depth") }
    $cloneArgs += @($Url, $Dest)

    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    git @cloneArgs 2>$null
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev

    if ($code -ne 0) {
        Write-LogError "Clone failed: $Url -> $Dest"
        return $false
    }
    return $true
}

function Test-GitFetchesAllBranches {
    # $true when remote.origin.fetch covers every head (refs/heads/*), $false when
    # it is narrowed to specific branches, $null when the question is not
    # answerable - no origin, or not a repository at all.
    #
    # Three-valued on purpose, like the freshness helpers above: "cannot tell" must
    # not read as "narrow", or a status report would accuse healthy clones.
    param([string]$Path = '.')
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $out = (git -C $Path config --get-all remote.origin.fetch 2>$null)
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    # git config exits 1 when the key is absent; both that and a failure to read
    # the repo at all leave us without an answer.
    if ($code -ne 0) { return $null }
    # Outer @() is load-bearing: a pipeline yielding ONE value returns a scalar, and
    # .Count on it throws under Set-StrictMode.
    # A healthy clone has exactly one refspec, so that is the COMMON case here.
    $lines = @(@($out) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($lines.Count -eq 0) { return $null }
    foreach ($line in $lines) {
        if ($line -match 'refs/heads/\*') { return $true }
    }
    return $false
}

function Repair-GitFetchRefspec {
    # Widens a narrow remote.origin.fetch to the full refspec so every branch
    # becomes fetchable. Idempotent: a clone that is already wide is left
    # untouched and reported as such via the return value.
    #
    # Returns $true when nothing needed doing or the repair succeeded, $false when
    # the repair was attempted and failed. Setting the refspec only makes other
    # branches *fetchable* - the caller's next `git fetch` is what actually
    # retrieves them, which is why Update-Repos.ps1 repairs before it fetches.
    param(
        [Parameter(Mandatory)][string]$RepoName,
        [string]$Path = '.',
        [switch]$DryRun
    )
    $wide = Test-GitFetchesAllBranches -Path $Path
    # $null = not answerable (no origin). Nothing to widen, and inventing an
    # origin here would be a different operation than the one asked for.
    if ($null -eq $wide -or $wide) { return $true }

    if ($DryRun) {
        Write-LogDryRun "${RepoName}: git config remote.origin.fetch '$script:FullFetchRefspec' (clone can currently see only one branch)"
        return $true
    }

    Write-LogWarn "${RepoName}: clone fetches a single branch - widening remote.origin.fetch so every branch is reachable"
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    # --replace-all: a narrow clone has exactly one value, and plain `config` would
    # fail rather than overwrite it if a second were ever present.
    git -C $Path config --replace-all remote.origin.fetch $script:FullFetchRefspec | Out-Null
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($code -ne 0) {
        Write-LogError "${RepoName}: failed to widen remote.origin.fetch"
        return $false
    }
    return $true
}

function Get-GitUpstreamRef {
    # Returns the upstream ref for the current branch (e.g. 'origin/development'),
    # or $null when the branch has no upstream configured - a purely local branch.
    # Never throws; $null is an answer here, not an error.
    param([string]$Path = '.')
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $out = (git -C $Path rev-parse --abbrev-ref --symbolic-full-name '@{upstream}' 2>$null)
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($code -ne 0) { return $null }
    $line = (@($out) | Select-Object -First 1)
    if ([string]::IsNullOrWhiteSpace($line)) { return $null }
    return $line.Trim()
}

function Test-GitRemoteAccessible {
    # Lightweight, read-only reachability/credential probe: `git ls-remote <Url>`
    # against an arbitrary clone URL - no local repository required, unlike
    # Get-GitRemoteSha (which queries a named remote inside an already-existing
    # clone). This is the pre-flight check a clone loop runs once, up front:
    # a missing/expired Git credential (Git Credential Manager, PAT,
    # SSH) or an unreachable host fails identically for every subsequent clone
    # against the same remote, so probing here catches it ONCE with one clear,
    # actionable error - instead of surfacing it confusingly partway through a
    # multi-repo clone loop (some repos cloned, the rest failing one by one for
    # the same root cause).
    # Returns $true when the remote answered (reachable AND the caller's ambient
    # credentials were accepted), $false otherwise. Never throws - a failed
    # probe is exactly the case callers want to handle themselves (fail fast
    # with their own message), not an exception to catch.
    param(
        [Parameter(Mandatory)][string]$Url
    )
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    git ls-remote $Url HEAD 2>$null | Out-Null
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    return ($code -eq 0)
}

function Get-GitAheadBehind {
    # Returns "<ahead> <behind>" relative to origin/<Branch>, or "? ?" if it
    # cannot be determined.
    param(
        [Parameter(Mandatory)][string]$Branch,
        [string]$Path = '.'
    )
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $result = (git -C $Path rev-list --left-right --count "HEAD...origin/$Branch" 2>$null)
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($code -ne 0 -or -not $result) { return '? ?' }
    return ($result -replace "`t", ' ').Trim()
}

function Get-GitRemoteSha {
    # Returns the full SHA at <Remote>/<Branch> via ls-remote, or $null when the
    # remote is unreachable, unauthenticated, or has no such branch. Read-only:
    # ls-remote queries the remote and writes nothing - no refs, no objects, no
    # working tree. Never throws; callers decide what an unreachable remote means.
    param(
        [Parameter(Mandatory)][string]$Branch,
        [string]$Remote = 'origin',
        [string]$Path = '.'
    )
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $out = (git -C $Path ls-remote $Remote "refs/heads/$Branch" 2>$null)
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($code -ne 0) { return $null }
    # Output is "<sha>\t<ref>"; empty when the branch does not exist remotely.
    $line = @($out) | Select-Object -First 1
    if ([string]::IsNullOrWhiteSpace($line)) { return $null }
    return (($line -split "`t")[0]).Trim()
}

function Get-GitHeadSha {
    # Returns the commit SHA at HEAD for the repo at <Path>, or $null when it
    # cannot be read - a repo with no commits yet, a corrupt object database, or
    # a path that is not a repo at all. Never throws: $null means "unknown", and
    # callers must not read it as "unchanged" or "empty". -Short returns git's
    # abbreviated form (what the workspace generator stamps into artifacts).
    #
    # Single home for the "read a git SHA safely" dance (CONTRIBUTING.md:
    # reusable logic lives in shared/*.psm1). Native commands do not throw on
    # non-zero, and under Set-StrictMode a $null result makes .Trim() throw a
    # cryptic error - so exit code and emptiness are both checked here, once.
    param(
        [string]$Path = '.',
        [switch]$Short
    )
    $revArgs = @('-C', $Path, 'rev-parse')
    if ($Short) { $revArgs += '--short' }
    $revArgs += 'HEAD'
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $out = (git @revArgs 2>$null)
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($code -ne 0) { return $null }
    $line = (@($out) | Select-Object -First 1)
    if ([string]::IsNullOrWhiteSpace($line)) { return $null }
    return $line.Trim()
}

function Test-GitCommitPresent {
    # Returns $true if <Sha> resolves to a commit in the local object database.
    # Used to decide whether an ancestry or distance question is answerable
    # offline, rather than guessing and reporting a wrong number.
    param(
        [Parameter(Mandatory)][string]$Sha,
        [string]$Path = '.'
    )
    if ([string]::IsNullOrWhiteSpace($Sha)) { return $false }
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    git -C $Path cat-file -e "$Sha^{commit}" 2>$null
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    return ($code -eq 0)
}

function Get-GitCommitDistance {
    # Returns the number of commits in <From>..<To>, or $null when either end is
    # not present locally (ls-remote does not fetch objects, so the remote tip is
    # often unknown here). $null means "not answerable", never "zero".
    #
    # git itself is the presence oracle: `rev-list` exits 128 ("fatal: bad
    # revision") when either endpoint is absent or unresolvable, and 0 only when
    # both resolved - verified empirically against a scratch repo. Calling
    # Test-GitCommitPresent for each endpoint first would spawn two extra git
    # processes per call to re-derive an answer this one already carries; on
    # Windows, process creation is the dominant cost of this whole check.
    param(
        [Parameter(Mandatory)][string]$From,
        [Parameter(Mandatory)][string]$To,
        [string]$Path = '.'
    )
    if ([string]::IsNullOrWhiteSpace($From) -or [string]::IsNullOrWhiteSpace($To)) { return $null }
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $out = (git -C $Path rev-list --count "$From..$To" 2>$null)
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($code -ne 0) { return $null }
    $text = (@($out) | Select-Object -First 1)
    if ([string]::IsNullOrWhiteSpace($text)) { return $null }
    $text = $text.Trim()
    # Anything that is not a plain count is an unparsed answer, not a zero.
    if ($text -notmatch '^\d+$') { return $null }
    return [int]$text
}

function Test-GitIsAncestor {
    # Returns $true if <Ancestor> is an ancestor of <Descendant>, $false if it is
    # not, and $null when either commit is absent locally so the question cannot
    # be answered. Three-valued deliberately: "unknown" must not read as "no".
    #
    # The three values come straight from git's own exit code, which already
    # separates them: 0 = ancestor, 1 = not an ancestor, 128 = the revision could
    # not be resolved (absent object, ambiguous or malformed sha, not a commit) -
    # verified empirically for missing shas on both sides, a bogus short sha, and
    # a blob. Pre-checking each endpoint with Test-GitCommitPresent added two git
    # processes per call to reproduce a distinction merge-base makes for free.
    param(
        [Parameter(Mandatory)][string]$Ancestor,
        [Parameter(Mandatory)][string]$Descendant,
        [string]$Path = '.'
    )
    if ([string]::IsNullOrWhiteSpace($Ancestor) -or [string]::IsNullOrWhiteSpace($Descendant)) { return $null }
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    git -C $Path merge-base --is-ancestor $Ancestor $Descendant 2>$null
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    # 0 = is an ancestor, 1 = is not; anything else is an error, not an answer.
    if ($code -eq 0) { return $true }
    if ($code -eq 1) { return $false }
    return $null
}

#region Publishing a change (branch -> stage -> commit -> push)

# These four follow the module's existing convention for mutating helpers: log via
# Write-LogError and return $false so the caller decides whether to stop. They exist so
# the onboarding orchestrator can raise its Infrastructure and Policy pull requests
# without every generator script growing its own copy of the same git sequence.

function New-GitFeatureBranch {
    # Creates and checks out <Branch> from <BaseRef>. If the branch already exists
    # locally it is checked out as-is rather than recreated - a re-run after a partial
    # failure should land on the same branch, not fail or silently discard it.
    param(
        [Parameter(Mandatory)][string]$RepoName,
        [Parameter(Mandatory)][string]$Branch,
        [string]$BaseRef = 'origin/main',
        [string]$Path = '.'
    )
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    git -C $Path rev-parse --verify --quiet "refs/heads/$Branch" | Out-Null
    $exists = ($LASTEXITCODE -eq 0)
    if ($exists) {
        Write-LogWarn "${RepoName}: branch '$Branch' already exists locally - checking it out rather than recreating."
        git -C $Path checkout $Branch | Out-Null
    } else {
        git -C $Path checkout -b $Branch $BaseRef | Out-Null
    }
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($code -ne 0) {
        Write-LogError "${RepoName}: failed to create or checkout branch '$Branch' from '$BaseRef'"
        return $false
    }
    return $true
}

function Add-GitPath {
    # Stages <Paths> (repo-relative).
    param(
        [Parameter(Mandatory)][string]$RepoName,
        [Parameter(Mandatory)][string[]]$Paths,
        [string]$Path = '.'
    )
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    git -C $Path add -- @Paths | Out-Null
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($code -ne 0) {
        Write-LogError "${RepoName}: failed to stage $($Paths -join ', ')"
        return $false
    }
    return $true
}

function Test-GitHasStagedChanges {
    # $true when something is staged. Checked before committing so "nothing to commit"
    # is reported as the no-op it is, rather than surfacing as a failed git commit.
    param([string]$Path = '.')
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    git -C $Path diff --cached --quiet
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    return ($code -ne 0)
}

function New-GitCommit {
    # Commits the staged changes. The message is passed via a temp file, not -m: a
    # multi-line message on the command line hits the same cmd.exe quoting corruption
    # documented for az in shared/README.md.
    param(
        [Parameter(Mandatory)][string]$RepoName,
        [Parameter(Mandatory)][string]$Message,
        [string]$Path = '.'
    )
    $messageFile = [System.IO.Path]::GetTempFileName()
    try {
        [System.IO.File]::WriteAllText($messageFile, $Message, [System.Text.UTF8Encoding]::new($false))
        $prev = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        git -C $Path commit -F $messageFile | Out-Null
        $code = $LASTEXITCODE
        $ErrorActionPreference = $prev
        if ($code -ne 0) {
            Write-LogError "${RepoName}: git commit failed"
            return $false
        }
        return $true
    } finally {
        Remove-Item -LiteralPath $messageFile -Force -ErrorAction SilentlyContinue
    }
}

function Push-GitBranch {
    # Pushes <Branch> to origin and sets upstream.
    param(
        [Parameter(Mandatory)][string]$RepoName,
        [Parameter(Mandatory)][string]$Branch,
        [string]$Path = '.'
    )
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    git -C $Path push -u origin $Branch 2>&1 | Out-Null
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($code -ne 0) {
        Write-LogError "${RepoName}: failed to push branch '$Branch'"
        return $false
    }
    return $true
}

#endregion

Export-ModuleMember -Function Get-GitCurrentBranch, Test-GitDirty, Invoke-GitStashIfDirty, Invoke-GitSafeCheckout, Invoke-GitFastForwardUpdate, Invoke-GitClone, Test-GitFetchesAllBranches, Repair-GitFetchRefspec, Get-GitUpstreamRef, Test-GitRemoteAccessible, Get-GitAheadBehind, Get-GitRemoteSha, Get-GitHeadSha, Test-GitCommitPresent, Get-GitCommitDistance, Test-GitIsAncestor, `
    New-GitFeatureBranch, Add-GitPath, Test-GitHasStagedChanges, New-GitCommit, Push-GitBranch

<#
    Pester tests for the shared modules (shared/Logging.psm1, shared/Validation.psm1,
    shared/Git.psm1). Pester v5+ syntax; runs on PowerShell 7 (pwsh).
    Run:  Invoke-Pester -Path tests\Shared.Tests.ps1
#>

BeforeAll {
    $SharedDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'shared'
    Import-Module (Join-Path $SharedDir 'Logging.psm1')    -Force
    Import-Module (Join-Path $SharedDir 'Validation.psm1') -Force
    Import-Module (Join-Path $SharedDir 'Git.psm1')        -Force
}

Describe 'Logging' {
    It 'Write-LogInfo emits the level tag and the message' {
        $out = (Write-LogInfo 'hello world' 6>&1 | Out-String)
        $out | Should -Match '\[INFO'
        $out | Should -Match 'hello world'
    }
    It 'Write-LogWarn emits the WARN tag' {
        (Write-LogWarn 'careful' 6>&1 | Out-String) | Should -Match '\[WARN'
    }
    It 'Write-LogError emits the ERROR tag' {
        (Write-LogError 'broken' 6>&1 | Out-String) | Should -Match '\[ERROR'
    }
    It 'Write-LogDebug is suppressed at the default INFO level' {
        $env:LOG_LEVEL = 'INFO'
        (Write-LogDebug 'secret' 6>&1 | Out-String).Trim() | Should -Be ''
    }
    It 'Write-LogDebug is visible at the DEBUG level' {
        $env:LOG_LEVEL = 'DEBUG'
        (Write-LogDebug 'visible' 6>&1 | Out-String) | Should -Match 'visible'
        $env:LOG_LEVEL = 'INFO'
    }
    It 'Write-LogDryRun marks the line as a dry run' {
        (Write-LogDryRun 'rm -rf' 6>&1 | Out-String) | Should -Match '\[DRY-RUN\]'
    }
    It 'Write-LogStep emits the stage label' {
        (Write-LogStep 'Stage 1' 6>&1 | Out-String) | Should -Match 'Stage 1'
    }
}

Describe 'Validation' {
    It 'Assert-Command passes for git (always present in CI)' {
        { Assert-Command -Name 'git' } | Should -Not -Throw
    }
    It 'Assert-Command throws for a missing command' {
        { Assert-Command -Name 'definitely-not-a-real-command-xyz-abc' } | Should -Throw
    }
    It 'Assert-EnvVar passes when the variable is set' {
        $env:TEST_PRESENT_VAR = 'hello'
        { Assert-EnvVar -Name 'TEST_PRESENT_VAR' } | Should -Not -Throw
        Remove-Item Env:\TEST_PRESENT_VAR -ErrorAction SilentlyContinue
    }
    It 'Assert-EnvVar throws when the variable is unset' {
        Remove-Item Env:\TEST_ABSENT_VAR -ErrorAction SilentlyContinue
        { Assert-EnvVar -Name 'TEST_ABSENT_VAR' } | Should -Throw
    }
    It 'Assert-EnvVar throws when the variable is empty' {
        $env:TEST_EMPTY_VAR = ''
        { Assert-EnvVar -Name 'TEST_EMPTY_VAR' } | Should -Throw
        Remove-Item Env:\TEST_EMPTY_VAR -ErrorAction SilentlyContinue
    }
    It 'Assert-FileExists throws for a missing file' {
        { Assert-FileExists -Path 'X:\nonexistent\path\xyz.tmp' } | Should -Throw
    }
    It 'Assert-DirExists throws for a missing directory' {
        { Assert-DirExists -Path 'X:\nonexistent-dir-xyz' } | Should -Throw
    }
}

Describe 'Git' {
    BeforeAll {
        $script:tmpRepo = Join-Path ([System.IO.Path]::GetTempPath()) ("git-pester-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:tmpRepo -Force | Out-Null
        git -C $script:tmpRepo init --initial-branch=main 2>$null | Out-Null
        git -C $script:tmpRepo config user.email 'test@test.com' | Out-Null
        git -C $script:tmpRepo config user.name  'Test' | Out-Null
        Set-Content -Path (Join-Path $script:tmpRepo 'file.txt') -Value 'init'
        git -C $script:tmpRepo add . | Out-Null
        git -C $script:tmpRepo commit -m 'init' 2>$null | Out-Null
    }
    AfterAll {
        if (Test-Path $script:tmpRepo) { Remove-Item -Recurse -Force $script:tmpRepo }
    }

    It 'Get-GitCurrentBranch returns main' {
        Get-GitCurrentBranch -Path $script:tmpRepo | Should -Be 'main'
    }
    It 'Test-GitDirty is false on a clean repo' {
        Test-GitDirty -Path $script:tmpRepo | Should -BeFalse
    }
    It 'Test-GitDirty is true after an edit, and Invoke-GitStashIfDirty cleans it' {
        Add-Content -Path (Join-Path $script:tmpRepo 'file.txt') -Value 'change'
        Test-GitDirty -Path $script:tmpRepo | Should -BeTrue
        (Invoke-GitStashIfDirty -RepoName 'test-repo' -Path $script:tmpRepo) | Should -BeTrue
        Test-GitDirty -Path $script:tmpRepo | Should -BeFalse
    }
    It 'Invoke-GitSafeCheckout on the current branch succeeds' {
        (Invoke-GitSafeCheckout -RepoName 'test-repo' -Branch 'main' -Path $script:tmpRepo) | Should -BeTrue
    }
    It 'Get-GitCurrentBranch throws a controlled error on a non-git path' {
        $notARepo = Join-Path ([System.IO.Path]::GetTempPath()) ("not-a-repo-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $notARepo -Force | Out-Null
        try {
            { Get-GitCurrentBranch -Path $notARepo } | Should -Throw
        } finally {
            Remove-Item -Recurse -Force $notARepo -ErrorAction SilentlyContinue
        }
    }

    # --- Test-GitRemoteAccessible (pre-flight credential probe) -----
    # `git ls-remote` works against a plain local filesystem path exactly like a
    # remote URL, with no network and no credentials involved - so both the
    # success and failure path are fully deterministic here, per Part 1 #11
    # ("never make real API calls in tests").
    It 'returns $true for a reachable repo (URL form, no named remote required)' {
        Test-GitRemoteAccessible -Url $script:tmpRepo | Should -BeTrue
    }
    It 'returns $false, never throwing, for a nonexistent/unreachable URL' {
        $bogus = Join-Path ([System.IO.Path]::GetTempPath()) ("does-not-exist-" + [guid]::NewGuid().ToString('N'))
        { Test-GitRemoteAccessible -Url $bogus } | Should -Not -Throw
        Test-GitRemoteAccessible -Url $bogus | Should -BeFalse
    }
}

Describe 'Git - branch reachability (Invoke-GitClone, refspec inspect/repair)' {
    # Driven against a real local bare repo used as the origin: `git clone <path>`
    # behaves exactly as it does against a URL, so the clone path under test is the
    # real one with no network. The fixture reproduces a real hazard shape - a
    # default branch that is an empty placeholder while the content lives on
    # another branch - because that is precisely the case a --single-branch clone
    # hides.
    BeforeAll {
        $script:reachRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("git-reach-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:reachRoot -Force | Out-Null

        $script:bare = Join-Path $script:reachRoot 'origin.git'
        $seed = Join-Path $script:reachRoot 'seed'
        git init --bare --initial-branch=main $script:bare 2>$null | Out-Null
        git init --initial-branch=main $seed 2>$null | Out-Null
        git -C $seed config user.email 'test@example.invalid' | Out-Null
        git -C $seed config user.name  'Pester' | Out-Null

        # main: placeholder, README only.
        Set-Content -LiteralPath (Join-Path $seed 'README.md') -Value 'placeholder'
        git -C $seed add -A 2>$null | Out-Null
        git -C $seed commit -m 'placeholder readme' 2>$null | Out-Null

        # development: where the real content actually is.
        git -C $seed checkout -b development 2>$null | Out-Null
        Set-Content -LiteralPath (Join-Path $seed 'Service.cs') -Value 'the actual service'
        git -C $seed add -A 2>$null | Out-Null
        git -C $seed commit -m 'the actual service' 2>$null | Out-Null

        git -C $seed remote add origin $script:bare 2>$null | Out-Null
        git -C $seed push origin main development 2>$null | Out-Null

        # A scriptblock, not a top-level function: bare function definitions in a
        # *.Tests.ps1 were found not to be reliably callable from inside It under
        # Pester's separate discovery/run passes (see AdoScripts.Tests.ps1 header).
        $script:RemoteBranches = { param([string]$Path) @(git -C $Path branch -r 2>$null | ForEach-Object { $_.Trim() }) }
    }
    AfterAll {
        if (Test-Path $script:reachRoot) { Remove-Item -Recurse -Force $script:reachRoot -ErrorAction SilentlyContinue }
    }

    It 'clones with every branch reachable while checking out only -Branch' {
        $dest = Join-Path $script:reachRoot 'wide'
        Invoke-GitClone $script:bare 'main' $dest | Should -BeTrue

        # Checkout behaviour is unchanged: -Branch still decides what is checked out.
        Get-GitCurrentBranch -Path $dest | Should -Be 'main'
        # ...but the branch holding the real content is now reachable.
        (& $script:RemoteBranches $dest) | Should -Contain 'origin/development'
        Test-GitFetchesAllBranches -Path $dest | Should -BeTrue
    }

    It 'reproduces the defect under -SingleBranch: the other branch is unreachable' {
        $dest = Join-Path $script:reachRoot 'narrow'
        Invoke-GitClone $script:bare 'main' $dest -SingleBranch | Should -BeTrue

        (& $script:RemoteBranches $dest) | Should -Not -Contain 'origin/development'
        Test-GitFetchesAllBranches -Path $dest | Should -BeFalse
        # The clone still reports success and the checkout still looks fine - which
        # is exactly why the defect went unnoticed.
        Get-GitCurrentBranch -Path $dest | Should -Be 'main'
    }

    It 'Repair-GitFetchRefspec widens a narrow clone so a fetch reaches the other branch' {
        $dest = Join-Path $script:reachRoot 'repaired'
        Invoke-GitClone $script:bare 'main' $dest -SingleBranch | Should -BeTrue
        Test-GitFetchesAllBranches -Path $dest | Should -BeFalse

        Repair-GitFetchRefspec -RepoName 'fixture' -Path $dest 6>$null | Should -BeTrue
        Test-GitFetchesAllBranches -Path $dest | Should -BeTrue

        # Widening only makes branches fetchable; the fetch is what retrieves them.
        git -C $dest fetch origin 2>$null | Out-Null
        (& $script:RemoteBranches $dest) | Should -Contain 'origin/development'
    }

    It 'Repair-GitFetchRefspec is idempotent and leaves an already-wide clone alone' {
        $dest = Join-Path $script:reachRoot 'already-wide'
        Invoke-GitClone $script:bare 'main' $dest | Should -BeTrue
        $before = @(git -C $dest config --get-all remote.origin.fetch)

        Repair-GitFetchRefspec -RepoName 'fixture' -Path $dest 6>$null | Should -BeTrue
        Repair-GitFetchRefspec -RepoName 'fixture' -Path $dest 6>$null | Should -BeTrue

        @(git -C $dest config --get-all remote.origin.fetch) | Should -Be $before
    }

    It 'Repair-GitFetchRefspec -DryRun reports without changing the refspec' {
        $dest = Join-Path $script:reachRoot 'dryrun'
        Invoke-GitClone $script:bare 'main' $dest -SingleBranch | Should -BeTrue

        $out = (Repair-GitFetchRefspec -RepoName 'fixture' -Path $dest -DryRun 6>&1 | Out-String)
        $out | Should -Match '\[DRY-RUN\]'
        Test-GitFetchesAllBranches -Path $dest | Should -BeFalse
    }

    It 'a shallow clone is NOT silently narrowed (--depth implies --single-branch without the guard)' {
        # --depth is ignored for a plain local path, so the origin must be a file://
        # URL for git to actually honour it and apply its implicit --single-branch.
        $fileUrl = 'file:///' + ($script:bare -replace '\\', '/')
        $dest = Join-Path $script:reachRoot 'shallow'
        Invoke-GitClone $fileUrl 'main' $dest 1 | Should -BeTrue

        Test-GitFetchesAllBranches -Path $dest | Should -BeTrue
        (& $script:RemoteBranches $dest) | Should -Contain 'origin/development'
    }

    It 'Test-GitFetchesAllBranches returns $null - not $false - when there is nothing to ask' {
        # "Cannot tell" must never read as "narrow", or a status report accuses
        # healthy clones.
        $notARepo = Join-Path $script:reachRoot 'not-a-repo'
        New-Item -ItemType Directory -Path $notARepo -Force | Out-Null
        Test-GitFetchesAllBranches -Path $notARepo | Should -BeNullOrEmpty

        $noOrigin = Join-Path $script:reachRoot 'no-origin'
        git init --initial-branch=main $noOrigin 2>$null | Out-Null
        Test-GitFetchesAllBranches -Path $noOrigin | Should -BeNullOrEmpty
    }

    It 'Get-GitUpstreamRef distinguishes a tracked branch from a purely local one' {
        $dest = Join-Path $script:reachRoot 'upstream'
        Invoke-GitClone $script:bare 'main' $dest | Should -BeTrue
        Get-GitUpstreamRef -Path $dest | Should -Be 'origin/main'

        git -C $dest checkout -b 'local-only-work' 2>$null | Out-Null
        Get-GitUpstreamRef -Path $dest | Should -BeNullOrEmpty
    }
}

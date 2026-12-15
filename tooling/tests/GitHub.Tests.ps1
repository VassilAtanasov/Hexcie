#Requires -Version 7.0

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../shared/GitHub.psm1') -Force

    function New-TestPr {
        param([string]$State = 'open', [bool]$Draft = $false, [string]$MergeableState = 'clean')
        [PSCustomObject]@{ state = $State; draft = $Draft; merged = $false; mergeable_state = $MergeableState }
    }
    function New-Run {
        param([string]$Name, [string]$Status = 'completed', [string]$Conclusion = 'success')
        [PSCustomObject]@{ name = $Name; status = $Status; conclusion = $Conclusion }
    }
    function New-Review {
        param([string]$Login, [string]$State)
        [PSCustomObject]@{ user = [PSCustomObject]@{ login = $Login }; state = $State }
    }
}

Describe 'Test-GhPullRequestMergeGate' {
    It 'passes an open, clean PR with green checks' {
        $g = Test-GhPullRequestMergeGate -PullRequest (New-TestPr) -CheckRuns @((New-Run 'build'), (New-Run 'lint' -Conclusion 'skipped'))
        $g.Passed | Should -BeTrue
    }
    It 'blocks a draft' {
        (Test-GhPullRequestMergeGate -PullRequest (New-TestPr -Draft $true)).Blockers | Should -Contain 'PR is a draft'
    }
    It 'blocks a closed PR' {
        (Test-GhPullRequestMergeGate -PullRequest (New-TestPr -State 'closed')).Passed | Should -BeFalse
    }
    It 'blocks on <State>' -ForEach @(
        @{ State = 'dirty'; Like = '*conflicts*' }, @{ State = 'blocked'; Like = '*branch protection*' },
        @{ State = 'behind'; Like = '*behind*' }, @{ State = 'unknown'; Like = '*not computed*' }
    ) {
        (Test-GhPullRequestMergeGate -PullRequest (New-TestPr -MergeableState $State)).Blockers | Should -BeLike $Like
    }
    It 'passes an unstable PR whose checks are all green' {
        (Test-GhPullRequestMergeGate -PullRequest (New-TestPr -MergeableState 'unstable')).Passed | Should -BeTrue
    }
    It 'blocks a running or failed check' {
        $g = Test-GhPullRequestMergeGate -PullRequest (New-TestPr) -CheckRuns @((New-Run 'build' -Status 'in_progress' -Conclusion ''), (New-Run 'test' -Conclusion 'failure'))
        $g.Blockers | Should -Contain 'check still running: build'
        $g.Blockers | Should -Contain 'check failed: test (failure)'
    }
    It 'blocks a failed commit status' {
        $s = [PSCustomObject]@{ context = 'sonar'; state = 'failure' }
        (Test-GhPullRequestMergeGate -PullRequest (New-TestPr) -Statuses @($s)).Blockers | Should -Contain 'check failed: sonar (failure)'
    }
    It 'blocks an outstanding change request but not one later approved' {
        $r = @((New-Review 'ana' 'CHANGES_REQUESTED'), (New-Review 'ben' 'CHANGES_REQUESTED'), (New-Review 'ana' 'APPROVED'), (New-Review 'ana' 'COMMENTED'))
        $b = (Test-GhPullRequestMergeGate -PullRequest (New-TestPr) -Reviews $r).Blockers
        $b | Should -Contain 'ben requested changes'
        $b | Should -Not -Contain 'ana requested changes'
    }
}

Describe 'Test-GhPullRequestTestPlanComplete' {
    It 'needs a Test plan section' {
        (Test-GhPullRequestTestPlanComplete -Description "## Summary`nx").Passed | Should -BeFalse
    }
    It 'flags unchecked items' {
        (Test-GhPullRequestTestPlanComplete -Description "## Test plan`n- [x] a`n- [ ] b").Blockers | Should -BeLike '*1 unchecked*'
    }
    It 'passes when every item is checked' {
        (Test-GhPullRequestTestPlanComplete -Description "## Test plan`n- [x] a`n`n## Notes`n- [ ] not in plan").Passed | Should -BeTrue
    }
}

Describe 'ConvertTo-GhPullRequestThread and Select-GhPullRequestThread' {
    BeforeAll {
        $u = { param($l) [PSCustomObject]@{ login = $l } }
        $script:Review = @(
            [PSCustomObject]@{ id = 10; in_reply_to_id = $null; path = 'a.cs'; line = 5; user = (& $u 'sonarbot'); body = 'S1172 unused'; created_at = 't1' }
            [PSCustomObject]@{ id = 12; in_reply_to_id = 10; path = 'a.cs'; line = 5; user = (& $u 'dev'); body = 'fixed'; created_at = 't3' }
            [PSCustomObject]@{ id = 11; in_reply_to_id = $null; path = 'b.cs'; line = 9; user = (& $u 'dev'); body = 'question'; created_at = 't2' }
        )
        $script:Issue = @([PSCustomObject]@{ id = 20; user = (& $u 'dev'); body = 'review_record: PASS'; created_at = 't4' })
        $script:Threads = ConvertTo-GhPullRequestThread -ReviewComments $Review -IssueComments $Issue -ThreadState @{ [long]10 = @{ Id = 'PRRT_x'; IsResolved = $true } }
    }
    It 'groups replies under their first comment' {
        $t = $Threads | Where-Object Id -EQ 10
        @($t.Comments).Count | Should -Be 2
        $t.NodeId | Should -Be 'PRRT_x'
        $t.IsResolved | Should -BeTrue
    }
    It 'leaves resolution unknown when no state was read' {
        ($Threads | Where-Object Id -EQ 11).IsResolved | Should -BeNullOrEmpty
    }
    It 'turns a conversation comment into its own thread' {
        ($Threads | Where-Object Id -EQ 20).Kind | Should -Be 'conversation'
        @($Threads).Count | Should -Be 3
    }
    It 'filters by author and content' {
        @(Select-GhPullRequestThread -Thread $Threads -AuthorLike 'sonar*').Id | Should -Be @(10)
        @(Select-GhPullRequestThread -Thread $Threads -ContentLike 'review_record:*').Id | Should -Be @(20)
    }
}

Describe 'Resolve-GhRepository' {
    BeforeAll {
        $script:Cfg = Join-Path ([System.IO.Path]::GetTempPath()) ("hexcie-gh-" + [guid]::NewGuid().ToString('N') + '.json')
        @{ workspace = @{ repositories = @(
            @{ name = 'orders-api'; host = 'github'; github = 'example/orders-api' },
            @{ name = 'billing'; type = 'backend-service' },
            @{ name = 'broken'; host = 'github' }
        ) } } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $script:Cfg
        $env:HEXCIE_CONFIG = $script:Cfg
    }
    AfterAll { Remove-Item Env:\HEXCIE_CONFIG; Remove-Item -LiteralPath $script:Cfg -ErrorAction SilentlyContinue }

    It 'passes owner/name through' { Resolve-GhRepository -Repo 'acme/web' | Should -Be 'acme/web' }
    It 'maps a config name to owner/name' { Resolve-GhRepository -Repo 'orders-api' | Should -Be 'example/orders-api' }
    It 'refuses an Azure DevOps repository' { { Resolve-GhRepository -Repo 'billing' } | Should -Throw '*Azure DevOps*' }
    It 'refuses a GitHub entry without owner/name' { { Resolve-GhRepository -Repo 'broken' } | Should -Throw "*'github'*" }
    It 'refuses an unknown repository' { { Resolve-GhRepository -Repo 'nope' } | Should -Throw '*not listed*' }
}

Describe 'Assert-GhWritableText' {
    It 'refuses text with U+FFFD' { { Assert-GhWritableText -Text "a$([char]0xFFFD)b" } | Should -Throw '*U+FFFD*' }
    It 'accepts other text' { { Assert-GhWritableText -Text 'naïve — ok' } | Should -Not -Throw }
}

Describe 'github entry scripts' {
    It '<Name> parses and has a synopsis' -ForEach @(
        Get-ChildItem (Join-Path $PSScriptRoot '../github') -Filter *.ps1 | ForEach-Object { @{ Name = $_.Name; Path = $_.FullName } }
    ) {
        $errors = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$errors)
        $errors | Should -BeNullOrEmpty
        (Get-Help $Path).Synopsis | Should -Not -BeNullOrEmpty
    }
}

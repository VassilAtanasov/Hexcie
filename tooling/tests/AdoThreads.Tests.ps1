BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../shared/Ado.psm1') -Force
    $script:Threads = @(
        [pscustomobject]@{ id = 1; comments = @([pscustomobject]@{ content = 'review_record: PASS'; author = [pscustomobject]@{ uniqueName = 'reviewer@example.com' } }) }
        [pscustomobject]@{ id = 2; comments = @([pscustomobject]@{ content = 'Remove this unused variable'; author = [pscustomobject]@{ uniqueName = 'svc_analyzer@example.com' } }) }
        [pscustomobject]@{ id = 3; comments = @() }
    )
}

Describe 'Select-AdoPullRequestThread' {
    It 'keeps every thread with no filter' {
        @(Select-AdoPullRequestThread -Thread $script:Threads).Count | Should -Be 3
    }
    It 'filters by first-comment author' {
        (Select-AdoPullRequestThread -Thread $script:Threads -AuthorLike 'svc_analyzer*').id | Should -Be 2
    }
    It 'filters by first-comment content' {
        (Select-AdoPullRequestThread -Thread $script:Threads -ContentLike 'review_record:*').id | Should -Be 1
    }
    It 'never matches a thread with no comments when a filter is set' {
        @(Select-AdoPullRequestThread -Thread $script:Threads -ContentLike '*').id | Should -Not -Contain 3
    }
    It 'reads hashtable-shaped threads too' {
        $h = @{ id = 9; comments = @(@{ content = 'review_record: x'; author = @{ uniqueName = 'a' } }) }
        (Select-AdoPullRequestThread -Thread @($h) -ContentLike 'review_record:*').id | Should -Be 9
    }
}

Describe 'ado entry scripts' {
    It '<Name> parses and has a synopsis' -ForEach @(
        Get-ChildItem (Join-Path $PSScriptRoot '../ado') -Filter *.ps1 | ForEach-Object { @{ Name = $_.Name; Path = $_.FullName } }
    ) {
        $errors = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$errors)
        $errors | Should -BeNullOrEmpty
        (Get-Help $Path).Synopsis | Should -Not -BeNullOrEmpty
    }
}

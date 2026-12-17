#Requires -Version 7.0
# Checks the Agent Plugins 1.0 layout that VS Code and Copilot load.

BeforeAll {
    $script:Root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path

    function Get-FrontMatter {
        param([string]$Path)
        $text = Get-Content -Raw -LiteralPath $Path
        if ($text -notmatch '(?s)^---\n(.*?)\n---\n') { return $null }
        $block = $Matches[1]
        $result = @{ Raw = $block }
        foreach ($line in $block -split '\n') {
            if ($line -match '^([a-z-]+):\s*(.*)$') { $result[$Matches[1]] = $Matches[2].Trim('"') }
        }
        return $result
    }
}

Describe 'Plugin manifest' {
    It 'declares the Agent Plugins 1.0 schema and the name hexcie' {
        $m = Get-Content -Raw (Join-Path $Root 'plugin.json') | ConvertFrom-Json
        $m.'$schema' | Should -Be 'https://agent-plugins.org/schemas/1.0.0/plugin.schema.json'
        $m.name | Should -Be 'hexcie'
    }

    It 'matches both marketplace versions and the version displayed in the README' {
        $m = Get-Content -Raw (Join-Path $Root 'plugin.json') | ConvertFrom-Json
        $mp = Get-Content -Raw (Join-Path $Root '.claude-plugin/marketplace.json') | ConvertFrom-Json
        $entry = $mp.plugins | Where-Object name -EQ 'hexcie'
        $entry.source | Should -Be './'
        $mp.version | Should -Be $m.version
        $entry.version | Should -Be $m.version
        $readme = Get-Content -Raw (Join-Path $Root 'README.md')
        $readme | Should -Match ('(?m)^\*\*Plugin version: `{0}`\*\*' -f [regex]::Escape($m.version))
    }

    It 'has no Claude-format manifest that would change format detection' {
        Join-Path $Root '.claude-plugin/plugin.json' | Should -Not -Exist
    }
}

Describe 'Custom agents' {
    BeforeAll {
        $script:AgentFiles = Get-ChildItem (Join-Path $Root 'com.github.copilot/agents') -Filter '*.agent.md'
    }

    It 'ships Hexcie and six role agents' {
        $AgentFiles.Count | Should -Be 7
    }

    It '<_> has a name matching its file and a description' -ForEach @(
        'hexcie', 'architecture-agent', 'backend-software-agent', 'backend-quality-agent',
        'security-review-agent', 'data-engineer-agent', 'platform-engineer-agent'
    ) {
        $fm = Get-FrontMatter (Join-Path $Root "com.github.copilot/agents/$_.agent.md")
        $fm | Should -Not -BeNullOrEmpty
        $fm['name'] | Should -Be $_
        $fm['description'] | Should -Not -BeNullOrEmpty
    }

    It 'hides every role agent from the picker' {
        foreach ($f in $AgentFiles | Where-Object Name -NE 'hexcie.agent.md') {
            (Get-FrontMatter $f.FullName)['user-invocable'] | Should -Be 'false' -Because $f.Name
        }
    }

    It 'lets Hexcie call every role agent as a subagent' {
        $raw = (Get-FrontMatter (Join-Path $Root 'com.github.copilot/agents/hexcie.agent.md')).Raw
        foreach ($f in $AgentFiles | Where-Object Name -NE 'hexcie.agent.md') {
            $role = $f.Name -replace '\.agent\.md$', ''
            $raw | Should -Match "(?m)^\s+- $role$" -Because "hexcie.agent.md agents list should include $role"
        }
    }
}

Describe 'Skills' {
    It '<_> has a SKILL.md whose name matches its folder' -ForEach @('refine-pbi', 'build-pbi', 'review-db-pr') {
        $fm = Get-FrontMatter (Join-Path $Root "skills/$_/SKILL.md")
        $fm['name'] | Should -Be $_
        $_ | Should -Match '^[a-z0-9-]{1,64}$'
    }

    It 'uses PLUGIN_ROOT, not the Claude Code variable' {
        $hits = Get-ChildItem (Join-Path $Root 'skills'), (Join-Path $Root 'com.github.copilot') -Recurse -File |
            Select-String -Pattern 'CLAUDE_PLUGIN_ROOT' -SimpleMatch
        $hits | Should -BeNullOrEmpty
    }

    It 'points only at plugin files that exist' {
        $refs = Get-ChildItem (Join-Path $Root 'skills'), (Join-Path $Root 'com.github.copilot') -Recurse -Filter '*.md' |
            Select-String -Pattern '\$\{PLUGIN_ROOT\}/([A-Za-z0-9._/-]+)' -AllMatches |
            ForEach-Object { $_.Matches } | ForEach-Object { $_.Groups[1].Value.TrimEnd('.', ',', '/') } |
            Sort-Object -Unique
        $refs | Should -Not -BeNullOrEmpty
        foreach ($r in $refs) {
            Join-Path $Root $r | Should -Exist -Because "a skill or agent refers to `${PLUGIN_ROOT}/$r"
        }
    }
}

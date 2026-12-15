BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../shared/HexcieConfig.psm1') -Force
    $script:Dir = Join-Path ([System.IO.Path]::GetTempPath()) ("hexcie-cfg-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $script:Dir | Out-Null
    $script:Good = Join-Path $script:Dir 'good.json'
    @{ ado = @{ orgUrl = 'https://dev.azure.com/example'; project = 'Example'; areaPath = '<project>\<area>' } } |
        ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $script:Good
}
AfterAll { Remove-Item -Recurse -Force $script:Dir -ErrorAction SilentlyContinue }

Describe 'Get-HexcieConfigPath' {
    It 'prefers HEXCIE_CONFIG' {
        $env:HEXCIE_CONFIG = '/tmp/x.json'
        Get-HexcieConfigPath | Should -Be '/tmp/x.json'
        Remove-Item Env:\HEXCIE_CONFIG
    }
    It 'defaults to ~/.hexcie/config.json' {
        Remove-Item Env:\HEXCIE_CONFIG -ErrorAction SilentlyContinue
        Get-HexcieConfigPath | Should -Match '\.hexcie[\\/]config\.json$'
    }
}

Describe 'Get-HexcieConfigValue' {
    BeforeAll { $script:Cfg = Get-HexcieConfig -Path $script:Good }
    It 'reads a dotted key' {
        Get-HexcieConfigValue -Key 'ado.orgUrl' -Config $script:Cfg | Should -Be 'https://dev.azure.com/example'
    }
    It 'throws on a missing key' {
        { Get-HexcieConfigValue -Key 'ado.nothing' -Config $script:Cfg } | Should -Throw '*no value*'
    }
    It 'throws on a placeholder' {
        { Get-HexcieConfigValue -Key 'ado.areaPath' -Config $script:Cfg } | Should -Throw '*placeholder*'
    }
    It 'returns null for a missing optional key' {
        Get-HexcieConfigValue -Key 'ado.nothing' -Config $script:Cfg -Optional | Should -BeNullOrEmpty
    }
    It 'throws a clear error when the file is missing' {
        { Get-HexcieConfig -Path (Join-Path $script:Dir 'none.json') } | Should -Throw '*not found*'
    }
}

Describe 'Ado defaults come from config' {
    BeforeAll {
        $env:HEXCIE_CONFIG = $script:Good
        Import-Module (Join-Path $PSScriptRoot '../shared/Ado.psm1') -Force
    }
    AfterAll { Remove-Item Env:\HEXCIE_CONFIG -ErrorAction SilentlyContinue }
    It 'Get-AdoDefaultOrganization reads ado.orgUrl' {
        Get-AdoDefaultOrganization | Should -Be 'https://dev.azure.com/example'
    }
    It 'Get-AdoDefaultProject reads ado.project' {
        Get-AdoDefaultProject | Should -Be 'Example'
    }
    It 'Get-AdoScopeArgs falls back to config' {
        (Get-AdoScopeArgs) -join ' ' | Should -Be '--org https://dev.azure.com/example --project Example'
    }
}

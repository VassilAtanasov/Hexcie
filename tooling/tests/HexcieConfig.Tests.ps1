BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../shared/HexcieConfig.psm1') -Force
    $script:Dir = Join-Path ([System.IO.Path]::GetTempPath()) ("hexcie-cfg-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $script:Dir | Out-Null
    $script:Good = Join-Path $script:Dir 'good.json'
    @{ ado = @{ orgUrl = 'https://dev.azure.com/example'; project = 'Example'; areaPath = '<project>\<area>' } } |
        ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $script:Good

    $script:StandardsRepo = Join-Path $script:Dir 'standards'
    New-Item -ItemType Directory -Path $script:StandardsRepo | Out-Null
    & git -C $script:StandardsRepo init --quiet
    if ($LASTEXITCODE -ne 0) { throw 'Could not initialize the local standards test repository.' }
    & git -C $script:StandardsRepo config user.name 'Hexcie tests'
    if ($LASTEXITCODE -ne 0) { throw 'Could not configure the local standards test repository.' }
    & git -C $script:StandardsRepo config user.email 'hexcie-tests@example.invalid'
    if ($LASTEXITCODE -ne 0) { throw 'Could not configure the local standards test repository.' }

    $requiredFiles = @(
        '.github/copilot-instructions.md',
        'standards/backend/code-practices.md',
        'standards/backend/formatting.md',
        'standards/backend/naming-conventions.md',
        'standards/backend/testing-standards.md',
        'standards/project-structure.md',
        'standards/backend/azure-deployment.md'
    )
    foreach ($file in $requiredFiles) {
        $filePath = Join-Path $script:StandardsRepo $file
        New-Item -ItemType Directory -Path (Split-Path -Parent $filePath) -Force | Out-Null
        Set-Content -LiteralPath $filePath -Value "Pinned $file"
    }
    & git -C $script:StandardsRepo add --all
    if ($LASTEXITCODE -ne 0) { throw 'Could not stage the local standards test files.' }
    & git -C $script:StandardsRepo commit --quiet -m 'Add standards test fixtures'
    if ($LASTEXITCODE -ne 0) { throw 'Could not commit the local standards test files.' }
    $script:StandardsRevision = (& git -C $script:StandardsRepo rev-parse HEAD).Trim()
    if ($LASTEXITCODE -ne 0) { throw 'Could not read the local standards test revision.' }

    Set-Content -LiteralPath (Join-Path $script:StandardsRepo 'standards/backend/code-practices.md') -Value 'Updated standards'
    & git -C $script:StandardsRepo add --all
    if ($LASTEXITCODE -ne 0) { throw 'Could not stage the updated standards fixture.' }
    & git -C $script:StandardsRepo commit --quiet -m 'Update a standards document'
    if ($LASTEXITCODE -ne 0) { throw 'Could not commit the updated standards fixture.' }
    $script:UpdatedStandardsRevision = (& git -C $script:StandardsRepo rev-parse HEAD).Trim()
    if ($LASTEXITCODE -ne 0) { throw 'Could not read the updated standards revision.' }

    Remove-Item -LiteralPath (Join-Path $script:StandardsRepo 'standards/backend/testing-standards.md')
    & git -C $script:StandardsRepo add --all
    if ($LASTEXITCODE -ne 0) { throw 'Could not stage the incomplete standards fixture.' }
    & git -C $script:StandardsRepo commit --quiet -m 'Remove a required standards document'
    if ($LASTEXITCODE -ne 0) { throw 'Could not commit the incomplete standards fixture.' }
    $script:IncompleteStandardsRevision = (& git -C $script:StandardsRepo rev-parse HEAD).Trim()
    if ($LASTEXITCODE -ne 0) { throw 'Could not read the incomplete standards revision.' }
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

Describe 'Get-HexcieCodingStandardsProfile' {
    It 'preserves the optional profile on a configured repository' {
        $codingStandardsProfile = @{
            path = $script:StandardsRepo
            revision = $script:StandardsRevision
        }
        $config = @{
            workspace = @{
                repositories = @(
                    @{
                        name = 'Example'
                        host = 'ado'
                        codingStandards = $codingStandardsProfile
                    }
                )
            }
        }

        $repository = Get-HexcieRepository -Name 'Example' -Config $config

        $repository['codingStandards']['revision'] | Should -Be $script:StandardsRevision
    }

    It 'leaves repositories without an opt-in unchanged' {
        Get-HexcieCodingStandardsProfile -Repository @{ name = 'Example' } -RepositoryType 'backend-service' |
            Should -BeNullOrEmpty
    }

    It 'does not require a standards mapping for an unconfigured repository type' {
        Get-HexcieCodingStandardsProfile -Repository @{ name = 'Example' } -RepositoryType 'infrastructure' |
            Should -BeNullOrEmpty
    }

    It 'reads only the configured commit and returns applicable backend files' {
        $codingStandardsProfile = @{
            path = $script:StandardsRepo
            revision = $script:StandardsRevision
        }
        $repository = @{ name = 'Example'; codingStandards = $codingStandardsProfile }

        $standards = Get-HexcieCodingStandardsProfile -Repository $repository -RepositoryType 'backend-service'

        $standards.Revision | Should -Be $script:StandardsRevision
        $standards.Files.Count | Should -Be 6
        $standards.Files['standards/backend/code-practices.md'] | Should -Be "Pinned standards/backend/code-practices.md"
        $standards.Files.Contains('standards/backend/azure-deployment.md') | Should -BeFalse
    }

    It 'restores caller Git fetch settings after reading the pinned source' {
        $previousLazyFetch = [Environment]::GetEnvironmentVariable('GIT_NO_LAZY_FETCH', 'Process')
        $previousReplaceObjects = [Environment]::GetEnvironmentVariable('GIT_NO_REPLACE_OBJECTS', 'Process')
        try {
            [Environment]::SetEnvironmentVariable('GIT_NO_LAZY_FETCH', 'caller-value', 'Process')
            [Environment]::SetEnvironmentVariable('GIT_NO_REPLACE_OBJECTS', 'caller-value', 'Process')
            $repository = @{
                codingStandards = @{
                    path = $script:StandardsRepo
                    revision = $script:StandardsRevision
                }
            }

            Get-HexcieCodingStandardsProfile -Repository $repository -RepositoryType 'backend-service' | Out-Null

            [Environment]::GetEnvironmentVariable('GIT_NO_LAZY_FETCH', 'Process') |
                Should -Be 'caller-value'
            [Environment]::GetEnvironmentVariable('GIT_NO_REPLACE_OBJECTS', 'Process') |
                Should -Be 'caller-value'
        }
        finally {
            [Environment]::SetEnvironmentVariable('GIT_NO_LAZY_FETCH', $previousLazyFetch, 'Process')
            [Environment]::SetEnvironmentVariable('GIT_NO_REPLACE_OBJECTS', $previousReplaceObjects, 'Process')
        }
    }

    It 'loads deployment guidance only when requested' {
        $repository = @{
            codingStandards = @{
                path = $script:StandardsRepo
                revision = $script:StandardsRevision
            }
        }

        $standards = Get-HexcieCodingStandardsProfile -Repository $repository -RepositoryType 'worker-service' -IncludeDeployment

        $standards.Files['standards/backend/azure-deployment.md'] |
            Should -Be 'Pinned standards/backend/azure-deployment.md'
    }

    It 'rejects a missing local checkout' {
        $repository = @{
            codingStandards = @{
                path = (Join-Path $script:Dir 'missing')
                revision = $script:StandardsRevision
            }
        }

        { Get-HexcieCodingStandardsProfile -Repository $repository -RepositoryType 'backend-service' } |
            Should -Throw
    }

    It 'rejects a relative checkout path' {
        $repository = @{
            codingStandards = @{
                path = 'relative\standards'
                revision = $script:StandardsRevision
            }
        }

        { Get-HexcieCodingStandardsProfile -Repository $repository -RepositoryType 'backend-service' } |
            Should -Throw '*absolute path*'
    }

    It 'rejects an unpinned revision' {
        $repository = @{
            codingStandards = @{
                path = $script:StandardsRepo
                revision = 'main'
            }
        }

        { Get-HexcieCodingStandardsProfile -Repository $repository -RepositoryType 'backend-service' } |
            Should -Throw '*full 40-character commit SHA*'
    }

    It 'rejects a full commit SHA that is unavailable locally' {
        $repository = @{
            codingStandards = @{
                path = $script:StandardsRepo
                revision = 'ffffffffffffffffffffffffffffffffffffffff'
            }
        }

        { Get-HexcieCodingStandardsProfile -Repository $repository -RepositoryType 'backend-service' } |
            Should -Throw '*not available as a commit in the configured local checkout*'
    }

    It 'rejects a repository type without a backend standards mapping when opted in' {
        $repository = @{
            codingStandards = @{
                path = $script:StandardsRepo
                revision = $script:StandardsRevision
            }
        }

        { Get-HexcieCodingStandardsProfile -Repository $repository -RepositoryType 'infrastructure' } |
            Should -Throw '*no configured coding-standards profile mapping*'
    }

    It 'rejects a pinned commit missing a required document' {
        $repository = @{
            codingStandards = @{
                path = $script:StandardsRepo
                revision = $script:IncompleteStandardsRevision
            }
        }

        { Get-HexcieCodingStandardsProfile -Repository $repository -RepositoryType 'backend-service' } |
            Should -Throw "*missing required file 'standards/backend/testing-standards.md'*"
    }

    It 'writes a standalone snapshot without modifying the source checkout' {
        $repository = @{
            codingStandards = @{
                path = $script:StandardsRepo
                revision = $script:StandardsRevision
            }
        }
        $standards = Get-HexcieCodingStandardsProfile -Repository $repository -RepositoryType 'backend-service'
        $snapshot = Join-Path $script:Dir 'run/inputs/coding-standards.md'
        $statusBefore = @(& git -C $script:StandardsRepo status --porcelain)
        if ($LASTEXITCODE -ne 0) { throw 'Could not verify the standards source checkout.' }

        Write-HexcieCodingStandardsSnapshot -Standards $standards -Path $snapshot

        $content = Get-Content -LiteralPath $snapshot -Raw
        $content | Should -Match $script:StandardsRevision
        $content | Should -Match 'standards/backend/code-practices\.md'
        $content | Should -Match 'Pinned standards/backend/code-practices\.md'
        $status = @(& git -C $script:StandardsRepo status --porcelain)
        if ($LASTEXITCODE -ne 0) { throw 'Could not verify the standards source checkout.' }
        $status | Should -Be $statusBefore
        { Write-HexcieCodingStandardsSnapshot -Standards $standards -Path $snapshot } |
            Should -Throw '*already exists*'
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

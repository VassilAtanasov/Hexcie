<#
.SYNOPSIS
    Reads Hexcie's per-user configuration: the one place every company-specific
    value lives (Azure DevOps organization and project, reviewer groups, analyzer
    bot accounts, protected branches, repositories).

.DESCRIPTION
    The file is HEXCIE_CONFIG when set, else ~/.hexcie/config.json. It is never
    committed; config.example.json at the repository root shows its shape.
    Values are read at the time of use and never cached across calls, so an edit
    takes effect on the next call.
#>

Set-StrictMode -Version Latest

function Get-HexcieConfigPath {
    # The config file path: HEXCIE_CONFIG, else ~/.hexcie/config.json.
    if ($env:HEXCIE_CONFIG) { return $env:HEXCIE_CONFIG }
    return (Join-Path ([Environment]::GetFolderPath('UserProfile')) '.hexcie/config.json')
}

function Get-HexcieConfig {
    # The parsed config as nested hashtables. Throws when the file is missing or
    # is not JSON.
    param([string]$Path = (Get-HexcieConfigPath))
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Hexcie config not found at '$Path'. Copy config.example.json there (or set HEXCIE_CONFIG) and fill it in."
    }
    try {
        return (Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -AsHashtable -Depth 20)
    } catch {
        throw "Hexcie config at '$Path' is not valid JSON: $($_.Exception.Message)"
    }
}

function Get-HexcieConfigValue {
    # One value by dotted key, for example 'ado.orgUrl'. Throws when it is missing,
    # empty, or still an example placeholder such as '<organization>', unless
    # -Optional is given, in which case $null is returned.
    param(
        [Parameter(Mandatory)][string]$Key,
        [hashtable]$Config,
        [switch]$Optional
    )
    if (-not $Config) { $Config = Get-HexcieConfig }
    $node = $Config
    foreach ($part in $Key.Split('.')) {
        if ($node -is [System.Collections.IDictionary] -and $node.Contains($part)) {
            $node = $node[$part]
        } else {
            if ($Optional) { return $null }
            throw "Hexcie config has no value for '$Key'."
        }
    }
    $isPlaceholder = $false
    foreach ($v in @($node)) {
        if ($v -is [string] -and $v -match '<[^>]+>') { $isPlaceholder = $true }
    }
    if ($null -eq $node -or ($node -is [string] -and [string]::IsNullOrWhiteSpace($node)) -or $isPlaceholder) {
        if ($Optional) { return $null }
        throw "Hexcie config value '$Key' is empty or still a placeholder."
    }
    return $node
}

function Get-HexcieRepository {
    # One entry of workspace.repositories by name, as a hashtable. 'host' defaults
    # to 'ado'; a GitHub repository has host 'github' and github '<owner>/<name>'.
    param(
        [Parameter(Mandatory)][string]$Name,
        [hashtable]$Config
    )
    if (-not $Config) { $Config = Get-HexcieConfig }
    $repos = @(Get-HexcieConfigValue -Key 'workspace.repositories' -Config $Config)
    $entry = $repos | Where-Object { $_ -is [System.Collections.IDictionary] -and $_['name'] -eq $Name } | Select-Object -First 1
    if (-not $entry) { throw "Repository '$Name' is not listed in workspace.repositories in the Hexcie config." }
    $result = @{} + $entry
    if (-not $result.Contains('host') -or [string]::IsNullOrWhiteSpace("$($result['host'])")) { $result['host'] = 'ado' }
    $result['host'] = "$($result['host'])".ToLowerInvariant()
    if ($result['host'] -notin @('ado', 'github')) {
        throw "Repository '$Name' has host '$($result['host'])' in the Hexcie config; use 'ado' or 'github'."
    }
    return $result
}

function Get-HexcieCodingStandardsProfile {
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Repository,
        [Parameter(Mandatory)][string]$RepositoryType,
        [switch]$IncludeDeployment
    )

    if (-not $Repository.Contains('codingStandards')) { return $null }
    if ($RepositoryType -notin @('backend-service', 'worker-service', 'nuget-package')) {
        throw "Repository type '$RepositoryType' has no configured coding-standards profile mapping."
    }

    $codingStandardsProfile = $Repository['codingStandards']
    if ($codingStandardsProfile -isnot [System.Collections.IDictionary]) {
        throw "Repository codingStandards must define a local Git path and revision."
    }

    $path = $codingStandardsProfile['path']
    $revision = $codingStandardsProfile['revision']
    if ($path -isnot [string] -or [string]::IsNullOrWhiteSpace($path) -or $path -match '<[^>]+>') {
        throw "Repository codingStandards.path must be an absolute path to a local standards Git checkout."
    }
    if (-not [System.IO.Path]::IsPathFullyQualified($path)) {
        throw "Repository codingStandards.path must be an absolute path to a local standards Git checkout."
    }
    if ($revision -isnot [string] -or $revision -notmatch '^[0-9a-fA-F]{40}$') {
        throw "Repository codingStandards.revision must be a full 40-character commit SHA."
    }
    if (-not (Test-Path -LiteralPath $path -PathType Container)) {
        throw "Repository codingStandards.path must resolve to a local Git checkout."
    }

    $checkout = Resolve-Path -LiteralPath $path -ErrorAction Stop
    $previousLazyFetch = [Environment]::GetEnvironmentVariable('GIT_NO_LAZY_FETCH', 'Process')
    $previousReplaceObjects = [Environment]::GetEnvironmentVariable('GIT_NO_REPLACE_OBJECTS', 'Process')
    $revision = $revision.ToLowerInvariant()
    try {
        $env:GIT_NO_LAZY_FETCH = '1'
        $env:GIT_NO_REPLACE_OBJECTS = '1'
        $root = & git -C $checkout.Path rev-parse --show-toplevel 2>$null
        if ($LASTEXITCODE -ne 0 -or -not $root) {
            throw "Repository codingStandards.path does not point inside a local Git checkout."
        }
        $root = (Resolve-Path -LiteralPath $root -ErrorAction Stop).Path

        & git -C $root cat-file -e "$revision^{commit}" 2>$null
        if ($LASTEXITCODE -ne 0) {
            throw "Repository codingStandards.revision is not available as a commit in the configured local checkout."
        }

        $files = [ordered]@{
            '.github/copilot-instructions.md' = $null
            'standards/backend/code-practices.md' = $null
            'standards/backend/formatting.md' = $null
            'standards/backend/naming-conventions.md' = $null
            'standards/backend/testing-standards.md' = $null
            'standards/project-structure.md' = $null
        }
        if ($IncludeDeployment) {
            $files['standards/backend/azure-deployment.md'] = $null
        }

        foreach ($file in @($files.Keys)) {
            $content = & git -C $root show "${revision}:$file" 2>$null
            if ($LASTEXITCODE -ne 0) {
                throw "Repository coding standards at the configured revision are missing required file '$file'."
            }
            $files[$file] = $content -join [Environment]::NewLine
        }

        return [pscustomobject]@{
            Path = $root
            Revision = $revision
            RepositoryType = $RepositoryType
            Files = $files
        }
    }
    finally {
        [Environment]::SetEnvironmentVariable('GIT_NO_LAZY_FETCH', $previousLazyFetch, 'Process')
        [Environment]::SetEnvironmentVariable('GIT_NO_REPLACE_OBJECTS', $previousReplaceObjects, 'Process')
    }
}

function Write-HexcieCodingStandardsSnapshot {
    param(
        [Parameter(Mandatory)][pscustomobject]$Standards,
        [Parameter(Mandatory)][string]$Path
    )

    if (Test-Path -LiteralPath $Path) {
        throw "Coding-standards snapshot '$Path' already exists; do not replace a pinned snapshot."
    }

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("# Coding standards snapshot")
    $lines.Add("")
    $lines.Add("Repository type: $($Standards.RepositoryType)")
    $lines.Add("Source revision: $($Standards.Revision)")
    $lines.Add("Source checkout: $($Standards.Path)")
    foreach ($file in $Standards.Files.Keys) {
        $lines.Add("")
        $lines.Add("---")
        $lines.Add("")
        $lines.Add('## `' + $file + '`')
        $lines.Add("")
        $lines.Add($Standards.Files[$file])
    }

    $parent = Split-Path -Parent $Path
    if ($parent) {
        New-Item -ItemType Directory -Path $parent -Force -ErrorAction Stop | Out-Null
    }
    Set-Content -LiteralPath $Path -Value $lines.ToArray() -Encoding utf8NoBOM -ErrorAction Stop
}

Export-ModuleMember -Function Get-HexcieConfigPath, Get-HexcieConfig, Get-HexcieConfigValue, Get-HexcieRepository, Get-HexcieCodingStandardsProfile, Write-HexcieCodingStandardsSnapshot

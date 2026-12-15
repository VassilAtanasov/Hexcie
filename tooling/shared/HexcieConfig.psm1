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

Export-ModuleMember -Function Get-HexcieConfigPath, Get-HexcieConfig, Get-HexcieConfigValue, Get-HexcieRepository

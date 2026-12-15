#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Adds words or GUIDs to the leak-scan deny list as SHA-256 hashes.

.DESCRIPTION
    Reads the terms from the pipeline or -Term so they never appear in a commit.
    A word is matched whole after the scanner splits text on non-alphanumerics and
    camelCase, so add the single word (for example the company's short name), not
    a host name. A GUID is matched whole.

.EXAMPLE
    'contoso', 'contosohq' | ./tooling/hooks/Add-LeakScanTerm.ps1
#>
[CmdletBinding()]
param(
    [Parameter(ValueFromPipeline)][string[]]$Term
)
begin {
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Import-Module (Join-Path $PSScriptRoot 'LeakScan.psm1') -Force
    $denyFile = Join-Path $PSScriptRoot 'leakscan-deny.sha256'
    $existing = Read-LeakScanDenyList -Path $denyFile
    $added = 0
}
process {
    foreach ($t in @($Term)) {
        if ([string]::IsNullOrWhiteSpace($t)) { continue }
        $h = Get-LeakScanHash -Text $t.Trim()
        if ($existing.Add($h)) {
            Add-Content -LiteralPath $denyFile -Value $h
            $added++
        }
    }
}
end { Write-Output "Added $added term(s)." }

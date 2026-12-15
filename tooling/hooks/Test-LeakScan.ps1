#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Scans the repository's tracked files (or the staged ones) for leaks.

.DESCRIPTION
    Exit 0 when clean, 1 when anything is found. Prints file, line and kind,
    never the matched text. See LeakScan.psm1 for what is checked.

.PARAMETER Path
    Repository root. Default: the current directory.

.PARAMETER Staged
    Scan only files staged for commit (pre-commit hook mode).

.EXAMPLE
    ./tooling/hooks/Test-LeakScan.ps1
#>
[CmdletBinding()]
param(
    [string]$Path = '.',
    [switch]$Staged
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'LeakScan.psm1') -Force

$root = (Resolve-Path -LiteralPath $Path).Path
$denyFile = Join-Path $PSScriptRoot 'leakscan-deny.sha256'
$deny = Read-LeakScanDenyList -Path $denyFile

$files = if ($Staged) {
    git -C $root diff --cached --name-only --diff-filter=ACMR
} else {
    git -C $root ls-files
}
if ($LASTEXITCODE -ne 0) { throw "git could not list files in '$root'." }

$binary = '\.(png|jpe?g|gif|ico|zip|gz|tar|pdf|dll|exe|nupkg)$'
$total = 0
foreach ($rel in @($files)) {
    if (-not $rel -or $rel -match $binary) { continue }
    if ($rel -eq 'tooling/hooks/leakscan-deny.sha256') { continue }
    $full = Join-Path $root $rel
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
    $text = if ($Staged) { (git -C $root show ":$rel") -join "`n" } else { Get-Content -LiteralPath $full -Raw }
    if ($null -eq $text) { continue }
    foreach ($f in @(Find-LeakInText -Text $text -DenyHashes $deny)) {
        Write-Output ("{0}:{1}: {2}" -f $rel, $f.Line, $f.Kind)
        $total++
    }
}

if ($total -gt 0) {
    Write-Output "Leak scan: $total finding(s). Remove them, or end a fixture line with 'leakscan:allow'."
    exit 1
}
Write-Output 'Leak scan: clean.'
exit 0

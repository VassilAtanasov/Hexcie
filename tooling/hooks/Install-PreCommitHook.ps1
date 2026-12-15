#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Installs a git pre-commit hook that runs the leak scan on staged files.
#>
[CmdletBinding()]
param([string]$Path = '.')
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $Path).Path
$hookDir = Join-Path $root '.git/hooks'
if (-not (Test-Path -LiteralPath $hookDir)) { throw "Not a git repository: $root" }
$hook = Join-Path $hookDir 'pre-commit'
$body = @'
#!/bin/sh
exec pwsh -NoProfile -File "$(git rev-parse --show-toplevel)/tooling/hooks/Test-LeakScan.ps1" -Staged
'@
Set-Content -LiteralPath $hook -Value $body -NoNewline
if (-not $IsWindows) { chmod +x $hook }
Write-Output "Installed $hook"

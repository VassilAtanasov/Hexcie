<#
.SYNOPSIS
    Prerequisite and assertion helpers for Hexcie tooling.

.DESCRIPTION
    Each Assert-* function throws a terminating error on failure so callers
    (which run with $ErrorActionPreference = 'Stop', or their own try/catch)
    control exit behaviour. Assert-EnvVar checks presence only and NEVER prints
    the value, so it is safe for secrets such as AZURE_DEVOPS_EXT_PAT
    (policy rule GLB-040).

    The Assert-* verb is used deliberately for these assertion helpers even
    though it is not on the PowerShell approved-verb list; PSUseApprovedVerbs is
    excluded for the repo in PSScriptAnalyzerSettings.psd1 with that rationale.
#>

Set-StrictMode -Version Latest

# Import dependencies WITHOUT -Force: a nested -Force would unload the caller's
# copy of Logging and strip Write-Log* from the session scope.
Import-Module (Join-Path $PSScriptRoot 'Logging.psm1')

function Assert-Command {
    # Throws if <Name> is not found in PATH.
    param(
        [Parameter(Mandatory)][string]$Name,
        [string]$Hint = ''
    )
    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        $msg = "Required command not found: $Name"
        if ($Hint) { $msg += " (install hint: $Hint)" }
        throw $msg
    }
}

function Assert-EnvVar {
    # Throws if the named environment variable is unset or empty.
    # Never prints the value - safe for secrets.
    param(
        [Parameter(Mandatory)][string]$Name,
        [string]$Description = ''
    )
    $value = [Environment]::GetEnvironmentVariable($Name)
    if ([string]::IsNullOrEmpty($value)) {
        $desc = if ($Description) { $Description } else { $Name }
        throw "Required environment variable not set: $Name ($desc)"
    }
}

function Assert-FileExists {
    # Throws if the file does not exist.
    param(
        [Parameter(Mandatory)][string]$Path,
        [string]$Description = ''
    )
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        $desc = if ($Description) { $Description } else { $Path }
        throw "Required file not found: $desc ($Path)"
    }
}

function Assert-DirExists {
    # Throws if the directory does not exist.
    param(
        [Parameter(Mandatory)][string]$Path,
        [string]$Description = ''
    )
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        $desc = if ($Description) { $Description } else { $Path }
        throw "Required directory not found: $desc ($Path)"
    }
}

function Assert-CleanWorkdir {
    # Throws if the working directory has uncommitted (staged or unstaged) changes.
    param([string]$Path = '.')
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    git -C $Path diff --quiet
    $unstaged = $LASTEXITCODE
    git -C $Path diff --cached --quiet
    $staged = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($unstaged -ne 0 -or $staged -ne 0) {
        throw "Working directory has uncommitted changes: $Path"
    }
}

Export-ModuleMember -Function Assert-Command, Assert-EnvVar, Assert-FileExists, Assert-DirExists, Assert-CleanWorkdir

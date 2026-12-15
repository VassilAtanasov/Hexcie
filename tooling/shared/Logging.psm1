<#
.SYNOPSIS
    Structured console logging helpers for Hexcie tooling.

.DESCRIPTION
    Import from any script:

        Import-Module (Join-Path $SharedDir 'Logging.psm1') -Force

    Output goes through Write-Host so it is always visible in the console
    regardless of stdout/stderr redirection. Timestamps are UTC ISO-8601.
    LOG_LEVEL (DEBUG < INFO < WARN < ERROR, default INFO) controls the minimum
    severity printed.
#>

Set-StrictMode -Version Latest

$script:LogLevelOrder  = @{ DEBUG = 0; INFO = 1; WARN = 2; ERROR = 3 }
$script:LogLevelColors = @{ DEBUG = 'Gray'; INFO = 'Cyan'; WARN = 'Yellow'; ERROR = 'Red' }

function Get-EffectiveLogLevel {
    # Resolve effective level: LOG_LEVEL env var (if valid) else INFO.
    $envLevel = $env:LOG_LEVEL
    if ($envLevel -and $script:LogLevelOrder.ContainsKey($envLevel.ToUpper())) {
        return $envLevel.ToUpper()
    }
    return 'INFO'
}

function Write-LogLine {
    param(
        [Parameter(Mandatory)][ValidateSet('DEBUG', 'INFO', 'WARN', 'ERROR')][string]$Level,
        [string]$Message
    )
    if ($script:LogLevelOrder[$Level] -lt $script:LogLevelOrder[(Get-EffectiveLogLevel)]) { return }
    $ts = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    Write-Host "$ts [$($Level.PadRight(5))] $Message" -ForegroundColor $script:LogLevelColors[$Level]
}

function Write-LogDebug  { param([string]$Message) Write-LogLine -Level 'DEBUG' -Message $Message }
function Write-LogInfo   { param([string]$Message) Write-LogLine -Level 'INFO'  -Message $Message }
function Write-LogWarn   { param([string]$Message) Write-LogLine -Level 'WARN'  -Message $Message }
function Write-LogError  { param([string]$Message) Write-LogLine -Level 'ERROR' -Message $Message }

# Notice that a command would run but is suppressed (dry-run mode).
function Write-LogDryRun { param([string]$Message) Write-LogLine -Level 'INFO' -Message "[DRY-RUN] would run: $Message" }

# Prominent separator for stage boundaries.
function Write-LogStep   { param([string]$Message) Write-LogLine -Level 'INFO' -Message "==== $Message ====" }

Export-ModuleMember -Function Write-LogDebug, Write-LogInfo, Write-LogWarn, Write-LogError, Write-LogDryRun, Write-LogStep

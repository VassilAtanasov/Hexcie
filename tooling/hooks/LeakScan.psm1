<#
.SYNOPSIS
    Leak scan: refuses text that names a former employer, its hosts or ids, card
    numbers, or secret-shaped values.

.DESCRIPTION
    Hexcie was written from patterns learnt elsewhere. Nothing that identifies that
    source may land here. The denied words are kept only as SHA-256 hashes in
    leakscan-deny.sha256, so the list does not itself publish what it guards.
    Hashing short words is obfuscation, not secrecy: the repository stays private.

    A file is split into lower-case words on every non-alphanumeric character and
    on camelCase boundaries, so "ContosoAgents", "contoso.example.com" and
    "svc_contoso_bot" all yield the word "contoso". GUIDs are hashed whole.

    Three more checks need no list:
      - a run of 13 to 19 digits that passes the Luhn check (a card number);
      - a private key block, a GitHub or Azure DevOps token shape, an AWS key id;
      - an assignment of a literal to a name like password, secret or token.

    A line that must carry a match (a test fixture) ends with the marker
    'leakscan:allow' and is skipped.
#>

Set-StrictMode -Version Latest

$script:AllowMarker = 'leakscan:allow'
$script:GuidPattern = '\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\b'
$script:SecretPatterns = @(
    [pscustomobject]@{ Name = 'private-key'; Regex = '-----BEGIN (?:RSA |EC |OPENSSH |DSA )?PRIVATE KEY-----' }
    [pscustomobject]@{ Name = 'github-token'; Regex = '\b(?:ghp|gho|ghu|ghs|ghr|github_pat)_[A-Za-z0-9_]{20,}' }
    [pscustomobject]@{ Name = 'aws-key-id'; Regex = '\bAKIA[0-9A-Z]{16}\b' }
    [pscustomobject]@{ Name = 'azure-storage-key'; Regex = 'AccountKey=[A-Za-z0-9+/=]{40,}' }
    [pscustomobject]@{ Name = 'secret-assignment'; Regex = '(?i)\b(?:password|passwd|pwd|secret|client_secret|api_?key|access_?token|pat)\b\s*[:=]\s*[''"][^''"\s$<{]{8,}[''"]' }
)

function Get-LeakScanHash {
    # SHA-256 of the lower-case UTF-8 text, as lower-case hex.
    param([Parameter(Mandatory)][string]$Text)
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text.ToLowerInvariant())
    $hash = [System.Security.Cryptography.SHA256]::HashData($bytes)
    return ([System.Convert]::ToHexString($hash)).ToLowerInvariant()
}

function Get-LeakScanWord {
    # The words a line is checked by: split on non-alphanumerics and camelCase.
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Line)
    $spaced = [regex]::Replace($Line, '(?<=[a-z0-9])(?=[A-Z])', ' ')
    $words = [System.Collections.Generic.HashSet[string]]::new()
    foreach ($w in ($Line -split '[^A-Za-z0-9]+')) { if ($w.Length -ge 2) { [void]$words.Add($w.ToLowerInvariant()) } }
    foreach ($w in ($spaced -split '[^A-Za-z0-9]+')) { if ($w.Length -ge 2) { [void]$words.Add($w.ToLowerInvariant()) } }
    return @($words)
}

function Test-LuhnNumber {
    param([Parameter(Mandatory)][string]$Digits)
    $sum = 0
    $double = $false
    for ($i = $Digits.Length - 1; $i -ge 0; $i--) {
        $d = [int]::Parse($Digits[$i].ToString())
        if ($double) { $d *= 2; if ($d -gt 9) { $d -= 9 } }
        $sum += $d
        $double = -not $double
    }
    return ($sum % 10 -eq 0)
}

function Read-LeakScanDenyList {
    # The hash set from a deny file: one lower-case hex SHA-256 per line, '#' comments.
    param([Parameter(Mandatory)][string]$Path)
    $set = [System.Collections.Generic.HashSet[string]]::new()
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return , $set }
    foreach ($line in Get-Content -LiteralPath $Path) {
        $t = $line.Trim()
        if ($t -and -not $t.StartsWith('#')) { [void]$set.Add($t.ToLowerInvariant()) }
    }
    return , $set
}

function Find-LeakInText {
    # Findings for one text: Line, Kind ('denied-word', 'denied-guid', 'card-number', or a
    # secret pattern name). The matched value is never returned, only where and what kind.
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Text,
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.HashSet[string]]$DenyHashes
    )
    $findings = [System.Collections.Generic.List[object]]::new()
    $lines = $Text -split "`r?`n"
    for ($n = 0; $n -lt $lines.Count; $n++) {
        $line = $lines[$n]
        if ($line.Contains($script:AllowMarker)) { continue }
        foreach ($w in Get-LeakScanWord -Line $line) {
            if ($DenyHashes.Contains((Get-LeakScanHash -Text $w))) {
                $findings.Add([pscustomobject]@{ Line = $n + 1; Kind = 'denied-word' })
                break
            }
        }
        foreach ($m in [regex]::Matches($line, $script:GuidPattern)) {
            if ($DenyHashes.Contains((Get-LeakScanHash -Text $m.Value))) {
                $findings.Add([pscustomobject]@{ Line = $n + 1; Kind = 'denied-guid' })
            }
        }
        foreach ($m in [regex]::Matches($line, '(?<![0-9])[0-9]{13,19}(?![0-9])')) {
            if (Test-LuhnNumber -Digits $m.Value) {
                $findings.Add([pscustomobject]@{ Line = $n + 1; Kind = 'card-number' })
            }
        }
        foreach ($p in $script:SecretPatterns) {
            if ($line -match $p.Regex) { $findings.Add([pscustomobject]@{ Line = $n + 1; Kind = $p.Name }) }
        }
    }
    return $findings.ToArray()
}

Export-ModuleMember -Function Get-LeakScanHash, Get-LeakScanWord, Test-LuhnNumber, Read-LeakScanDenyList, Find-LeakInText

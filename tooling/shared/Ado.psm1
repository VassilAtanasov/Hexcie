<#
.SYNOPSIS
    Azure DevOps helpers for Hexcie, built on the Azure CLI.

.DESCRIPTION
    All Azure DevOps access goes through the Azure CLI (`az` + the `azure-devops`
    extension) using the host's current signed-in user (`az login`). No personal
    access token is read, stored or put on a command line.

      - work items:  az boards work-item relation add / show; create and field
                     updates are JSON-patch documents through az rest
                     (New-AdoWorkItem, Update-AdoWorkItem)
      - repos:       az repos ref create, az repos pr work-item add; PR create and
                     description through az rest (New-AdoPullRequest,
                     Set-AdoPullRequestDescription)
      - PR threads:  az devops invoke --area git --resource pullRequestThreads /
                     pullRequestThreadComments (create / reply / set status)

    Free text never reaches az as a raw command-line token or as an '@file' value:
    it travels inside JSON that is escaped to ASCII (Invoke-AdoRestJson, and the
    --in-file of Invoke-AdoDevOpsInvoke), and write responses are read from a file
    as UTF-8 rather than from az's stdout. See README.md in this folder.

    The organization and project come from the Hexcie config (ado.orgUrl,
    ado.project) at the time of each call and are overridable per call.

    Requirements: az CLI with the azure-devops extension, and a signed-in session
    (az login) whose user has access to the project. Call Assert-AdoAuthenticated
    to verify before issuing commands.
#>

Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'Logging.psm1')
Import-Module (Join-Path $PSScriptRoot 'Validation.psm1')
Import-Module (Join-Path $PSScriptRoot 'HexcieConfig.psm1')


# The Azure DevOps application id, used as `az rest --resource` so the CLI acquires
# an Azure DevOps token from the ambient `az login` session (Microsoft's documented
# resource id for Azure DevOps). Used by every `az rest` call, all of which go
# through Invoke-AdoRestJson.
$script:AdoAadResourceId = '499b84ac-1321-427f-aa17-267ca6975798'

# Resolved once by Get-AdoCliPython. Declared here because Set-StrictMode makes
# reading an unset script variable a terminating error, so the cache cannot be
# lazily created inside the function.
$script:AdoCliPython = $null
$script:AdoCliPythonResolved = $false

# Work-item fields the create tooling supplies itself (title param, ADO defaults on
# create, or area/iteration resolution). Excluded from caller-supply validation in
# Assert-AdoWorkItemRequiredFields.
$script:AdoWorkItemCreateAutoSuppliedReferenceNames = @(
    'System.Title',
    'System.State',
    'System.AreaId',
    'System.IterationId'
)

function Get-AdoDefaultOrganization {
    # The organization URL from the Hexcie config (ado.orgUrl), read at call time.
    return [string](Get-HexcieConfigValue -Key 'ado.orgUrl')
}

function Get-AdoDefaultProject {
    # The project name from the Hexcie config (ado.project), read at call time.
    return [string](Get-HexcieConfigValue -Key 'ado.project')
}

function Get-AdoWorkItemCreateAutoSuppliedField {
    # The reference names the create tooling supplies itself. Exported so a caller
    # that pre-computes "which required fields must I supply?" (once per type instead of once per
    # item) uses the same list
    # Assert-AdoWorkItemRequiredFields does, rather than a second copy of it that
    # can drift.
    return @($script:AdoWorkItemCreateAutoSuppliedReferenceNames)
}

function Get-AdoCliPython {
    # Path to the Azure CLI's OWN bundled python.exe, or $null when it cannot be
    # found. Resolved from the `az` launcher rather than PATH, so it can never pick
    # up an unrelated interpreter.
    #
    # This exists because of `az.cmd` itself:
    #
    #   "%~dp0\..\python.exe" -IBm azure.cli %*
    #
    # `-I` is python's ISOLATED mode, which implies `-E`: every PYTHON* environment
    # variable is discarded. That is why setting PYTHONUTF8 or PYTHONIOENCODING has
    # no effect whatsoever on `az` output - the launcher throws them away on every
    # invocation. Invoking the same module without `-I` is the only way to tell the
    # CLI to write UTF-8, and it is still the Azure CLI (same module, same auth,
    # same version), just not via the shim.
    if ($script:AdoCliPythonResolved) { return $script:AdoCliPython }
    $script:AdoCliPythonResolved = $true
    $launcher = (Get-Command az -ErrorAction SilentlyContinue)
    if (-not $launcher) { return $null }
    # .Source is empty when `az` has been shadowed by an alias, even though
    # .Definition then holds the real path - so reading only .Source silently gave
    # up the UTF-8 fast path on any host whose profile aliases az, losing the
    # silent-deletion fix with no signal. Alias resolution can chain, so follow it.
    $path = "$($launcher.Source)"
    $hops = 0
    while (-not $path -and $launcher.CommandType -eq 'Alias' -and $hops -lt 10) {
        $hops++
        $launcher = (Get-Command "$($launcher.Definition)" -ErrorAction SilentlyContinue)
        if (-not $launcher) { return $null }
        $path = "$($launcher.Source)"
        if (-not $path -and $launcher.CommandType -ne 'Alias') { return $null }
    }
    if (-not $path) { return $null }
    # az.cmd lives in <root>\wbin\, python.exe in <root>\.
    $candidate = Join-Path (Split-Path -Parent (Split-Path -Parent $path)) 'python.exe'
    if (Test-Path -LiteralPath $candidate -PathType Leaf) { $script:AdoCliPython = $candidate }
    return $script:AdoCliPython
}

function Invoke-AzCli {
    # Central az invocation point (also the single seam that tests mock).
    # Returns ONLY stdout, so callers can safely ConvertFrom-Json even when az
    # writes warnings/notices to stderr on success. Success/failure is decided
    # purely from the exit code (native commands do not throw on non-zero in
    # PowerShell). No secrets are ever passed here.
    #
    # ---- Why this function cares about text encoding -------------------------
    #
    # The Azure CLI does NOT write UTF-8 on Windows. With a non-tty stdout, python
    # falls back to the machine's ANSI code page (cp1252 here), so an em dash comes
    # out as the single byte 0x97 rather than E2 80 94. PowerShell then decodes
    # native stdout using [Console]::OutputEncoding, which is UTF-8 - and 0x97 is a
    # lone continuation byte, invalid UTF-8, so .NET substitutes U+FFFD.
    #
    # Measured on a work item, whose title contains an em dash:
    #   raw bytes from az        0x97          (cp1252 em dash, intact)
    #   after our UTF-8 decode   U+FFFD        (destroyed here, not by az)
    #
    # So the corruption was ours. Worse, the damaged value round-trips: nothing
    # stopped a read-modify-write caller writing U+FFFD back onto a work item.
    #
    # There is a second, nastier mode. When a character is not representable in
    # cp1252 at all (U+2003 EM SPACE, U+2192 RIGHTWARDS ARROW both occur on this
    # Feature), knack catches the UnicodeEncodeError and DISCARDS the characters -
    # exit code 0, no U+FFFD, no '?', just a shorter string. The only signal is a
    # warning on stderr, which this function used to swallow on success. Decoding
    # cannot recover that; only making the CLI emit UTF-8 in the first place can.
    #
    # Hence two paths, best first:
    #   1. the CLI's own python without -I, with PYTHONUTF8=1  -> real UTF-8, both
    #      modes fixed.
    #   2. plain `az`, decoded as the ANSI code page           -> mode 1 fixed,
    #      mode 2 still lossy, so the stderr warning is surfaced.
    #
    # ---- Per-call timing (ADO_CALL_TIMING_LOG) ------------------------------------
    #
    # When the ADO_CALL_TIMING_LOG environment variable names a file, every call appends
    # one JSON line to it: start (UTC), seconds, exit code and a summary of the command
    # (Get-AdoCallSummary - command words and ids only, never a body, header or file
    # path). ado/Invoke-WorkItemFieldBatch.ps1 sets it so its run log shows the duration
    # of every Azure DevOps call, including those a script it drives makes. An
    # environment variable rather than module state, because the scripts it drives
    # re-import this module with -Force, which would reset module state mid-run.
    param([Parameter(Mandatory)][string[]]$Arguments)

    $callStart = [DateTime]::UtcNow
    $callWatch = [System.Diagnostics.Stopwatch]::StartNew()
    $code = $null
    $errFile = [System.IO.Path]::GetTempFileName()
    $prevEap = $ErrorActionPreference
    $prevEncoding = [Console]::OutputEncoding
    # Dropping -I to let PYTHONUTF8 through also drops the -E and -s that -I implied,
    # so PYTHONPATH, PYTHONHOME and the user site-packages directory reach the
    # interpreter again - a developer machine with PYTHONPATH set could shadow azure,
    # knack or msal and make this path behave unlike az.cmd. Put that isolation back
    # deliberately: -s on the command line, and the two path variables neutralised for
    # the duration of the call. PYTHONUTF8 is the single PYTHON* variable we want
    # honoured, which is the only reason -I is gone at all.
    $isolatedVars = @('PYTHONUTF8', 'PYTHONPATH', 'PYTHONHOME')
    $prevEnv = @{}
    foreach ($varName in $isolatedVars) { $prevEnv[$varName] = [Environment]::GetEnvironmentVariable($varName) }
    $ErrorActionPreference = 'Continue'
    # pwsh 7.3+ can promote native stderr to a terminating error; disable that
    # locally so the exit code is the sole success signal.
    $PSNativeCommandUseErrorActionPreference = $false
    $python = Get-AdoCliPython
    try {
        if ($python) {
            $env:PYTHONUTF8 = '1'
            Remove-Item Env:PYTHONPATH -ErrorAction SilentlyContinue
            Remove-Item Env:PYTHONHOME -ErrorAction SilentlyContinue
            [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
            $stdout = & $python -sBm azure.cli @Arguments 2>$errFile
        } else {
            # Decode what az actually writes. GetEncoding on the ANSI code page is
            # the inverse of the transcode az performed, so 0x97 becomes U+2014
            # again instead of U+FFFD.
            [Console]::OutputEncoding = [System.Text.Encoding]::GetEncoding((Get-Culture).TextInfo.ANSICodePage)
            $stdout = & az @Arguments 2>$errFile
        }
        $code = $LASTEXITCODE
        $stderr = Get-Content -Raw -LiteralPath $errFile -ErrorAction SilentlyContinue
        if ($code -ne 0) {
            throw "az command failed (exit $code): az $($Arguments -join ' ')`n$stderr"
        }
        # Surfaced even though the call succeeded. This warning is the ONLY evidence
        # that characters were silently dropped from the payload; staying quiet here
        # is what let the loss go unnoticed.
        if ($stderr -and $stderr -match 'Unable to encode the output') {
            Write-LogWarn "az discarded characters it could not encode - the returned text is incomplete: az $($Arguments -join ' ')"
        }
        return ($stdout -join "`n")
    } finally {
        $ErrorActionPreference = $prevEap
        [Console]::OutputEncoding = $prevEncoding
        # $null means the variable was genuinely absent, which is not the same as an
        # empty string - restoring '' would leave a variable behind that was never there.
        foreach ($varName in $isolatedVars) {
            if ($null -eq $prevEnv[$varName]) { Remove-Item "Env:$varName" -ErrorAction SilentlyContinue }
            else { [Environment]::SetEnvironmentVariable($varName, $prevEnv[$varName]) }
        }
        Remove-Item -LiteralPath $errFile -Force -ErrorAction SilentlyContinue
        $callWatch.Stop()
        if ($env:ADO_CALL_TIMING_LOG) {
            Write-AdoCallTiming -Path $env:ADO_CALL_TIMING_LOG -Arguments $Arguments -Start $callStart `
                -Seconds $callWatch.Elapsed.TotalSeconds -ExitCode $code
        }
    }
}

function Get-AdoCallSummary {
    # A one-line summary of an az command for a timing log: the command words (up to
    # the first flag) and the values of the flags that identify what was called - ids,
    # the REST method and URL, the invoke area/resource/route. Every other flag's value
    # (a body or output file path, headers, a WIQL query, the org) is left out, so the
    # summary never carries free text. Private.
    param([AllowEmptyCollection()][string[]]$Arguments)
    $words = [System.Collections.Generic.List[string]]::new()
    $i = 0
    while ($i -lt $Arguments.Count -and -not "$($Arguments[$i])".StartsWith('--')) { $words.Add("$($Arguments[$i])"); $i++ }
    $kept = if ($words.Count -gt 0 -and $words[0] -eq 'rest') { @('--method', '--url') }
            else { @('--id', '--work-items', '--target-id', '--relation-type', '--area', '--resource', '--route-parameters', '--http-method') }
    for (; $i -lt $Arguments.Count; $i++) {
        $flag = "$($Arguments[$i])"
        if (-not $flag.StartsWith('--') -or $kept -notcontains $flag) { continue }
        $words.Add($flag)
        for ($j = $i + 1; $j -lt $Arguments.Count -and -not "$($Arguments[$j])".StartsWith('--'); $j++) { $words.Add("$($Arguments[$j])") }
    }
    return ($words -join ' ')
}

function Write-AdoCallTiming {
    # Appends one call's timing to the ADO_CALL_TIMING_LOG file as a JSON line. Never
    # fails the call it times: a log that cannot be written is reported and skipped.
    # Private.
    param(
        [Parameter(Mandatory)][string]$Path,
        [AllowEmptyCollection()][string[]]$Arguments,
        [Parameter(Mandatory)][DateTime]$Start,
        [Parameter(Mandatory)][double]$Seconds,
        [AllowNull()]$ExitCode
    )
    try {
        $line = [ordered]@{
            start   = $Start.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture)
            seconds = [Math]::Round($Seconds, 3)
            exit    = $ExitCode
            call    = (Get-AdoCallSummary -Arguments $Arguments)
        } | ConvertTo-Json -Compress -EscapeHandling EscapeNonAscii
        [System.IO.File]::AppendAllText($Path, "$line`n", [System.Text.UTF8Encoding]::new($false))
    } catch {
        Write-LogWarn "Could not append to ADO_CALL_TIMING_LOG ($Path): $($_.Exception.Message)"
    }
}

function New-AdoCliFileArg {
    # Returns the az CLI '@file' token for a free-text value (e.g. --description, or
    # a single --fields value passed as "key=@file"), bypassing PowerShell -> cmd.exe
    # (az.cmd) command-line argument parsing entirely. Fixes two confirmed defects when
    # az is invoked from a native Windows PowerShell host: multi-line values are silently
    # truncated at the first newline, and values with embedded double quotes are
    # word-split - both because `az` resolves to `az.cmd`, so PowerShell must spawn
    # `cmd.exe` as an intermediary (line-oriented, different quoting rules than native
    # PowerShell argument passing). Per Azure CLI's own documented '@file' convention
    # (bypasses shell interpretation entirely), this also matches upstream guidance for
    # this exact class of bug. Confirmed live that this
    # '@file' expansion also resolves inside a composite "field=@file" --fields token,
    # not only as a whole-argument value like --description.
    #
    # '@file' keeps a value off the command line, but az's loader still edits it: on
    # az 2.78.0 azure-cli-core reads it as UTF-8 and strips trailing line breaks
    # (rstrip(os.linesep)), and on the host of the 2026-09-30 report knack's loader
    # read it as cp1252 instead (UnicodeDecodeError on byte 0x8f). So it is no longer
    # used for free text: Invoke-AdoRestJson passes its ASCII-escaped JSON body this way,
    # which neither edit can change. Set-AdoWorkItemLink's -Comment is the one raw-text
    # value left on it, and no caller passes one.
    #
    # Written via .NET directly (not a PowerShell cmdlet) so the no-BOM UTF-8 encoding
    # is identical on Windows PowerShell 5.1 and pwsh 7+. Caller must delete the
    # returned .Path (e.g. in a `finally` block) once the az call completes.
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Value)
    $path = [System.IO.Path]::GetTempFileName()
    [System.IO.File]::WriteAllText($path, $Value, [System.Text.UTF8Encoding]::new($false))
    return [pscustomobject]@{ Arg = "@$path"; Path = $path }
}

function Get-AdoScopeArgs {
    # Common --org/--project args. Empty values fall back to the Hexcie config
    # (ado.orgUrl, ado.project).
    param([string]$Organization, [string]$Project)
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    $projVal = if ($Project) { $Project } else { (Get-AdoDefaultProject) }
    return @('--org', $orgVal, '--project', $projVal)
}

function Assert-AdoAuthenticated {
    # Verifies az, the azure-devops extension, and a logged-in current user.
    # Never handles or prints any secret (auth is the ambient az session).
    Assert-Command -Name 'az' -Hint 'Install the Azure CLI from https://aka.ms/azure-cli'
    $extensions = (Invoke-AzCli @('extension', 'list', '--output', 'json') | ConvertFrom-Json)
    if (-not ($extensions | Where-Object { $_.name -eq 'azure-devops' })) {
        throw "The 'azure-devops' az extension is not installed. Run: az extension add --name azure-devops"
    }
    try {
        $account = (Invoke-AzCli @('account', 'show', '--output', 'json') | ConvertFrom-Json)
    } catch {
        throw "Not logged in to Azure CLI. Run: az login"
    }
    Write-LogDebug "Azure CLI authenticated as: $($account.user.name)"
}

function Get-AdoRepositoryId {
    # Returns the ADO repository GUID for <RepositoryName>.
    param(
        [Parameter(Mandatory)][string]$RepositoryName,
        [string]$Organization = '',
        [string]$Project = ''
    )
    $azArgs = @('repos', 'show', '--repository', $RepositoryName) + (Get-AdoScopeArgs -Organization $Organization -Project $Project) + @('--output', 'json')
    $repo = Invoke-AzCli $azArgs | ConvertFrom-Json
    return $repo.id
}

function Get-AdoWorkItemTypeRequiredFields {
    # Returns the alwaysRequired fieldInstances for a work-item type, resolved live
    # from the process template.
    #
    # A customised Scrum process's workItemTypes payload's `transitions` map has an
    # empty-string key (the process template's unlabeled from-state transition,
    # seen live) - ConvertFrom-Json rejects ANY empty
    # property name outright ("... only supported using the -AsHashTable switch"),
    # even though the only fields this function reads (`fieldInstances`) are
    # unaffected. Invoke-AdoDevOpsInvoke retries with -AsHashtable on exactly that
    # failure so this (and every other caller of that function) is unaffected by a
    # part of the payload it does not use.
    param(
        [Parameter(Mandatory)][string]$Type,
        [string]$Organization = '',
        [string]$Project = ''
    )
    $projVal = if ($Project) { $Project } else { (Get-AdoDefaultProject) }
    $route = @("project=$projVal", "type=$Type")
    $witType = Invoke-AdoDevOpsInvoke -Area 'wit' -Resource 'workItemTypes' -RouteParameters $route -HttpMethod 'GET' -Organization $Organization
    $fieldInstances = ConvertTo-AdoArray (Get-AdoPropertyValue -Object $witType -Name 'fieldInstances')
    $required = @($fieldInstances | Where-Object { (Get-AdoPropertyValue -Object $_ -Name 'alwaysRequired') -eq $true })
    # Same unrolling hazard as ConvertTo-AdoArray: if $required ends up a single
    # element that is itself a Hashtable (the -AsHashtable fallback shape), a plain
    # `return`/pipeline output re-enumerates that one dictionary's own entries
    # instead of yielding it as the single array element it is - -NoEnumerate stops
    # that at this function boundary too.
    Write-Output -NoEnumerate -InputObject $required
}

function Get-AdoWorkItemTypeFields {
    # Every field on a work-item type, with its allowedValues, in one call: the list
    # form of wit/workItemTypesField (no field= route parameter) given
    # $expand=allowedValues. Measured live 2026-09-28 on a customised Scrum process: the same
    # field set as wit/workItemTypes' fieldInstances, with identical alwaysRequired and
    # defaultValue, on PBI, Epic, Feature, Task and Bug.
    #
    # allowedValues is NOT a closed list, and this payload does not say when it is one.
    # It mixes restricted values with suggested ones: four custom picklists on PBI are
    # isPicklistSuggested (custom component, release and change-type lists), and Integration Build suggests '<None>'. Meanwhile
    # Value Area, which ADO does enforce, reports isPicklist false. So never reject a
    # caller's value for being absent from this list - that would refuse values ADO
    # accepts. Resolve-AdoFieldValueRejection is the one place the list is safe to use:
    # after ADO has already refused the value.
    param(
        [Parameter(Mandatory)][string]$Type,
        [string]$Organization = '',
        [string]$Project = ''
    )
    $projVal = if ($Project) { $Project } else { (Get-AdoDefaultProject) }
    $invokeArgs = @{
        Area            = 'wit'
        Resource        = 'workItemTypesField'
        RouteParameters = @("project=$projVal", "type=$Type")
        QueryParameters = @('$expand=allowedValues')
        HttpMethod      = 'GET'
        Organization    = $Organization
    }
    $response = Invoke-AdoDevOpsInvoke @invokeArgs
    $fields = ConvertTo-AdoArray (Get-AdoPropertyValue -Object $response -Name 'value')
    Write-Output -NoEnumerate -InputObject $fields
}

function Resolve-AdoFieldValueRejection {
    # Turns ADO's refusal of a field value into an error the caller can act on.
    # Returns $null when -Message is not that refusal, so the caller rethrows unchanged.
    #
    # After the fact, not before, on purpose. A pre-create check against allowedValues
    # would reject values ADO accepts (see Get-AdoWorkItemTypeFields). Once ADO has
    # refused a value, the list is exactly what the caller needs, and the create has
    # made nothing: ADO refuses the whole request.
    #
    # On 2026-08-20 an Epic create passed Value Area 'Data' from guidance written before
    # the business-line values (Acquiring, Crypto, Data, ...) moved off Value Area. On a
    # Product Backlog Item they now live on their own field, P&L (Custom.PnL), so a value
    # refused here but allowed on another field of the same type is named as such. The
    # hint is same-type only: measured 2026-09-28, P&L is on PBI and on no Epic, Feature
    # or Bug, so for the Epic that started this the answer is just the allowed list.
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Message,
        [Parameter(Mandatory)][string]$Type,
        [AllowNull()]$FieldDefinition = $null,
        [string]$Organization = '',
        [string]$Project = ''
    )
    # The form az prints, observed 2026-07-24 ('Business') and 2026-08-20 ('Data').
    $refusal = [regex]::Match($Message, "The field '(?<field>[^']+)' contains the value '(?<value>[^']*)' that is not in the list of supported values")
    if (-not $refusal.Success) { return $null }
    $fieldName = $refusal.Groups['field'].Value
    $value = $refusal.Groups['value'].Value

    $definitions = if ($null -ne $FieldDefinition) {
        @($FieldDefinition)
    } else {
        Get-AdoWorkItemTypeFields -Type $Type -Organization $Organization -Project $Project
    }
    # ADO names the field by its display name; match the reference name too in case
    # that ever changes.
    $refused = @($definitions | Where-Object { $_.name -eq $fieldName -or $_.referenceName -eq $fieldName }) | Select-Object -First 1
    if ($null -eq $refused) { return $null }
    $allowed = @(ConvertTo-AdoArray (Get-AdoPropertyValue -Object $refused -Name 'allowedValues'))

    $lines = @("Azure DevOps refused '$value' for $($refused.name) ($($refused.referenceName)) on $Type.")
    if ($allowed.Count -gt 0) { $lines += "Allowed values: $($allowed -join ', ')." }
    $caseVariant = @($allowed | Where-Object { $_ -ieq $value -and $_ -cne $value }) | Select-Object -First 1
    if ($caseVariant) { $lines += "Did you mean '$caseVariant'?" }
    foreach ($other in $definitions) {
        if ($other.referenceName -eq $refused.referenceName) { continue }
        $otherAllowed = @(ConvertTo-AdoArray (Get-AdoPropertyValue -Object $other -Name 'allowedValues'))
        if ($otherAllowed -contains $value) {
            $lines += "'$value' is an allowed value of $($other.name) ($($other.referenceName)) on $Type - did you mean to set that field?"
        }
    }
    return ($lines -join ' ')
}

function Get-AdoPropertyValue {
    # Reads a named property off either a PSCustomObject (default ConvertFrom-Json
    # shape) or a Hashtable/OrderedDictionary (the -AsHashtable fallback shape from
    # Invoke-AdoDevOpsInvoke), so callers do not need to know which parse path
    # produced a given response. Returns $null if absent on either shape.
    param(
        [Parameter(Mandatory)][AllowNull()]$Object,
        [Parameter(Mandatory)][string]$Name
    )
    if ($null -eq $Object) { return $null }
    if ($Object -is [System.Collections.IDictionary]) {
        if ($Object.Contains($Name)) { return $Object[$Name] }
        return $null
    }
    $prop = $Object.PSObject.Properties[$Name]
    if ($null -ne $prop) { return $prop.Value }
    return $null
}

function ConvertTo-AdoArray {
    # Wraps a value in an array WITHOUT enumerating it, when the value is itself
    # something PowerShell's `@()`/pipe would otherwise flatten instead of treating
    # as one item: a Hashtable/OrderedDictionary (IDictionary is IEnumerable - `|`
    # or a bare `@()` iterates its key/value pairs, not the dictionary as a whole)
    # or a PSCustomObject with no natural array identity. This is the -AsHashtable
    # counterpart to the existing "wrap ConvertFrom-Json in @()" rule (Part 1 #4
    # ): a JSON array with exactly one element parses to a
    # bare scalar under -AsHashtable too, and if that scalar happens to be a
    # dictionary, `@($scalar)` unwraps its entries instead of yielding a
    # single-element array.
    param([Parameter(Mandatory)][AllowNull()]$Value)
    if ($null -eq $Value) { return @() }
    if ($Value -is [System.Collections.IDictionary]) {
        # `return @(, $Value)` looks right but PowerShell's output stream unrolls
        # ANY array/collection as it crosses a function boundary (return/Write-Output
        # both do this) - so a would-be one-element array wrapping a dictionary
        # comes out the far side as the dictionary's own enumerated entries again,
        # silently defeating the wrap. Write-Output -NoEnumerate suppresses that
        # unrolling for exactly this call.
        Write-Output -NoEnumerate -InputObject @(, $Value)
        return
    }
    return @($Value)
}

function Test-AdoWorkItemFieldValuePresent {
    # True when a caller-supplied field value is non-empty (Boolean $false counts).
    param([AllowNull()][object]$Value)
    if ($Value -is [bool]) { return $true }
    if ($null -eq $Value) { return $false }
    return -not [string]::IsNullOrWhiteSpace([string]$Value)
}

function Test-AdoWorkItemTypeHasProcessTemplateDefault {
    # True when the live work-item-type field carries a process-template default ADO
    # will apply on create (including Boolean false - [string]$false is '' in PowerShell).
    param([Parameter(Mandatory)]$FieldInstance)
    if ($FieldInstance.defaultValue -is [bool]) { return $true }
    if ($null -eq $FieldInstance.defaultValue) { return $false }
    return -not [string]::IsNullOrWhiteSpace([string]$FieldInstance.defaultValue)
}

function Test-AdoCheckboxHtml {
    # Detects the a customised Scrum process checkbox-list HTML shape used on Acceptance
    # Criteria and Assumptions.
    param([AllowEmptyString()][string]$Value)
    return $Value -match '(?s)<div>\s*<span>\[[ xX]\]</span>\s*<span>'
}

function Format-AdoCheckboxHtml {
    # Formats plain-text lines into ADO checkbox-list HTML:
    # <div><span>[ ]</span><span> item </span> </div>
    # Use -CheckedIndex to mark item(s) as [x] (e.g. for Done PBIs).
    #
    # Blank and whitespace-only lines are skipped, and -CheckedIndex counts the
    # NON-BLANK lines only, so an index means the same line whether or not the caller
    # left blank lines between items. [AllowEmptyString()] is load-bearing: without it
    # a single '' element failed parameter binding - a NON-terminating error inside a
    # module - so the function returned nothing and the caller wrote '' over the whole
    # field and reported success.
    param(
        [Parameter(Mandatory, ValueFromPipeline = $true)][AllowEmptyCollection()][AllowEmptyString()][AllowNull()][string[]]$Item,
        [int[]]$CheckedIndex = @()
    )
    begin { $items = @() }
    process { if ($null -ne $Item) { $items += @($Item) } }
    end {
        $parts = @()
        $index = 0
        foreach ($entry in $items) {
            $line = [string]$entry
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            $mark = if ($CheckedIndex -contains $index) { 'x' } else { ' ' }
            $parts += "<div><span>[$mark]</span><span> $($line.Trim())</span> </div>"
            $index++
        }
        return ($parts -join '')
    }
}

function Get-AdoCheckboxFieldLine {
    # The lines a plain checklist value is wrapped from: every element split at
    # newlines, blank and whitespace-only lines dropped. This is exactly what
    # Format-AdoCheckboxHtml indexes -CheckedIndex against, so a caller validating an
    # index range counts with this and nothing else.
    param([AllowNull()][AllowEmptyCollection()][string[]]$Items)
    $lines = @()
    foreach ($item in @($Items)) {
        foreach ($line in ("$item" -split "`r?`n")) {
            if (-not [string]::IsNullOrWhiteSpace($line)) { $lines += $line }
        }
    }
    return $lines
}

function Resolve-AdoCheckboxFieldValue {
    # Passes through existing checkbox HTML; otherwise wraps plain text (one or
    # more lines) via Format-AdoCheckboxHtml for ADO rich-text fields. Blank lines
    # and '' elements are dropped rather than failing the wrap.
    param(
        [AllowEmptyCollection()][AllowNull()][string[]]$Items,
        [int[]]$CheckedIndex = @()
    )
    $ErrorActionPreference = 'Stop'   # a binding error here must never become a silent ''
    $Items = @($Items | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($Items.Count -eq 0) { return '' }
    if ($Items.Count -eq 1 -and (Test-AdoCheckboxHtml -Value $Items[0])) { return $Items[0] }
    $lines = @(Get-AdoCheckboxFieldLine -Items $Items)
    if ($lines.Count -eq 0) { return '' }
    return Format-AdoCheckboxHtml -Item $lines -CheckedIndex $CheckedIndex
}

function Assert-AdoWorkItemRequiredFields {
    # Fail fast before `az boards work-item create` when the caller has not supplied
    # process-required fields that lack a template default. Required
    # fields are read from the live work-item-type definition; first-class script
    # parameters and -Fields are merged into -FieldValues before calling this.
    #
    # -RequiredField lets a caller creating MANY items of one type pass the field
    # instances it already resolved, instead of this function re-reading the same
    # work-item-type definition once per item (one `az devops invoke` round trip
    # each). The validation performed is identical either way; only the source of
    # the definition changes.
    param(
        [Parameter(Mandatory)][string]$Type,
        [Parameter(Mandatory)][hashtable]$FieldValues,
        [string]$Title = '',
        [string]$Description = '',
        [AllowNull()]$RequiredField = $null,
        [string]$Organization = '',
        [string]$Project = ''
    )
    $requiredFields = if ($null -ne $RequiredField) {
        @($RequiredField)
    } else {
        Get-AdoWorkItemTypeRequiredFields -Type $Type -Organization $Organization -Project $Project
    }
    $missing = @()

    foreach ($field in $requiredFields) {
        $ref = [string]$field.referenceName

        if ($script:AdoWorkItemCreateAutoSuppliedReferenceNames -contains $ref) {
            if ($ref -eq 'System.Title' -and -not (Test-AdoWorkItemFieldValuePresent -Value $Title)) {
                $missing += $field
                continue
            }
            # Caller explicitly supplied the field (including via -Fields): validate even
            # when it is otherwise auto-supplied - empty overrides must fail locally.
            if ($FieldValues.ContainsKey($ref) -and -not (Test-AdoWorkItemFieldValuePresent -Value $FieldValues[$ref])) {
                $missing += $field
            }
            continue
        }

        # Caller explicitly supplied the field (including via -Fields): validate even
        # when the process template has a default — empty overrides must fail locally.
        if ($FieldValues.ContainsKey($ref)) {
            if (-not (Test-AdoWorkItemFieldValuePresent -Value $FieldValues[$ref])) {
                $missing += $field
            }
            continue
        }

        # Process-template defaults are applied by ADO on create; callers need not
        # pass them explicitly (confirmed live on a customised Scrum process, 2026-07-15).
        if (Test-AdoWorkItemTypeHasProcessTemplateDefault -FieldInstance $field) {
            continue
        }

        if ($ref -eq 'System.Description' -and (Test-AdoWorkItemFieldValuePresent -Value $Description)) {
            continue
        }

        if (-not (Test-AdoWorkItemFieldValuePresent -Value $FieldValues[$ref])) {
            $missing += $field
        }
    }

    if ($missing.Count -gt 0) {
        $names = ($missing | ForEach-Object { "$($_.name) ($($_.referenceName))" }) -join '; '
        throw "Missing required field(s) for work item type '$Type': $names. Supply them via the script's first-class parameters or -Fields before calling Azure DevOps."
    }
}

function New-AdoWorkItem {
    # Creates a work item of <Type> (e.g. 'Product Backlog Item', 'Task').
    # AreaPath/IterationPath are optional and team-specific (e.g.
    # 'Project\Team' and 'Project\Sprint YY-WW').
    #
    # When -ParentId is given, the item is linked under that parent as an atomic
    # unit: if the link fails, the just-created work item is rolled back (deleted)
    # so a required parent link never leaves an orphan (e.g. a parent-less child work item).
    #
    # The create is ONE JSON-patch document through `az rest` (Invoke-AdoRestJson):
    #   POST {org}/{project}/_apis/wit/workitems/${type}?api-version=7.1
    #   Content-Type: application/json-patch+json
    #   [ { op: add, path: /fields/System.Title, value: ... }, ... ]
    # the same 'add' per field that `az boards work-item create` built (--title,
    # --description, --area, --iteration and every --fields pair), so the stored
    # result is unchanged - but no value passes through the '@file' loader any more,
    # which stripped trailing line breaks and, on the 2026-09-30 host, decoded as cp1252
    # (see Update-AdoWorkItem). The title is in the document too, so a title carrying a
    # double quote is no longer at the mercy of cmd.exe word-splitting.
    #
    # ADO's refusal of a field value comes back through `az rest` with the same text az
    # boards showed - confirmed live 2026-09-30 with ?validateOnly=true, which saves
    # nothing: "Bad Request({... "message":"The field 'Value Area' contains the value
    # 'Data' that is not in the list of supported values" ...})" - so
    # Resolve-AdoFieldValueRejection explains it exactly as before.
    param(
        [Parameter(Mandatory)][string]$Type,
        [Parameter(Mandatory)][string]$Title,
        [string]$Description = '',
        [string]$AreaPath = '',
        [string]$IterationPath = '',
        [hashtable]$AdditionalFields,
        [int]$ParentId = 0,
        [string]$ParentRelationType = 'parent',
        [string]$Organization = '',
        [string]$Project = '',
        [switch]$DryRun
    )
    Assert-AdoWritableText -Value $Title -Name 'Title'
    Assert-AdoWritableText -Value $Description -Name 'Description'
    if ($AdditionalFields) { Assert-AdoWritableText -Fields $AdditionalFields }
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    $projVal = if ($Project) { $Project } else { (Get-AdoDefaultProject) }

    # Title, description, area and iteration first, as az built them; then the caller's
    # fields, sorted so a given set always produces the same document (and dry run).
    $fieldValues = [ordered]@{ 'System.Title' = $Title }
    if ($Description)   { $fieldValues['System.Description'] = $Description }
    if ($AreaPath)      { $fieldValues['System.AreaPath'] = $AreaPath }
    if ($IterationPath) { $fieldValues['System.IterationPath'] = $IterationPath }
    $document = [System.Collections.Generic.List[object]]::new()
    foreach ($key in $fieldValues.Keys) {
        $document.Add([ordered]@{ op = 'add'; path = "/fields/$key"; value = $fieldValues[$key] })
    }
    if ($AdditionalFields) {
        foreach ($key in ($AdditionalFields.Keys | Sort-Object)) {
            $value = $AdditionalFields[$key]
            # ADO Boolean fields expect lowercase true/false; PowerShell's $true/$false
            # would otherwise stringify as True/False.
            # Every value is sent as the string az sent for it.
            $value = if ($value -is [bool]) { $value.ToString().ToLowerInvariant() } elseif ($null -eq $value) { '' } else { [string]$value }
            $document.Add([ordered]@{ op = 'add'; path = "/fields/$key"; value = $value })
        }
    }
    # The type is a path segment ('Product Backlog Item' has spaces) after a literal '$'.
    $url = "$($orgVal.TrimEnd('/'))/$([uri]::EscapeDataString($projVal))/_apis/wit/workitems/`$$([uri]::EscapeDataString($Type))?api-version=7.1"

    if ($DryRun) {
        $preview = ($document | ForEach-Object { "$($_.path.Substring('/fields/'.Length))=$($_.value)" }) -join '; '
        Write-LogDryRun "az rest POST $url (json-patch create) { $preview }"
        if ($ParentId -gt 0) {
            Write-LogDryRun "az boards work-item relation add --relation-type $ParentRelationType --target-id $ParentId (link the new item to its parent)"
        }
        return $null
    }

    try {
        $wi = Invoke-AdoRestJson -Method post -Url $url -Body $document.ToArray() -ContentType 'application/json-patch+json'
    } catch {
        $createError = $_
        $explained = $null
        try {
            $explained = Resolve-AdoFieldValueRejection -Message $createError.Exception.Message -Type $Type -Organization $Organization -Project $Project
        } catch {
            # The explanation is a courtesy. Failing to build it must not replace the
            # error the caller actually needs to see.
            Write-LogDebug "Could not look up allowed values after a refused create: $($_.Exception.Message)"
        }
        if ($explained) { throw "$explained Nothing was created.`n$($createError.Exception.Message)" }
        throw $createError
    }

    if ($ParentId -gt 0) {
        try {
            $null = Add-AdoWorkItemRelation -Id ([int]$wi.id) -RelationType $ParentRelationType -TargetId $ParentId -Organization $Organization
        } catch {
            # The parent link is required; never leave an unparented work item.
            Write-LogError "Failed to link new $Type #$($wi.id) to parent #$ParentId - rolling back the created work item."
            try {
                $null = Invoke-AzCli @('boards', 'work-item', 'delete', '--id', "$($wi.id)", '--org', $orgVal, '--project', $projVal, '--yes', '--output', 'none')
                Write-LogWarn "Rolled back (deleted) orphan work item #$($wi.id)."
            } catch {
                Write-LogError "Rollback failed - work item #$($wi.id) may remain unparented and needs manual cleanup."
            }
            throw
        }
    }
    return $wi
}

function Add-AdoWorkItemRelation {
    # Adds a relation to a work item (e.g. -RelationType parent -TargetId <PBI>).
    param(
        [Parameter(Mandatory)][int]$Id,
        [Parameter(Mandatory)][string]$RelationType,
        [Parameter(Mandatory)][int]$TargetId,
        [string]$Organization = '',
        [switch]$DryRun
    )
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    $azArgs = @('boards', 'work-item', 'relation', 'add', '--id', "$Id", '--relation-type', $RelationType, '--target-id', "$TargetId", '--org', $orgVal, '--output', 'json')
    if ($DryRun) { Write-LogDryRun "az $($azArgs -join ' ')"; return $null }
    return (Invoke-AzCli $azArgs | ConvertFrom-Json)
}

function Invoke-AdoDevOpsInvoke {
    # Wrapper around `az devops invoke` for REST resources the az verbs do not
    # cover directly (PR threads, workItemTypes). Serialises $Body to a temp JSON
    # file.
    #
    # Some live process-template resources (confirmed on 'wit/workItemTypes')
    # return a JSON object with an empty-string property name (e.g. an
    # unlabeled from-state key in a `transitions` map) - .NET's default
    # ConvertFrom-Json throws "The provided JSON includes a property whose name is
    # an empty string, this is only supported using the -AsHashTable switch" and
    # refuses to parse the WHOLE payload, not just that one property. Retrying with
    # -AsHashtable on exactly that error keeps every other caller's happy path (a
    # PSCustomObject with dot-access) unchanged, while callers that may hit this
    # resource use Get-AdoPropertyValue for shape-agnostic field access.
    #
    # ---- Text encoding, both directions (read from azext_devops 1.0.2 invoke.py) ----
    #
    # Request: --in-file is read with open(encoding=<--encoding>, default 'utf-8'), not
    # through the '@file' loader, so it was never exposed to the cp1252 decode. It is
    # written as ASCII-escaped JSON, no BOM, anyway: the content then reads the same
    # under any codec an extension version might pick, and a BOM - which json.loads
    # rejects under a plain 'utf-8' open - cannot appear.
    #
    # Response: for a JSON response invoke.py returns response.json() for az to print,
    # and az's stdout drops every character cp1252 cannot encode whenever Invoke-AzCli
    # cannot use its UTF-8 fast path. With --out-file it streams the raw response bytes
    # to the file instead, and they are decoded here as strict UTF-8. That is used for
    # every method except GET, because --out-file also skips the one thing invoke.py
    # adds to the body: 'continuation_token', copied from the X-MS-ContinuationToken
    # header, which paged GETs (Get-AdoWorkItemComment) read. Writes, and the
    # workitemsbatch read that the story map's titles come through (a POST), are not
    # paged. GET responses stay on stdout, fast path or not.
    param(
        [Parameter(Mandatory)][string]$Area,
        [Parameter(Mandatory)][string]$Resource,
        [Parameter(Mandatory)][string[]]$RouteParameters,
        [ValidateSet('GET', 'POST', 'PATCH', 'PUT', 'DELETE')][string]$HttpMethod = 'GET',
        [object]$Body,
        [string[]]$QueryParameters = @(),
        [string]$ApiVersion = '7.1',
        [string]$Organization = ''
    )
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    $azArgs = @('devops', 'invoke', '--area', $Area, '--resource', $Resource, '--route-parameters') + $RouteParameters
    # Several resources are only addressable via the query string rather than the
    # route - build/folders takes ?path=, pipelinePermissions takes the resource id,
    # and workItemTypesField only returns allowedValues given $expand=allowedValues
    # (the gap called out in ado/README.md). Appended only when supplied so every
    # existing caller's argument vector is byte-identical to before.
    if ($QueryParameters.Count -gt 0) { $azArgs += @('--query-parameters') + $QueryParameters }
    $azArgs += @('--http-method', $HttpMethod, '--api-version', $ApiVersion, '--org', $orgVal, '--output', 'json')

    $tempFile = $null
    $outFile = $null
    try {
        if ($null -ne $Body) {
            $tempFile = [System.IO.Path]::GetTempFileName()
            [System.IO.File]::WriteAllText($tempFile, ($Body | ConvertTo-Json -Depth 10 -EscapeHandling EscapeNonAscii), [System.Text.UTF8Encoding]::new($false))
            $azArgs += @('--in-file', $tempFile)
        }
        if ($HttpMethod -ne 'GET') {
            # A fresh name, not GetTempFileName: invoke.py refuses an --out-file that
            # already exists ("Out file already exists, please give a new name.").
            $outFile = Join-Path ([System.IO.Path]::GetTempPath()) "ado-invoke-$([guid]::NewGuid().ToString('N')).json"
            $azArgs += @('--out-file', $outFile)
        }
        $raw = Invoke-AzCli $azArgs
        if ($outFile) {
            # No file means the response had no Content-Type (e.g. 204): invoke.py writes
            # nothing, as it printed nothing before. throwOnInvalidBytes, as in
            # Invoke-AdoRestJson: bytes that are not UTF-8 fail here, not as U+FFFD.
            $raw = if (Test-Path -LiteralPath $outFile) {
                [System.IO.File]::ReadAllText($outFile, [System.Text.UTF8Encoding]::new($false, $true))
            } else { '' }
        }
        try {
            return ($raw | ConvertFrom-Json)
        } catch [System.InvalidOperationException] {
            # Confirmed live (2026-07-17): ConvertFrom-Json throws exactly this type
            # for the empty-string-property-name case, with 'empty string' in the
            # message. Any other InvalidOperationException re-throws unchanged.
            if ($_.Exception.Message -notmatch 'empty string') { throw }
            Write-LogDebug "Response from $Area/$Resource has an empty-string property name; retrying parse with -AsHashtable."
            return ($raw | ConvertFrom-Json -AsHashtable)
        }
    } finally {
        if ($tempFile -and (Test-Path -LiteralPath $tempFile)) { Remove-Item -LiteralPath $tempFile -Force }
        if ($outFile) { Remove-Item -LiteralPath $outFile -Force -ErrorAction SilentlyContinue }
    }
}

function Get-AdoResponseId {
    # Extracts the 'id' of a just-created/replied-to PR thread or thread comment from
    # an `az devops invoke` response. The confirmed live shape for a create
    # (POST pullRequestThreads) / reply (POST pullRequestThreadComments) call is a flat
    # object with a top-level 'id'.
    # `az devops invoke`'s generic resource routing can return a list envelope for other
    # verbs on the *same* resource name (confirmed live: GET on 'pullRequestThreadComments'
    # returns `{ count, value: [...] }`, and a thread's own 'comments' array is a related
    # shape) - handled here defensively so a routing/shape change on the create/reply path
    # fails with a clear, actionable error instead of Set-StrictMode's cryptic "property
    # 'id' cannot be found on this object".
    param([Parameter(Mandatory)][AllowNull()]$Response, [Parameter(Mandatory)][string]$Context)
    if ($null -eq $Response) { throw "${Context}: az returned no response body." }
    if ($Response.PSObject.Properties.Name -contains 'id') { return $Response.id }
    foreach ($wrapperProperty in @('value', 'comments')) {
        if ($Response.PSObject.Properties.Name -contains $wrapperProperty) {
            $items = @($Response.$wrapperProperty)
            if ($items.Count -gt 0 -and $items[-1].PSObject.Properties.Name -contains 'id') {
                return $items[-1].id
            }
        }
    }
    throw "${Context}: unrecognized az response shape (no 'id' found). Raw response: $($Response | ConvertTo-Json -Depth 5 -Compress)"
}

function New-AdoPullRequestThread {
    # Opens a comment (review_record) thread on a PR. Returns the created thread.
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][int]$PullRequestId,
        [Parameter(Mandatory)][string]$Content,
        [ValidateSet('active', 'fixed', 'wontFix', 'closed', 'byDesign', 'pending')][string]$Status = 'active',
        [string]$Organization = '',
        [string]$Project = '',
        [switch]$DryRun
    )
    Assert-AdoWritableText -Value $Content -Name 'Content'
    $projVal = if ($Project) { $Project } else { (Get-AdoDefaultProject) }
    $route = @("project=$projVal", "repositoryId=$Repository", "pullRequestId=$PullRequestId")
    # commentType 1 = 'text' (integer enum per the ADO REST contract).
    $body = @{ comments = @(@{ parentCommentId = 0; content = $Content; commentType = 1 }); status = $Status }
    if ($DryRun) { Write-LogDryRun "az devops invoke POST git/pullRequestThreads ($($route -join ' '))"; return $null }
    return (Invoke-AdoDevOpsInvoke -Area 'git' -Resource 'pullRequestThreads' -RouteParameters $route -HttpMethod 'POST' -Body $body -Organization $Organization)
}

function Get-AdoPullRequestThreads {
    # Read-only: every comment thread on a PR (GET git/pullRequestThreads), as the
    # service returns them. Optional filters: -AuthorLike matches the first comment's
    # author uniqueName (wildcards), -ContentLike the first comment's content.
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][int]$PullRequestId,
        [string]$AuthorLike = '',
        [string]$ContentLike = '',
        [string]$Organization = '',
        [string]$Project = ''
    )
    $projVal = if ($Project) { $Project } else { (Get-AdoDefaultProject) }
    $route = @("project=$projVal", "repositoryId=$Repository", "pullRequestId=$PullRequestId")
    $response = Invoke-AdoDevOpsInvoke -Area 'git' -Resource 'pullRequestThreads' -RouteParameters $route -Organization $Organization
    $threads = @(Get-AdoPropertyValue -Object $response -Name 'value')
    return @(Select-AdoPullRequestThread -Thread $threads -AuthorLike $AuthorLike -ContentLike $ContentLike)
}

function Select-AdoPullRequestThread {
    # Pure filter over threads by the FIRST comment's author uniqueName and content.
    # Empty filters keep everything. A thread with no comments never matches a filter.
    param(
        [AllowEmptyCollection()][object[]]$Thread = @(),
        [string]$AuthorLike = '',
        [string]$ContentLike = ''
    )
    $out = foreach ($t in @($Thread)) {
        if ($null -eq $t) { continue }
        $comments = @(Get-AdoPropertyValue -Object $t -Name 'comments')
        $first = if ($comments.Count -gt 0) { $comments[0] } else { $null }
        if ($AuthorLike) {
            if ($null -eq $first) { continue }
            $author = Get-AdoPropertyValue -Object $first -Name 'author'
            $unique = if ($author) { "$(Get-AdoPropertyValue -Object $author -Name 'uniqueName')" } else { '' }
            if ($unique -notlike $AuthorLike) { continue }
        }
        if ($ContentLike) {
            if ($null -eq $first) { continue }
            if ("$(Get-AdoPropertyValue -Object $first -Name 'content')" -notlike $ContentLike) { continue }
        }
        $t
    }
    return @($out)
}

function Add-AdoPullRequestThreadComment {
    # Replies within an existing PR thread.
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][int]$PullRequestId,
        [Parameter(Mandatory)][int]$ThreadId,
        [Parameter(Mandatory)][string]$Content,
        [int]$ParentCommentId = 0,
        [string]$Organization = '',
        [string]$Project = '',
        [switch]$DryRun
    )
    Assert-AdoWritableText -Value $Content -Name 'Content'
    $projVal = if ($Project) { $Project } else { (Get-AdoDefaultProject) }
    $route = @("project=$projVal", "repositoryId=$Repository", "pullRequestId=$PullRequestId", "threadId=$ThreadId")
    $body = @{ content = $Content; commentType = 1 }  # 1 = 'text' (integer enum)
    if ($ParentCommentId -gt 0) { $body['parentCommentId'] = $ParentCommentId }
    if ($DryRun) { Write-LogDryRun "az devops invoke POST git/pullRequestThreadComments ($($route -join ' '))"; return $null }
    return (Invoke-AdoDevOpsInvoke -Area 'git' -Resource 'pullRequestThreadComments' -RouteParameters $route -HttpMethod 'POST' -Body $body -Organization $Organization)
}

function Set-AdoPullRequestThreadStatus {
    # Sets a PR thread's status (e.g. resolve/close a review_record thread).
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][int]$PullRequestId,
        [Parameter(Mandatory)][int]$ThreadId,
        [ValidateSet('active', 'fixed', 'wontFix', 'closed', 'byDesign', 'pending')][string]$Status = 'closed',
        [string]$Organization = '',
        [string]$Project = '',
        [switch]$DryRun
    )
    $projVal = if ($Project) { $Project } else { (Get-AdoDefaultProject) }
    $route = @("project=$projVal", "repositoryId=$Repository", "pullRequestId=$PullRequestId", "threadId=$ThreadId")
    $body = @{ status = $Status }
    if ($DryRun) { Write-LogDryRun "az devops invoke PATCH git/pullRequestThreads status=$Status ($($route -join ' '))"; return $null }
    return (Invoke-AdoDevOpsInvoke -Area 'git' -Resource 'pullRequestThreads' -RouteParameters $route -HttpMethod 'PATCH' -Body $body -Organization $Organization)
}

function Find-AdoWorkItems {
    # Runs a flat WIQL query and returns a BOUNDED, structured result -
    # never the raw unbounded list (day-to-day query scripts must not dump
    # everything; see ). Truncation is reported,
    # not silent: callers can tell the user "showing N of Total".
    param(
        [Parameter(Mandatory)][string]$Wiql,
        [string]$Organization = '',
        [string]$Project = '',
        [int]$MaxResults = 50
    )
    $azArgs = @('boards', 'query', '--wiql', $Wiql) + (Get-AdoScopeArgs -Organization $Organization -Project $Project) + @('--output', 'json')
    $all = @(Invoke-AzCli $azArgs | ConvertFrom-Json)
    $bounded = @($all | Select-Object -First $MaxResults)
    return [PSCustomObject]@{
        Items      = $bounded
        TotalCount = $all.Count
        Truncated  = ($all.Count -gt $MaxResults)
    }
}

function Get-AdoWorkItemsBatch {
    # Reads many work items in one call via the wit/workitemsbatch REST resource,
    # rather than one `az boards work-item show` per id. A Feature tree of
    # ~130 items is ~130 round trips per item, but 1 per 200 as a batch read.
    #
    # Unlike Find-AdoWorkItems this is deliberately UNBOUNDED: the caller has already
    # bounded the set by choosing the id list (
    # open-ended day-to-day queries, not "read exactly these ids"). The 200-id ceiling
    # is the REST resource's own documented limit, so the chunking is not a policy
    # choice - it is the API contract.
    #
    # -Expand and -Fields are mutually exclusive in the REST contract; passing both
    # is rejected here rather than by a less obvious server-side error.
    #
    # -ErrorPolicy omit sends errorPolicy 'omit': an id the service cannot return (it
    # does not exist, or the caller may not read it) is left out of the result instead
    # of failing the whole call. Without it the service's default applies, which fails
    # the call on the first such id - read live 2026-11-10: "TF401232: Work item
    # 999999999 does not exist, or you do not have permissions to read it.", where with
    # 'omit' the same request returned the other item alone. A caller that passes
    # 'omit' compares the ids it gets back with the ids it asked for, and drops any null
    # entry, should the service ever send one in an omitted item's place.
    param(
        [Parameter(Mandatory)][int[]]$Id,
        [ValidateSet('none', 'relations', 'fields', 'links', 'all')][string]$Expand = 'none',
        [string[]]$Fields = @(),
        [ValidateSet('', 'fail', 'omit')][string]$ErrorPolicy = '',
        [string]$Organization = '',
        [string]$Project = ''
    )
    if ($Fields.Count -gt 0 -and $Expand -ne 'none') {
        throw "Get-AdoWorkItemsBatch: -Fields and -Expand are mutually exclusive (wit/workitemsbatch contract). Pass one or the other."
    }
    $projVal = if ($Project) { $Project } else { (Get-AdoDefaultProject) }
    $route = @("project=$projVal")

    $results = @()
    # 200 is the documented per-request ceiling for wit/workitemsbatch.
    $chunkSize = 200
    for ($offset = 0; $offset -lt $Id.Count; $offset += $chunkSize) {
        $take = [Math]::Min($chunkSize, $Id.Count - $offset)
        $chunk = @($Id[$offset..($offset + $take - 1)])
        $body = @{ ids = $chunk }
        # The REST field names are literally '$expand' / 'fields'; the leading $ is part
        # of the wire contract, so it is quoted here and never interpolated.
        if ($Fields.Count -gt 0) { $body['fields'] = $Fields } else { $body['$expand'] = $Expand }
        if ($ErrorPolicy) { $body['errorPolicy'] = $ErrorPolicy }

        Write-LogDebug "workitemsbatch: requesting $($chunk.Count) work item(s) (offset $offset of $($Id.Count))"
        $response = Invoke-AdoDevOpsInvoke -Area 'wit' -Resource 'workitemsbatch' -RouteParameters $route `
            -HttpMethod 'POST' -Body $body -Organization $Organization
        $results += ConvertTo-AdoArray (Get-AdoPropertyValue -Object $response -Name 'value')
    }
    # Returned WITHOUT -NoEnumerate, deliberately. Get-AdoWorkItemTypeRequiredFields
    # uses -NoEnumerate to stop a lone Hashtable element being unrolled into its own
    # entries, but here that cure is worse than the disease: -NoEnumerate sends the
    # whole array down the pipeline as ONE object, so the idiomatic
    # `@(Get-AdoWorkItemsBatch ...)` at every call site yields a 1-element array
    # containing the array - 136 work items read, 1 counted. Plain enumeration is
    # correct for 0, 1 and n elements alike. tests/Ado.Tests.ps1 pins this.
    return $results
}

function Set-AdoWorkItemState {
    # Updates a work item's System.State. State names are process- and
    # type-specific (e.g. Task: To Do/In Progress/Done; PBI/Bug: New/.../Done
    # on a customised Scrum process, live-validated) - not enforced as a
    # fixed PowerShell set here, so a rejected value surfaces the real `az`
    # error rather than a stale hardcoded list.
    #
    # -AssignedTo is optional (backward compatible: omitting it emits no
    # --assigned-to arg at all). It closes the [ADO-011] tooling gap:
    # outside an Azure DevOps MCP session, this is the only sanctioned way to set state and assignee
    # in the single `az` call the MCP `wit_update_work_item` path already
    # does, instead of hand-rolling a second `az boards work-item update`.
    param(
        [Parameter(Mandatory)][int]$Id,
        [Parameter(Mandatory)][string]$State,
        [string]$AssignedTo = '',
        [string]$Organization = '',
        [switch]$DryRun
    )
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    $azArgs = @('boards', 'work-item', 'update', '--id', "$Id", '--state', $State)
    if ($AssignedTo) { $azArgs += @('--assigned-to', $AssignedTo) }
    $azArgs += @('--org', $orgVal, '--output', 'json')
    if ($DryRun) { Write-LogDryRun "az $($azArgs -join ' ')"; return $null }
    return (Invoke-AzCli $azArgs | ConvertFrom-Json)
}

function Assert-AdoWritableText {
    # Refuses to write a value containing U+FFFD, the Unicode replacement character.
    #
    # U+FFFD is never authored deliberately. It is what a decoder emits when it is
    # handed bytes it cannot interpret, so its presence means the value was damaged
    # in transit and is no longer the text anyone wrote. Writing it back would make
    # a transient read defect permanent on the board - and silently, because the
    # write succeeds and the field simply reads a little worse than before.
    #
    # This exists because that nearly happened: Invoke-AzCli was decoding the CLI's
    # cp1252 output as UTF-8, so 99 of the 136 work items on a feature read
    # back with U+FFFD where an em dash, en dash or curly quote had been. Nothing in
    # this module objected, and a read-modify-write caller writes back values it
    # read earlier. The decode is fixed, but the guard stays: a round-trip should
    # fail loudly rather than quietly degrade a work item.
    # Two shapes because the write paths have two shapes: Update-AdoWorkItem patches a
    # field bag, while New-AdoWorkItem, the comment helpers and the PR-thread helpers
    # each take a single named free-text argument. Guarding only the bag left every
    # other write path open, which is exactly what a review of the first version of
    # this function found.
    [CmdletBinding(DefaultParameterSetName = 'Fields')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Fields')][hashtable]$Fields,
        [Parameter(Mandatory, ParameterSetName = 'Value')][AllowNull()][AllowEmptyString()]$Value,
        [Parameter(Mandatory, ParameterSetName = 'Value')][string]$Name,
        [int]$Id = 0
    )
    if ($PSCmdlet.ParameterSetName -eq 'Value') { $Fields = @{ $Name = $Value } }
    $damaged = @()
    foreach ($name in $Fields.Keys) {
        $value = "$($Fields[$name])"
        if ($value.Contains([char]0xFFFD)) { $damaged += $name }
    }
    if ($damaged.Count -gt 0) {
        $where = if ($Id -gt 0) { " on work item #$Id" } else { '' }
        throw ("Refusing to write$where - the replacement character U+FFFD is present in: $($damaged -join ', '). " +
               'That means the text was corrupted when it was read, not authored that way, and writing it would ' +
               'make the damage permanent. Re-export from Azure DevOps and retry; if it persists, the read path ' +
               'is mis-decoding the CLI output (see the encoding note on Invoke-AzCli).')
    }
}

function Update-AdoWorkItem {
    # Generic field patcher: sets an arbitrary set of work-item fields in one JSON-patch
    # document, keyed by field REFERENCE name (e.g. 'System.Tags',
    # 'Microsoft.VSTS.Scheduling.Effort'). See Invoke-AdoWorkItemFieldPatch for the
    # document and the transport.
    #
    # Set-AdoWorkItemState covers state+assignee only; everything else previously had
    # no sanctioned path, which is what this closes. Prefer Set-AdoWorkItemState when
    # state is all you are changing - it stays the narrower, better-validated seam.
    #
    # Every field goes out through `az rest` (Invoke-AdoRestJson), not `az boards
    # work-item update --fields Name=@file`. That earlier path kept values off the
    # az.cmd command line (a newline truncated a --fields token, a double quote
    # word-split it, and the damage spilled into the following tokens), but the '@file'
    # loader itself still edited them: azure-cli-core strips a value's trailing line
    # breaks (rstrip(os.linesep), az 2.78.0), and on the host of the 2026-09-30 report
    # knack decoded the file as cp1252, where U+FE0F's 0x8f byte crashes and an em dash
    # arrives as three wrong characters. A JSON-patch document escaped to ASCII has
    # neither problem, and its values never touch a command line either.
    #
    # -ExpectedRev gives optimistic concurrency: the work item is re-read first, the
    # update refused if someone else has revised it since the caller's snapshot, and the
    # document pinned to that revision with 'test /rev'. Omit it to write unconditionally.
    #
    # -PinnedRev is the same pin WITHOUT the re-read, for a caller that has just read the
    # item itself and decided from that read (ado/Invoke-WorkItemFieldBatch.ps1: one read
    # and one write per item). The document leads with 'test /rev' = -PinnedRev, so an
    # edit landing after the caller's read fails the whole patch. It cannot carry
    # System.Tags, whose op is chosen from a read this path does not make, and it is an
    # alternative to -ExpectedRev, not an addition.
    #
    # A System.Tags value is the COMPLETE new tag set: any tag it omits is removed. Without
    # -ExpectedRev that replace is guarded only against edits made after this function's
    # own read of the item, not against edits made since the caller's snapshot - pass
    # -ExpectedRev whenever the tag set was derived from an earlier read.
    #
    # `az rest` authenticates through the `az login` session (--resource), so every field
    # write needs an `az login` identity with Azure DevOps access; a PAT configured for
    # the azure-devops extension (AZURE_DEVOPS_EXT_PAT / `az devops login`) is not used.
    # The returned object is the work item as the service returned it (id, rev, fields),
    # so callers chaining revisions read 'rev' off it.
    param(
        [Parameter(Mandatory)][int]$Id,
        [Parameter(Mandatory)][hashtable]$Fields,
        [int]$ExpectedRev = 0,
        [int]$PinnedRev = 0,
        [string]$Organization = '',
        [switch]$DryRun
    )
    if ($Fields.Count -eq 0) { throw "Update-AdoWorkItem: -Fields is empty; nothing to update on work item #$Id." }
    Assert-AdoWritableText -Fields $Fields -Id $Id
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    return (Invoke-AdoWorkItemFieldPatch -Id $Id -Fields $Fields -ExpectedRev $ExpectedRev -PinnedRev $PinnedRev -Organization $orgVal -DryRun:$DryRun)
}

function Invoke-AdoWorkItemFieldPatch {
    # Update-AdoWorkItem's JSON-patch document. Private: callers go through
    # Update-AdoWorkItem, which keeps one entry point for field patches.
    #
    # Every field is an 'add', which is what `az boards work-item update` sent for it
    # (and 'add' on an existing field overwrites) - except System.Tags, below. The item
    # is read first only when something depends on the read: a System.Tags op, or
    # -ExpectedRev. Otherwise the document goes out unpinned, as the az path did.
    #
    # ---- Why System.Tags cannot go through `az boards work-item update` ----------
    #
    # The CLI builds its JSON-patch document with op 'add' for every --fields token
    # (azext_devops/dev/boards/work_item.py, _create_work_item_field_patch_operation
    # ('add', ...)). For an ordinary field 'add' overwrites. For System.Tags it does
    # NOT: Azure DevOps UNIONS the value with the tags already on the item. Microsoft
    # documents both halves on "Work Items - Update" (REST 7.1,
    # https://learn.microsoft.com/en-us/rest/api/azure/devops/wit/work-items/update?view=azure-devops-rest-7.1):
    #   "Add a tag"    - op "add"     "/fields/System.Tags" "Tag1; Tag2"
    #                    -> response "System.Tags": "Tag0; Tag1; Tag2"  (Tag0 kept)
    #   "Update a tag" - op "replace" "/fields/System.Tags" "Tag1; Tag2"
    #                    -> response "System.Tags": "Tag1; Tag2"        (set exactly)
    # Observed live 2026-09-28 on a feature: a track rename wrote
    # 'map:S1-01; track:Screening API; wave:2' and the board kept track:A beside it on
    # all 18 items. Every earlier tag write only ever ADDED tags, which is why the
    # union went unnoticed.
    #
    # So the tags op here is 'replace' - the caller's value is the complete new set,
    # and a tag it omits is removed. The one exception is an item with no tags at
    # all: there is nothing for 'add' to union with, so 'add' already means "set
    # exactly", and it is used there because RFC 6902 defines 'replace' only for a
    # target that exists and the documentation does not say how Azure DevOps treats
    # 'replace' on an empty field. Every other field in the same set keeps 'add'.
    #
    # Whenever the item was read, the document leads with the documented `test /rev` op
    # (the same examples carry it), pinned to the revision just read. The tags op was
    # CHOSEN from that read, so the write must land on exactly that revision: a
    # concurrent edit between the read and the write fails the whole patch instead of
    # replacing a tag set nobody saw. That is the ONLY guard when -ExpectedRev is
    # omitted: the caller's value is replaced over whatever the item holds at this read,
    # so a tag added between the caller's own snapshot and this read is removed. Callers
    # that derived the set from an earlier read pass -ExpectedRev. With -ExpectedRev and no tags the pin also closes the gap
    # the az path left between its revision check and its write.
    #
    # ---- Transport: `az rest`, not `az devops invoke` ---------------------------
    #
    # `az devops invoke --area wit --resource workitems` cannot reach this endpoint.
    # Two REST locations share the resource name 'workItems' - update
    # ({project}/_apis/wit/workItems/{id}) and create ({project}/_apis/wit/workItems/
    # ${type}) - and invoke.py picks one by version alone. Confirmed live 2026-09-28:
    # `--route-parameters id=1234` fails in msrest format_url with KeyError: 'type',
    # i.e. it resolved the CREATE route. Passing a type= would address create, which a
    # PATCH must never do. So the documented URL is called directly:
    #   PATCH {org}/_apis/wit/workitems/{id}?api-version=7.1
    #   Content-Type: application/json-patch+json   (the only media type the page lists)
    # through `az rest`, with --resource set to the Azure DevOps application id
    # 499b84ac-1321-427f-aa17-267ca6975798 so az acquires the token from the ambient
    # `az login` session, no PAT. That needs an `az login` identity with Azure DevOps
    # access; it can differ from the identity `az boards` uses when the azure-devops
    # extension is configured with a PAT (AZURE_DEVOPS_EXT_PAT / `az devops login`). It
    # still goes through Invoke-AzCli, the module's single az seam, via
    # Invoke-AdoWorkItemJsonPatch.
    param(
        [Parameter(Mandatory)][int]$Id,
        [Parameter(Mandatory)][hashtable]$Fields,
        [int]$ExpectedRev = 0,
        [int]$PinnedRev = 0,
        [Parameter(Mandatory)][string]$Organization,
        [switch]$DryRun
    )
    # Sorted so a given field set always produces the same document, which is what
    # makes the -DryRun output diffable across runs.
    $names = @($Fields.Keys | Sort-Object)
    $valueOf = { param($name) if ($null -eq $Fields[$name]) { '' } else { [string]$Fields[$name] } }
    $hasTags = $Fields.ContainsKey('System.Tags')

    if ($PinnedRev -gt 0) {
        # The caller's own read is the pin (Update-AdoWorkItem -PinnedRev): no read here.
        if ($ExpectedRev -gt 0) { throw "Update-AdoWorkItem: -PinnedRev and -ExpectedRev are alternatives on work item #$Id; pass one." }
        if ($hasTags) {
            throw "Update-AdoWorkItem: -PinnedRev cannot carry System.Tags on work item #$Id - the tags op is chosen from a read of the item, which -PinnedRev skips. Use -ExpectedRev."
        }
        $pinned = [System.Collections.Generic.List[object]]::new()
        $pinned.Add([ordered]@{ op = 'test'; path = '/rev'; value = $PinnedRev })
        foreach ($name in $names) {
            $pinned.Add([ordered]@{ op = 'add'; path = "/fields/$name"; value = (& $valueOf $name) })
        }
        if ($DryRun) {
            $preview = ($pinned | Where-Object { $_.op -ne 'test' } | ForEach-Object { "$($_.op) $($_.path)=$($_.value)" }) -join '; '
            Write-LogDryRun "az rest PATCH _apis/wit/workitems/$Id (json-patch, test /rev=$PinnedRev) { $preview }"
            return $null
        }
        return (Invoke-AdoWorkItemJsonPatch -Id $Id -Document $pinned.ToArray() -Organization $Organization)
    }

    if ($DryRun -and $ExpectedRev -le 0) {
        # No read in a plain dry run. The op shown for tags is the one a tagged item
        # gets; an untagged one would get 'add', with the same result.
        $preview = ($names | ForEach-Object { "$_=$(& $valueOf $_)" }) -join '; '
        $shape = if ($hasTags) { 'json-patch, System.Tags replaces' } else { 'json-patch' }
        Write-LogDryRun "az rest PATCH _apis/wit/workitems/$Id ($shape) { $preview }"
        return $null
    }

    $document = [System.Collections.Generic.List[object]]::new()
    $tagsOp = 'add'
    $liveRev = 0
    if ($hasTags -or $ExpectedRev -gt 0) {
        $current = Invoke-AzCli @('boards', 'work-item', 'show', '--id', "$Id", '--org', $Organization, '--output', 'json') | ConvertFrom-Json
        $liveRev = [int](Get-AdoPropertyValue -Object $current -Name 'rev')
        if ($ExpectedRev -gt 0 -and $liveRev -ne $ExpectedRev) {
            throw "Update-AdoWorkItem: work item #$Id is at rev $liveRev but the caller expected rev $ExpectedRev. It changed in Azure DevOps since your snapshot - re-read it before writing."
        }
        $currentFields = Get-AdoPropertyValue -Object $current -Name 'fields'
        $currentTags = [string](Get-AdoPropertyValue -Object $currentFields -Name 'System.Tags')
        if ($hasTags -and -not [string]::IsNullOrWhiteSpace($currentTags)) { $tagsOp = 'replace' }
        $document.Add([ordered]@{ op = 'test'; path = '/rev'; value = $liveRev })
    }
    foreach ($name in $names) {
        $op = if ($name -eq 'System.Tags') { $tagsOp } else { 'add' }
        $document.Add([ordered]@{ op = $op; path = "/fields/$name"; value = (& $valueOf $name) })
    }

    if ($DryRun) {
        $preview = ($document | Where-Object { $_.op -ne 'test' } | ForEach-Object { "$($_.op) $($_.path)=$($_.value)" }) -join '; '
        Write-LogDryRun "az rest PATCH _apis/wit/workitems/$Id (json-patch, test /rev=$liveRev) { $preview }"
        return $null
    }
    return (Invoke-AdoWorkItemJsonPatch -Id $Id -Document $document.ToArray() -Organization $Organization)
}

function Invoke-AdoWorkItemJsonPatch {
    # The one `az rest` PATCH of {org}/_apis/wit/workitems/{id}, shared by every field
    # write (Invoke-AdoWorkItemFieldPatch) and the re-parent path (Set-AdoWorkItemParent).
    # Private. See Invoke-AdoWorkItemFieldPatch for why this is `az rest` and not
    # `az devops invoke` (the resource name resolves to the CREATE route) and why the
    # identity is the `az login` session (--resource is the Azure DevOps app id).
    #
    # Through Invoke-AdoRestJson, so the document is ASCII-escaped JSON and the response
    # is read from a file as UTF-8: a field value survives whatever codec az would have
    # applied to an '@file' body or to its stdout. Parameter binding hands -Body the
    # array as one object and Invoke-AdoRestJson serialises it with -InputObject, so a
    # one-element document stays the array the resource requires.
    param(
        [Parameter(Mandatory)][int]$Id,
        [Parameter(Mandatory)][object[]]$Document,
        [Parameter(Mandatory)][string]$Organization
    )
    $url = "$($Organization.TrimEnd('/'))/_apis/wit/workitems/$($Id)?api-version=7.1"
    return (Invoke-AdoRestJson -Method patch -Url $url -Body $Document -ContentType 'application/json-patch+json')
}

function Set-AdoWorkItemLink {
    # Adds a typed link between two work items. Add-AdoWorkItemRelation already does
    # this for the hierarchy verbs; this is the same call with the dependency link
    # vocabulary made explicit, because the direction is the part that gets inverted.
    #
    #   'predecessor' -> System.LinkTypes.Dependency-Reverse : $Id DEPENDS ON $TargetId
    #   'successor'   -> System.LinkTypes.Dependency-Forward : $Id UNBLOCKS  $TargetId
    #
    # Read that as "$TargetId is the predecessor of $Id", which is the direction ADO
    # stores and the opposite of how a story map card reads ("depends on X").
    param(
        [Parameter(Mandatory)][int]$Id,
        [Parameter(Mandatory)][ValidateSet('predecessor', 'successor', 'related', 'parent', 'child')][string]$LinkType,
        [Parameter(Mandatory)][int]$TargetId,
        [string]$Comment = '',
        [string]$Organization = '',
        [switch]$DryRun
    )
    if ($Id -eq $TargetId) { throw "Set-AdoWorkItemLink: refusing to link work item #$Id to itself." }
    # -Comment is free text that reaches the board, so it needs the same guard as
    # every other write path. No caller passes it today, which is precisely why it
    # was missed twice: an unexercised parameter looks safe right up until someone
    # annotates a link with text they read back out of ADO.
    Assert-AdoWritableText -Value $Comment -Name 'Comment' -Id $Id
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    $azArgs = @('boards', 'work-item', 'relation', 'add', '--id', "$Id", '--relation-type', $LinkType, '--target-id', "$TargetId")
    $tempPath = $null
    try {
        if ($Comment) {
            $fileArg = New-AdoCliFileArg -Value $Comment
            $tempPath = $fileArg.Path
            $azArgs += @('--comment', $fileArg.Arg)
        }
        $azArgs += @('--org', $orgVal, '--output', 'json')
        if ($DryRun) { Write-LogDryRun "az boards work-item relation add --id $Id --relation-type $LinkType --target-id $TargetId"; return $null }
        return (Invoke-AzCli $azArgs | ConvertFrom-Json)
    } finally {
        if ($tempPath) { Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue }
    }
}

function Remove-AdoWorkItemLink {
    # Removes a typed link between two work items. --yes suppresses az's interactive
    # confirmation, which would otherwise hang a non-interactive session (the tooling
    # runs with stdin closed).
    param(
        [Parameter(Mandatory)][int]$Id,
        [Parameter(Mandatory)][ValidateSet('predecessor', 'successor', 'related', 'parent', 'child')][string]$LinkType,
        [Parameter(Mandatory)][int]$TargetId,
        [string]$Organization = '',
        [switch]$DryRun
    )
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    $azArgs = @('boards', 'work-item', 'relation', 'remove', '--id', "$Id", '--relation-type', $LinkType, '--target-id', "$TargetId", '--yes', '--org', $orgVal, '--output', 'json')
    if ($DryRun) { Write-LogDryRun "az $($azArgs -join ' ')"; return $null }
    return (Invoke-AzCli $azArgs | ConvertFrom-Json)
}

function Add-AdoWorkItemComment {
    # Adds a discussion comment to a work item via the modern comments REST
    # resource (`_apis/wit/workItems/{id}/comments`) - System.History is the
    # legacy field and is not what the ADO UI's "Discussion" panel reads.
    param(
        [Parameter(Mandatory)][int]$Id,
        [Parameter(Mandatory)][string]$Comment,
        [string]$Organization = '',
        [string]$Project = '',
        [switch]$DryRun
    )
    Assert-AdoWritableText -Value $Comment -Name 'Comment' -Id $Id
    $projVal = if ($Project) { $Project } else { (Get-AdoDefaultProject) }
    $route = @("project=$projVal", "workItemId=$Id")
    $body = @{ text = $Comment }
    if ($DryRun) { Write-LogDryRun "az devops invoke POST wit/comments text=$Comment (project=$projVal workItemId=$Id)"; return $null }
    return (Invoke-AdoDevOpsInvoke -Area 'wit' -Resource 'comments' -RouteParameters $route -HttpMethod 'POST' -Body $body -ApiVersion '7.1-preview' -Organization $Organization)
}

function Get-AdoWorkItemComment {
    # Reads a work item's discussion comments (`_apis/wit/workItems/{id}/comments`)
    # and returns the comment objects, newest first as the resource orders them.
    # Read-only.
    #
    # api-version '7.1-preview', NOT the REST reference's '7.1-preview.4': the az
    # devops extension parses the version as a float, and 'preview.4' fails every
    # call with "could not convert string to float: '7.1.4'" (live, 2026-09-30).
    # '7.1-preview' through the same invoke path returns the comments. A test pins it.
    #
    # Paged: the resource returns at most $top comments and a continuation token.
    # The story map needs the OLDEST ones (the Split tool writes its comment when the
    # item is created), so every page is read, up to a bound that no real item comes
    # near. The token has been seen as 'continuation_token' through az devops invoke
    # (2026-09-30); 'continuationToken' is the documented REST name, so both are read.
    param(
        [Parameter(Mandatory)][int]$Id,
        [string]$Organization = '',
        [string]$Project = '',
        [int]$PageSize = 200,
        [int]$MaxPages = 20
    )
    $projVal = if ($Project) { $Project } else { (Get-AdoDefaultProject) }
    $route = @("project=$projVal", "workItemId=$Id")
    $comments = [System.Collections.Generic.List[object]]::new()
    $token = ''
    for ($page = 0; $page -lt $MaxPages; $page++) {
        $query = @("`$top=$PageSize")
        if ($token) { $query += "continuationToken=$token" }
        $response = Invoke-AdoDevOpsInvoke -Area 'wit' -Resource 'comments' -RouteParameters $route -HttpMethod 'GET' `
            -QueryParameters $query -ApiVersion '7.1-preview' -Organization $Organization
        foreach ($comment in (ConvertTo-AdoArray (Get-AdoPropertyValue -Object $response -Name 'comments'))) { $comments.Add($comment) }
        $token = "$(Get-AdoPropertyValue -Object $response -Name 'continuationToken')"
        if (-not $token) { $token = "$(Get-AdoPropertyValue -Object $response -Name 'continuation_token')" }
        if (-not $token) { break }
    }
    return @($comments)
}

function Get-AdoTeamIterations {
    # Lists a team's CURRENT iteration. `az boards iteration team list
    # --timeframe` only supports 'current' (confirmed via its own --help:
    # "Only Current is supported currently") - there is no team-scoped
    # past/future lookup, so this deliberately does not expose one rather
    # than accept a parameter that would silently do nothing (GLB-012).
    param(
        [Parameter(Mandatory)][string]$Team,
        [string]$Organization = '',
        [string]$Project = ''
    )
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    $projVal = if ($Project) { $Project } else { (Get-AdoDefaultProject) }
    $azArgs = @('boards', 'iteration', 'team', 'list', '--team', $Team, '--timeframe', 'current', '--project', $projVal, '--org', $orgVal, '--output', 'json')
    return @(Invoke-AzCli $azArgs | ConvertFrom-Json)
}

function Get-AdoIterationByPath {
    # Resolves a System.IterationPath-style value (e.g. 'Project\Sprint 26-15',
    # the shape used by -IterationPath elsewhere in this repo) to its
    # classification-node id/identifier via `az boards iteration project
    # list --path`. That command expects the classification-TREE path shape
    # (\<Project>\Iteration\<...>), which is NOT the same string as
    # System.IterationPath - the 'Iteration' segment must be inserted and a
    # leading backslash added. This is project-wide (not team-scoped), so -
    # unlike Get-AdoTeamIterations - it can resolve past/future iterations too.
    param(
        [Parameter(Mandatory)][string]$IterationPath,
        [string]$Organization = '',
        [string]$Project = ''
    )
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    $projVal = if ($Project) { $Project } else { (Get-AdoDefaultProject) }
    $segments = $IterationPath -split '\\'
    if ($segments.Count -lt 2) {
        throw "IterationPath must include the project segment, e.g. '$projVal\Sprint 26-15' (got '$IterationPath')"
    }
    $classificationPath = '\' + $segments[0] + '\Iteration\' + ($segments[1..($segments.Count - 1)] -join '\')
    $azArgs = @('boards', 'iteration', 'project', 'list', '--project', $projVal, '--path', $classificationPath, '--org', $orgVal, '--output', 'json')
    return (Invoke-AzCli $azArgs | ConvertFrom-Json)
}

function Get-AdoIterationWorkItems {
    # Returns the team-iteration work-item tree (az boards iteration team
    # list-work-items): a flat relations list where top-level items have a
    # null source/rel and children carry rel='Child' + a source id. Callers
    # resolve titles/state/type by batch-fetching the returned ids.
    param(
        [Parameter(Mandatory)][string]$Team,
        [Parameter(Mandatory)][string]$IterationId,
        [string]$Organization = '',
        [string]$Project = ''
    )
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    $projVal = if ($Project) { $Project } else { (Get-AdoDefaultProject) }
    $azArgs = @('boards', 'iteration', 'team', 'list-work-items', '--team', $Team, '--id', $IterationId, '--project', $projVal, '--org', $orgVal, '--output', 'json')
    $result = Invoke-AzCli $azArgs | ConvertFrom-Json
    # An empty iteration returns workItemRelations=null; @() on a null scalar
    # yields a one-element array containing $null, not an empty array, so
    # guard explicitly rather than trusting the array-wrap idiom here.
    if ($null -eq $result.workItemRelations) { return @() }
    return @($result.workItemRelations)
}

function Get-AdoWorkItemChildren {
    # Returns the direct children (System.LinkTypes.Hierarchy-Forward) of a
    # work item, via its relations - read-only, does not fetch child detail
    # (callers batch-fetch titles/state/type for the returned ids).
    param(
        [Parameter(Mandatory)][int]$Id,
        [string]$Organization = ''
    )
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    $azArgs = @('boards', 'work-item', 'show', '--id', "$Id", '--expand', 'relations', '--org', $orgVal, '--output', 'json')
    $wi = Invoke-AzCli $azArgs | ConvertFrom-Json
    $children = @($wi.relations | Where-Object { $_.rel -eq 'System.LinkTypes.Hierarchy-Forward' })
    return $children | ForEach-Object {
        # url ends in /_apis/wit/workItems/<id>
        [int](($_.url -split '/')[-1])
    }
}

function Get-AdoWorkItemParent {
    # Returns the current parent work-item id (via the item's own
    # System.LinkTypes.Hierarchy-Reverse relation), or $null if the item has no
    # parent. Read-only.
    param(
        [Parameter(Mandatory)][int]$Id,
        [string]$Organization = ''
    )
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    $azArgs = @('boards', 'work-item', 'show', '--id', "$Id", '--expand', 'relations', '--org', $orgVal, '--output', 'json')
    $wi = Invoke-AzCli $azArgs | ConvertFrom-Json
    $parentRelation = @($wi.relations | Where-Object { $_.rel -eq 'System.LinkTypes.Hierarchy-Reverse' }) | Select-Object -First 1
    if ($null -eq $parentRelation) { return $null }
    # url ends in /_apis/wit/workItems/<id>
    return [int](($parentRelation.url -split '/')[-1])
}

function Set-AdoWorkItemParent {
    # Re-parents a work item: its System.LinkTypes.Hierarchy-Reverse ("Parent") relation
    # is replaced by one to -NewParentId. The one write path for a move - used by
    # ado/Set-WorkItemParent.ps1.
    #
    # ONE JSON-patch document through `az rest` - the transport Update-AdoWorkItem uses
    # for System.Tags (Invoke-AdoWorkItemJsonPatch):
    #
    #   [ { op: test,   path: /rev,             value: <rev just read> },
    #     { op: remove, path: /relations/<i> },                 # the current parent link
    #     { op: add,    path: /relations/-,
    #       value: { rel: System.LinkTypes.Hierarchy-Reverse, url: {org}/_apis/wit/workItems/<new> } } ]
    #
    # Atomic: Azure DevOps applies the whole document or none of it, so a failure never
    # leaves the item parentless. (The earlier two-call form - `az boards work-item
    # relation remove` then `relation add` - could, and had to name the unlinked parent
    # in its error for a manual retry.) The index <i> comes from the read this function
    # makes, and 'test /rev' pins the document to that read, so an index that shifted
    # under a concurrent edit fails the patch instead of removing the wrong relation.
    #
    # -CurrentParentId is the parent the caller expects the item to be under: the move is
    # refused when the item is under anything else, because moving an item someone else
    # already re-parented would silently undo their decision. Omit it to move from
    # whatever the read finds. -ExpectedRev additionally refuses when the item changed
    # since the caller's snapshot.
    #
    # Already under -NewParentId: a no-op reported as Changed = $false (and, when the
    # caller says so with -CurrentParentId, decided without a read). -DryRun with
    # -CurrentParentId and no -ExpectedRev previews without a read, as it always has;
    # otherwise it reads and previews the exact document.
    param(
        [Parameter(Mandatory)][int]$Id,
        [Parameter(Mandatory)][int]$NewParentId,
        [int]$CurrentParentId = 0,
        [int]$ExpectedRev = 0,
        [string]$Organization = '',
        [switch]$DryRun
    )
    if ($NewParentId -le 0) { throw "Set-AdoWorkItemParent: -NewParentId must be a work item id; got $NewParentId." }
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }

    if ($CurrentParentId -gt 0 -and $CurrentParentId -eq $NewParentId -and $ExpectedRev -le 0) {
        Write-LogInfo "Work item #$Id is already a child of #$NewParentId - no re-parent needed."
        return [PSCustomObject]@{ Id = $Id; PreviousParentId = $CurrentParentId; NewParentId = $NewParentId; Changed = $false; rev = 0 }
    }
    if ($DryRun -and $CurrentParentId -gt 0 -and $ExpectedRev -le 0) {
        Write-LogDryRun "az rest PATCH _apis/wit/workitems/$Id (json-patch, test /rev) parent #$CurrentParentId (remove) -> #$NewParentId (add /relations/-)"
        return [PSCustomObject]@{ Id = $Id; PreviousParentId = $CurrentParentId; NewParentId = $NewParentId; Changed = $true; rev = 0 }
    }

    $current = Invoke-AzCli @('boards', 'work-item', 'show', '--id', "$Id", '--expand', 'relations', '--org', $orgVal, '--output', 'json') | ConvertFrom-Json
    $liveRev = [int](Get-AdoPropertyValue -Object $current -Name 'rev')
    if ($ExpectedRev -gt 0 -and $liveRev -ne $ExpectedRev) {
        throw "Set-AdoWorkItemParent: work item #$Id is at rev $liveRev but the caller expected rev $ExpectedRev. It changed in Azure DevOps since your snapshot - re-read it before writing."
    }

    $relations = @(ConvertTo-AdoArray (Get-AdoPropertyValue -Object $current -Name 'relations'))
    $parentIndex = -1
    $livePreviousId = 0
    $parentLinks = @()
    for ($i = 0; $i -lt $relations.Count; $i++) {
        if ([string](Get-AdoPropertyValue -Object $relations[$i] -Name 'rel') -ne 'System.LinkTypes.Hierarchy-Reverse') { continue }
        # url ends in /_apis/wit/workItems/<id>
        $parentLinks += [int](([string](Get-AdoPropertyValue -Object $relations[$i] -Name 'url') -split '/')[-1])
        if ($parentIndex -lt 0) { $parentIndex = $i; $livePreviousId = $parentLinks[0] }
    }
    # Azure DevOps allows one parent. A read showing two is a state this function does
    # not understand; removing one and adding a third would only deepen it.
    if ($parentLinks.Count -gt 1) {
        throw "Set-AdoWorkItemParent: work item #$Id has $($parentLinks.Count) parent (Hierarchy-Reverse) links (#$($parentLinks -join ', #')). Refusing to move it - repair the links on the board first."
    }
    if ($CurrentParentId -gt 0 -and $livePreviousId -ne $CurrentParentId) {
        $actual = if ($livePreviousId -gt 0) { "#$livePreviousId" } else { 'no parent' }
        throw "Set-AdoWorkItemParent: work item #$Id is under $actual, not #$CurrentParentId as expected. Re-read it before moving."
    }
    if ($livePreviousId -eq $NewParentId) {
        Write-LogInfo "Work item #$Id is already a child of #$NewParentId - no re-parent needed."
        return [PSCustomObject]@{ Id = $Id; PreviousParentId = $livePreviousId; NewParentId = $NewParentId; Changed = $false; rev = $liveRev }
    }

    $document = [System.Collections.Generic.List[object]]::new()
    $document.Add([ordered]@{ op = 'test'; path = '/rev'; value = $liveRev })
    if ($parentIndex -ge 0) { $document.Add([ordered]@{ op = 'remove'; path = "/relations/$parentIndex" }) }
    $document.Add([ordered]@{
        op    = 'add'
        path  = '/relations/-'
        value = [ordered]@{ rel = 'System.LinkTypes.Hierarchy-Reverse'; url = "$($orgVal.TrimEnd('/'))/_apis/wit/workItems/$NewParentId" }
    })

    if ($DryRun) {
        $from = if ($livePreviousId -gt 0) { "#$livePreviousId (remove /relations/$parentIndex)" } else { 'no parent' }
        Write-LogDryRun "az rest PATCH _apis/wit/workitems/$Id (json-patch, test /rev=$liveRev) parent $from -> #$NewParentId (add /relations/-)"
        return [PSCustomObject]@{ Id = $Id; PreviousParentId = $livePreviousId; NewParentId = $NewParentId; Changed = $true; rev = $liveRev }
    }
    try {
        $result = Invoke-AdoWorkItemJsonPatch -Id $Id -Document $document.ToArray() -Organization $orgVal
    } catch {
        $kept = if ($livePreviousId -gt 0) { " It is still under #${livePreviousId}: the patch is applied whole or not at all." } else { '' }
        throw "Re-parenting work item #${Id} to #${NewParentId} failed.$kept Original error: $($_.Exception.Message)"
    }
    return [PSCustomObject]@{
        Id = $Id; PreviousParentId = $livePreviousId; NewParentId = $NewParentId; Changed = $true
        rev = [int](Get-AdoPropertyValue -Object $result -Name 'rev')
    }
}

function Invoke-AdoRestJson {
    # One `az rest` call to Azure DevOps whose request and response never pass through
    # a text codec the Azure CLI chooses. Private. For payloads that must survive
    # byte-for-byte - arbitrary Unicode, multi-line - such as a PR description.
    #
    # Invoke-AzCli's UTF-8 fast path (Get-AdoCliPython) only applies when it can find
    # the CLI's bundled python.exe. Everywhere else `az` runs its python in isolated
    # mode (-I, which ignores PYTHONUTF8), where text is encoded in the ANSI code
    # page. So neither direction is trusted to az here:
    #   - request:  the JSON body is serialised with every non-ASCII character escaped
    #               as \uXXXX (and newlines as \n), so the '@file' holds pure ASCII -
    #               it reads back identically in UTF-8, cp1252 or any other codepage
    #               az might decode it with, and no raw newline ever reaches az.cmd.
    #   - response: --output-file makes az write the service's response bytes to a
    #               file untouched, and they are decoded here as strict UTF-8 (the
    #               service's charset); az's stdout, which is where knack discards
    #               characters cp1252 cannot encode, is not read at all.
    # Auth is `az rest --resource <Azure DevOps app id>`: az acquires the token from
    # the ambient `az login` session itself, so no token or header is handled here.
    # Still goes through Invoke-AzCli, the module's single az seam.
    #
    # The body is also immune to the '@file' loader's other edit: azure-cli-core strips
    # trailing line breaks from every '@file' value (rstrip(os.linesep), az 2.78.0), and
    # compact JSON never ends in one - a value's own trailing newline travels as \n.
    #
    # -ContentType is 'application/json' except for the work-item resource, which takes
    # only 'application/json-patch+json' (Invoke-AdoWorkItemJsonPatch, New-AdoWorkItem).
    #
    # -Url must not contain '&'. On the fallback path Invoke-AzCli runs az.cmd, and
    # cmd.exe treats an unquoted '&' as a command separator: observed 2026-09-30, a
    # '...?validateOnly=true&api-version=7.1' URL reached az cut at the '&', with every
    # later argument (--resource, --body) run as a separate command. So a URL carries
    # api-version as its only query parameter.
    param(
        [Parameter(Mandatory)][ValidateSet('get', 'post', 'patch')][string]$Method,
        [Parameter(Mandatory)][string]$Url,
        [AllowNull()][object]$Body = $null,
        [ValidateSet('application/json', 'application/json-patch+json')][string]$ContentType = 'application/json'
    )
    if ($Url.Contains('&')) {
        throw "Invoke-AdoRestJson: refusing a URL with '&' - cmd.exe (az.cmd) would cut the command there: $Url"
    }
    $bodyArg = $null
    $responsePath = [System.IO.Path]::GetTempFileName()
    try {
        $azArgs = @('rest', '--method', $Method, '--url', $Url, '--resource', $script:AdoAadResourceId)
        if ($null -ne $Body) {
            $json = ConvertTo-Json -InputObject $Body -Depth 10 -Compress -EscapeHandling EscapeNonAscii
            $bodyArg = New-AdoCliFileArg -Value $json
            $azArgs += @('--headers', "Content-Type=$ContentType", '--body', $bodyArg.Arg)
        }
        $azArgs += @('--output-file', $responsePath)
        $null = Invoke-AzCli $azArgs
        # throwOnInvalidBytes: a response that is not valid UTF-8 must fail here, not
        # turn into U+FFFD that a later write would make permanent.
        $raw = [System.IO.File]::ReadAllText($responsePath, [System.Text.UTF8Encoding]::new($false, $true))
        if ([string]::IsNullOrWhiteSpace($raw)) {
            throw "az rest $($Method.ToUpperInvariant()) $Url returned an empty response body."
        }
        # -DateKind String (pwsh 7.5+) keeps a string that merely looks like an ISO date
        # a string, so a value such as a description that is exactly "2026-09-30" is not
        # turned into a DateTime and then fail an exact comparison. Older pwsh lacks it.
        $parseArgs = @{}
        if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { $parseArgs['DateKind'] = 'String' }
        try {
            return ($raw | ConvertFrom-Json @parseArgs)
        } catch [System.InvalidOperationException] {
            # Same narrow retry as Invoke-AdoDevOpsInvoke.
            if ($_.Exception.Message -notmatch 'empty string') { throw }
            Write-LogDebug "Response from az rest $Url has an empty-string property name; retrying parse with -AsHashtable."
            return ($raw | ConvertFrom-Json -AsHashtable @parseArgs)
        }
    } finally {
        if ($bodyArg) { Remove-Item -LiteralPath $bodyArg.Path -Force -ErrorAction SilentlyContinue }
        Remove-Item -LiteralPath $responsePath -Force -ErrorAction SilentlyContinue
    }
}

function Get-AdoPullRequestById {
    # Read-only: GET {org}/_apis/git/pullrequests/{id} - the org-scoped lookup, which
    # needs only the PR id and returns the repository (id, name) and its project id.
    # Through Invoke-AdoRestJson, so the description comes back exactly as stored,
    # where `az repos pr show` drops what cp1252 cannot encode whenever Invoke-AzCli
    # cannot use the CLI's bundled python.exe (its UTF-8 fast path) and falls back to
    # plain `az`.
    param(
        [Parameter(Mandatory)][int]$Id,
        [string]$Organization = ''
    )
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    return (Invoke-AdoRestJson -Method get -Url "$($orgVal.TrimEnd('/'))/_apis/git/pullrequests/$($Id)?api-version=7.1")
}

function Set-AdoPullRequestDescription {
    # Replaces a PR's description with <Description> exactly: any Unicode (emoji, the
    # U+FE0F variation selector, arrows, em dashes), any number of lines. Returns the
    # PR as read back AFTER the write, which is verified identical to <Description>.
    #
    #   1. GET  {org}/_apis/git/pullrequests/{id}                      -> repo + project ids
    #   2. PATCH {org}/{project}/_apis/git/repositories/{repo}/pullrequests/{id}
    #            body {"description": ...}, Content-Type application/json
    #   3. GET  {org}/_apis/git/pullrequests/{id}                      -> compare, ordinal
    #
    # Step 3 is an independent read, not the PATCH's own response (Part 1 #20), and it
    # compares with StringComparison.Ordinal, i.e. UTF-16 code unit for code unit -
    # equivalent to comparing the UTF-8 bytes. A mismatch throws, naming the first
    # differing position, instead of reporting success over altered text.
    #
    # The check runs AFTER the PATCH, so a mismatch does not undo it: the PR keeps
    # whatever the service stored (e.g. if it ever normalised whitespace). There is
    # nothing safe to roll back to automatically - the previous description may be
    # the very thing being fixed - so the error says so and leaves the retry to the
    # caller.
    param(
        [Parameter(Mandatory)][int]$Id,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Description,
        [string]$Organization = '',
        [switch]$DryRun
    )
    Assert-AdoPullRequestDescription -Description $Description -Caller 'Set-AdoPullRequestDescription'
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    $org = $orgVal.TrimEnd('/')

    if ($DryRun) {
        # No read in a dry run, matching Update-AdoWorkItem: the repository is shown as
        # the placeholder the real run resolves from the PR id. The full text is logged
        # because dry-run output is what a reviewer reads; the length leads so a long
        # one is easy to size up.
        Write-LogDryRun "az rest PATCH $org/{project}/_apis/git/repositories/{repository of PR #$Id}/pullrequests/$($Id)?api-version=7.1 description ($($Description.Length) chars)=$Description"
        return $null
    }

    $before = Get-AdoPullRequestById -Id $Id -Organization $org
    $repository = Get-AdoPropertyValue -Object $before -Name 'repository'
    $repositoryId = [string](Get-AdoPropertyValue -Object $repository -Name 'id')
    $projectId = [string](Get-AdoPropertyValue -Object (Get-AdoPropertyValue -Object $repository -Name 'project') -Name 'id')
    if (-not $repositoryId -or -not $projectId) {
        throw "Set-AdoPullRequestDescription: PR #$Id lookup returned no repository/project id. Raw response: $($before | ConvertTo-Json -Depth 4 -Compress)"
    }
    Write-LogDebug "PR #$Id is in repository $(Get-AdoPropertyValue -Object $repository -Name 'name') ($repositoryId), project $projectId"

    $url = "$org/$projectId/_apis/git/repositories/$repositoryId/pullrequests/$($Id)?api-version=7.1"
    $null = Invoke-AdoRestJson -Method patch -Url $url -Body ([ordered]@{ description = $Description })

    $after = Get-AdoPullRequestById -Id $Id -Organization $org
    $difference = Get-AdoPullRequestDescriptionDifference -PullRequest $after -Sent $Description
    if ($difference) {
        throw ("Set-AdoPullRequestDescription: PR #$Id description read back differently from what was sent $difference. " +
               "The update WAS applied and has not been rolled back - the PR now holds the stored text.")
    }
    return $after
}

function Assert-AdoPullRequestDescription {
    # The checks a PR description must pass before it is sent, shared by the create
    # (New-AdoPullRequest) and update (Set-AdoPullRequestDescription) paths. Private.
    # -Caller prefixes each message so the error names the function the caller called.
    # Throws; returns nothing. Runs before -DryRun returns, so a dry run reports it too.
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Description,
        [Parameter(Mandatory)][string]$Caller
    )
    Assert-AdoWritableText -Value $Description -Name 'Description'
    # The service's own limit, confirmed live on a PR update: a longer
    # body is refused with InvalidArgumentValueException "... must not be longer than
    # 4000 characters". Applied to create as well: whether create enforces it
    # identically is unverified, but a longer description could never be edited
    # afterwards, and `az repos pr create` had no check at all.
    if ($Description.Length -gt 4000) {
        throw "${Caller}: Azure DevOps limits a PR description to 4000 characters; this one is $($Description.Length). Shorten it (move detail into a PR thread) and retry."
    }
    Assert-AdoWellFormedText -Value $Description -Name 'description' -Caller $Caller
}

function Assert-AdoWellFormedText {
    # Refuses text with an unpaired UTF-16 surrogate. Private. Such text has no UTF-8
    # form: ConvertTo-Json would still escape it (\ud83d), so it would be sent, stored as
    # something else, and only caught by a read-back - after the write.
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Value,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Caller
    )
    try {
        $null = [System.Text.UTF8Encoding]::new($false, $true).GetByteCount($Value)
    } catch [System.Text.EncoderFallbackException] {
        throw "${Caller}: the $Name is not well-formed Unicode - an unpaired UTF-16 surrogate at index $($_.Exception.Index). It was probably cut in the middle of an emoji; fix the text and retry."
    }
}

function Get-AdoPullRequestDescriptionDifference {
    # Compares the description a PR read back with the one that was sent, ordinally -
    # UTF-16 code unit for code unit, equivalent to comparing the UTF-8 bytes. Private.
    # Returns $null when identical, else a phrase naming the lengths and the first
    # differing position, for the caller's error message.
    param(
        [Parameter(Mandatory)][AllowNull()]$PullRequest,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Sent
    )
    # An empty description can come back as an absent property; [string]$null is ''.
    $stored = [string](Get-AdoPropertyValue -Object $PullRequest -Name 'description')
    if ([string]::Equals($stored, $Sent, [System.StringComparison]::Ordinal)) { return $null }
    $at = 0
    $shorter = [Math]::Min($stored.Length, $Sent.Length)
    while ($at -lt $shorter -and $stored[$at] -eq $Sent[$at]) { $at++ }
    $codeUnit = { param($text) if ($at -lt $text.Length) { 'U+{0:X4}' -f [int]$text[$at] } else { 'end of text' } }
    return ("(sent $($Sent.Length) chars, stored $($stored.Length)); first difference at index ${at}: " +
            "sent $(& $codeUnit $Sent), stored $(& $codeUnit $stored)")
}

function New-AdoPullRequest {
    # Creates a pull request whose description is stored exactly as given - any Unicode,
    # any number of lines, a trailing newline included - and returns the PR as read back
    # AFTER the create, verified identical to <Description>.
    #
    #   1. GET  {org}/{project}/_apis/git/repositories/{name}          -> repo + project ids
    #   2. POST {org}/{project id}/_apis/git/repositories/{repo id}/pullrequests
    #           body {sourceRefName, targetRefName, title, description, isDraft}
    #   3. GET  {org}/_apis/git/pullrequests/{id}                      -> compare, ordinal
    #
    # Replaces `az repos pr create --description @file` (ado/New-PullRequest.ps1's
    # previous transport), which the '@file' loader edited on the way in: azure-cli-core
    # strips trailing line breaks (rstrip(os.linesep); a
    # 3143-character description ending in "\n" read back as 3142), and on one Windows
    # host knack decoded the file as cp1252 and crashed on U+FE0F's
    # 0x8f byte. The create response came back on az's stdout, and nothing checked the
    # 4000-character limit. Here every request and response goes through
    # Invoke-AdoRestJson, and the title rides in the body rather than on the az.cmd
    # command line.
    #
    # Step 1 addresses the repository by name, which "Repositories - Get Repository"
    # documents ("The name or ID of the repository"); step 2 uses the ids it returns. Step 3 is the same
    # independent read-back Set-AdoPullRequestDescription makes. A mismatch throws, and
    # says the PR exists - it is not deleted, so the caller fixes the description with
    # ado/Set-PullRequestDescription.ps1 instead of opening a duplicate.
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][string]$SourceBranch,
        [Parameter(Mandatory)][string]$TargetBranch,
        [AllowEmptyString()][string]$Description = '',
        [switch]$Draft,
        [string]$Organization = '',
        [string]$Project = '',
        [switch]$DryRun
    )
    Assert-AdoWritableText -Value $Title -Name 'Title'
    Assert-AdoWellFormedText -Value $Title -Name 'title' -Caller 'New-AdoPullRequest'
    Assert-AdoPullRequestDescription -Description $Description -Caller 'New-AdoPullRequest'
    $org = $(if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }).TrimEnd('/')
    $projVal = if ($Project) { $Project } else { (Get-AdoDefaultProject) }
    # `az repos pr create` accepted a branch with or without the refs/heads/ prefix.
    $toRef = { param($branch) if ($branch.StartsWith('refs/')) { $branch } else { "refs/heads/$branch" } }
    $body = [ordered]@{
        sourceRefName = & $toRef $SourceBranch
        targetRefName = & $toRef $TargetBranch
        title         = $Title
        description   = $Description
        isDraft       = [bool]$Draft
    }

    if ($DryRun) {
        # No read in a dry run: the ids are shown as the placeholders the real run
        # resolves. The full text is logged because dry-run output is what a reviewer reads.
        Write-LogDryRun ("az rest POST $org/{project id of $projVal}/_apis/git/repositories/{id of $Repository}/pullrequests?api-version=7.1 " +
            "$($body.sourceRefName) -> $($body.targetRefName) isDraft=$($body.isDraft) title=$Title description ($($Description.Length) chars)=$Description")
        return $null
    }

    $repo = Invoke-AdoRestJson -Method get -Url "$org/$([uri]::EscapeDataString($projVal))/_apis/git/repositories/$([uri]::EscapeDataString($Repository))?api-version=7.1"
    $repositoryId = [string](Get-AdoPropertyValue -Object $repo -Name 'id')
    $projectId = [string](Get-AdoPropertyValue -Object (Get-AdoPropertyValue -Object $repo -Name 'project') -Name 'id')
    if (-not $repositoryId -or -not $projectId) {
        throw "New-AdoPullRequest: repository '$Repository' lookup returned no repository/project id. Raw response: $($repo | ConvertTo-Json -Depth 4 -Compress)"
    }

    $created = Invoke-AdoRestJson -Method post -Url "$org/$projectId/_apis/git/repositories/$repositoryId/pullrequests?api-version=7.1" -Body $body
    $id = [int](Get-AdoPropertyValue -Object $created -Name 'pullRequestId')
    if ($id -le 0) {
        throw "New-AdoPullRequest: the create returned no pullRequestId. Raw response: $($created | ConvertTo-Json -Depth 4 -Compress)"
    }

    $after = Get-AdoPullRequestById -Id $id -Organization $org
    $difference = Get-AdoPullRequestDescriptionDifference -PullRequest $after -Sent $Description
    if ($difference) {
        throw ("New-AdoPullRequest: PR #$id was created, but its description read back differently from what was sent $difference. " +
               "The PR has not been deleted; correct it with ado/Set-PullRequestDescription.ps1 -Id $id rather than opening another.")
    }
    return $after
}

function Get-AdoPullRequestStatus {
    # Read-only: `az repos pr show` (status/isDraft/mergeStatus/reviewers[] with
    # vote/isRequired). Per
    # only, not --project.
    param(
        [Parameter(Mandatory)][int]$Id,
        [string]$Organization = ''
    )
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    $azArgs = @('repos', 'pr', 'show', '--id', "$Id", '--org', $orgVal, '--output', 'json')
    return (Invoke-AzCli $azArgs | ConvertFrom-Json)
}

function Get-AdoPullRequestPolicyEvaluations {
    # Read-only: `az repos pr policy list` - the configured branch/merge policy
    # evaluations for a PR (each with configuration.type.displayName / status /
    # isBlocking). This is the real GLB-023 enforcement surface:
    # required-reviewer counts, build validation, etc. Wrapped in
    # @() because a PR with exactly one policy would otherwise parse to a
    # scalar.
    #
    # CALLERS MUST WRAP THE CALL IN @() TOO. The @() below does not survive the
    # return: PowerShell unrolls an empty array crossing the function boundary,
    # so a PR with NO policy evaluations (its target branch has no branch
    # policies - e.g. a task PR into a PBI feature branch) hands the caller
    # $null, not an empty array, and Test-AdoPullRequestMergeGate refuses to
    # bind $null. Returning with the
    # unary comma is not the fix: it makes every @()-wrapped caller count 1 for
    # an empty result.
    param(
        [Parameter(Mandatory)][int]$Id,
        [string]$Organization = ''
    )
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    $azArgs = @('repos', 'pr', 'policy', 'list', '--id', "$Id", '--org', $orgVal, '--output', 'json')
    return @(Invoke-AzCli $azArgs | ConvertFrom-Json)
}

function Test-AdoPullRequestTestPlanComplete {
    # Pure (no az calls): advisory check of the PR description's `## Test plan`
    # checkbox list. NOT part of Test-AdoPullRequestMergeGate —
    # deliberately did not add a runtime for test-plan checkbox parsing; [GLB-023]'s
    # "test plan complete" is honored by review discipline ([HND-033]) and close-out
    # in author-pr-description-and-threads, not by the mechanical ADO-policy gate.
    param([AllowEmptyString()][string]$Description)
    $blockers = @()

    if ([string]::IsNullOrWhiteSpace($Description)) {
        return [PSCustomObject]@{
            Passed   = $false
            Blockers = @('PR description has no ## Test plan section')
        }
    }

    if ($Description -notmatch '(?im)^##\s+Test plan\s*$') {
        return [PSCustomObject]@{
            Passed   = $false
            Blockers = @('PR description has no ## Test plan section')
        }
    }

    if ($Description -match '(?is)(?:^|\r?\n)##\s+Test plan\s*\r?\n(.*?)(?=\r?\n##\s|\z)') {
        $section = $Matches[1]
        if ([string]::IsNullOrWhiteSpace($section)) {
            $blockers += 'Test plan section is empty (no checklist items under ## Test plan)'
        } else {
            $unchecked = [regex]::Matches($section, '(?m)^\s*-\s*\[\s*\]\s*')
            if ($unchecked.Count -gt 0) {
                $blockers += "Test plan has $($unchecked.Count) unchecked item(s) (- [ ] remaining; complete per [HND-033] before merge)"
            }
        }
    } else {
        $blockers += 'Test plan section is empty or malformed (expected checklist items under ## Test plan)'
    }

    return [PSCustomObject]@{
        Passed   = ($blockers.Count -eq 0)
        Blockers = $blockers
    }
}

function Test-AdoPullRequestMergeGate {
    # Pure (no az calls): evaluates the mechanical [GLB-023] merge gate
    # from already-fetched PR status + policy-evaluation data — i.e. what ADO
    # reports: active/non-draft, mergeStatus, required-reviewer votes, blocking
    # branch/merge policies. Test-plan checkbox completion is intentionally
    # excluded; use Test-AdoPullRequestTestPlanComplete separately
    # for an advisory read of the PR description only.
    # Returns @{ Passed = <bool>; Blockers = <string[]> } - never throws, so
    # callers (a read-only report vs. a refusing mutation) decide what to do
    # with a failed gate.
    param(
        [Parameter(Mandatory)]$PullRequest,
        [Parameter(Mandatory)][AllowEmptyCollection()][array]$PolicyEvaluations
    )
    # Local, not inherited: a function imported from a module runs in the
    # module's OWN session state, which defaults ErrorActionPreference to
    # 'Continue' regardless of the calling script's ':Stop' setting. Without this, a property-path bug against this
    # externally-sourced shape (confirmed live 2026-07-09) silently skips the
    # affected check instead of failing closed - exactly what happened when
    # `.isBlocking` was read at the wrong nesting level: the gate reported PASS
    # while a real merge went through.
    $ErrorActionPreference = 'Stop'
    $blockers = @()

    if ($PullRequest.status -ne 'active') {
        $blockers += "PR status is '$($PullRequest.status)', not 'active'"
    }
    if ($PullRequest.isDraft) {
        $blockers += 'PR is a draft'
    }
    # Review finding: reviewers/policies can be green while the
    # branch still has merge conflicts or the async merge hasn't been computed
    # yet - mergeStatus is ADO's own signal for that and must gate independently
    # of the policy-evaluation list, which does not cover it.
    if ($PullRequest.mergeStatus -ne 'succeeded') {
        $blockers += "Merge status is '$($PullRequest.mergeStatus)', not 'succeeded' (possible conflicts or not yet computed)"
    }

    $reviewers = @($PullRequest.reviewers)
    foreach ($reviewer in $reviewers) {
        if (-not $reviewer.isRequired) { continue }
        # ADO vote scale: -10 rejected, -5 waiting on author, 0 no vote,
        # 5 approved with suggestions, 10 approved. Anything below 5 is not
        # an approval.
        if ($reviewer.vote -lt 5) {
            $blockers += "Required reviewer '$($reviewer.displayName)' has not approved (vote $($reviewer.vote))"
        }
    }

    foreach ($policyEval in $PolicyEvaluations) {
        # isBlocking lives under .configuration, NOT top-level (confirmed live
        # via `az repos pr policy list` 2026-07-09 - top-level fields are only
        # artifactId/completedDate/configuration/context/evaluationId/
        # startedDate/status).
        if (-not $policyEval.configuration.isBlocking) { continue }
        if ($policyEval.status -in @('approved', 'notApplicable')) { continue }
        $policyName = $policyEval.configuration.type.displayName
        $blockers += "Blocking policy '$policyName' status is '$($policyEval.status)', not 'approved'"
    }

    return [PSCustomObject]@{
        Passed   = ($blockers.Count -eq 0)
        Blockers = $blockers
    }
}

function Complete-AdoPullRequest {
    # Mutating: `az repos pr update --status completed`. Callers (only
    # ado/Complete-PullRequest.ps1) are responsible for the [GLB-024]
    # human-direction check and the [GLB-023] gate check via
    # Test-AdoPullRequestMergeGate before calling this - it performs no gate
    # check itself, matching the rest of this module's read/write split.
    param(
        [Parameter(Mandatory)][int]$Id,
        [switch]$DeleteSourceBranch,
        [switch]$Squash,
        [string]$Organization = '',
        [switch]$DryRun
    )
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    $azArgs = @('repos', 'pr', 'update', '--id', "$Id", '--status', 'completed')
    if ($DeleteSourceBranch) { $azArgs += @('--delete-source-branch', 'true') }
    if ($Squash) { $azArgs += @('--squash', 'true') }
    $azArgs += @('--org', $orgVal, '--output', 'json')
    if ($DryRun) { Write-LogDryRun "az $($azArgs -join ' ')"; return $null }
    return (Invoke-AzCli $azArgs | ConvertFrom-Json)
}

function Set-AdoPullRequestAutoComplete {
    # Mutating: `az repos pr update --auto-complete true/false`. Arms (or
    # disarms) ADO's deferred-merge flag: the PR completes automatically once
    # required-reviewer votes and blocking branch/merge policies pass, without
    # bypassing them. Callers
    # (only ado/Set-PullRequestAutoComplete.ps1) are responsible for the
    # [GLB-024] human-direction check before calling this, matching
    # Complete-AdoPullRequest's read/write split.
    param(
        [Parameter(Mandatory)][int]$Id,
        [Parameter(Mandatory)][bool]$Enabled,
        [switch]$DeleteSourceBranch,
        [switch]$Squash,
        [string]$Organization = '',
        [switch]$DryRun
    )
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    $autoCompleteVal = if ($Enabled) { 'true' } else { 'false' }
    $azArgs = @('repos', 'pr', 'update', '--id', "$Id", '--auto-complete', $autoCompleteVal)
    if ($DeleteSourceBranch) { $azArgs += @('--delete-source-branch', 'true') }
    if ($Squash) { $azArgs += @('--squash', 'true') }
    $azArgs += @('--org', $orgVal, '--output', 'json')
    if ($DryRun) { Write-LogDryRun "az $($azArgs -join ' ')"; return $null }
    return (Invoke-AzCli $azArgs | ConvertFrom-Json)
}

function Add-AdoPullRequestWorkItemLink {
    # Mutating: `az repos pr work-item add`. Creates the durable work-item <-> PR
    # ArtifactLink (ADO-003).
    #
    # This is not cosmetic: a repository that enforces a work-item-linking policy
    # on main so a PR raised without one lands with that
    # policy in 'rejected' state and cannot merge until a human links something.
    param(
        [Parameter(Mandatory)][int]$PullRequestId,
        [Parameter(Mandatory)][int[]]$WorkItemId,
        [string]$Organization = '',
        [switch]$DryRun
    )
    $orgVal = if ($Organization) { $Organization } else { (Get-AdoDefaultOrganization) }
    $azArgs = @('repos', 'pr', 'work-item', 'add', '--id', "$PullRequestId", '--work-items') +
        @($WorkItemId | ForEach-Object { "$_" }) +
        @('--org', $orgVal, '--output', 'json')
    if ($DryRun) { Write-LogDryRun "az $($azArgs -join ' ')"; return $null }
    return (Invoke-AzCli $azArgs | ConvertFrom-Json)
}

#region Repositories, refs and pushes

function Get-AdoRepository {
    # Returns the repository object for <RepositoryName>, or $null when it does not
    # exist. Deliberately lists and filters client-side rather than calling
    # `az repos show`: show exits non-zero for an unknown repository, which
    # Invoke-AzCli surfaces as a throw - useless for an existence check, which is
    # the only reason this function exists (a provisioning step must be safely
    # re-runnable). Name comparison is ordinal-ignore-case, matching ADO's own
    # case-insensitive repository naming.
    param(
        [Parameter(Mandatory)][string]$RepositoryName,
        [string]$Organization = '',
        [string]$Project = ''
    )
    $azArgs = @('repos', 'list') + (Get-AdoScopeArgs -Organization $Organization -Project $Project) + @('--output', 'json')
    $repos = @(Invoke-AzCli $azArgs | ConvertFrom-Json)
    foreach ($repo in $repos) {
        # A skipped $null guard is not paranoia: an az command that writes nothing to
        # stdout makes `@('' | ConvertFrom-Json)` a ONE-element array holding $null,
        # and dotting into it throws PropertyNotFoundException under Set-StrictMode.
        if ($null -eq $repo) { continue }
        if ($repo.name -and $repo.name.Equals($RepositoryName, [System.StringComparison]::OrdinalIgnoreCase)) { return $repo }
    }
    return $null
}

function Get-AdoRepositoryRef {
    # Returns the ref object for heads/<Branch>, or $null when absent.
    #
    # `az repos ref list --filter` is a PREFIX filter, not an exact match: filtering
    # on heads/development also returns heads/development-spike. Every hit is
    # therefore re-checked against the exact full ref name here, so an
    # idempotency check cannot mistake a similarly-named branch for the one it is
    # about to create.
    param(
        [Parameter(Mandatory)][string]$RepositoryName,
        [Parameter(Mandatory)][string]$Branch,
        [string]$Organization = '',
        [string]$Project = ''
    )
    $azArgs = @('repos', 'ref', 'list', '--repository', $RepositoryName, '--filter', "heads/$Branch") + (Get-AdoScopeArgs -Organization $Organization -Project $Project) + @('--output', 'json')
    # Wrapped in @() so a single match (a bare object from ConvertFrom-Json) stays
    # indexable - .
    $refs = @(Invoke-AzCli $azArgs | ConvertFrom-Json)
    foreach ($ref in $refs) {
        if ($null -eq $ref) { continue }
        if ($ref.name -eq "refs/heads/$Branch") { return $ref }
    }
    return $null
}

function New-AdoRepositoryRef {
    # Creates refs/heads/<Branch> at <ObjectId>.
    param(
        [Parameter(Mandatory)][string]$RepositoryName,
        [Parameter(Mandatory)][string]$Branch,
        [Parameter(Mandatory)][string]$ObjectId,
        [string]$Organization = '',
        [string]$Project = '',
        [switch]$DryRun
    )
    $azArgs = @('repos', 'ref', 'create', '--name', "heads/$Branch", '--object-id', $ObjectId, '--repository', $RepositoryName) + (Get-AdoScopeArgs -Organization $Organization -Project $Project) + @('--output', 'json')
    if ($DryRun) { Write-LogDryRun "az $($azArgs -join ' ')"; return $null }
    return (Invoke-AzCli $azArgs | ConvertFrom-Json)
}

function New-AdoPush {
    # Pushes a commit through the git/pushes REST resource - the only way to put the
    # first commit into a freshly created repository without a local clone, credential
    # helper, or `git push`.
    #
    # An all-zero oldObjectId is the REST contract's "this ref does not exist yet",
    # which is what makes this work on a repository with no commits.
    #
    # <Files> is an ordered map of repo-relative path -> UTF-8 text content. Binary
    # content is not supported (changes are sent as rawtext).
    #
    # Content is written into the blob byte for byte. This resource is not `git
    # add`, so core.autocrlf never sees it and CRLF in <Files> becomes CRLF in the
    # repository - callers normalise their own line endings before calling.
    param(
        [Parameter(Mandatory)][string]$RepositoryId,
        [Parameter(Mandatory)][string]$Branch,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Files,
        [string]$Comment = 'Initial commit',
        [string]$OldObjectId = '0000000000000000000000000000000000000000',
        [string]$Organization = '',
        [string]$Project = '',
        [switch]$DryRun
    )
    # Commit message and blob content both land in the repository permanently, so both
    # get the U+FFFD guard. This path took three review rounds to find because it is
    # the one write that carries no `az` CLI flag - it builds a JSON body for
    # `az devops invoke` - so every grep for --title/--description/--comment missed it.
    # Its only caller passes a literal message and files read off local disk, which is
    # exactly the "no caller exercises it, so it looks safe" reasoning that left
    # Set-AdoWorkItemLink unguarded through two rounds. A seed template containing
    # U+FFFD is itself a mis-encoded template worth failing on.
    Assert-AdoWritableText -Value $Comment -Name 'Comment'
    Assert-AdoWritableText -Fields $Files
    $projVal = if ($Project) { $Project } else { (Get-AdoDefaultProject) }
    $changes = @()
    foreach ($path in $Files.Keys) {
        $itemPath = if ($path.StartsWith('/')) { $path } else { "/$path" }
        $changes += @{
            changeType = 'add'
            item       = @{ path = $itemPath }
            newContent = @{ content = [string]$Files[$path]; contentType = 'rawtext' }
        }
    }
    $body = @{
        refUpdates = @(@{ name = "refs/heads/$Branch"; oldObjectId = $OldObjectId })
        commits    = @(@{ comment = $Comment; changes = $changes })
    }
    $route = @("project=$projVal", "repositoryId=$RepositoryId")
    if ($DryRun) { Write-LogDryRun "az devops invoke POST git/pushes ($($route -join ' ')) - $($changes.Count) file(s) onto refs/heads/$Branch"; return $null }
    return (Invoke-AdoDevOpsInvoke -Area 'git' -Resource 'pushes' -RouteParameters $route -HttpMethod 'POST' -Body $body -Organization $Organization)
}

#endregion


Export-ModuleMember -Function `
    Get-AdoDefaultOrganization, Get-AdoDefaultProject, Get-AdoScopeArgs, Invoke-AzCli, Get-AdoCliPython, `
    Assert-AdoAuthenticated, Get-AdoRepositoryId, Assert-AdoWritableText, `
    Get-AdoWorkItemTypeRequiredFields, Get-AdoWorkItemCreateAutoSuppliedField, `
    Get-AdoWorkItemTypeFields, Resolve-AdoFieldValueRejection, `
    Get-AdoPropertyValue, ConvertTo-AdoArray, Test-AdoWorkItemFieldValuePresent, Test-AdoWorkItemTypeHasProcessTemplateDefault, `
    Test-AdoCheckboxHtml, Format-AdoCheckboxHtml, Get-AdoCheckboxFieldLine, Resolve-AdoCheckboxFieldValue, Assert-AdoWorkItemRequiredFields, `
    New-AdoWorkItem, Add-AdoWorkItemRelation, `
    Invoke-AdoDevOpsInvoke, Get-AdoResponseId, New-AdoPullRequestThread, Add-AdoPullRequestThreadComment, `
    Set-AdoPullRequestThreadStatus, Get-AdoPullRequestThreads, Select-AdoPullRequestThread, New-AdoCliFileArg, `
    Find-AdoWorkItems, Get-AdoWorkItemsBatch, Set-AdoWorkItemState, Update-AdoWorkItem, `
    Set-AdoWorkItemLink, Remove-AdoWorkItemLink, Add-AdoWorkItemComment, Get-AdoWorkItemComment, Get-AdoTeamIterations, `
    Get-AdoIterationByPath, Get-AdoIterationWorkItems, Get-AdoWorkItemChildren, Get-AdoWorkItemParent, Set-AdoWorkItemParent, `
    Get-AdoPullRequestStatus, Get-AdoPullRequestPolicyEvaluations, Test-AdoPullRequestTestPlanComplete, Test-AdoPullRequestMergeGate, `
    Complete-AdoPullRequest, Set-AdoPullRequestAutoComplete, Add-AdoPullRequestWorkItemLink, `
    Get-AdoPullRequestById, Set-AdoPullRequestDescription, New-AdoPullRequest, `
    Get-AdoRepository, Get-AdoRepositoryRef, New-AdoRepositoryRef, New-AdoPush

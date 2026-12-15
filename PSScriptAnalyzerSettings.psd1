<#
    PSScriptAnalyzer settings for Hexcie.

        Invoke-ScriptAnalyzer -Path ./tooling -Recurse -Settings ./PSScriptAnalyzerSettings.psd1

    Must be clean before a PR. Each excluded rule is a deliberate convention.
#>
@{
    IncludeDefaultRules = $true
    ExcludeRules = @(
        # Assert-* helpers read better than Test-* for functions that throw.
        'PSUseApprovedVerbs',
        # Console tools write to the host on purpose so output survives redirection.
        'PSAvoidUsingWriteHost',
        # Mutating scripts expose -DryRun instead of -WhatIf/ShouldProcess.
        'PSUseShouldProcessForStateChangingFunctions',
        # Some helper names read correctly with plural nouns.
        'PSUseSingularNouns',
        # Entry scripts carry comment help; internal helpers carry inline comments.
        'PSProvideCommentHelp',
        # pwsh 7 reads UTF-8 without a BOM; files are LF/no-BOM.
        'PSUseBOMForUnicodeEncodedFile'
    )
}

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../hooks/LeakScan.psm1') -Force
    $script:Deny = [System.Collections.Generic.HashSet[string]]::new()
    [void]$script:Deny.Add((Get-LeakScanHash -Text 'contoso'))
    [void]$script:Deny.Add((Get-LeakScanHash -Text '11111111-2222-3333-4444-555555555555'))
}

Describe 'Get-LeakScanWord' {
    It 'splits on punctuation and camelCase' {
        $w = Get-LeakScanWord -Line 'ContosoAgents.Policy svc_contoso_bot'
        $w | Should -Contain 'contoso'
        $w | Should -Contain 'agents'
        $w | Should -Contain 'contosoagents'
    }
}

Describe 'Find-LeakInText' {
    It 'finds a denied word in a host name' {
        $r = @(Find-LeakInText -Text "see https://dev.azure.com/Contoso/Project" -DenyHashes $script:Deny)
        $r.Kind | Should -Contain 'denied-word'
    }
    It 'finds a denied word inside a camelCase identifier' {
        $r = @(Find-LeakInText -Text 'Import-Module ContosoAgents' -DenyHashes $script:Deny)
        $r.Kind | Should -Contain 'denied-word'
    }
    It 'does not flag a word that only contains a denied word' {
        $r = @(Find-LeakInText -Text 'contosoish words' -DenyHashes $script:Deny)
        $r | Should -BeNullOrEmpty
    }
    It 'finds a denied GUID' {
        $r = @(Find-LeakInText -Text 'tenant 11111111-2222-3333-4444-555555555555 here' -DenyHashes $script:Deny)
        $r.Kind | Should -Contain 'denied-guid'
    }
    It 'finds a Luhn-valid card number' {
        $text = 'card 4111111111111111 used' # leakscan:allow
        $r = @(Find-LeakInText -Text ($text -replace ' # leakscan:allow', '') -DenyHashes $script:Deny)
        $r.Kind | Should -Contain 'card-number'
    }
    It 'ignores a long number that fails Luhn' {
        $r = @(Find-LeakInText -Text 'id 4111111111111112' -DenyHashes $script:Deny)
        $r | Should -BeNullOrEmpty
    }
    It 'finds a secret assignment' {
        $r = @(Find-LeakInText -Text ('password = "' + 'hunter2hunter2' + '"') -DenyHashes $script:Deny)
        $r.Kind | Should -Contain 'secret-assignment'
    }
    It 'skips a line marked leakscan:allow' {
        $r = @(Find-LeakInText -Text 'Contoso fixture leakscan:allow' -DenyHashes $script:Deny)
        $r | Should -BeNullOrEmpty
    }
    It 'reports line numbers, never the value' {
        $r = @(Find-LeakInText -Text "ok`nContoso" -DenyHashes $script:Deny)
        $r[0].Line | Should -Be 2
        $r[0].PSObject.Properties.Name | Should -Not -Contain 'Value'
    }
}

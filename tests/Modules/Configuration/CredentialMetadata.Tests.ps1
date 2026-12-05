BeforeAll {
    $modulePath = Join-Path $PSScriptRoot '..\..\..\src\Modules\Configuration\CredentialMetadata.psm1'
    Import-Module $modulePath -Force
    $originalLocalAppData = $env:LOCALAPPDATA
}

AfterAll {
    $env:LOCALAPPDATA = $originalLocalAppData
    Remove-Module -Name CredentialMetadata -Force -ErrorAction SilentlyContinue
}

Describe 'Credential metadata repository' {
    BeforeEach {
        $env:LOCALAPPDATA = Join-Path $TestDrive ('local-app-data-' + [guid]::NewGuid().ToString('N'))
    }

    It 'returns an empty collection when no metadata file exists' {
        @(Get-PACredentialRecord).Count | Should -Be 0
    }

    It 'creates and retrieves non-secret metadata' {
        $entry = Add-PACredentialRecord -Name 'Development account' -Category 'Development' -TargetName 'PasswordAssistant:synthetic-one'

        $result = Get-PACredentialRecord
        $result.Count | Should -Be 1
        $result[0].Id | Should -Be $entry.Id
        $result[0].Name | Should -Be 'Development account'
        $result[0].Category | Should -Be 'Development'
        $result[0].TargetName | Should -Be 'PasswordAssistant:synthetic-one'

        $metadataPath = Join-Path $env:LOCALAPPDATA 'PasswordAssistant\credentials.json'
        $rawContent = Get-Content -LiteralPath $metadataPath -Raw
        $rawContent | Should -Not -Match '"Password"\s*:'
        $rawContent | Should -Not -Match 'Synthetic-Test-Password'
    }

    It 'rejects duplicate names' {
        Add-PACredentialRecord -Name 'Duplicate' -TargetName 'PasswordAssistant:one' | Out-Null

        { Add-PACredentialRecord -Name 'Duplicate' -TargetName 'PasswordAssistant:two' } |
            Should -Throw
    }

    It 'updates a credential label and category' {
        $entry = Add-PACredentialRecord -Name 'Old label' -Category 'Old' -TargetName 'PasswordAssistant:update'

        Update-PACredentialRecord -Id ([guid]$entry.Id) -Name 'New label' -Category 'Production' | Out-Null

        $result = Get-PACredentialRecord
        $result[0].Name | Should -Be 'New label'
        $result[0].Category | Should -Be 'Production'
        $result[0].TargetName | Should -Be 'PasswordAssistant:update'
    }

    It 'deletes a metadata entry' {
        $entry = Add-PACredentialRecord -Name 'Delete me' -TargetName 'PasswordAssistant:delete'

        Remove-PACredentialRecord -Id ([guid]$entry.Id) | Should -BeTrue
        @(Get-PACredentialRecord).Count | Should -Be 0
    }

    It 'assigns and removes a unique global shortcut' {
        $first = Add-PACredentialRecord -Name 'First shortcut' -TargetName 'PasswordAssistant:shortcut-one'
        $second = Add-PACredentialRecord -Name 'Second shortcut' -TargetName 'PasswordAssistant:shortcut-two'

        Set-PACredentialShortcut -Id ([guid]$first.Id) -Shortcut 'Ctrl+Alt+1' | Out-Null

        (Get-PACredentialRecord | Where-Object { $_.Id -eq $first.Id }).Shortcut |
            Should -Be 'Ctrl+Alt+1'

        { Set-PACredentialShortcut -Id ([guid]$second.Id) -Shortcut 'Ctrl+Alt+1' } |
            Should -Throw

        Set-PACredentialShortcut -Id ([guid]$first.Id) -Shortcut '' | Out-Null
        (Get-PACredentialRecord | Where-Object { $_.Id -eq $first.Id }).Shortcut |
            Should -Be ''
    }

    It 'rejects malformed metadata instead of overwriting it' {
        $metadataDirectory = Join-Path $env:LOCALAPPDATA 'PasswordAssistant'
        $null = New-Item -ItemType Directory -Path $metadataDirectory -Force
        Set-Content -LiteralPath (Join-Path $metadataDirectory 'credentials.json') -Value '{ invalid json'

        { Add-PACredentialRecord -Name 'Must not overwrite' -TargetName 'PasswordAssistant:bad-file' } |
            Should -Throw
    }
}

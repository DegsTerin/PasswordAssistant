BeforeAll {
    $modulePath = Join-Path $PSScriptRoot '..\..\..\src\Modules\Credentials\CredentialService.psm1'
    Import-Module $modulePath -Force
    Import-Module (Join-Path $PSScriptRoot '..\..\..\src\Modules\Credentials\CredentialManager.psm1') -Force
}

AfterAll {
    Remove-Module -Name CredentialService -Force -ErrorAction SilentlyContinue
}

Describe 'Credential lifecycle service' {
    It 'creates, updates, retrieves, and deletes a synthetic credential' -Skip:(-not $IsWindows) {
        $originalLocalAppData = $env:LOCALAPPDATA
        $env:LOCALAPPDATA = Join-Path $TestDrive ('service-test-' + [guid]::NewGuid().ToString('N'))
        $initialPassword = ConvertTo-SecureString 'Synthetic-Initial-Password' -AsPlainText -Force
        $replacementPassword = ConvertTo-SecureString 'Synthetic-Replacement-Password' -AsPlainText -Force
        $created = $null

        try {
            $created = New-PACredential -Name 'Service test account' -Category 'Testing' -UserName 'synthetic-user' -Password $initialPassword

            $created | Should -Not -BeNullOrEmpty
            $stored = Get-PAStoredCredential -TargetName $created.TargetName
            $stored.UserName | Should -Be 'synthetic-user'
            $stored.Password.Length | Should -Be $initialPassword.Length
            $stored.Password.Dispose()

            Set-PACredential -Id ([guid]$created.Id) -Name 'Updated service account' -Category 'Updated' -Password $replacementPassword -Confirm:$false | Out-Null

            $updated = Get-PACredential | Where-Object { $_.Id -eq $created.Id }
            $updated.Name | Should -Be 'Updated service account'
            $updated.Category | Should -Be 'Updated'

            $storedUpdated = Get-PAStoredCredential -TargetName $created.TargetName
            $storedUpdated.UserName | Should -Be 'synthetic-user'
            $storedUpdated.Password.Length | Should -Be $replacementPassword.Length
            $storedUpdated.Password.Dispose()

            Set-PACredential -Id ([guid]$created.Id) -Name 'Updated service account' -Category 'Updated' -UserName 'updated-synthetic-user' -Confirm:$false | Out-Null

            $storedUserNameUpdated = Get-PAStoredCredential -TargetName $created.TargetName
            $storedUserNameUpdated.UserName | Should -Be 'updated-synthetic-user'
            $storedUserNameUpdated.Password.Length | Should -Be $replacementPassword.Length
            $storedUserNameUpdated.Password.Dispose()

            Remove-PAStoredCredential -TargetName $created.TargetName -Confirm:$false | Should -BeTrue
            Restore-PACredential -Id $created.Id -UserName 'restored-user' -Password $replacementPassword
            $restored = Get-PAStoredCredential -TargetName $created.TargetName
            try {
                $restored.UserName | Should -Be 'restored-user'
                $restored.Password.Length | Should -Be $replacementPassword.Length
            }
            finally {
                $restored.Password.Dispose()
            }

            Remove-PACredential -Id ([guid]$created.Id) -Confirm:$false | Should -BeTrue
            Get-PAStoredCredential -TargetName $created.TargetName | Should -BeNullOrEmpty
        }
        finally {
            if ($created) {
                Remove-PACredential -Id ([guid]$created.Id) -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
            }

            $initialPassword.Dispose()
            $replacementPassword.Dispose()
            $env:LOCALAPPDATA = $originalLocalAppData
        }
    }
}

Describe 'Credential edits and recovery' {
    BeforeEach {
        InModuleScope CredentialService {
            $script:previousAppData = $env:LOCALAPPDATA
            $env:LOCALAPPDATA = Join-Path $TestDrive ([guid]::NewGuid().ToString())
            $script:entry = Add-PACredentialRecord -Name 'First' -Category 'Work' -TargetName 'PasswordAssistant:first'
            $script:replacement = ConvertTo-SecureString 'Synthetic-replacement' -AsPlainText -Force
            Mock Set-PAStoredCredential {}
        }
    }

    AfterEach {
        InModuleScope CredentialService {
            $replacement.Dispose()
            $env:LOCALAPPDATA = $previousAppData
        }
    }

    It 'refuses a duplicate name before writing the replacement password' {
        InModuleScope CredentialService {
            Add-PACredentialRecord -Name 'Second' -TargetName 'PasswordAssistant:second' | Out-Null
            { Set-PACredential -Id $entry.Id -Name ' second ' -Password $replacement } |
                Should -Throw '*name already exists*'
            Should -Invoke Set-PAStoredCredential -Times 0 -Exactly
        }
    }

    It 'restores the previous user name and password when the metadata write fails' {
        InModuleScope CredentialService {
            $original = ConvertTo-SecureString 'Synthetic-original' -AsPlainText -Force
            Mock Get-PAStoredCredential { [pscustomobject]@{ UserName = 'original'; Password = $original } }
            Mock Update-PACredentialRecord { throw 'Metadata write failed.' }
            $writes = [System.Collections.Generic.List[object]]::new()
            Mock Set-PAStoredCredential { $writes.Add(@{ UserName = $UserName; Password = $Password }) }

            { Set-PACredential -Id $entry.Id -Name 'Renamed' -UserName 'new' -Password $replacement } |
                Should -Throw '*Metadata write failed*'
            $writes.Count | Should -Be 2
            $writes[0].UserName | Should -Be 'new'
            [object]::ReferenceEquals($writes[0].Password, $replacement) | Should -BeTrue
            $writes[1].UserName | Should -Be 'original'
            [object]::ReferenceEquals($writes[1].Password, $original) | Should -BeTrue
            (Get-PACredentialRecord).Name | Should -Be 'First'
        }
    }

    It 'restores the missing vault entry and retains all metadata' {
        InModuleScope CredentialService {
            Set-PACredentialShortcut -Id $entry.Id -Shortcut 'Ctrl+Alt+Shift+F2' | Out-Null
            $before = Get-PACredentialRecord | ConvertTo-Json
            Mock Get-PAStoredCredential { $null }
            Restore-PACredential -Id $entry.Id -UserName 'synthetic' -Password $replacement
            Should -Invoke Set-PAStoredCredential -Times 1 -Exactly -ParameterFilter {
                $TargetName -eq $entry.TargetName -and $UserName -eq 'synthetic' -and $Password -eq $replacement
            }
            (Get-PACredentialRecord | ConvertTo-Json) | Should -BeExactly $before
        }
    }

    It 'refuses recovery if another edit has already restored the password' {
        InModuleScope CredentialService {
            Mock Get-PAStoredCredential { [pscustomobject]@{ Password = $replacement.Copy() } }
            { Restore-PACredential -Id $entry.Id -Password $replacement } | Should -Throw '*already exists*'
            Should -Invoke Set-PAStoredCredential -Times 0 -Exactly
        }
    }

    It 'refuses a competing edit before changing the vault' {
        InModuleScope CredentialService {
            $lock = Open-PACredentialWriteLock
            try {
                { Set-PACredential -Id $entry.Id -Name 'Renamed' -Password $replacement } | Should -Throw
                Should -Invoke Set-PAStoredCredential -Times 0 -Exactly
            }
            finally {
                $lock.Dispose()
            }
        }
    }
}

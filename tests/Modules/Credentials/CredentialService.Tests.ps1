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
        $replacementPassword = ConvertTo-SecureString 'Synthetic-Updated-Password' -AsPlainText -Force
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
            $matchesReplacement = [Net.NetworkCredential]::new('', $storedUpdated.Password).Password -ceq 'Synthetic-Updated-Password'
            $matchesReplacement | Should -BeTrue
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

    It 'refuses stale deletions before reading the vault' {
        InModuleScope CredentialService {
            $null = Set-PACredential -Id $entry.Id -Name 'Renamed'
            Mock Get-PAStoredCredential { throw 'Unexpected vault read' }
            { Remove-PACredential -Id $entry.Id -ExpectedRevision $entry.Revision -Confirm:$false } | Should -Throw '*changed*'
            Should -Invoke Get-PAStoredCredential -Times 0
            (Get-PACredentialRecord).Name | Should -Be 'Renamed'
        }
    }

    It 'reports an unsuccessful cleanup after an index creation error' {
        InModuleScope CredentialService {
            Mock Add-PACredentialRecord { throw 'Fixture write failure' }
            Mock Remove-PAStoredCredential { $false }
            { New-PACredential -Name 'New' -Password $replacement } | Should -Throw '*vault cleanup was not confirmed*'
        }
    }

    It 'compensates a vault deletion when the index cannot be written' {
        InModuleScope CredentialService {
            Mock Get-PAStoredCredential { [pscustomobject]@{ UserName = 'previous'; Password = $replacement.Copy() } }
            Mock Remove-PAStoredCredential { $true }
            Mock Remove-PACredentialRecord { throw 'Synthetic write error' }
            { Remove-PACredential -Id $entry.Id -Confirm:$false } | Should -Throw '*Synthetic write error*'
            Should -Invoke Set-PAStoredCredential -Times 1 -Exactly -ParameterFilter { $UserName -eq 'previous' -and $TargetName -eq $entry.TargetName }
            (Get-PACredentialRecord).Id | Should -Be $entry.Id
        }
    }

    It 'does not overwrite an edit made after the form was opened' {
        InModuleScope CredentialService {
            $revision = $entry.Revision
            Set-PACredential -Id $entry.Id -Name 'Other session' | Out-Null
            { Set-PACredential -Id $entry.Id -Name 'Stale' -ExpectedRevision $revision } | Should -Throw '*another session*'
            (Get-PACredentialRecord).Name | Should -Be 'Other session'
        }
    }

    It 'keeps the synthetic password out of metadata, backup and service output' {
        InModuleScope CredentialService {
            $created = New-PACredential -Name 'Safe label' -Password $replacement
            $output = $created | Out-String
            Mock Get-PAStoredCredential { [pscustomobject]@{ Password = $replacement.Copy(); UserName = 'test' } }
            $output += Set-PACredential -Id $created.Id -Name 'Edited' -Password $replacement *>&1 | Out-String
            Mock Get-PAStoredCredential { $null }
            $output += Restore-PACredential -Id $created.Id -Password $replacement *>&1 | Out-String
            $dir = Join-Path $env:LOCALAPPDATA 'PasswordAssistant'
            $observed = $output + (Get-Content -LiteralPath "$dir/credentials.json" -Raw) + (Get-Content -LiteralPath "$dir/credentials.json.bak" -Raw)
            $observed.Contains('Synthetic-replacement') | Should -BeFalse
        }
    }

    It 'checks the password size before a vault write' {
        InModuleScope CredentialService {
            $secret = [Security.SecureString]::new()
            try {
                { New-PACredential -Name 'Empty' -Password $secret } | Should -Throw
                foreach ($i in 1..1280) { $secret.AppendChar('x') }
                New-PACredential -Name 'Maximum' -Password $secret | Out-Null
                $secret.AppendChar('x')
                { New-PACredential -Name 'Oversize' -Password $secret } | Should -Throw
                Should -Invoke Set-PAStoredCredential -Times 1 -Exactly
            }
            finally { $secret.Dispose() }
        }
    }

    It 'deletes a record whose vault entry is already absent and is safe to repeat' {
        InModuleScope CredentialService {
            Mock Get-PAStoredCredential { $null }
            Mock Remove-PAStoredCredential { $false }
            Remove-PACredential -Id $entry.Id -Confirm:$false | Should -BeTrue
            Remove-PACredential -Id $entry.Id -Confirm:$false | Should -BeFalse
        }
    }

    It 'reports a failed compensation separately' {
        InModuleScope CredentialService {
            Mock Get-PAStoredCredential { [pscustomobject]@{ UserName = ''; Password = $replacement.Copy() } }
            Mock Remove-PAStoredCredential { $true }
            Mock Remove-PACredentialRecord { throw 'Synthetic metadata failure' }
            Mock Set-PAStoredCredential { throw 'Synthetic restore failure' }
            { Remove-PACredential -Id $entry.Id -Confirm:$false } | Should -Throw '*could not be restored*'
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

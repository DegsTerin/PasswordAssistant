BeforeAll {
    $modulePath = Join-Path $PSScriptRoot '..\..\..\src\Modules\Credentials\CredentialService.psm1'
    Import-Module $modulePath -Force
    Import-Module (Join-Path $PSScriptRoot '..\..\..\src\Modules\Credentials\CredentialManager.psm1') -Force
}

AfterAll {
    Remove-Module -Name CredentialService -Force -ErrorAction SilentlyContinue
}

Describe 'Credential lifecycle service' {
    It 'creates, updates, retrieves, and deletes a synthetic credential' {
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

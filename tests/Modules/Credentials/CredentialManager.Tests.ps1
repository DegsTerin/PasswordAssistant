BeforeAll {
    $modulePath = Join-Path $PSScriptRoot '..\..\..\src\Modules\Credentials\CredentialManager.psm1'
    Import-Module $modulePath -Force

    $testTarget = 'PasswordAssistant:Tests.' + [guid]::NewGuid().ToString('N')
    $testPassword = ConvertTo-SecureString 'Synthetic-Test-Password-Only' -AsPlainText -Force
}

AfterAll {
    if ($IsWindows -and $testTarget -and (Get-Module -Name CredentialManager)) {
        Remove-PAStoredCredential -TargetName $testTarget -Confirm:$false -ErrorAction SilentlyContinue
        Remove-Module -Name CredentialManager -Force
    }

    if ($testPassword) {
        $testPassword.Dispose()
    }
}

Describe 'PasswordAssistant Credential Manager integration' -Skip:(-not $IsWindows) {
    It 'stores and retrieves a synthetic credential' {
        Set-PAStoredCredential -TargetName $testTarget -UserName 'synthetic-user' -Password $testPassword

        $result = Get-PAStoredCredential -TargetName $testTarget

        $result | Should -Not -BeNullOrEmpty
        $result.TargetName | Should -Be $testTarget
        $result.UserName | Should -Be 'synthetic-user'
        try {
            $same = [Net.NetworkCredential]::new('', $result.Password).Password -ceq [Net.NetworkCredential]::new('', $testPassword).Password
            $same | Should -BeTrue
        }
        finally { $result.Password.Dispose() }
    }

    It 'compares application targets without returning secrets or account names' {
        Set-PAStoredCredential -TargetName $testTarget -UserName 'synthetic-user' -Password $testPassword
        $missing = 'PasswordAssistant:Tests.Missing.' + [guid]::NewGuid().ToString('N')
        $present = [PasswordAssistant.Native.CredentialManager]::CompareIndex(@($testTarget,$missing))
        $present.Item1 | Should -Be 1
        $excluded = [PasswordAssistant.Native.CredentialManager]::CompareIndex(@($missing))
        $excluded.Item2 | Should -Be ($present.Item2 + 1)
    }

    It 'returns null when a credential does not exist' {
        $missingTarget = 'PasswordAssistant:Tests.Missing.' + [guid]::NewGuid().ToString('N')

        Get-PAStoredCredential -TargetName $missingTarget | Should -BeNullOrEmpty
    }

    It 'deletes a stored synthetic credential' {
        Set-PAStoredCredential -TargetName $testTarget -UserName 'synthetic-user' -Password $testPassword

        Remove-PAStoredCredential -TargetName $testTarget -Confirm:$false | Should -BeTrue
        Get-PAStoredCredential -TargetName $testTarget | Should -BeNullOrEmpty
    }

    It 'returns false when deleting a credential that does not exist' {
        $missingTarget = 'PasswordAssistant:Tests.Missing.' + [guid]::NewGuid().ToString('N')

        Remove-PAStoredCredential -TargetName $missingTarget -Confirm:$false | Should -BeFalse
    }
}

Describe 'Vault ownership' {
    It 'rejects unrelated targets before calling Windows' {
        $secret = ConvertTo-SecureString 'Synthetic-value' -AsPlainText -Force
        try {
            { Get-PAStoredCredential -TargetName 'OtherApp:fixture' } | Should -Throw '*belong to PasswordAssistant*'
            { Set-PAStoredCredential -TargetName 'OtherApp:fixture' -Password $secret } | Should -Throw '*belong to PasswordAssistant*'
            { Remove-PAStoredCredential -TargetName 'OtherApp:fixture' -Confirm:$false } | Should -Throw '*belong to PasswordAssistant*'
        }
        finally { $secret.Dispose() }
    }
}

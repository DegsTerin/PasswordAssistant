BeforeAll {
    $modulePath = Join-Path $PSScriptRoot '..\..\..\src\Modules\Input\KeyboardInput.psm1'
    Import-Module $modulePath -Force
}

AfterAll {
    Remove-Module -Name KeyboardInput -Force -ErrorAction SilentlyContinue
}

Describe 'Keyboard input safeguards' {
    It 'rejects an empty password before attempting keyboard input' {
        $emptyPassword = [System.Security.SecureString]::new()

        try {
            { Send-PAPassword -Password $emptyPassword } |
                Should -Throw '*password cannot be empty*'
        }
        finally {
            $emptyPassword.Dispose()
        }
    }

    It 'rejects an invalid primary shortcut key before accessing Windows keyboard state' {
        {
            [PasswordAssistant.Input.KeyboardAutomation]::WaitForHotkeyKeysToBeReleased(0)
        } | Should -Throw '*primaryVirtualKey*'
    }

    It 'waits for the primary shortcut key and modifiers to be released on Windows' -Skip:(-not $IsWindows) {
        {
            [PasswordAssistant.Input.KeyboardAutomation]::WaitForHotkeyKeysToBeReleased(0x7A)
        } | Should -Not -Throw
    }
}

Describe 'Hosted terminal protection' {
    It 'refuses to send input when the host window is still active' {
        InModuleScope KeyboardInput {
            Mock Get-PAActiveWindow { [IntPtr]42 }
            $password = ConvertTo-SecureString 'Synthetic-input' -AsPlainText -Force
            try {
                { Send-PAPassword -Password $password -TerminalWindow ([IntPtr]42) } |
                    Should -Throw '*terminal is still active*'
            }
            finally {
                $password.Dispose()
            }
        }
    }
}

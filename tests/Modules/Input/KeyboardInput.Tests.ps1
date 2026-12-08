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

Describe 'Window captured by a global shortcut' {
    It 'cancels before native input when a different window is active after key release' {
        InModuleScope KeyboardInput {
            Mock Get-PAActiveWindow { [IntPtr]102 }
            $password = [System.Security.SecureString]::new()
            try {
                # Empty input would raise a different error if it reached TypePassword.
                { Send-PAPassword -Password $password -TerminalWindow ([IntPtr]42) -ExpectedWindow ([IntPtr]101) } |
                    Should -Throw '*window changed after the shortcut*'
                Should -Invoke Get-PAActiveWindow -Times 1 -Exactly
            }
            finally {
                $password.Dispose()
            }
        }
    }

    It 'refuses an activation without a foreground window' {
        $password = [System.Security.SecureString]::new()
        try {
            { Send-PAPassword -Password $password -ExpectedWindow ([IntPtr]::Zero) } |
                Should -Throw '*No active target window*'
        }
        finally {
            $password.Dispose()
        }
    }
}

Describe 'Windows delivery results' {
    It 'distinguishes blocked, partial and complete delivery without sending any keys' {
        { [PasswordAssistant.Input.KeyboardAutomation]::CheckInputResult(0, 4, 5) } | Should -Throw '*Windows did not accept*'
        { [PasswordAssistant.Input.KeyboardAutomation]::CheckInputResult(2, 4, 0) } | Should -Throw '*clear the target field*'
        { [PasswordAssistant.Input.KeyboardAutomation]::CheckInputResult(4, 4, 0) } | Should -Not -Throw
    }
}

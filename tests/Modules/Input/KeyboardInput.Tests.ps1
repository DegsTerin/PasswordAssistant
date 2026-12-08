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

    It 'releases only the shortcut modifiers that are still pressed' {
        $sequence = [PasswordAssistant.Input.KeyboardAutomation]::GetHotkeyModifierReleaseSequence(
            $false,
            $true,
            $true,
            $false,
            $true,
            $false
        )

        ($sequence -join ',') | Should -Be '165,160,162'
    }

    It 'does not add key-up events when the shortcut modifiers are already released' {
        $sequence = [PasswordAssistant.Input.KeyboardAutomation]::GetHotkeyModifierReleaseSequence(
            $false,
            $false,
            $false,
            $false,
            $false,
            $false
        )

        $sequence.Count | Should -Be 0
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
    It 'cancels before native input when the active window changed after shortcut activation' {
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

Describe 'Windows Terminal tabs' {
    It 'loads the accessibility provider and refuses an unknown window on Windows' -Skip:(-not $IsWindows) {
        InModuleScope KeyboardInput {
            Initialize-PAWindowsTerminalTabProvider
            [PasswordAssistant.Input.WindowsTerminalTabs]::Bind([IntPtr]::Zero, 'test-marker') | Should -BeNullOrEmpty
        }
    }

    It 'passes only a verified, unchanged sibling tab to native password input' -ForEach @(
        @{ Captured = 'ubuntu/pane'; Current = 'ubuntu/pane'; ErrorText = '*password cannot be empty*' }
        @{ Captured = 'ubuntu/pane'; Current = 'other/pane'; ErrorText = '*tab or pane changed*' }
        @{ Captured = ''; Current = 'ubuntu/pane'; ErrorText = '*tab or pane changed*' }
        @{ Captured = 'ubuntu/pane'; Current = ''; ErrorText = '*tab or pane changed*' }
    ) {
        InModuleScope KeyboardInput -Parameters @{ Captured = $Captured; Current = $Current; ErrorText = $ErrorText } {
            param($Captured, $Current, $ErrorText)
            Mock Get-PAActiveWindow { [IntPtr]42 }
            $reader = [Func[IntPtr,string]]{ param($handle) $Current }.GetNewClosure()
            $password = [Security.SecureString]::new()
            try {
                { Send-PAPassword -TerminalWindow 42 -ExpectedWindow 42 -TabReader $reader -ExpectedTab $Captured -Password $password } |
                    Should -Throw $ErrorText
            }
            finally { $password.Dispose() }
        }
    }
}

BeforeAll {
    $modulePath = Join-Path $PSScriptRoot '..\..\..\src\Modules\Hotkeys\GlobalHotkeyListener.psm1'
    Import-Module $modulePath -Force
}

AfterAll {
    Remove-Module -Name GlobalHotkeyListener -Force -ErrorAction SilentlyContinue
}

Describe 'Global hotkey listener' {
    It 'loads the native listener type without registering shortcuts' {
        'PasswordAssistant.Hotkeys.GlobalHotkeyListener' -as [type] |
            Should -Not -BeNullOrEmpty
    }

    It 'exposes the listener startup command' {
        Get-Command Start-PAGlobalHotkeyListener -ErrorAction SilentlyContinue |
            Should -Not -BeNullOrEmpty
    }
}

Describe 'Windows shortcut registration lifecycle' -Skip:(-not $IsWindows) {
    It 'reports a conflicting registration and permits reuse after disposal' {
        # F23 avoids the combinations offered in the interactive menu.
        $registration = @{ Ids = @(1); Modifiers = @(7); VirtualKeys = @(0x86); Confirm = $false }
        $first = Start-PAGlobalHotkeyListener @registration
        try {
            { Start-PAGlobalHotkeyListener @registration } | Should -Throw '*F23*'
        }
        finally { $first.Dispose() }
        $second = Start-PAGlobalHotkeyListener @registration
        $second.Dispose()
    }
}

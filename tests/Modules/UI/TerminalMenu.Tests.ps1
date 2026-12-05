BeforeAll {
    $modulePath = Join-Path $PSScriptRoot '..\..\..\src\Modules\UI\TerminalMenu.psm1'
    Import-Module $modulePath -Force
}

AfterAll {
    Remove-Module -Name TerminalMenu -Force -ErrorAction SilentlyContinue
}

Describe 'Terminal user interface' {
    It 'loads the terminal menu entry point' {
        Get-Command Invoke-PATerminalMenu -ErrorAction SilentlyContinue |
            Should -Not -BeNullOrEmpty
    }

    It 'loads the keyboard automation native type' {
        'PasswordAssistant.Input.KeyboardAutomation' -as [type] |
            Should -Not -BeNullOrEmpty
    }

    It 'loads the global shortcut native type' {
        'PasswordAssistant.Hotkeys.GlobalHotkeyListener' -as [type] |
            Should -Not -BeNullOrEmpty
    }
}

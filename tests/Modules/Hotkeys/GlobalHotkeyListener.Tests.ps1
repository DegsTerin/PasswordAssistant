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

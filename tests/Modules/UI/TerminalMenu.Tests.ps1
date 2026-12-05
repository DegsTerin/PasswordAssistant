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

Describe 'Numbered credential selection' {
    BeforeAll {
        $script:selectionCredentials = @(
            [pscustomobject]@{
                Id = '00000000-0000-0000-0000-000000000002'
                Name = 'Zulu'
                Category = 'Work'
                Shortcut = ''
            },
            [pscustomobject]@{
                Id = '00000000-0000-0000-0000-000000000001'
                Name = 'Alpha'
                Category = 'Personal'
                Shortcut = 'Ctrl+Alt+1'
            }
        )
    }

    It 'orders credentials consistently by category and name' {
        InModuleScope TerminalMenu {
            $ordered = @(Get-PAOrderedCredentials -Credentials $using:selectionCredentials)
            $ordered[0].Name | Should -Be 'Alpha'
            $ordered[1].Name | Should -Be 'Zulu'
        }
    }

    It 'returns the credential selected by its displayed number' {
        InModuleScope TerminalMenu {
            Mock Read-Host { '2' }
            $selected = Select-PACredentialFromMenu -Credentials $using:selectionCredentials -Prompt 'Credential number'
            $selected.Name | Should -Be 'Zulu'
            $selected.Id | Should -Be '00000000-0000-0000-0000-000000000002'
        }
    }

    It 'returns null when selection is cancelled with zero' {
        InModuleScope TerminalMenu {
            Mock Read-Host { '0' }
            $selected = Select-PACredentialFromMenu -Credentials $using:selectionCredentials -Prompt 'Credential number'
            $selected | Should -BeNullOrEmpty
        }
    }

    It 'rejects invalid numbers and asks again' {
        InModuleScope TerminalMenu {
            Mock Read-Host { '9' } -ParameterFilter { $Prompt -like '*Credential number*' }
            Mock Read-Host { '1' } -ParameterFilter { $Prompt -like '*Credential number*' } -Verifiable:$false
            $script:responses = [System.Collections.Generic.Queue[string]]::new()
            $script:responses.Enqueue('9')
            $script:responses.Enqueue('1')
            Mock Read-Host { $script:responses.Dequeue() }
            $selected = Select-PACredentialFromMenu -Credentials $using:selectionCredentials -Prompt 'Credential number'
            $selected.Name | Should -Be 'Alpha'
        }
    }
}

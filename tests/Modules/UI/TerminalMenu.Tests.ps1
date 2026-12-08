BeforeAll {
    # Remove every previously loaded copy so InModuleScope resolves one unambiguous module.
    Get-Module -Name TerminalMenu |
        Remove-Module -Force -ErrorAction SilentlyContinue

    $modulePath = Join-Path $PSScriptRoot '..\..\..\src\Modules\UI\TerminalMenu.psm1'
    $modulePath = (Resolve-Path -LiteralPath $modulePath).Path
    Import-Module $modulePath -Force -ErrorAction Stop

    $loadedModules = @(Get-Module -Name TerminalMenu)
    if ($loadedModules.Count -ne 1) {
        throw "Expected exactly one TerminalMenu module to be loaded, but found $($loadedModules.Count)."
    }
}

AfterAll {
    Get-Module -Name TerminalMenu |
        Remove-Module -Force -ErrorAction SilentlyContinue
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
    It 'orders credentials consistently by category and name' {
        InModuleScope TerminalMenu {
            $records = @(
                [pscustomobject]@{ Id = '00000000-0000-0000-0000-000000000002'; Name = 'Zulu'; Category = 'Work'; Shortcut = '' },
                [pscustomobject]@{ Id = '00000000-0000-0000-0000-000000000001'; Name = 'Alpha'; Category = 'Personal'; Shortcut = 'Ctrl+Alt+1' }
            )
            $ordered = @(Get-PAOrderedCredential -Records $records)
            $ordered[0].Name | Should -Be 'Alpha'
            $ordered[1].Name | Should -Be 'Zulu'
        }
    }

    It 'returns the credential selected by its displayed number' {
        InModuleScope TerminalMenu {
            $records = @(
                [pscustomobject]@{ Id = '00000000-0000-0000-0000-000000000002'; Name = 'Zulu'; Category = 'Work'; Shortcut = '' },
                [pscustomobject]@{ Id = '00000000-0000-0000-0000-000000000001'; Name = 'Alpha'; Category = 'Personal'; Shortcut = 'Ctrl+Alt+1' }
            )
            $script:responses = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            $script:responses.Enqueue([System.ConsoleKeyInfo]::new([char]'2', [System.ConsoleKey]::D2, $false, $false, $false))
            $script:responses.Enqueue([System.ConsoleKeyInfo]::new([char]13, [System.ConsoleKey]::Enter, $false, $false, $false))
            Mock Read-PAConsoleKey { $script:responses.Dequeue() }
            $selected = Select-PACredentialFromMenu -Records $records -Prompt 'Credential number'
            $selected.Name | Should -Be 'Zulu'
            $selected.Id | Should -Be '00000000-0000-0000-0000-000000000002'
        }
    }

    It 'displays the credential configuration prompt in yellow' {
        InModuleScope TerminalMenu {
            $script:responses = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            $script:responses.Enqueue([System.ConsoleKeyInfo]::new([char]13, [System.ConsoleKey]::Enter, $false, $false, $false))
            Mock Read-PAConsoleKey { $script:responses.Dequeue() }
            Mock Write-Host {}

            $null = Read-PACredentialSelection -Prompt 'Credential number to configure'

            Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter {
                $Object -eq 'Credential number to configure (Esc to cancel): ' -and
                $ForegroundColor -eq 'Yellow' -and
                $NoNewline
            }
        }
    }

    It 'returns null when selection is cancelled with Escape' {
        InModuleScope TerminalMenu {
            $records = @(
                [pscustomobject]@{ Id = '00000000-0000-0000-0000-000000000002'; Name = 'Zulu'; Category = 'Work'; Shortcut = '' },
                [pscustomobject]@{ Id = '00000000-0000-0000-0000-000000000001'; Name = 'Alpha'; Category = 'Personal'; Shortcut = 'Ctrl+Alt+1' }
            )
            Mock Read-PAConsoleKey {
                [System.ConsoleKeyInfo]::new([char]27, [System.ConsoleKey]::Escape, $false, $false, $false)
            }
            $selected = Select-PACredentialFromMenu -Records $records -Prompt 'Credential number'
            $selected | Should -BeNullOrEmpty
            $script:PAActionCancelled | Should -BeTrue
        }
    }

    It 'rejects invalid numbers and asks again' {
        InModuleScope TerminalMenu {
            $records = @(
                [pscustomobject]@{ Id = '00000000-0000-0000-0000-000000000002'; Name = 'Zulu'; Category = 'Work'; Shortcut = '' },
                [pscustomobject]@{ Id = '00000000-0000-0000-0000-000000000001'; Name = 'Alpha'; Category = 'Personal'; Shortcut = 'Ctrl+Alt+1' }
            )
            $script:responses = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            $script:responses.Enqueue([System.ConsoleKeyInfo]::new([char]'9', [System.ConsoleKey]::D9, $false, $false, $false))
            $script:responses.Enqueue([System.ConsoleKeyInfo]::new([char]13, [System.ConsoleKey]::Enter, $false, $false, $false))
            $script:responses.Enqueue([System.ConsoleKeyInfo]::new([char]'1', [System.ConsoleKey]::D1, $false, $false, $false))
            $script:responses.Enqueue([System.ConsoleKeyInfo]::new([char]13, [System.ConsoleKey]::Enter, $false, $false, $false))
            Mock Read-PAConsoleKey { $script:responses.Dequeue() }
            $selected = Select-PACredentialFromMenu -Records $records -Prompt 'Credential number'
            $selected.Name | Should -Be 'Alpha'
        }
    }
}

Describe 'Menu cancellation flow' {
    It 'returns directly to the main menu after the installation option without a continuation prompt' {
        InModuleScope TerminalMenu {
            $script:readHostResponses = [System.Collections.Generic.Queue[string]]::new()
            $script:readHostResponses.Enqueue('9')
            $script:readHostResponses.Enqueue('0')

            Mock Read-Host { $script:readHostResponses.Dequeue() }
            Mock Read-PAConsoleKey {}
            Mock Clear-Host {}
            Mock Install-PAPasswordAssistant {}

            Invoke-PATerminalMenu

            Should -Invoke Install-PAPasswordAssistant -Times 1 -Exactly
            Should -Invoke Read-PAConsoleKey -Times 0 -Exactly
            Should -Invoke Read-Host -Times 2 -Exactly
        }
    }

    It 'returns directly to the main menu when credential selection is cancelled' {
        InModuleScope TerminalMenu {
            $script:readHostResponses = [System.Collections.Generic.Queue[string]]::new()
            $script:readHostResponses.Enqueue('3')
            $script:readHostResponses.Enqueue('0')

            $records = @(
                [pscustomobject]@{
                    Id = '00000000-0000-0000-0000-000000000001'
                    Name = 'Alpha'
                    Category = 'Personal'
                    Shortcut = ''
                    TargetName = 'PasswordAssistant:synthetic-alpha'
                }
            )

            Mock Read-Host { $script:readHostResponses.Dequeue() }
            Mock Read-PAConsoleKey {
                [System.ConsoleKeyInfo]::new([char]27, [System.ConsoleKey]::Escape, $false, $false, $false)
            }
            Mock Clear-Host {}
            Mock Get-PACredential { $records }

            Invoke-PATerminalMenu

            Should -Invoke Read-PAConsoleKey -Times 1 -Exactly
            Should -Invoke Read-Host -Times 2 -Exactly
        }
    }
}

Describe 'Global shortcut definitions' {
    It 'parses Ctrl+Alt+Shift+F11 into the expected Windows key definition' {
        InModuleScope TerminalMenu {
            $definition = ConvertTo-PAHotkeyDefinition -Shortcut 'Ctrl+Alt+Shift+F11'
            $definition.Canonical | Should -Be 'Ctrl+Alt+Shift+F11'
            $definition.Modifiers | Should -Be 7
            $definition.VirtualKey | Should -Be 122
        }
    }

    It 'rejects shortcuts that do not use all three required modifiers or contain multiple keys' {
        InModuleScope TerminalMenu {
            { ConvertTo-PAHotkeyDefinition -Shortcut 'Ctrl+Alt+F11' } | Should -Throw
            { ConvertTo-PAHotkeyDefinition -Shortcut 'Ctrl+Alt+Shift+F11+A' } | Should -Throw
            { ConvertTo-PAHotkeyDefinition -Shortcut 'Ctrl+Alt+Shift+F13' } | Should -Throw
        }
    }

    It 'drops a shortcut that was reassigned in another session' {
        InModuleScope TerminalMenu {
            $record = [pscustomobject]@{ Id = [guid]::NewGuid(); Name = 'Test'; Shortcut = 'Ctrl+Alt+Shift+F11'; TargetName = 'PasswordAssistant:test' }
            Mock Get-PACredential { [pscustomobject]@{ Id = $record.Id; Shortcut = ''; TargetName = $record.TargetName } }
            Mock Wait-PAHotkeyKeysReleased {}
            Mock Test-PAHotkeyStop { $false }
            Mock Open-PACredentialWriteLock { [IO.MemoryStream]::new() }
            Mock Get-PAStoredCredential {}
            Mock Send-PAPassword {}
            Invoke-PACredentialHotkey -CredentialRecord $record -TerminalWindow ([IntPtr]42) -ExpectedWindow ([IntPtr]101)
            Should -Invoke Get-PAStoredCredential -Times 0 -Exactly
            Should -Invoke Send-PAPassword -Times 0 -Exactly
        }
    }

    It 'sends the matching stored password immediately without a countdown' {
        InModuleScope TerminalMenu {
            $password = [System.Security.SecureString]::new()
            $password.AppendChar('x')
            $password.MakeReadOnly()
            $syntheticVaultResult = [pscustomobject]@{
                Password = $password
                UserName = 'synthetic-user'
            }
            $credential = [pscustomobject]@{
                Id = [guid]::NewGuid()
                Name = 'Synthetic test credential'
                TargetName = 'PasswordAssistant:synthetic-hotkey-test'
                Shortcut = 'Ctrl+Alt+Shift+F11'
            }
            $script:hotkeyInputOrder = [System.Collections.Generic.List[string]]::new()

            Mock Get-PACredential { $credential }
            Mock Test-PAHotkeyStop { $false }
            Mock Open-PACredentialWriteLock { [IO.MemoryStream]::new() }
            Mock Get-PAStoredCredential { $syntheticVaultResult }
            Mock Wait-PAHotkeyKeysReleased {
                param($PrimaryVirtualKey)
                [void]$script:hotkeyInputOrder.Add("wait:$PrimaryVirtualKey")
            }
            Mock Start-Sleep {}
            Mock Send-PAPassword {
                [void]$script:hotkeyInputOrder.Add('send')
            }

            try {
                Invoke-PACredentialHotkey -CredentialRecord $credential -TerminalWindow ([IntPtr]42) -ExpectedWindow ([IntPtr]101)

                Should -Invoke Wait-PAHotkeyKeysReleased -Times 1 -Exactly -ParameterFilter {
                    $PrimaryVirtualKey -eq 122
                }
                Should -Invoke Start-Sleep -Times 0 -Exactly
                Should -Invoke Send-PAPassword -Times 1 -Exactly -ParameterFilter { $TerminalWindow -eq [IntPtr]42 -and $ExpectedWindow -eq [IntPtr]101 }
                ($script:hotkeyInputOrder -join ',') | Should -Be 'wait:122,send'
            }
            finally {
                $password.Dispose()
            }
        }
    }
}

Describe 'Global shortcut keyboard capture' {
    It 'recognises Ctrl+Alt+Shift+F11 from the pressed key information' {
        InModuleScope TerminalMenu {
            $keyInfo = [System.ConsoleKeyInfo]::new(
                [char]0,
                [System.ConsoleKey]::F11,
                $true,
                $true,
                $true
            )

            $selection = ConvertFrom-PAConsoleKeyInfo -KeyInfo $keyInfo

            $selection.Action | Should -Be 'Assign'
            $selection.Shortcut | Should -Be 'Ctrl+Alt+Shift+F11'
        }
    }

    It 'recognises Ctrl+Alt+Shift+A from the pressed key information' {
        InModuleScope TerminalMenu {
            $keyInfo = [System.ConsoleKeyInfo]::new(
                [char]1,
                [System.ConsoleKey]::A,
                $true,
                $true,
                $true
            )

            $selection = ConvertFrom-PAConsoleKeyInfo -KeyInfo $keyInfo

            $selection.Action | Should -Be 'Assign'
            $selection.Shortcut | Should -Be 'Ctrl+Alt+Shift+A'
        }
    }

    It 'uses Backspace to request shortcut removal' {
        InModuleScope TerminalMenu {
            $keyInfo = [System.ConsoleKeyInfo]::new(
                [char]8,
                [System.ConsoleKey]::Backspace,
                $false,
                $false,
                $false
            )

            (ConvertFrom-PAConsoleKeyInfo -KeyInfo $keyInfo).Action | Should -Be 'Remove'
        }
    }

    It 'uses Escape to cancel shortcut configuration' {
        InModuleScope TerminalMenu {
            $keyInfo = [System.ConsoleKeyInfo]::new(
                [char]27,
                [System.ConsoleKey]::Escape,
                $false,
                $false,
                $false
            )

            (ConvertFrom-PAConsoleKeyInfo -KeyInfo $keyInfo).Action | Should -Be 'Cancel'
        }
    }

    It 'captures a shortcut from console key events without requesting typed text' {
        InModuleScope TerminalMenu {
            $script:capturedKeys = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            $script:capturedKeys.Enqueue(
                [System.ConsoleKeyInfo]::new(
                    [char]0,
                    [System.ConsoleKey]::F11,
                    $true,
                    $true,
                    $true
                )
            )

            Mock Read-PAConsoleKey {
                return $script:capturedKeys.Dequeue()
            }

            $selection = Read-PAHotkeyFromKeyboard

            $selection.Action | Should -Be 'Assign'
            $selection.Shortcut | Should -Be 'Ctrl+Alt+Shift+F11'
            Should -Invoke Read-PAConsoleKey -Times 1 -Exactly
        }
    }

    It 'rejects a captured combination when Shift is missing' {
        InModuleScope TerminalMenu {
            $keyInfo = [System.ConsoleKeyInfo]::new(
                [char]0,
                [System.ConsoleKey]::F11,
                $false,
                $true,
                $true
            )

            { ConvertFrom-PAConsoleKeyInfo -KeyInfo $keyInfo } | Should -Throw '*Ctrl, Alt, and Shift*'
        }
    }

    It 'rejects shortcut keys without the required modifiers' {
        InModuleScope TerminalMenu {
            $keyInfo = [System.ConsoleKeyInfo]::new(
                [char]'A',
                [System.ConsoleKey]::A,
                $false,
                $false,
                $false
            )

            { ConvertFrom-PAConsoleKeyInfo -KeyInfo $keyInfo } | Should -Throw '*Ctrl, Alt, and Shift*'
        }
    }
}


Describe 'Credential recovery and manual input' {
    BeforeEach {
        InModuleScope TerminalMenu {
            $script:entry = [pscustomobject]@{
                Id = [guid]::NewGuid()
                Name = 'Synthetic'
                TargetName = 'PasswordAssistant:synthetic'
            }
            Mock Get-PACredential { $entry }
            Mock Select-PACredentialFromMenu { $entry }
            Mock Get-PAStoredCredential { $null }
            Mock Restore-PACredential {}
        }
    }

    It 'allows the user to decline recovery' {
        InModuleScope TerminalMenu {
            Mock Read-Host { 'n' }
            Update-PACredentialFromMenu
            Should -Invoke Restore-PACredential -Times 0 -Exactly
        }
    }

    It 'uses the selected credential for confirmed recovery' {
        InModuleScope TerminalMenu {
            Mock Read-PAText { 'synthetic-user' }
            Mock Read-Host { 'y' }
            Mock Read-Host { ConvertTo-SecureString 'Synthetic-input' -AsPlainText -Force } -ParameterFilter { $AsSecureString }
            Update-PACredentialFromMenu
            Should -Invoke Restore-PACredential -Times 1 -Exactly -ParameterFilter {
                $Id -eq $entry.Id -and $UserName -eq 'synthetic-user'
            }
        }
    }

    It 'cancels manual input if the active terminal cannot be identified' {
        InModuleScope TerminalMenu {
            Mock Get-PAActiveWindow { throw 'No active window.' }
            Mock Send-PAPassword {}
            Send-PACredentialFromMenu
            Should -Invoke Get-PAStoredCredential -Times 0 -Exactly
            Should -Invoke Send-PAPassword -Times 0 -Exactly
        }
    }

    It 'displays the specific focus warning without reporting success' -ForEach @(
        @{ Reason = 'The PasswordAssistant terminal is still active. Try again and switch to the intended password field.' }
        @{ Reason = 'The target window changed during password input. Some or all of the password may already have been typed.' }
    ) {
        InModuleScope TerminalMenu -Parameters @{ Reason = $Reason } {
            param($Reason)
            Mock Get-PAStoredCredential { [pscustomobject]@{ Password = [System.Security.SecureString]::new() } }
            Mock Get-PATerminalTabReader {}
            Mock Get-PAActiveWindow { [IntPtr]42 }
            Mock Read-Host {}
            Mock Start-Sleep {}
            Mock Write-Host {}
            Mock Send-PAPassword { throw [PasswordAssistant.Input.PasswordFocusException]::new($Reason) }

            Send-PACredentialFromMenu

            Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter {
                $Object -eq $Reason -and $ForegroundColor -eq 'Yellow'
            }
            Should -Invoke Write-Host -Times 0 -Exactly -ParameterFilter { $ForegroundColor -eq 'Green' }
        }
    }

    It 'binds the destination before a slow vault read can change the foreground' {
        InModuleScope TerminalMenu {
            $script:fixtureWindow = [IntPtr]42
            Mock Get-PAActiveWindow { $script:fixtureWindow }
            Mock Get-PATerminalTabReader {}
            Mock Read-Host {}
            Mock Start-Sleep { $script:fixtureWindow = [IntPtr]100 }
            Mock Get-PAStoredCredential {
                $script:fixtureWindow = [IntPtr]101
                [pscustomobject]@{ Password = [Security.SecureString]::new() }
            }
            Mock Send-PAPassword {}
            Send-PACredentialFromMenu
            Should -Invoke Send-PAPassword -Times 1 -Exactly -ParameterFilter {
                $TerminalWindow -eq [IntPtr]42 -and $ExpectedWindow -eq [IntPtr]100
            }
        }
    }

    It 'passes the terminal window captured before the countdown to the input guard' {
        InModuleScope TerminalMenu {
            Mock Get-PAStoredCredential { [pscustomobject]@{ Password = [System.Security.SecureString]::new() } }
            Mock Get-PATerminalTabReader {}
            Mock Get-PAActiveWindow { [IntPtr]42 }
            Mock Read-Host {}
            Mock Start-Sleep {}
            Mock Send-PAPassword {}
            Send-PACredentialFromMenu
            Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 3 }
            Should -Invoke Send-PAPassword -Times 1 -Exactly -ParameterFilter { $TerminalWindow -eq [IntPtr]42 }
        }
    }
}

Describe 'Literal search and empty selection' {
    It 'returns safely when delete is selected on an empty index' {
        InModuleScope TerminalMenu {
            Mock Get-PACredential {}
            Mock Remove-PACredential {}
            Remove-PACredentialFromMenu
            Should -Invoke Remove-PACredential -Times 0 -Exactly
        }
    }
    It 'acts on the ID from a literal filtered match' {
        InModuleScope TerminalMenu {
            $wanted = [pscustomobject]@{ Id = [guid]::NewGuid(); Name = '[a]'; Category = '' }
            Mock Read-PAText { '[' }
            Mock Get-PACredential { $wanted; [pscustomobject]@{ Id = [guid]::NewGuid(); Name = 'a'; Category = '' } }
            Mock Select-PACredentialFromMenu { $Records[0] }
            Mock Read-Host { 'e' }
            Mock Update-PACredentialFromMenu {}
            Search-PACredentialFromMenu
            Should -Invoke Select-PACredentialFromMenu -Times 1 -ParameterFilter { $Records.Count -eq 1 }
            Should -Invoke Update-PACredentialFromMenu -Times 1 -ParameterFilter { $Selected.Id -eq $wanted.Id }
        }
    }
}

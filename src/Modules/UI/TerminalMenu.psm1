Set-StrictMode -Version Latest

$moduleRoot = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $moduleRoot 'Credentials\CredentialManager.psm1') -Force
Import-Module (Join-Path $moduleRoot 'Credentials\CredentialService.psm1') -Force
Import-Module (Join-Path $moduleRoot 'Input\KeyboardInput.psm1') -Force
Import-Module (Join-Path $moduleRoot 'Hotkeys\GlobalHotkeyListener.psm1') -Force
Import-Module (Join-Path $moduleRoot 'Configuration\CredentialMetadata.psm1') -Force

function Read-PAText {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $Prompt,

        [string] $DefaultValue = '',

        [int] $MaximumLength = 80
    )

    while ($true) {
        if ([string]::IsNullOrEmpty($DefaultValue)) {
            $value = Read-Host $Prompt
        }
        else {
            $value = Read-Host "$Prompt [$DefaultValue]"
            if ([string]::IsNullOrWhiteSpace($value)) {
                $value = $DefaultValue
            }
        }

        if ($value.Length -le $MaximumLength) {
            return $value.Trim()
        }

        Write-Host "The value must not exceed $MaximumLength characters." -ForegroundColor Yellow
    }
}

function Show-PACredentialList {
    [CmdletBinding()]
    param()

    $credentials = @(Get-PACredential)

    if ($credentials.Count -eq 0) {
        Write-Host 'No credentials have been added yet.'
        return
    }

    $credentials |
        Sort-Object Category, Name |
        Format-Table -Property Name, Category, Shortcut, Id -AutoSize |
        Out-Host
}

function Add-PACredentialFromMenu {
    [CmdletBinding()]
    param()

    $name = Read-PAText -Prompt 'Credential name' -MaximumLength 80
    if ([string]::IsNullOrWhiteSpace($name)) {
        Write-Host 'Credential name is required.' -ForegroundColor Yellow
        return
    }

    $category = Read-PAText -Prompt 'Category (optional)' -MaximumLength 60
    $userName = Read-PAText -Prompt 'User name (optional)' -MaximumLength 256
    $password = Read-Host 'Password' -AsSecureString

    if ($password.Length -eq 0) {
        $password.Dispose()
        Write-Host 'An empty password was not saved.' -ForegroundColor Yellow
        return
    }

    try {
        $null = New-PACredential -Name $name -Category $category -UserName $userName -Password $password -Confirm:$false
        Write-Host 'Credential added successfully.' -ForegroundColor Green
    }
    catch {
        Write-Host 'The credential could not be added. Check the input and Windows Credential Manager.' -ForegroundColor Red
    }
    finally {
        $password.Dispose()
    }
}

function Update-PACredentialFromMenu {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param()

    $credentials = @(Get-PACredential)
    if ($credentials.Count -eq 0) {
        Write-Host 'There are no credentials to edit.'
        return
    }

    Show-PACredentialList
    $idText = Read-PAText -Prompt 'Credential ID to edit' -MaximumLength 36
    $id = [guid]::Empty

    if (-not [guid]::TryParse($idText, [ref]$id)) {
        Write-Host 'The credential ID is invalid.' -ForegroundColor Yellow
        return
    }

    $selected = $credentials | Where-Object { $_.Id -eq $id.ToString() } | Select-Object -First 1
    if ($null -eq $selected) {
        Write-Host 'Credential not found.' -ForegroundColor Yellow
        return
    }

    $name = Read-PAText -Prompt 'New name' -DefaultValue $selected.Name -MaximumLength 80
    $category = Read-PAText -Prompt 'New category' -DefaultValue $selected.Category -MaximumLength 60
    $changePassword = Read-Host 'Change password as well? (y/N)'

    if (-not $PSCmdlet.ShouldProcess($selected.Name, 'Update credential')) {
        return
    }

    try {
        if ($changePassword -match '^(y|yes)$') {
            $password = Read-Host 'New password' -AsSecureString
            try {
                if ($password.Length -eq 0) {
                    Write-Host 'An empty password was not saved.' -ForegroundColor Yellow
                    return
                }

                Set-PACredential -Id $id -Name $name -Category $category -Password $password -Confirm:$false
            }
            finally {
                $password.Dispose()
            }
        }
        else {
            Set-PACredential -Id $id -Name $name -Category $category -Confirm:$false
        }

        Write-Host 'Credential updated successfully.' -ForegroundColor Green
    }
    catch {
        Write-Host 'The credential could not be updated.' -ForegroundColor Red
    }
}

function Remove-PACredentialFromMenu {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param()

    Show-PACredentialList
    $idText = Read-PAText -Prompt 'Credential ID to delete' -MaximumLength 36
    $id = [guid]::Empty

    if (-not [guid]::TryParse($idText, [ref]$id)) {
        Write-Host 'The credential ID is invalid.' -ForegroundColor Yellow
        return
    }

    $confirmation = Read-Host 'Delete this credential and its stored password? (y/N)'
    if ($confirmation -notmatch '^(y|yes)$') {
        Write-Host 'Deletion cancelled.'
        return
    }

    if (-not $PSCmdlet.ShouldProcess($id, 'Delete credential and stored password')) {
        return
    }

    try {
        $null = Remove-PACredential -Id $id -Confirm:$false
        Write-Host 'Credential deleted.' -ForegroundColor Green
    }
    catch {
        Write-Host 'The credential could not be deleted.' -ForegroundColor Red
    }
}

function Search-PACredentialFromMenu {
    [CmdletBinding()]
    param()

    $term = Read-PAText -Prompt 'Search name or category' -MaximumLength 80
    Get-PACredential |
        Where-Object { $_.Name -like "*$term*" -or $_.Category -like "*$term*" } |
        Sort-Object Category, Name |
        Format-Table -Property Name, Category, Shortcut, Id -AutoSize |
        Out-Host
}

function Send-PACredentialFromMenu {
    [CmdletBinding()]
    param()

    $credentials = @(Get-PACredential)
    if ($credentials.Count -eq 0) {
        Write-Host 'There are no credentials to use.'
        return
    }

    Show-PACredentialList
    $idText = Read-PAText -Prompt 'Credential ID to use' -MaximumLength 36
    $id = [guid]::Empty

    if (-not [guid]::TryParse($idText, [ref]$id)) {
        Write-Host 'The credential ID is invalid.' -ForegroundColor Yellow
        return
    }

    $selected = $credentials | Where-Object { $_.Id -eq $id.ToString() } | Select-Object -First 1
    if ($null -eq $selected) {
        Write-Host 'Credential not found.' -ForegroundColor Yellow
        return
    }

    $stored = Get-PAStoredCredential -TargetName $selected.TargetName
    if ($null -eq $stored) {
        Write-Host 'The stored password is missing. Re-enter the password by editing this credential.' -ForegroundColor Red
        return
    }

    Write-Host ''
    Write-Host 'Switch to the application password field now.' -ForegroundColor Yellow
    Write-Host 'The password will be typed after the three-second countdown.'
    $null = Read-Host 'Press Enter when you are ready'
    Start-Sleep -Seconds 3

    try {
        Send-PAPassword -Password $stored.Password
        Write-Host 'Password input completed.' -ForegroundColor Green
    }
    catch {
        Write-Host 'Password input was cancelled or could not be completed. Check the active window and Windows security restrictions.' -ForegroundColor Red
    }
    finally {
        $stored.Password.Dispose()
    }
}

function ConvertTo-PAHotkeyDefinition {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Shortcut
    )

    $parts = @($Shortcut -split '\+' | ForEach-Object { $_.Trim() })
    if ($parts.Count -lt 2 -or $parts -contains '') {
        throw 'Use a shortcut such as Ctrl+Alt+1.'
    }

    [uint32]$modifiers = 0
    $keyParts = @()

    foreach ($part in $parts) {
        switch -Regex ($part.ToLowerInvariant()) {
            '^(ctrl|control)$' { $modifiers = $modifiers -bor 0x0002; continue }
            '^alt$'            { $modifiers = $modifiers -bor 0x0001; continue }
            '^shift$'          { $modifiers = $modifiers -bor 0x0004; continue }
            '^(win|windows)$'  { $modifiers = $modifiers -bor 0x0008; continue }
            default            { $keyParts += $part }
        }
    }

    if ($modifiers -eq 0 -or $keyParts.Count -ne 1) {
        throw 'A shortcut must contain one key and at least one modifier.'
    }

    $key = $keyParts[0].ToUpperInvariant()
    [uint32]$virtualKey = 0

    if ($key -match '^[A-Z0-9]$') {
        $virtualKey = [uint32][char]$key[0]
    }
    elseif ($key -match '^F([1-9]|1[0-2])$') {
        $virtualKey = [uint32](0x70 + [int]$Matches[1] - 1)
    }
    else {
        throw 'Supported keys are A-Z, 0-9, and F1-F12.'
    }

    $canonicalModifiers = [System.Collections.Generic.List[string]]::new()
    if (($modifiers -band 0x0002) -ne 0) { $canonicalModifiers.Add('Ctrl') }
    if (($modifiers -band 0x0001) -ne 0) { $canonicalModifiers.Add('Alt') }
    if (($modifiers -band 0x0004) -ne 0) { $canonicalModifiers.Add('Shift') }
    if (($modifiers -band 0x0008) -ne 0) { $canonicalModifiers.Add('Win') }

    [pscustomobject]@{
        Canonical  = (($canonicalModifiers.ToArray() + $key) -join '+')
        Modifiers  = $modifiers
        VirtualKey = $virtualKey
    }
}

function Set-PACredentialShortcutFromMenu {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param()

    $credentials = @(Get-PACredential)
    if ($credentials.Count -eq 0) {
        Write-Host 'There are no credentials to configure.'
        return
    }

    Show-PACredentialList
    $idText = Read-PAText -Prompt 'Credential ID' -MaximumLength 36
    $id = [guid]::Empty

    if (-not [guid]::TryParse($idText, [ref]$id)) {
        Write-Host 'The credential ID is invalid.' -ForegroundColor Yellow
        return
    }

    $selected = $credentials | Where-Object { $_.Id -eq $id.ToString() } | Select-Object -First 1
    if ($null -eq $selected) {
        Write-Host 'Credential not found.' -ForegroundColor Yellow
        return
    }

    $shortcut = Read-PAText -Prompt 'Shortcut (for example Ctrl+Alt+1; blank removes it)' -MaximumLength 40

    if (-not $PSCmdlet.ShouldProcess($selected.Name, 'Assign or remove global shortcut')) {
        return
    }

    try {
        if ([string]::IsNullOrWhiteSpace($shortcut)) {
            Set-PACredentialShortcut -Id $id -Shortcut '' -Confirm:$false | Out-Null
            Write-Host 'Shortcut removed.' -ForegroundColor Green
            return
        }

        $definition = ConvertTo-PAHotkeyDefinition -Shortcut $shortcut
        Set-PACredentialShortcut -Id $id -Shortcut $definition.Canonical -Confirm:$false | Out-Null
        Write-Host "Shortcut $($definition.Canonical) assigned." -ForegroundColor Green
    }
    catch {
        Write-Host 'The shortcut could not be assigned. Check its format and ensure it is not already in use.' -ForegroundColor Red
    }
}

function Start-PAGlobalHotkeyMode {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param()

    if (-not $PSCmdlet.ShouldProcess('Windows desktop', 'Activate global shortcuts')) {
        return
    }

    $credentials = @(Get-PACredential | Where-Object { -not [string]::IsNullOrWhiteSpace($_.Shortcut) })
    if ($credentials.Count -eq 0) {
        Write-Host 'No global shortcuts are configured.'
        return
    }

    $ids = [System.Collections.Generic.List[int]]::new()
    $modifiers = [System.Collections.Generic.List[uint32]]::new()
    $virtualKeys = [System.Collections.Generic.List[uint32]]::new()
    $credentialLookup = @{}
    $nextId = 1

    try {
        foreach ($credential in $credentials) {
            $definition = ConvertTo-PAHotkeyDefinition -Shortcut $credential.Shortcut
            $ids.Add($nextId)
            $modifiers.Add($definition.Modifiers)
            $virtualKeys.Add($definition.VirtualKey)
            $credentialLookup[$nextId] = $credential
            $nextId++
        }

        $listener = Start-PAGlobalHotkeyListener -Ids $ids.ToArray() -Modifiers $modifiers.ToArray() -VirtualKeys $virtualKeys.ToArray() -Confirm:$false
    }
    catch {
        Write-Host 'Global shortcuts could not be activated. A shortcut may already be in use.' -ForegroundColor Red
        return
    }

    Write-Host ''
    Write-Host 'Global shortcuts are active. Press Escape in this terminal to stop.' -ForegroundColor Green

    try {
        while ($true) {
            $hotkeyId = 0

            while ($listener.TryDequeue([ref]$hotkeyId)) {
                $credential = $credentialLookup[$hotkeyId]
                $stored = Get-PAStoredCredential -TargetName $credential.TargetName

                if ($null -eq $stored) {
                    Write-Host "Stored password missing for $($credential.Name)." -ForegroundColor Red
                    continue
                }

                try {
                    Send-PAPassword -Password $stored.Password
                }
                catch {
                    Write-Host "Password input failed for $($credential.Name). Check the active window." -ForegroundColor Red
                }
                finally {
                    $stored.Password.Dispose()
                }
            }

            if ([Console]::KeyAvailable) {
                $keyInfo = [Console]::ReadKey($true)
                if ($keyInfo.Key -eq [ConsoleKey]::Escape) {
                    break
                }
            }

            Start-Sleep -Milliseconds 40
        }
    }
    finally {
        $listener.Dispose()
        Write-Host 'Global shortcuts stopped.' -ForegroundColor Yellow
    }
}

function Invoke-PATerminalMenu {
    [CmdletBinding()]
    param()

    while ($true) {
        Clear-Host
        Write-Host '========================================' -ForegroundColor Cyan
        Write-Host '           PASSWORD ASSISTANT' -ForegroundColor Cyan
        Write-Host '========================================' -ForegroundColor Cyan
        Write-Host ''
        Write-Host '  1. List credentials'
        Write-Host '  2. Add credential'
        Write-Host '  3. Edit credential'
        Write-Host '  4. Delete credential'
        Write-Host '  5. Search credentials'
        Write-Host '  6. Type password'
        Write-Host '  7. Configure a global shortcut'
        Write-Host '  8. Activate global shortcuts'
        Write-Host '  0. Exit'
        Write-Host ''

        $choice = Read-Host 'Select an option'

        switch ($choice) {
            '1' { Show-PACredentialList }
            '2' { Add-PACredentialFromMenu }
            '3' { Update-PACredentialFromMenu }
            '4' { Remove-PACredentialFromMenu }
            '5' { Search-PACredentialFromMenu }
            '6' { Send-PACredentialFromMenu }
            '7' { Set-PACredentialShortcutFromMenu }
            '8' { Start-PAGlobalHotkeyMode }
            '0' { return }
            default { Write-Host 'Invalid option.' -ForegroundColor Yellow }
        }

        if ($choice -ne '0') {
            Write-Host ''
            $null = Read-Host 'Press Enter to continue'
        }
    }
}

Export-ModuleMember -Function 'Invoke-PATerminalMenu'
) {
            $password = Read-Host 'New password' -AsSecureString
            try {
                if ($password.Length -eq 0) {
                    Write-Host 'An empty password was not saved.' -ForegroundColor Yellow
                    return
                }

                Set-PACredential -Id $id -Name $name -Category $category -Password $password -Confirm:$false
            }
            finally {
                $password.Dispose()
            }
        }
        else {
            Set-PACredential -Id $id -Name $name -Category $category -Confirm:$false
        }

        Write-Host 'Credential updated successfully.' -ForegroundColor Green
    }
    catch {
        Write-Host 'The credential could not be updated.' -ForegroundColor Red
    }
}

function Remove-PACredentialFromMenu {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param()

    Show-PACredentialList
    $idText = Read-PAText -Prompt 'Credential ID to delete' -MaximumLength 36
    $id = [guid]::Empty

    if (-not [guid]::TryParse($idText, [ref]$id)) {
        Write-Host 'The credential ID is invalid.' -ForegroundColor Yellow
        return
    }

    $confirmation = Read-Host 'Delete this credential and its stored password? (y/N)'
    if ($confirmation -notmatch '^(y|yes)$') {
        Write-Host 'Deletion cancelled.'
        return
    }

    try {
        $null = Remove-PACredential -Id $id -Confirm:$false
        Write-Host 'Credential deleted.' -ForegroundColor Green
    }
    catch {
        Write-Host 'The credential could not be deleted.' -ForegroundColor Red
    }
}

function Search-PACredentialFromMenu {
    [CmdletBinding()]
    param()

    $term = Read-PAText -Prompt 'Search name or category' -MaximumLength 80
    Get-PACredential |
        Where-Object { $_.Name -like "*$term*" -or $_.Category -like "*$term*" } |
        Sort-Object Category, Name |
        Format-Table -Property Name, Category, Shortcut, Id -AutoSize |
        Out-Host
}

function Send-PACredentialFromMenu {
    [CmdletBinding()]
    param()

    $credentials = @(Get-PACredential)
    if ($credentials.Count -eq 0) {
        Write-Host 'There are no credentials to use.'
        return
    }

    Show-PACredentialList
    $idText = Read-PAText -Prompt 'Credential ID to use' -MaximumLength 36
    $id = [guid]::Empty

    if (-not [guid]::TryParse($idText, [ref]$id)) {
        Write-Host 'The credential ID is invalid.' -ForegroundColor Yellow
        return
    }

    $selected = $credentials | Where-Object { $_.Id -eq $id.ToString() } | Select-Object -First 1
    if ($null -eq $selected) {
        Write-Host 'Credential not found.' -ForegroundColor Yellow
        return
    }

    $stored = Get-PAStoredCredential -TargetName $selected.TargetName
    if ($null -eq $stored) {
        Write-Host 'The stored password is missing. Re-enter the password by editing this credential.' -ForegroundColor Red
        return
    }

    Write-Host ''
    Write-Host 'Switch to the application password field now.' -ForegroundColor Yellow
    Write-Host 'The password will be typed after the three-second countdown.'
    $null = Read-Host 'Press Enter when you are ready'
    Start-Sleep -Seconds 3

    try {
        Send-PAPassword -Password $stored.Password
        Write-Host 'Password input completed.' -ForegroundColor Green
    }
    catch {
        Write-Host 'Password input was cancelled or could not be completed. Check the active window and Windows security restrictions.' -ForegroundColor Red
    }
    finally {
        $stored.Password.Dispose()
    }
}

function ConvertTo-PAHotkeyDefinition {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Shortcut
    )

    $parts = @($Shortcut -split '\+' | ForEach-Object { $_.Trim() })
    if ($parts.Count -lt 2 -or $parts -contains '') {
        throw 'Use a shortcut such as Ctrl+Alt+1.'
    }

    [uint32]$modifiers = 0
    $keyParts = @()

    foreach ($part in $parts) {
        switch -Regex ($part.ToLowerInvariant()) {
            '^(ctrl|control)$' { $modifiers = $modifiers -bor 0x0002; continue }
            '^alt$'            { $modifiers = $modifiers -bor 0x0001; continue }
            '^shift$'          { $modifiers = $modifiers -bor 0x0004; continue }
            '^(win|windows)$'  { $modifiers = $modifiers -bor 0x0008; continue }
            default            { $keyParts += $part }
        }
    }

    if ($modifiers -eq 0 -or $keyParts.Count -ne 1) {
        throw 'A shortcut must contain one key and at least one modifier.'
    }

    $key = $keyParts[0].ToUpperInvariant()
    [uint32]$virtualKey = 0

    if ($key -match '^[A-Z0-9]$') {
        $virtualKey = [uint32][char]$key[0]
    }
    elseif ($key -match '^F([1-9]|1[0-2])$') {
        $virtualKey = [uint32](0x70 + [int]$Matches[1] - 1)
    }
    else {
        throw 'Supported keys are A-Z, 0-9, and F1-F12.'
    }

    $canonicalModifiers = [System.Collections.Generic.List[string]]::new()
    if (($modifiers -band 0x0002) -ne 0) { $canonicalModifiers.Add('Ctrl') }
    if (($modifiers -band 0x0001) -ne 0) { $canonicalModifiers.Add('Alt') }
    if (($modifiers -band 0x0004) -ne 0) { $canonicalModifiers.Add('Shift') }
    if (($modifiers -band 0x0008) -ne 0) { $canonicalModifiers.Add('Win') }

    [pscustomobject]@{
        Canonical  = (($canonicalModifiers.ToArray() + $key) -join '+')
        Modifiers  = $modifiers
        VirtualKey = $virtualKey
    }
}

function Set-PACredentialShortcutFromMenu {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param()

    $credentials = @(Get-PACredential)
    if ($credentials.Count -eq 0) {
        Write-Host 'There are no credentials to configure.'
        return
    }

    Show-PACredentialList
    $idText = Read-PAText -Prompt 'Credential ID' -MaximumLength 36
    $id = [guid]::Empty

    if (-not [guid]::TryParse($idText, [ref]$id)) {
        Write-Host 'The credential ID is invalid.' -ForegroundColor Yellow
        return
    }

    $selected = $credentials | Where-Object { $_.Id -eq $id.ToString() } | Select-Object -First 1
    if ($null -eq $selected) {
        Write-Host 'Credential not found.' -ForegroundColor Yellow
        return
    }

    $shortcut = Read-PAText -Prompt 'Shortcut (for example Ctrl+Alt+1; blank removes it)' -MaximumLength 40

    try {
        if ([string]::IsNullOrWhiteSpace($shortcut)) {
            Set-PACredentialShortcut -Id $id -Shortcut '' -Confirm:$false | Out-Null
            Write-Host 'Shortcut removed.' -ForegroundColor Green
            return
        }

        $definition = ConvertTo-PAHotkeyDefinition -Shortcut $shortcut
        Set-PACredentialShortcut -Id $id -Shortcut $definition.Canonical -Confirm:$false | Out-Null
        Write-Host "Shortcut $($definition.Canonical) assigned." -ForegroundColor Green
    }
    catch {
        Write-Host 'The shortcut could not be assigned. Check its format and ensure it is not already in use.' -ForegroundColor Red
    }
}

function Start-PAGlobalHotkeyMode {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param()

    $credentials = @(Get-PACredential | Where-Object { -not [string]::IsNullOrWhiteSpace($_.Shortcut) })
    if ($credentials.Count -eq 0) {
        Write-Host 'No global shortcuts are configured.'
        return
    }

    $ids = [System.Collections.Generic.List[int]]::new()
    $modifiers = [System.Collections.Generic.List[uint32]]::new()
    $virtualKeys = [System.Collections.Generic.List[uint32]]::new()
    $credentialLookup = @{}
    $nextId = 1

    try {
        foreach ($credential in $credentials) {
            $definition = ConvertTo-PAHotkeyDefinition -Shortcut $credential.Shortcut
            $ids.Add($nextId)
            $modifiers.Add($definition.Modifiers)
            $virtualKeys.Add($definition.VirtualKey)
            $credentialLookup[$nextId] = $credential
            $nextId++
        }

        $listener = Start-PAGlobalHotkeyListener -Ids $ids.ToArray() -Modifiers $modifiers.ToArray() -VirtualKeys $virtualKeys.ToArray() -Confirm:$false
    }
    catch {
        Write-Host 'Global shortcuts could not be activated. A shortcut may already be in use.' -ForegroundColor Red
        return
    }

    Write-Host ''
    Write-Host 'Global shortcuts are active. Press Escape in this terminal to stop.' -ForegroundColor Green

    try {
        while ($true) {
            $hotkeyId = 0

            while ($listener.TryDequeue([ref]$hotkeyId)) {
                $credential = $credentialLookup[$hotkeyId]
                $stored = Get-PAStoredCredential -TargetName $credential.TargetName

                if ($null -eq $stored) {
                    Write-Host "Stored password missing for $($credential.Name)." -ForegroundColor Red
                    continue
                }

                try {
                    Send-PAPassword -Password $stored.Password
                }
                catch {
                    Write-Host "Password input failed for $($credential.Name). Check the active window." -ForegroundColor Red
                }
                finally {
                    $stored.Password.Dispose()
                }
            }

            if ([Console]::KeyAvailable) {
                $keyInfo = [Console]::ReadKey($true)
                if ($keyInfo.Key -eq [ConsoleKey]::Escape) {
                    break
                }
            }

            Start-Sleep -Milliseconds 40
        }
    }
    finally {
        $listener.Dispose()
        Write-Host 'Global shortcuts stopped.' -ForegroundColor Yellow
    }
}

function Invoke-PATerminalMenu {
    [CmdletBinding()]
    param()

    while ($true) {
        Clear-Host
        Write-Host '========================================' -ForegroundColor Cyan
        Write-Host '           PASSWORD ASSISTANT' -ForegroundColor Cyan
        Write-Host '========================================' -ForegroundColor Cyan
        Write-Host ''
        Write-Host '  1. List credentials'
        Write-Host '  2. Add credential'
        Write-Host '  3. Edit credential'
        Write-Host '  4. Delete credential'
        Write-Host '  5. Search credentials'
        Write-Host '  6. Type password'
        Write-Host '  7. Configure a global shortcut'
        Write-Host '  8. Activate global shortcuts'
        Write-Host '  0. Exit'
        Write-Host ''

        $choice = Read-Host 'Select an option'

        switch ($choice) {
            '1' { Show-PACredentialList }
            '2' { Add-PACredentialFromMenu }
            '3' { Update-PACredentialFromMenu }
            '4' { Remove-PACredentialFromMenu }
            '5' { Search-PACredentialFromMenu }
            '6' { Send-PACredentialFromMenu }
            '7' { Set-PACredentialShortcutFromMenu }
            '8' { Start-PAGlobalHotkeyMode }
            '0' { return }
            default { Write-Host 'Invalid option.' -ForegroundColor Yellow }
        }

        if ($choice -ne '0') {
            Write-Host ''
            $null = Read-Host 'Press Enter to continue'
        }
    }
}

Export-ModuleMember -Function 'Invoke-PATerminalMenu'

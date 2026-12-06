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


function Get-PAOrderedCredential {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]] $Records
    )

    return @($Records | Sort-Object Category, Name)
}

function Read-PACredentialSelection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $Prompt
    )

    $inputBuilder = [System.Text.StringBuilder]::new()
    Write-Host -NoNewline "$Prompt (Esc to cancel): "

    while ($true) {
        $keyInfo = Read-PAConsoleKey

        if ($keyInfo.Key -eq [System.ConsoleKey]::Escape -and $keyInfo.Modifiers -eq 0) {
            Write-Host ''
            return $null
        }

        if ($keyInfo.Key -eq [System.ConsoleKey]::Enter) {
            Write-Host ''
            return $inputBuilder.ToString()
        }

        if ($keyInfo.Key -eq [System.ConsoleKey]::Backspace) {
            if ($inputBuilder.Length -gt 0) {
                $inputBuilder.Length--
                Write-Host -NoNewline ([char]8 + ' ' + [char]8)
            }
            continue
        }

        if ($keyInfo.KeyChar -match '^[0-9]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object[]] $Records,

        [Parameter(Mandatory)]
        [string] $Prompt
    )

    $ordered = @(Get-PAOrderedCredential -Records $Records)
    if ($ordered.Count -eq 0) {
        Write-Host 'No credentials are available.' -ForegroundColor Yellow
        return $null
    }

    $rows = for ($index = 0; $index -lt $ordered.Count; $index++) {
        [pscustomobject]@{
            Number   = $index + 1
            Name     = $ordered[$index].Name
            Category = $ordered[$index].Category
            Shortcut = $ordered[$index].Shortcut
            Id       = $ordered[$index].Id
        }
    }

    while ($true) {
        $rows |
            Format-Table -Property Number, Name, Category, Shortcut, Id -AutoSize |
            Out-Host

        $selection = Read-PACredentialSelection -Prompt $Prompt
        if ($null -eq $selection) {
            Write-Host 'Selection cancelled.' -ForegroundColor Yellow
            return $null
        }

        $number = 0
        if (-not [int]::TryParse($selection, [ref]$number) -or
            $number -lt 1 -or
            $number -gt $ordered.Count) {
            Write-Host "Enter a number between 1 and $($ordered.Count)." -ForegroundColor Yellow
            continue
        }

        return $ordered[$number - 1]
    }
}

function Show-PACredentialList {
    [CmdletBinding()]
    param()

    $credentials = @(Get-PAOrderedCredential -Records @(Get-PACredential))

    if ($credentials.Count -eq 0) {
        Write-Host 'No credentials have been added yet.'
        return
    }

    $rows = for ($index = 0; $index -lt $credentials.Count; $index++) {
        [pscustomobject]@{
            Number   = $index + 1
            Name     = $credentials[$index].Name
            Category = $credentials[$index].Category
            Shortcut = $credentials[$index].Shortcut
            Id       = $credentials[$index].Id
        }
    }

    $rows |
        Format-Table -Property Number, Name, Category, Shortcut, Id -AutoSize |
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

    $selected = Select-PACredentialFromMenu -Records $credentials -Prompt 'Credential number to edit'
    if ($null -eq $selected) {
        return
    }

    $id = [guid]$selected.Id
    $storedCredential = Get-PAStoredCredential -TargetName $selected.TargetName

    if ($null -eq $storedCredential) {
        Write-Host 'The stored password is missing. The credential cannot be edited safely.' -ForegroundColor Red
        return
    }

    try {
        $currentUserName = $storedCredential.UserName
    }
    finally {
        $storedCredential.Password.Dispose()
    }

    $name = Read-PAText -Prompt 'New name' -DefaultValue $selected.Name -MaximumLength 80
    $category = Read-PAText -Prompt 'New category' -DefaultValue $selected.Category -MaximumLength 60
    $userName = Read-PAText -Prompt 'New user name' -DefaultValue $currentUserName -MaximumLength 256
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

                Set-PACredential -Id $id -Name $name -Category $category -UserName $userName -Password $password -Confirm:$false
            }
            finally {
                $password.Dispose()
            }
        }
        else {
            Set-PACredential -Id $id -Name $name -Category $category -UserName $userName -Confirm:$false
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

    $credentials = @(Get-PACredential)
    $selected = Select-PACredentialFromMenu -Records $credentials -Prompt 'Credential number to delete'
    if ($null -eq $selected) {
        return
    }

    $id = [guid]$selected.Id
    $confirmation = Read-Host "Delete '$($selected.Name)' and its stored password? (y/N)"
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
    $searchResults = @(Get-PAOrderedCredential -Records @(
        Get-PACredential |
            Where-Object { $_.Name -like "*$term*" -or $_.Category -like "*$term*" }
    ))

    if ($searchResults.Count -eq 0) {
        Write-Host 'No matching credentials were found.'
        return
    }

    $rows = for ($index = 0; $index -lt $searchResults.Count; $index++) {
        [pscustomobject]@{
            Number   = $index + 1
            Name     = $searchResults[$index].Name
            Category = $searchResults[$index].Category
            Shortcut = $searchResults[$index].Shortcut
            Id       = $searchResults[$index].Id
        }
    }

    $rows |
        Format-Table -Property Number, Name, Category, Shortcut, Id -AutoSize |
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

    $selected = Select-PACredentialFromMenu -Records $credentials -Prompt 'Credential number to use'
    if ($null -eq $selected) {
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

function Read-PAConsoleKey {
    [CmdletBinding()]
    param()

    return [System.Console]::ReadKey($true)
}

function ConvertFrom-PAConsoleKeyInfo {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.ConsoleKeyInfo] $KeyInfo
    )

    if ($KeyInfo.Key -eq [System.ConsoleKey]::Escape -and $KeyInfo.Modifiers -eq 0) {
        return [pscustomobject]@{
            Action   = 'Cancel'
            Shortcut = ''
        }
    }

    if ($KeyInfo.Key -eq [System.ConsoleKey]::Backspace -and $KeyInfo.Modifiers -eq 0) {
        return [pscustomobject]@{
            Action   = 'Remove'
            Shortcut = ''
        }
    }

    $keyName = [string]$KeyInfo.Key

    if ($keyName -match '^D([0-9])$') {
        $keyName = $Matches[1]
    }
    elseif ($keyName -notmatch '^[A-Z]$|^F([1-9]|1[0-2])$') {
        throw 'Supported shortcut keys are A-Z, 0-9, and F1-F12.'
    }

    $modifiers = [System.Collections.Generic.List[string]]::new()

    if (($KeyInfo.Modifiers -band [System.ConsoleModifiers]::Control) -ne 0) {
        $modifiers.Add('Ctrl')
    }

    if (($KeyInfo.Modifiers -band [System.ConsoleModifiers]::Alt) -ne 0) {
        $modifiers.Add('Alt')
    }

    if (($KeyInfo.Modifiers -band [System.ConsoleModifiers]::Shift) -ne 0) {
        $modifiers.Add('Shift')
    }

    if ($modifiers.Count -eq 0) {
        throw 'Press at least one modifier key with the shortcut key.'
    }

    $shortcut = ($modifiers.ToArray() + $keyName) -join '+'
    $definition = ConvertTo-PAHotkeyDefinition -Shortcut $shortcut

    return [pscustomobject]@{
        Action   = 'Assign'
        Shortcut = $definition.Canonical
    }
}

function Read-PAHotkeyFromKeyboard {
    [CmdletBinding()]
    param()

    Write-Host 'Press the shortcut combination now.' -ForegroundColor Yellow
    Write-Host 'Recommended: Ctrl+Alt+Shift with F9-F12, A-Z, or 0-9.'
    Write-Host 'Other combinations are supported, but may conflict with system or application shortcuts.'
    Write-Host 'Use Ctrl, Alt or Shift with A-Z, 0-9, or F1-F12.'
    Write-Host 'Press Backspace to remove the current shortcut, or Escape to cancel.'
    Write-Host ''

    while ($true) {
        $keyInfo = Read-PAConsoleKey

        try {
            $selection = ConvertFrom-PAConsoleKeyInfo -KeyInfo $keyInfo
        }
        catch {
            Write-Host $_.Exception.Message -ForegroundColor Yellow
            continue
        }

        if ($selection.Action -eq 'Assign') {
            Write-Host "Detected shortcut: $($selection.Shortcut)" -ForegroundColor Green
        }
        elseif ($selection.Action -eq 'Remove') {
            Write-Host 'Shortcut removal selected.' -ForegroundColor Yellow
        }
        else {
            Write-Host 'Shortcut configuration cancelled.' -ForegroundColor Yellow
        }

        return $selection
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

    $selected = Select-PACredentialFromMenu -Records $credentials -Prompt 'Credential number'
    if ($null -eq $selected) {
        return
    }

    $id = [guid]$selected.Id

    $selection = Read-PAHotkeyFromKeyboard

    if ($null -eq $selection -or $selection.Action -eq 'Cancel') {
        return
    }

    try {
        if ($selection.Action -eq 'Remove') {
            if (-not $PSCmdlet.ShouldProcess($selected.Name, 'Remove global shortcut')) {
                return
            }

            Set-PACredentialShortcut -Id $id -Shortcut '' -Confirm:$false | Out-Null
            Write-Host 'Shortcut removed.' -ForegroundColor Green
            return
        }

        $definition = ConvertTo-PAHotkeyDefinition -Shortcut $selection.Shortcut

        if (-not $PSCmdlet.ShouldProcess($selected.Name, 'Assign global shortcut')) {
            return
        }

        Set-PACredentialShortcut -Id $id -Shortcut $definition.Canonical -Confirm:$false | Out-Null
        Write-Host "Shortcut $($definition.Canonical) assigned." -ForegroundColor Green
    }
    catch {
        Write-Host ("The shortcut could not be assigned. Reason: {0}" -f $_.Exception.Message) -ForegroundColor Red
    }
}

function Invoke-PACredentialHotkey {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [psobject] $CredentialRecord,

        [ValidateRange(0, 30)]
        [int] $DelaySeconds = 3
    )

    $stored = Get-PAStoredCredential -TargetName $CredentialRecord.TargetName

    if ($null -eq $stored) {
        Write-Host ("Stored password missing for {0}." -f $CredentialRecord.Name) -ForegroundColor Red
        return
    }

    try {
        Write-Host ("Shortcut detected for {0}. Password input starts in {1} seconds." -f $Credential.Name, $DelaySeconds) -ForegroundColor Yellow
        if ($DelaySeconds -gt 0) {
            Start-Sleep -Seconds $DelaySeconds
        }

        Send-PAPassword -Password $stored.Password
        Write-Host ("Password input completed for {0}." -f $Credential.Name) -ForegroundColor Green
    }
    catch {
        Write-Host ("Password input failed for {0}. Reason: {1}" -f $Credential.Name, $_.Exception.Message) -ForegroundColor Red
    }
    finally {
        $stored.Password.Dispose()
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
        Write-Host ("Global shortcuts could not be activated. Reason: {0}" -f $_.Exception.Message) -ForegroundColor Red
        return
    }

    Write-Host ''
    Write-Host 'Global shortcuts are active. Press the Escape (Esc) key in this terminal to interrupt.' -ForegroundColor Green

    try {
        while ($true) {
            $hotkeyId = 0

            while ($listener.TryDequeue([ref]$hotkeyId)) {
                $credential = $credentialLookup[$hotkeyId]
                Invoke-PACredentialHotkey -CredentialRecord $credential -DelaySeconds 3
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

function Install-PAPasswordAssistant {
    [CmdletBinding()]
    param()

    $projectRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    $installerPath = Join-Path $projectRoot 'Install-PasswordAssistant.cmd'

    Write-Host ''
    Write-Host 'INSTALL OR REINSTALL PASSWORDASSISTANT' -ForegroundColor Cyan
    Write-Host ''
    Write-Host 'This installer prepares PasswordAssistant for the current Windows user.'
    Write-Host ''
    Write-Host 'What the installer does:'
    Write-Host '  1. Checks for PowerShell 7.4 or later and Git.'
    Write-Host '  2. Clones or updates the main branch in:'
    Write-Host '     %LOCALAPPDATA%\Programs\PasswordAssistant'
    Write-Host '  3. Configures the pa command in your PowerShell 7 profile.'
    Write-Host ''
    Write-Host 'If that directory already contains this Git repository, it is updated from the latest main branch.'
    Write-Host 'Local changes are never overwritten. The update stops if the repository is not clean.'
    Write-Host 'Credentials remain stored in the current Windows user credential store.'
    Write-Host ''
    Write-Host 'After installation:'
    Write-Host '  1. Open a new PowerShell 7 terminal.'
    Write-Host '  2. Run: pa'
    Write-Host ''
    Write-Host 'Requirements: PowerShell 7.4 or later and Git for Windows.'
    Write-Host 'Administrator privileges are not required.'
    Write-Host ''

    if (-not (Test-Path -LiteralPath $installerPath -PathType Leaf)) {
        Write-Host 'The installer was not found in the application directory.' -ForegroundColor Red
        return
    }

    $confirmation = Read-Host 'Start the installer now? (Y/N)'
    if ($confirmation -notmatch '^(y|yes)$') {
        Write-Host 'Installation cancelled.' -ForegroundColor Yellow
        return
    }

    try {
        & $env:ComSpec /d /c "`"$installerPath`""
        $installerExitCode = $LASTEXITCODE

        if ($installerExitCode -ne 0) {
            Write-Host "The installer exited with code $installerExitCode." -ForegroundColor Yellow
        }
    }
    catch {
        Write-Host "The installer could not be started: $($_.Exception.Message)" -ForegroundColor Red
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
        Write-Host '  9. Install or reinstall PasswordAssistant'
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
            '9' { Install-PAPasswordAssistant }
            '0' { return }
            default { Write-Host 'Invalid option.' -ForegroundColor Yellow }
        }

    }
}

Export-ModuleMember -Function 'Invoke-PATerminalMenu'
) {
            [void]$inputBuilder.Append($keyInfo.KeyChar)
            Write-Host -NoNewline $keyInfo.KeyChar
        }
    }
}

function Select-PACredentialFromMenu {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object[]] $Records,

        [Parameter(Mandatory)]
        [string] $Prompt
    )

    $ordered = @(Get-PAOrderedCredential -Records $Records)
    if ($ordered.Count -eq 0) {
        Write-Host 'No credentials are available.' -ForegroundColor Yellow
        return $null
    }

    $rows = for ($index = 0; $index -lt $ordered.Count; $index++) {
        [pscustomobject]@{
            Number   = $index + 1
            Name     = $ordered[$index].Name
            Category = $ordered[$index].Category
            Shortcut = $ordered[$index].Shortcut
            Id       = $ordered[$index].Id
        }
    }

    while ($true) {
        $rows |
            Format-Table -Property Number, Name, Category, Shortcut, Id -AutoSize |
            Out-Host

        $selection = Read-PACredentialSelection -Prompt $Prompt
        if ($null -eq $selection) {
            Write-Host 'Selection cancelled.' -ForegroundColor Yellow
            return $null
        }

        $number = 0
        if (-not [int]::TryParse($selection, [ref]$number) -or
            $number -lt 1 -or
            $number -gt $ordered.Count) {
            Write-Host "Enter a number between 1 and $($ordered.Count)." -ForegroundColor Yellow
            continue
        }

        return $ordered[$number - 1]
    }
}

function Show-PACredentialList {
    [CmdletBinding()]
    param()

    $credentials = @(Get-PAOrderedCredential -Records @(Get-PACredential))

    if ($credentials.Count -eq 0) {
        Write-Host 'No credentials have been added yet.'
        return
    }

    $rows = for ($index = 0; $index -lt $credentials.Count; $index++) {
        [pscustomobject]@{
            Number   = $index + 1
            Name     = $credentials[$index].Name
            Category = $credentials[$index].Category
            Shortcut = $credentials[$index].Shortcut
            Id       = $credentials[$index].Id
        }
    }

    $rows |
        Format-Table -Property Number, Name, Category, Shortcut, Id -AutoSize |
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

    $selected = Select-PACredentialFromMenu -Records $credentials -Prompt 'Credential number to edit'
    if ($null -eq $selected) {
        return
    }

    $id = [guid]$selected.Id
    $storedCredential = Get-PAStoredCredential -TargetName $selected.TargetName

    if ($null -eq $storedCredential) {
        Write-Host 'The stored password is missing. The credential cannot be edited safely.' -ForegroundColor Red
        return
    }

    try {
        $currentUserName = $storedCredential.UserName
    }
    finally {
        $storedCredential.Password.Dispose()
    }

    $name = Read-PAText -Prompt 'New name' -DefaultValue $selected.Name -MaximumLength 80
    $category = Read-PAText -Prompt 'New category' -DefaultValue $selected.Category -MaximumLength 60
    $userName = Read-PAText -Prompt 'New user name' -DefaultValue $currentUserName -MaximumLength 256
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

                Set-PACredential -Id $id -Name $name -Category $category -UserName $userName -Password $password -Confirm:$false
            }
            finally {
                $password.Dispose()
            }
        }
        else {
            Set-PACredential -Id $id -Name $name -Category $category -UserName $userName -Confirm:$false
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

    $credentials = @(Get-PACredential)
    $selected = Select-PACredentialFromMenu -Records $credentials -Prompt 'Credential number to delete'
    if ($null -eq $selected) {
        return
    }

    $id = [guid]$selected.Id
    $confirmation = Read-Host "Delete '$($selected.Name)' and its stored password? (y/N)"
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
    $searchResults = @(Get-PAOrderedCredential -Records @(
        Get-PACredential |
            Where-Object { $_.Name -like "*$term*" -or $_.Category -like "*$term*" }
    ))

    if ($searchResults.Count -eq 0) {
        Write-Host 'No matching credentials were found.'
        return
    }

    $rows = for ($index = 0; $index -lt $searchResults.Count; $index++) {
        [pscustomobject]@{
            Number   = $index + 1
            Name     = $searchResults[$index].Name
            Category = $searchResults[$index].Category
            Shortcut = $searchResults[$index].Shortcut
            Id       = $searchResults[$index].Id
        }
    }

    $rows |
        Format-Table -Property Number, Name, Category, Shortcut, Id -AutoSize |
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

    $selected = Select-PACredentialFromMenu -Records $credentials -Prompt 'Credential number to use'
    if ($null -eq $selected) {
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

function Read-PAConsoleKey {
    [CmdletBinding()]
    param()

    return [System.Console]::ReadKey($true)
}

function ConvertFrom-PAConsoleKeyInfo {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.ConsoleKeyInfo] $KeyInfo
    )

    if ($KeyInfo.Key -eq [System.ConsoleKey]::Escape -and $KeyInfo.Modifiers -eq 0) {
        return [pscustomobject]@{
            Action   = 'Cancel'
            Shortcut = ''
        }
    }

    if ($KeyInfo.Key -eq [System.ConsoleKey]::Backspace -and $KeyInfo.Modifiers -eq 0) {
        return [pscustomobject]@{
            Action   = 'Remove'
            Shortcut = ''
        }
    }

    $keyName = [string]$KeyInfo.Key

    if ($keyName -match '^D([0-9])$') {
        $keyName = $Matches[1]
    }
    elseif ($keyName -notmatch '^[A-Z]$|^F([1-9]|1[0-2])$') {
        throw 'Supported shortcut keys are A-Z, 0-9, and F1-F12.'
    }

    $modifiers = [System.Collections.Generic.List[string]]::new()

    if (($KeyInfo.Modifiers -band [System.ConsoleModifiers]::Control) -ne 0) {
        $modifiers.Add('Ctrl')
    }

    if (($KeyInfo.Modifiers -band [System.ConsoleModifiers]::Alt) -ne 0) {
        $modifiers.Add('Alt')
    }

    if (($KeyInfo.Modifiers -band [System.ConsoleModifiers]::Shift) -ne 0) {
        $modifiers.Add('Shift')
    }

    if ($modifiers.Count -eq 0) {
        throw 'Press at least one modifier key with the shortcut key.'
    }

    $shortcut = ($modifiers.ToArray() + $keyName) -join '+'
    $definition = ConvertTo-PAHotkeyDefinition -Shortcut $shortcut

    return [pscustomobject]@{
        Action   = 'Assign'
        Shortcut = $definition.Canonical
    }
}

function Read-PAHotkeyFromKeyboard {
    [CmdletBinding()]
    param()

    Write-Host 'Press the shortcut combination now.' -ForegroundColor Yellow
    Write-Host 'Use Ctrl, Alt or Shift with A-Z, 0-9, or F1-F12.'
    Write-Host 'Press Backspace to remove the current shortcut, or Escape to cancel.'
    Write-Host ''

    while ($true) {
        $keyInfo = Read-PAConsoleKey

        try {
            $selection = ConvertFrom-PAConsoleKeyInfo -KeyInfo $keyInfo
        }
        catch {
            Write-Host $_.Exception.Message -ForegroundColor Yellow
            continue
        }

        if ($selection.Action -eq 'Assign') {
            Write-Host "Detected shortcut: $($selection.Shortcut)" -ForegroundColor Green
        }
        elseif ($selection.Action -eq 'Remove') {
            Write-Host 'Shortcut removal selected.' -ForegroundColor Yellow
        }
        else {
            Write-Host 'Shortcut configuration cancelled.' -ForegroundColor Yellow
        }

        return $selection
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

    $selected = Select-PACredentialFromMenu -Records $credentials -Prompt 'Credential number'
    if ($null -eq $selected) {
        return
    }

    $id = [guid]$selected.Id

    $selection = Read-PAHotkeyFromKeyboard

    if ($null -eq $selection -or $selection.Action -eq 'Cancel') {
        return
    }

    try {
        if ($selection.Action -eq 'Remove') {
            if (-not $PSCmdlet.ShouldProcess($selected.Name, 'Remove global shortcut')) {
                return
            }

            Set-PACredentialShortcut -Id $id -Shortcut '' -Confirm:$false | Out-Null
            Write-Host 'Shortcut removed.' -ForegroundColor Green
            return
        }

        $definition = ConvertTo-PAHotkeyDefinition -Shortcut $selection.Shortcut

        if (-not $PSCmdlet.ShouldProcess($selected.Name, 'Assign global shortcut')) {
            return
        }

        Set-PACredentialShortcut -Id $id -Shortcut $definition.Canonical -Confirm:$false | Out-Null
        Write-Host "Shortcut $($definition.Canonical) assigned." -ForegroundColor Green
    }
    catch {
        Write-Host ("The shortcut could not be assigned. Reason: {0}" -f $_.Exception.Message) -ForegroundColor Red
    }
}

function Invoke-PACredentialHotkey {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [psobject] $CredentialRecord,

        [ValidateRange(0, 30)]
        [int] $DelaySeconds = 3
    )

    $stored = Get-PAStoredCredential -TargetName $CredentialRecord.TargetName

    if ($null -eq $stored) {
        Write-Host ("Stored password missing for {0}." -f $CredentialRecord.Name) -ForegroundColor Red
        return
    }

    try {
        Write-Host ("Shortcut detected for {0}. Password input starts in {1} seconds." -f $Credential.Name, $DelaySeconds) -ForegroundColor Yellow
        if ($DelaySeconds -gt 0) {
            Start-Sleep -Seconds $DelaySeconds
        }

        Send-PAPassword -Password $stored.Password
        Write-Host ("Password input completed for {0}." -f $Credential.Name) -ForegroundColor Green
    }
    catch {
        Write-Host ("Password input failed for {0}. Reason: {1}" -f $Credential.Name, $_.Exception.Message) -ForegroundColor Red
    }
    finally {
        $stored.Password.Dispose()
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
        Write-Host ("Global shortcuts could not be activated. Reason: {0}" -f $_.Exception.Message) -ForegroundColor Red
        return
    }

    Write-Host ''
    Write-Host 'Global shortcuts are active. Press the Escape (Esc) key in this terminal to interrupt.' -ForegroundColor Green

    try {
        while ($true) {
            $hotkeyId = 0

            while ($listener.TryDequeue([ref]$hotkeyId)) {
                $credential = $credentialLookup[$hotkeyId]
                Invoke-PACredentialHotkey -CredentialRecord $credential -DelaySeconds 3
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

function Install-PAPasswordAssistant {
    [CmdletBinding()]
    param()

    $projectRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    $installerPath = Join-Path $projectRoot 'Install-PasswordAssistant.cmd'

    Write-Host ''
    Write-Host 'INSTALL OR REINSTALL PASSWORDASSISTANT' -ForegroundColor Cyan
    Write-Host ''
    Write-Host 'This installer prepares PasswordAssistant for the current Windows user.'
    Write-Host ''
    Write-Host 'What the installer does:'
    Write-Host '  1. Checks for PowerShell 7.4 or later and Git.'
    Write-Host '  2. Clones or updates the main branch in:'
    Write-Host '     %LOCALAPPDATA%\Programs\PasswordAssistant'
    Write-Host '  3. Configures the pa command in your PowerShell 7 profile.'
    Write-Host ''
    Write-Host 'If that directory already contains this Git repository, it is updated from the latest main branch.'
    Write-Host 'Local changes are never overwritten. The update stops if the repository is not clean.'
    Write-Host 'Credentials remain stored in the current Windows user credential store.'
    Write-Host ''
    Write-Host 'After installation:'
    Write-Host '  1. Open a new PowerShell 7 terminal.'
    Write-Host '  2. Run: pa'
    Write-Host ''
    Write-Host 'Requirements: PowerShell 7.4 or later and Git for Windows.'
    Write-Host 'Administrator privileges are not required.'
    Write-Host ''

    if (-not (Test-Path -LiteralPath $installerPath -PathType Leaf)) {
        Write-Host 'The installer was not found in the application directory.' -ForegroundColor Red
        return
    }

    $confirmation = Read-Host 'Start the installer now? (Y/N)'
    if ($confirmation -notmatch '^(y|yes)$') {
        Write-Host 'Installation cancelled.' -ForegroundColor Yellow
        return
    }

    try {
        & $env:ComSpec /d /c "`"$installerPath`""
        $installerExitCode = $LASTEXITCODE

        if ($installerExitCode -ne 0) {
            Write-Host "The installer exited with code $installerExitCode." -ForegroundColor Yellow
        }
    }
    catch {
        Write-Host "The installer could not be started: $($_.Exception.Message)" -ForegroundColor Red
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
        Write-Host '  9. Install or reinstall PasswordAssistant'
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
            '9' { Install-PAPasswordAssistant }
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

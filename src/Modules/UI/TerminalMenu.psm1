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

        [int] $MaximumLength = 80,
        [switch] $AllowClear
    )

    while ($true) {
        if ([string]::IsNullOrEmpty($DefaultValue)) {
            $value = Read-Host $Prompt
        }
        else {
            $hint = if ($AllowClear) { ' (Enter to keep, /clear to remove)' } else { '' }
            $value = Read-Host "$Prompt [$DefaultValue]$hint"
            if ($AllowClear -and $value -ceq '/clear') { return '' }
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
    Write-Host -NoNewline "$Prompt (Esc to cancel): " -ForegroundColor Yellow

    while ($true) {
        $keyInfo = Read-PAConsoleKey

        if ($keyInfo.Key -eq [System.ConsoleKey]::Escape -and $keyInfo.Modifiers -eq 0) {
            Write-Host ''
            $script:PAActionCancelled = $true
            return $null
        }

        if ($keyInfo.Key -eq [System.ConsoleKey]::Enter -and $keyInfo.Modifiers -eq 0) {
            Write-Host ''
            return $inputBuilder.ToString()
        }

        if ($keyInfo.Key -eq [System.ConsoleKey]::Backspace -and $keyInfo.Modifiers -eq 0) {
            if ($inputBuilder.Length -gt 0) {
                $inputBuilder.Length--
                Write-Host -NoNewline ([char]8 + ' ' + [char]8)
            }
            continue
        }

        if ($keyInfo.KeyChar -match '^[0-9]$' -and $keyInfo.Modifiers -eq 0) {
            [void]$inputBuilder.Append($keyInfo.KeyChar)
            Write-Host -NoNewline $keyInfo.KeyChar
        }
    }
}

function Select-PACredentialFromMenu {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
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
        if ($_.Exception -is [System.InvalidOperationException]) { Write-Host $_.Exception.Message -ForegroundColor Red; return }
        Write-Host 'The credential could not be added. Check the input and Windows Credential Manager.' -ForegroundColor Red
    }
    finally {
        $password.Dispose()
    }
}

function Update-PACredentialFromMenu {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param([psobject] $Selected)

    if ($null -eq $Selected) {
        $credentials = @(Get-PACredential)
        if ($credentials.Count -eq 0) {
            Write-Host 'There are no credentials to edit.'
            return
        }

        $selected = Select-PACredentialFromMenu -Records $credentials -Prompt 'Credential number to edit'
    }
    if ($null -eq $selected) {
        return
    }

    $id = [guid]$selected.Id
    $storedCredential = Get-PAStoredCredential -TargetName $selected.TargetName -InfoOnly

    $recover = $null -eq $storedCredential
    if ($recover) {
        $answer = Read-Host "The stored password for '$($selected.Name)' is missing. Set a replacement? (y/N)"
        if ($answer -notmatch '^(y|yes)$') {
            return
        }
        $userName = Read-PAText -Prompt 'User name (optional)' -MaximumLength 256
        $changePassword = $true
    }
    else {
        $currentUserName = $storedCredential.UserName
        $name = Read-PAText -Prompt 'New name' -DefaultValue $selected.Name -MaximumLength 80
        $category = Read-PAText -Prompt 'New category' -AllowClear -DefaultValue $selected.Category -MaximumLength 60
        $userName = Read-PAText -Prompt 'New user name' -AllowClear -DefaultValue $currentUserName -MaximumLength 256
        $changePassword = (Read-Host 'Change password as well? (y/N)') -match '^(y|yes)$'
    }

    if (-not $PSCmdlet.ShouldProcess($selected.Name, 'Update credential')) {
        return
    }

    if (-not $recover) {
        $edit = @{ Id = $id; Name = $name; Category = $category; ExpectedRevision = $selected.Revision; Confirm = $false }
        if ($userName -cne $currentUserName) { $edit.UserName = $userName }
    }

    try {
        if ($changePassword) {
            $password = Read-Host 'New password' -AsSecureString
            try {
                if ($password.Length -eq 0) {
                    Write-Host 'An empty password was not saved.' -ForegroundColor Yellow
                    return
                }

                if ($recover) {
                    Restore-PACredential -Id $id -UserName $userName -Password $password -Confirm:$false
                }
                else {
                    Set-PACredential @edit -Password $password | Out-Null
                }
            }
            finally {
                $password.Dispose()
            }
        }
        else {
            Set-PACredential @edit | Out-Null
        }

        Write-Host 'Credential updated successfully.' -ForegroundColor Green
    }
    catch [System.IO.IOException] {
        Write-Host 'Could not save the edit. Check file access and retry after other changes finish.' -ForegroundColor Red
    }
    catch [System.Data.DBConcurrencyException], [System.Data.DuplicateNameException] {
        Write-Host $_.Exception.Message -ForegroundColor Yellow
    }
    catch [System.InvalidOperationException] {
        Write-Host 'The update failed. Verify the stored credential before using it again.' -ForegroundColor Red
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
        if (Remove-PACredential -Id $id -ExpectedRevision $selected.Revision -Confirm:$false) {
            Write-Host 'Credential deleted.' -ForegroundColor Green
        }
        else { Write-Host 'This credential is already absent.' -ForegroundColor Yellow }
    }
    catch [System.Data.DBConcurrencyException] { Write-Host $_.Exception.Message -ForegroundColor Yellow }
    catch [InvalidOperationException] {
        Write-Host 'Deletion failed. Verify the vault entry and metadata before retrying.' -ForegroundColor Red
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
            Where-Object { $_.Name.Contains($term, [StringComparison]::OrdinalIgnoreCase) -or $_.Category.Contains($term, [StringComparison]::OrdinalIgnoreCase) }
    ))

    if ($searchResults.Count -eq 0) {
        Write-Host 'No matching credentials were found.'
        return
    }

    $selected = Select-PACredentialFromMenu -Records $searchResults -Prompt 'Search result number'
    if ($null -eq $selected) { return }
    $action = Read-Host 'Type password (T), edit (E), or Enter to return'
    switch ($action) {
        't' { Send-PACredentialFromMenu -Selected $selected }
        'e' { Update-PACredentialFromMenu -Selected $selected }
    }
}

function Send-PACredentialFromMenu {
    [CmdletBinding()]
    param([psobject] $Selected)

    if ($null -eq $Selected) {
        $credentials = @(Get-PACredential)
        if ($credentials.Count -eq 0) {
            Write-Host 'There are no credentials to use.'
            return
        }

        $selected = Select-PACredentialFromMenu -Records $credentials -Prompt 'Credential number to use'
    }
    if ($null -eq $selected) {
        return
    }

    try {
        $terminalWindow = Get-PAActiveWindow
        $tabReader = Get-PATerminalTabReader -Window $terminalWindow
    }
    catch {
        Write-Host 'The active terminal window could not be identified. Password input cancelled.' -ForegroundColor Red
        return
    }

    $stored = $null
    try {
        $null = Read-Host 'Press Enter here, then switch to the intended password field within three seconds'
        if ((Get-PAActiveWindow) -ne $terminalWindow) {
            throw [PasswordAssistant.Input.PasswordFocusException]::new('The active window changed before the countdown started. Try again and press Enter in the terminal.')
        }
        Start-Sleep -Seconds 3
        $destination = Get-PAActiveWindow
        $pane = if ($null -ne $tabReader) { $tabReader.Invoke($destination) }
        if ($null -ne $tabReader -and -not $pane) {
            throw [PasswordAssistant.Input.PasswordFocusException]::new('Focus a password field in a different terminal tab or application.')
        }
        $stored = Get-PAStoredCredential -TargetName $selected.TargetName
        if ($null -eq $stored) {
            Write-Host 'The stored password is missing. Re-enter the password by editing this credential.' -ForegroundColor Red
            return
        }

        Send-PAPassword -Password $stored.Password -TerminalWindow $terminalWindow -TabReader $tabReader -ExpectedWindow $destination -ExpectedTab $pane
        Write-Host 'Password input completed.' -ForegroundColor Green
    }
    catch [PasswordAssistant.Input.PasswordInputException] {
        Write-Host $_.Exception.GetBaseException().Message -ForegroundColor Yellow
    }
    catch {
        Write-Host 'Password input was cancelled or could not be completed. Check the active window and Windows security restrictions.' -ForegroundColor Red
    }
    finally {
        if ($null -ne $stored) { $stored.Password.Dispose() }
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
    elseif ($keyName -notmatch '^[A-Z]$|^F([1-9]|1[01])$') {
        throw 'Supported shortcut keys are A-Z, 0-9, and F1-F11.'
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

    if ($KeyInfo.Modifiers -ne ([System.ConsoleModifiers]::Control -bor [System.ConsoleModifiers]::Alt -bor [System.ConsoleModifiers]::Shift)) {
        throw 'Press Ctrl, Alt, and Shift together with one supported key.'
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
    Write-Host 'Use Ctrl+Alt+Shift with A-Z, 0-9, or F1-F11.'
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
            $script:PAActionCancelled = $true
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

    $selected = Select-PACredentialFromMenu -Records $credentials -Prompt 'Credential number to configure'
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

function Test-PAHotkeyStop {
    while ([Console]::KeyAvailable) {
        if ([Console]::ReadKey($true).Key -eq [ConsoleKey]::Escape) { return $true }
    }
    return $false
}

function Invoke-PACredentialHotkey {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [psobject] $CredentialRecord,

        [Parameter(Mandatory)]
        [IntPtr] $TerminalWindow,

        [Parameter(Mandatory)]
        [IntPtr] $ExpectedWindow,

        [Func[IntPtr,string]] $TabReader,

        [string] $ExpectedTab
    )

    $stored = $null
    $lock = $null
    try {
        $hotkeyDefinition = ConvertTo-PAHotkeyDefinition -Shortcut $CredentialRecord.Shortcut
        Wait-PAHotkeyKeysReleased -PrimaryVirtualKey $hotkeyDefinition.VirtualKey
        if (Test-PAHotkeyStop) { $script:PAActionCancelled = $true; return }
        $lock = Open-PACredentialWriteLock
        $current = Get-PACredential | Where-Object Id -eq $CredentialRecord.Id | Select-Object -First 1
        if ($null -eq $current -or $current.Shortcut -ne $CredentialRecord.Shortcut -or $current.TargetName -ne $CredentialRecord.TargetName) {
            Write-Host 'Shortcut assignment changed. Stop and reactivate global shortcuts.' -ForegroundColor Yellow
            return
        }
        $stored = Get-PAStoredCredential -TargetName $current.TargetName
        if ($null -eq $stored) {
            Write-Host 'The stored password is missing. Edit the credential to restore it.' -ForegroundColor Red
            return
        }
        Send-PAPassword -Password $stored.Password -TerminalWindow $TerminalWindow -ExpectedWindow $ExpectedWindow -TabReader $TabReader -ExpectedTab $ExpectedTab
        Write-Host ("Password input completed for {0}." -f $CredentialRecord.Name) -ForegroundColor Green
    }
    catch {
        Write-Host ("Password input failed for {0}. Reason: {1}" -f $CredentialRecord.Name, $_.Exception.Message) -ForegroundColor Red
    }
    finally {
        if ($null -ne $lock) { $lock.Dispose() }
        if ($null -ne $stored) { $stored.Password.Dispose() }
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
        $terminalWindow = Get-PAActiveWindow
        $tabReader = Get-PATerminalTabReader -Window $terminalWindow
        foreach ($credential in $credentials) {
            try { $definition = ConvertTo-PAHotkeyDefinition -Shortcut $credential.Shortcut }
            catch { throw "Reconfigure the saved shortcut for '$($credential.Name)' using option 7." }
            $ids.Add($nextId)
            $modifiers.Add($definition.Modifiers)
            $virtualKeys.Add($definition.VirtualKey)
            $credentialLookup[$nextId] = $credential
            $nextId++
        }

        $listener = Start-PAGlobalHotkeyListener -Ids $ids.ToArray() -Modifiers $modifiers.ToArray() -VirtualKeys $virtualKeys.ToArray() -TabReader $tabReader -Confirm:$false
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

            $targetWindow = [IntPtr]::Zero
            $targetTab = ''
            if ($script:PAActionCancelled -or (Test-PAHotkeyStop)) {
                $script:PAActionCancelled = $true
                break
            }

            if ($listener.TryDequeue([ref]$hotkeyId, [ref]$targetWindow, [ref]$targetTab)) {
                $credential = $credentialLookup[$hotkeyId]
                Invoke-PACredentialHotkey -CredentialRecord $credential -TerminalWindow $terminalWindow -ExpectedWindow $targetWindow -TabReader $tabReader -ExpectedTab $targetTab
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
    Write-Host '  3. Configures the pwa command in your PowerShell 7 profile.'
    Write-Host ''
    Write-Host 'If that directory already contains this Git repository, it is updated from the latest main branch.'
    Write-Host 'Local changes are never overwritten. The update stops if the repository is not clean.'
    Write-Host 'Credentials remain stored in the current Windows user credential store.'
    Write-Host ''
    Write-Host 'After installation:'
    Write-Host '  Exit with 0 and run pwa again. The installer shows the installed folder and version.'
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
        Push-Location -LiteralPath $projectRoot -ErrorAction Stop
        try {
            & $env:ComSpec /d /v:off /c 'call .\Install-PasswordAssistant.cmd'
            $installerExitCode = $LASTEXITCODE
        }
        finally { Pop-Location }

        if ($installerExitCode -ne 0) {
            Write-Host "The installer exited with code $installerExitCode." -ForegroundColor Yellow
        }
    }
    catch {
        Write-Host "The installer could not be started: $($_.Exception.Message)" -ForegroundColor Red
    }
}

function Get-PAWorkingRevision {
    $root = (Get-Item $PSScriptRoot).Parent.Parent.Parent.FullName
    if ((Test-Path -LiteralPath (Join-Path $root '.git')) -and (Get-Command git -ErrorAction SilentlyContinue)) {
        $commit = git -C $root rev-parse --short HEAD 2>$null
        if ($LASTEXITCODE -eq 0) { return $commit }
    }
    return 'unavailable'
}

$script:PALoadedRevision = Get-PAWorkingRevision

function Show-PAInstallationStatus {
    [CmdletBinding()]
    param()
    $root = (Get-Item $PSScriptRoot).Parent.Parent.Parent.FullName
    Write-Host "PowerShell $($PSVersionTable.PSVersion)"
    Write-Host "Application folder: $root"
    Write-Host "Option 9 installs main in: $(Join-Path $env:LOCALAPPDATA 'Programs/PasswordAssistant')"
    if ((Get-Command git -ErrorAction SilentlyContinue) -and (Test-Path -LiteralPath (Join-Path $root '.git'))) {
        $branch = git -C $root branch --show-current 2>$null
        if ($branch) { Write-Host "Branch: $branch" }
        $changes = git -C $root status --porcelain 2>$null
        if ($LASTEXITCODE -eq 0) { Write-Host "Local changes: $([bool]$changes)" }
    }
    Write-Host "Session commit: $script:PALoadedRevision"
    $version = Get-PAWorkingRevision
    Write-Host "Commit on disk: $version"
    if ($script:PALoadedRevision -ne $version) { Write-Host 'Exit and run pwa again to load the updated files.' }
    $preview = Get-PAMetadataRecoveryPreview
    $status = $preview.Files
    $status | Select-Object Path, State, Count, ModifiedUtc, ShortcutIssue | Format-List | Out-Host
    if ($null -ne $preview.Changes) {
        Write-Host 'Restoring this backup would change these record counts:'
        $preview.Changes | Format-List | Out-Host
    }
    $choices = 'Type TEST to send the sample TabTest42, VAULT to check entry counts'
    if ($status[1].State -eq 'Valid') { $choices += ', or RESTORE to replace the current index with the backup' }
    $answer = Read-Host "$choices. Press Enter to return"
    switch -CaseSensitive ($answer) {
        'VAULT' { Get-PAVaultStatus | Format-List | Out-Host }
        'TEST' {
            $origin = Get-PAActiveWindow
            $reader = Get-PATerminalTabReader -Window $origin
            Write-Host 'Switch to an empty test field within three seconds.'
            Start-Sleep -Seconds 3
            $target = Get-PAActiveWindow
            $pane = if ($null -ne $reader) { $reader.Invoke($target) }
            $sample = [Security.SecureString]::new()
            try {
                foreach ($ch in 'TabTest42'.ToCharArray()) { $sample.AppendChar($ch) }
                Send-PAPassword -Password $sample -TerminalWindow $origin -ExpectedWindow $target -ExpectedTab $pane -TabReader $reader
                Write-Host 'Sample sent. Check that the field contains TabTest42.'
            }
            finally { $sample.Dispose() }
        }
        'RESTORE' {
            if ($status[1].State -ne 'Valid') { Write-Host 'No validated index backup is available.'; return }
            Restore-PAMetadataBackup -ExpectedCurrentHash $status[0].Hash -ExpectedBackupHash $status[1].Hash -Confirm:$false
            Write-Host 'Index restored. A previously valid current index is now the backup. Passwords remain in Windows Credential Manager.'
        }
    }
}

function Invoke-PATerminalMenu {
    [CmdletBinding()]
    param()

    :MenuLoop while ($true) {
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
        Write-Host ' 10. Diagnostics and index recovery'
        Write-Host '  0. Exit'
        Write-Host ''

        $choice = Read-Host 'Select an option'

        if ($choice -eq '0') {
            return
        }

        if ($choice -notin @('1', '2', '3', '4', '5', '6', '7', '8', '9', '10')) {
            Write-Host 'Invalid option.' -ForegroundColor Yellow
            Start-Sleep -Milliseconds 800
            continue
        }

        $script:PAActionCancelled = $false

        do {
            try {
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
                    '10' { Show-PAInstallationStatus }
                }
            }
            catch [IO.InvalidDataException] {
                Write-Host $_.Exception.Message -ForegroundColor Red
            }
            catch {
                Write-Host 'The action failed. Check the installation and metadata in Diagnostics.' -ForegroundColor Red
            }

            if ($script:PAActionCancelled) {
                $script:PAActionCancelled = $false
                continue MenuLoop
            }

            if ($choice -eq '9') {
                continue MenuLoop
            }

            Write-Host 'Press Enter to repeat this action or Esc to return to the menu.' -ForegroundColor Yellow
            do {
                $continuationKey = Read-PAConsoleKey
            }
            while (
                $continuationKey.Modifiers -ne 0 -or
                $continuationKey.Key -notin @([System.ConsoleKey]::Enter, [System.ConsoleKey]::Escape)
            )
        }
        while ($continuationKey.Key -eq [System.ConsoleKey]::Enter)
    }
}

Export-ModuleMember -Function 'Invoke-PATerminalMenu'

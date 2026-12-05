Set-StrictMode -Version Latest

$moduleRoot = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $moduleRoot 'Credentials\CredentialService.psm1') -Force
Import-Module (Join-Path $moduleRoot 'Input\KeyboardInput.psm1') -Force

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

function Show-PACredentials {
    [CmdletBinding()]
    param()

    $credentials = @(Get-PACredential)

    if ($credentials.Count -eq 0) {
        Write-Host 'No credentials have been added yet.'
        return
    }

    $credentials |
        Sort-Object Category, Name |
        Format-Table -Property Name, Category, Id -AutoSize |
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
        Write-Host 'An empty password was not saved.' -ForegroundColor Yellow
        return
    }

    try {
        $null = New-PACredential -Name $name -Category $category -UserName $userName -Password $password
        Write-Host 'Credential added successfully.' -ForegroundColor Green
    }
    catch {
        Write-Host 'The credential could not be added. Check the input and Windows Credential Manager.' -ForegroundColor Red
    }
    finally {
        if ($null -ne $password) {
            $password.Dispose()
        }
    }
}

function Edit-PACredentialFromMenu {
    [CmdletBinding()]
    param()

    $credentials = @(Get-PACredential)
    if ($credentials.Count -eq 0) {
        Write-Host 'There are no credentials to edit.'
        return
    }

    Show-PACredentials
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

    try {
        if ($changePassword -match '^(y|yes)$') {
            $password = Read-Host 'New password' -AsSecureString
            try {
                Set-PACredential -Id $id -Name $name -Category $category -Password $password
            }
            finally {
                $password.Dispose()
            }
        }
        else {
            Set-PACredential -Id $id -Name $name -Category $category
        }

        Write-Host 'Credential updated successfully.' -ForegroundColor Green
    }
    catch {
        Write-Host 'The credential could not be updated.' -ForegroundColor Red
    }
}

function Remove-PACredentialFromMenu {
    [CmdletBinding()]
    param()

    Show-PACredentials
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
        Format-Table -Property Name, Category, Id -AutoSize |
        Out-Host
}


function Type-PACredentialFromMenu {
    [CmdletBinding()]
    param()

    $credentials = @(Get-PACredential)
    if ($credentials.Count -eq 0) {
        Write-Host 'There are no credentials to use.'
        return
    }

    Show-PACredentials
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

function Start-PATerminalMenu {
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
        Write-Host '  0. Exit'
        Write-Host ''

        $choice = Read-Host 'Select an option'

        switch ($choice) {
            '1' { Show-PACredentials }
            '2' { Add-PACredentialFromMenu }
            '3' { Edit-PACredentialFromMenu }
            '4' { Remove-PACredentialFromMenu }
            '5' { Search-PACredentialFromMenu }
            '6' { Type-PACredentialFromMenu }
            '0' { return }
            default { Write-Host 'Invalid option.' -ForegroundColor Yellow }
        }

        if ($choice -ne '0') {
            Write-Host ''
            $null = Read-Host 'Press Enter to continue'
        }
    }
}

Export-ModuleMember -Function 'Start-PATerminalMenu'

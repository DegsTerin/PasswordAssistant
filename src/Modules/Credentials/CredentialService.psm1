Set-StrictMode -Version Latest

$moduleRoot = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $moduleRoot 'Credentials\CredentialManager.psm1') -Force
Import-Module (Join-Path $moduleRoot 'Configuration\CredentialMetadata.psm1') -Force

function Get-PACredential {
    [CmdletBinding()]
    param()

    Get-PACredentialRecord
}

function New-PACredential {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrWhiteSpace()]
        [ValidateLength(1, 80)]
        [string] $Name,

        [ValidateLength(0, 60)]
        [string] $Category = '',

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [ValidateScript({ $_.Length -ge 1 -and $_.Length -le 1280 }, ErrorMessage = 'Use a password of 1 to 1280 UTF-16 code units.')]
        [System.Security.SecureString] $Password,

        [AllowEmptyString()]
        [string] $UserName = ''
    )

    if ($PSCmdlet.ShouldProcess($Name, 'Create credential')) {
        $lock = Open-PACredentialWriteLock
        try {
            $targetName = 'PasswordAssistant:' + [guid]::NewGuid().ToString('N')
            Set-PAStoredCredential -TargetName $targetName -UserName $UserName -Password $Password -Confirm:$false

            try {
                Add-PACredentialRecord -WriteLock $lock -Name $Name -Category $Category -TargetName $targetName -Confirm:$false
            }
            catch {
                try {
                    $removed = Remove-PAStoredCredential -TargetName $targetName -Confirm:$false -ErrorAction Stop
                    if (-not $removed) { throw 'Vault cleanup was not confirmed.' }
                }
                catch {
                    throw [InvalidOperationException]::new('The index could not be saved and vault cleanup was not confirmed. An unlisted credential may remain.')
                }
                throw
            }
        }
        finally {
            $lock.Dispose()
        }
    }
}

function Set-PACredential {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)]
        [guid] $Id,

        [Parameter(Mandatory)]
        [ValidateNotNullOrWhiteSpace()]
        [ValidateLength(1, 80)]
        [string] $Name,

        [ValidateLength(0, 60)]
        [string] $Category = '',

        [ValidateScript({ $_.Length -ge 1 -and $_.Length -le 1280 }, ErrorMessage = 'Use a password of 1 to 1280 UTF-16 code units.')]
        [System.Security.SecureString] $Password,

        [AllowEmptyString()]
        [string] $UserName,

        [AllowEmptyString()]
        [string] $ExpectedRevision
    )

    if ([string]::IsNullOrWhiteSpace($Name)) {
        throw 'A credential name is required.'
    }
    if (-not $PSCmdlet.ShouldProcess($Name, 'Update credential')) {
        return
    }

    $lock = Open-PACredentialWriteLock
    try {
        $records = @(Get-PACredentialRecord)
        $metadata = $records | Where-Object { $_.Id -eq $Id.ToString() } | Select-Object -First 1
        if ($null -eq $metadata) {
            throw 'The selected credential does not exist.'
        }
        if ($PSBoundParameters.ContainsKey('ExpectedRevision') -and $metadata.Revision -ne $ExpectedRevision) {
            throw [System.Data.DBConcurrencyException]::new('The credential changed in another session. Reopen it before editing.')
        }
        if ($records | Where-Object { $_.Id -ne $metadata.Id -and [StringComparer]::OrdinalIgnoreCase.Equals($_.Name.Trim(), $Name.Trim()) }) {
            throw [System.Data.DuplicateNameException]::new('A credential with this name already exists.')
        }

        $updateUserName = $PSBoundParameters.ContainsKey('UserName')
        $updatePassword = $PSBoundParameters.ContainsKey('Password')
        if (-not ($updateUserName -or $updatePassword)) {
            return Update-PACredentialRecord -WriteLock $lock -Id $Id -Name $Name -Category $Category -Confirm:$false
        }

        $existing = Get-PAStoredCredential -TargetName $metadata.TargetName
        if ($null -eq $existing) {
            throw 'The stored password is missing. Edit this credential again to set a replacement.'
        }

        try {
            if (-not $updateUserName) {
                $UserName = $existing.UserName
            }
            $passwordToStore = if ($updatePassword) { $Password } else { $existing.Password }
            Set-PAStoredCredential -TargetName $metadata.TargetName -UserName $UserName -Password $passwordToStore -Confirm:$false -ErrorAction Stop
            try {
                Update-PACredentialRecord -VaultChanged -WriteLock $lock -Id $Id -Name $Name -Category $Category -Confirm:$false -ErrorAction Stop
            }
            catch {
                try {
                    Set-PAStoredCredential -TargetName $metadata.TargetName -UserName $existing.UserName -Password $existing.Password -Confirm:$false -ErrorAction Stop
                }
                catch {
                    throw [System.InvalidOperationException]::new('Metadata could not be saved and the previous vault entry could not be restored. Verify the stored credential.')
                }
                throw
            }
        }
        finally {
            $existing.Password.Dispose()
        }
    }
    finally {
        $lock.Dispose()
    }
}

function Restore-PACredential {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)]
        [guid] $Id,

        [Parameter(Mandatory)]
        [ValidateScript({ $_.Length -ge 1 -and $_.Length -le 1280 }, ErrorMessage = 'Use a password of 1 to 1280 UTF-16 code units.')]
        [System.Security.SecureString] $Password,

        [AllowEmptyString()]
        [string] $UserName = ''
    )

    if (-not $PSCmdlet.ShouldProcess($Id, 'Restore missing stored password')) {
        return
    }

    $lock = Open-PACredentialWriteLock
    try {
        $metadata = Get-PACredentialRecord | Where-Object { $_.Id -eq $Id.ToString() } | Select-Object -First 1
        if ($null -eq $metadata -or $metadata.TargetName -notlike 'PasswordAssistant:*') {
            throw 'The selected credential has no valid storage target.'
        }
        $existing = Get-PAStoredCredential -TargetName $metadata.TargetName
        if ($null -ne $existing) {
            $existing.Password.Dispose()
            throw 'A stored password already exists. Edit the credential again.'
        }

        Set-PAStoredCredential -TargetName $metadata.TargetName -UserName $UserName -Password $Password -Confirm:$false
    }
    finally {
        $lock.Dispose()
    }
}

function Remove-PACredential {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory)]
        [guid] $Id,
        [AllowEmptyString()] [string] $ExpectedRevision
    )

    if (-not $PSCmdlet.ShouldProcess($Id, 'Delete credential and stored password')) { return $false }
    $lock = Open-PACredentialWriteLock
    $stored = $null
    try {
        $metadata = Get-PACredentialRecord | Where-Object Id -eq $Id.ToString() | Select-Object -First 1
        if ($null -eq $metadata) { return $false }
        if ($PSBoundParameters.ContainsKey('ExpectedRevision') -and $metadata.Revision -ne $ExpectedRevision) {
            throw [System.Data.DBConcurrencyException]::new('The credential changed. Review it again before deleting.')
        }
        $stored = Get-PAStoredCredential -TargetName $metadata.TargetName -ErrorAction Stop
        $deleted = Remove-PAStoredCredential -TargetName $metadata.TargetName -Confirm:$false -ErrorAction Stop
        try {
            if (-not (Remove-PACredentialRecord -WriteLock $lock -Id $Id -Confirm:$false -ErrorAction Stop)) {
                throw 'The credential index changed during deletion.'
            }
            return $true
        }
        catch {
            if ($deleted -and $null -ne $stored) {
                try {
                    Set-PAStoredCredential -TargetName $metadata.TargetName -UserName $stored.UserName -Password $stored.Password -Confirm:$false -ErrorAction Stop
                }
                catch {
                    throw [InvalidOperationException]::new('Deletion failed and the previous vault entry could not be restored. Check the credential before use.')
                }
            }
            throw
        }
    }
    finally {
        if ($null -ne $stored) { $stored.Password.Dispose() }
        $lock.Dispose()
    }
}

function Get-PAVaultStatus {
    [CmdletBinding()]
    param()
    $lock = Open-PACredentialWriteLock
    try {
        [string[]]$targets = @(Get-PACredentialRecord | ForEach-Object TargetName)
        $result = [PasswordAssistant.Native.CredentialManager]::CompareIndex($targets)
        [pscustomobject]@{ MissingVaultEntries = $result.Item1; UnindexedVaultEntries = $result.Item2 }
    }
    finally { $lock.Dispose() }
}

Export-ModuleMember -Function @(
    'Get-PAVaultStatus'
    'Get-PACredential'
    'New-PACredential'
    'Set-PACredential'
    'Restore-PACredential'
    'Remove-PACredential'
)

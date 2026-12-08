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
        [ValidateNotNullOrEmpty()]
        [ValidateLength(1, 80)]
        [string] $Name,

        [ValidateLength(0, 60)]
        [string] $Category = '',

        [Parameter(Mandatory)]
        [ValidateNotNull()]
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
                Add-PACredentialRecord -Name $Name -Category $Category -TargetName $targetName -Confirm:$false
            }
            catch {
                Remove-PAStoredCredential -TargetName $targetName -Confirm:$false -ErrorAction SilentlyContinue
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
        [ValidateNotNullOrEmpty()]
        [ValidateLength(1, 80)]
        [string] $Name,

        [ValidateLength(0, 60)]
        [string] $Category = '',

        [System.Security.SecureString] $Password,

        [AllowEmptyString()]
        [string] $UserName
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
        if ($records | Where-Object { $_.Id -ne $metadata.Id -and $_.Name -eq $Name.Trim() }) {
            throw 'A credential with this name already exists.'
        }

        $updateUserName = $PSBoundParameters.ContainsKey('UserName')
        $updatePassword = $PSBoundParameters.ContainsKey('Password')
        if (-not ($updateUserName -or $updatePassword)) {
            return Update-PACredentialRecord -Id $Id -Name $Name -Category $Category -Confirm:$false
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
                Update-PACredentialRecord -Id $Id -Name $Name -Category $Category -Confirm:$false -ErrorAction Stop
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
        [System.Security.SecureString] $Password,

        [AllowEmptyString()]
        [string] $UserName = ''
    )

    if ($Password.Length -eq 0) {
        throw 'A replacement password is required.'
    }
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
        [guid] $Id
    )

    $metadata = Get-PACredentialRecord | Where-Object { $_.Id -eq $Id.ToString() } | Select-Object -First 1

    if ($null -eq $metadata) {
        return $false
    }

    if ($PSCmdlet.ShouldProcess($metadata.Name, 'Delete credential and stored password')) {
        $lock = Open-PACredentialWriteLock
        try {
            $null = Remove-PAStoredCredential -TargetName $metadata.TargetName -Confirm:$false
            Remove-PACredentialRecord -Id $Id -Confirm:$false
        }
        finally {
            $lock.Dispose()
        }
    }
}

Export-ModuleMember -Function @(
    'Get-PACredential'
    'New-PACredential'
    'Set-PACredential'
    'Restore-PACredential'
    'Remove-PACredential'
)

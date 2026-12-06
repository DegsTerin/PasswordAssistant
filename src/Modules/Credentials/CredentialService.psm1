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

    $metadata = Get-PACredentialRecord | Where-Object { $_.Id -eq $Id.ToString() } | Select-Object -First 1

    if ($null -eq $metadata) {
        throw 'The selected credential does not exist.'
    }

    if ($PSCmdlet.ShouldProcess($metadata.Name, 'Update credential')) {
        $updateUserName = $PSBoundParameters.ContainsKey('UserName')
        $updatePassword = $PSBoundParameters.ContainsKey('Password')

        if ($updatePassword -or $updateUserName) {
            $existing = Get-PAStoredCredential -TargetName $metadata.TargetName

            if ($null -eq $existing) {
                throw 'The stored password is missing. The credential cannot be updated safely.'
            }

            try {
                if (-not $updateUserName) {
                    $UserName = $existing.UserName
                }

                $passwordToStore = if ($updatePassword) { $Password } else { $existing.Password }

                Set-PAStoredCredential -TargetName $metadata.TargetName -UserName $UserName -Password $passwordToStore -Confirm:$false
            }
            finally {
                $existing.Password.Dispose()
            }
        }

        Update-PACredentialRecord -Id $Id -Name $Name -Category $Category -Confirm:$false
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
        $null = Remove-PAStoredCredential -TargetName $metadata.TargetName -Confirm:$false
        Remove-PACredentialRecord -Id $Id -Confirm:$false
    }
}

Export-ModuleMember -Function @(
    'Get-PACredential'
    'New-PACredential'
    'Set-PACredential'
    'Remove-PACredential'
)

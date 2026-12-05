Set-StrictMode -Version Latest

$moduleRoot = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $moduleRoot 'Credentials\CredentialManager.psm1') -Force
Import-Module (Join-Path $moduleRoot 'Configuration\CredentialMetadata.psm1') -Force

function Get-PACredential {
    [CmdletBinding()]
    param()

    Get-PACredentialMetadata
}

function New-PACredential {
    [CmdletBinding()]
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

    $targetName = 'PasswordAssistant:' + [guid]::NewGuid().ToString('N')
    Set-PAStoredCredential -TargetName $targetName -UserName $UserName -Password $Password

    try {
        Add-PACredentialMetadata -Name $Name -Category $Category -TargetName $targetName
    }
    catch {
        Remove-PAStoredCredential -TargetName $targetName -Confirm:$false -ErrorAction SilentlyContinue
        throw
    }
}

function Set-PACredential {
    [CmdletBinding()]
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

    $metadata = Get-PACredentialMetadata | Where-Object { $_.Id -eq $Id.ToString() } | Select-Object -First 1

    if ($null -eq $metadata) {
        throw 'The selected credential does not exist.'
    }

    if ($PSBoundParameters.ContainsKey('Password')) {
        $existing = Get-PAStoredCredential -TargetName $metadata.TargetName

        if ($null -eq $existing) {
            throw 'The stored password is missing. The credential cannot be updated safely.'
        }

        try {
            if (-not $PSBoundParameters.ContainsKey('UserName')) {
                $UserName = $existing.UserName
            }

            Set-PAStoredCredential -TargetName $metadata.TargetName -UserName $UserName -Password $Password
        }
        finally {
            $existing.Password.Dispose()
        }
    }

    Update-PACredentialMetadata -Id $Id -Name $Name -Category $Category
}

function Remove-PACredential {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory)]
        [guid] $Id
    )

    $metadata = Get-PACredentialMetadata | Where-Object { $_.Id -eq $Id.ToString() } | Select-Object -First 1

    if ($null -eq $metadata) {
        return $false
    }

    if ($PSCmdlet.ShouldProcess($metadata.Name, 'Delete credential and stored password')) {
        $null = Remove-PAStoredCredential -TargetName $metadata.TargetName -Confirm:$false
        Remove-PACredentialMetadata -Id $Id
    }
}

Export-ModuleMember -Function @(
    'Get-PACredential'
    'New-PACredential'
    'Set-PACredential'
    'Remove-PACredential'
)

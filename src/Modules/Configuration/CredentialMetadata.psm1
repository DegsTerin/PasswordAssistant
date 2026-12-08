Set-StrictMode -Version Latest

$script:MetadataSchemaVersion = 1

function Get-PAMetadataPath {
    [CmdletBinding()]
    param()

    if ([string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
        throw 'The Windows local application data directory is not available.'
    }

    Join-Path $env:LOCALAPPDATA 'PasswordAssistant\credentials.json'
}

# Hold the per-user lock across both the vault write and the metadata commit.
function Open-PACredentialWriteLock {
    [CmdletBinding()]
    param()

    $directory = Split-Path -Parent (Get-PAMetadataPath)
    $null = [System.IO.Directory]::CreateDirectory($directory)
    $path = Join-Path $directory 'credentials.lock'
    [System.IO.File]::Open($path, 'OpenOrCreate', 'ReadWrite', 'None')
}

function Read-PAMetadataDocument {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return [ordered]@{
            SchemaVersion = $script:MetadataSchemaVersion
            Credentials  = @()
        }
    }

    try {
        $document = Get-Content -LiteralPath $Path -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    }
    catch {
        throw 'The credential metadata file is invalid or cannot be read.'
    }

    if ($document.SchemaVersion -ne $script:MetadataSchemaVersion -or
        $null -eq $document.Credentials -or
        $document.Credentials -isnot [array]) {
        throw 'The credential metadata file has an unsupported structure.'
    }

    foreach ($entry in $document.Credentials) {
        if ([string]::IsNullOrWhiteSpace([string]$entry.Id) -or
            [string]::IsNullOrWhiteSpace([string]$entry.Name) -or
            [string]::IsNullOrWhiteSpace([string]$entry.TargetName)) {
            throw 'The credential metadata file contains an invalid entry.'
        }
    }

    return $document
}

function Write-PAMetadataDocument {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $Path,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary] $Document
    )

    $directory = Split-Path -Parent $Path
    $null = New-Item -ItemType Directory -Path $directory -Force
    $temporaryPath = Join-Path $directory ('.credentials.' + [guid]::NewGuid().ToString('N') + '.tmp')
    $json = ConvertTo-Json -InputObject $Document -Depth 6
    $encoding = [System.Text.UTF8Encoding]::new($false)
    $bytes = $encoding.GetBytes($json)

    try {
        [System.IO.File]::WriteAllBytes($temporaryPath, $bytes)

        if ([System.IO.File]::Exists($Path)) {
            [System.IO.File]::Move($temporaryPath, $Path, $true)
        }
        else {
            [System.IO.File]::Move($temporaryPath, $Path)
        }
    }
    finally {
        if ([System.IO.File]::Exists($temporaryPath)) {
            [System.IO.File]::Delete($temporaryPath)
        }

        [array]::Clear($bytes, 0, $bytes.Length)
    }
}

function Get-PACredentialRecord {
    [CmdletBinding()]
    param()

    $document = Read-PAMetadataDocument -Path (Get-PAMetadataPath)
    @($document.Credentials | ForEach-Object {
        [pscustomobject]@{
            Id         = [string]$_.Id
            Name       = [string]$_.Name
            Category   = [string]$_.Category
            TargetName = [string]$_.TargetName
            Shortcut   = if ($_.Contains('Shortcut')) { [string]$_.Shortcut } else { '' }
        }
    })
}

function Add-PACredentialRecord {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ValidateLength(1, 80)]
        [string] $Name,

        [ValidateLength(0, 60)]
        [string] $Category = '',

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $TargetName
    )

    $path = Get-PAMetadataPath
    $document = Read-PAMetadataDocument -Path $path

    if (@($document.Credentials | Where-Object { $_.TargetName -eq $TargetName }).Count -gt 0) {
        throw 'A credential with this storage target is already registered.'
    }

    if (@($document.Credentials | Where-Object { $_.Name -eq $Name.Trim() }).Count -gt 0) {
        throw 'A credential with this name already exists.'
    }

    $entry = [ordered]@{
        Id         = [guid]::NewGuid().ToString()
        Name       = $Name.Trim()
        Category   = $Category.Trim()
        TargetName = $TargetName
        Shortcut   = ''
    }

    if ($PSCmdlet.ShouldProcess($Name, 'Add credential metadata')) {
        $document.Credentials = @($document.Credentials) + @($entry)
        Write-PAMetadataDocument -Path $path -Document $document
        [pscustomobject]$entry
    }
}

function Update-PACredentialRecord {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)]
        [guid] $Id,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ValidateLength(1, 80)]
        [string] $Name,

        [ValidateLength(0, 60)]
        [string] $Category = ''
    )

    $path = Get-PAMetadataPath
    $document = Read-PAMetadataDocument -Path $path
    $entry = @($document.Credentials | Where-Object { $_.Id -eq $Id.ToString() }) | Select-Object -First 1

    if ($null -eq $entry) {
        throw 'The selected credential metadata entry does not exist.'
    }

    if (@($document.Credentials | Where-Object { $_.Name -eq $Name.Trim() -and $_.Id -ne $Id.ToString() }).Count -gt 0) {
        throw 'A credential with this name already exists.'
    }

    if ($PSCmdlet.ShouldProcess($Name, 'Update credential metadata')) {
        $entry.Name = $Name.Trim()
        $entry.Category = $Category.Trim()
        Write-PAMetadataDocument -Path $path -Document $document

        [pscustomobject]@{
            Id         = [string]$entry.Id
            Name       = [string]$entry.Name
            Category   = [string]$entry.Category
            TargetName = [string]$entry.TargetName
            Shortcut   = if ($entry.Contains('Shortcut')) { [string]$entry.Shortcut } else { '' }
        }
    }
}

function Remove-PACredentialRecord {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)]
        [guid] $Id
    )

    $path = Get-PAMetadataPath
    $document = Read-PAMetadataDocument -Path $path
    $remaining = @($document.Credentials | Where-Object { $_.Id -ne $Id.ToString() })

    if ($remaining.Count -eq @($document.Credentials).Count) {
        return $false
    }

    if ($PSCmdlet.ShouldProcess($Id, 'Remove credential metadata')) {
        $document.Credentials = $remaining
        Write-PAMetadataDocument -Path $path -Document $document
        return $true
    }

    return $false
}


function Set-PACredentialShortcut {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)]
        [guid] $Id,

        [AllowEmptyString()]
        [string] $Shortcut = ''
    )

    if (-not $PSCmdlet.ShouldProcess($Id, 'Update global shortcut')) {
        return
    }

    $lock = Open-PACredentialWriteLock
    try {
        $path = Get-PAMetadataPath
        $document = Read-PAMetadataDocument -Path $path
        $entry = @($document.Credentials | Where-Object { $_.Id -eq $Id.ToString() }) | Select-Object -First 1

        if ($null -eq $entry) {
            throw 'The selected credential metadata entry does not exist.'
        }

        if (-not [string]::IsNullOrWhiteSpace($Shortcut)) {
            $conflict = @($document.Credentials | Where-Object {
                $_.Id -ne $Id.ToString() -and
                $_.Contains('Shortcut') -and
                $_.Shortcut -eq $Shortcut
            })

            if ($conflict.Count -gt 0) {
                throw 'This keyboard shortcut is already assigned to another credential.'
            }
        }

        $entry.Shortcut = $Shortcut
        Write-PAMetadataDocument -Path $path -Document $document

        [pscustomobject]@{
            Id         = [string]$entry.Id
            Name       = [string]$entry.Name
            Category   = [string]$entry.Category
            TargetName = [string]$entry.TargetName
            Shortcut   = $Shortcut
        }
    }
    finally {
        $lock.Dispose()
    }
}

Export-ModuleMember -Function @(
    'Open-PACredentialWriteLock'
    'Get-PACredentialRecord'
    'Add-PACredentialRecord'
    'Update-PACredentialRecord'
    'Remove-PACredentialRecord'
    'Set-PACredentialShortcut'
)

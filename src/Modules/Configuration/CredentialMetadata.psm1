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
        $document = Get-Content -LiteralPath $Path -Raw -Encoding utf8 -ErrorAction Stop | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    }
    catch {
        throw [IO.InvalidDataException]::new('The credential metadata file is invalid or cannot be read.')
    }

    if ($document -isnot [System.Collections.IDictionary]) {
        throw [IO.InvalidDataException]::new('The credential metadata file must contain an object.')
    }
    $version = $document['SchemaVersion']
    $extraFields = @($document.Keys | Where-Object { $_ -cnotin @('SchemaVersion', 'Credentials') })
    if (($version -isnot [long] -and $version -isnot [int]) -or $version -ne $script:MetadataSchemaVersion -or
        $document['Credentials'] -isnot [array] -or $extraFields.Count) {
        throw [IO.InvalidDataException]::new('The credential metadata file has an unsupported structure.')
    }

    $ids = [System.Collections.Generic.HashSet[guid]]::new()
    $targets = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $names = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $shortcuts = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $index = 0
    foreach ($entry in $document.Credentials) {
        $index++
        if ($entry -isnot [System.Collections.IDictionary] -or @($entry.Keys | Where-Object {
            $_ -cnotin @('Id','Name','Category','Shortcut','TargetName','Revision')
        }).Count) {
            throw [IO.InvalidDataException]::new("Invalid metadata fields in record $index.")
        }
        $id = [guid]::Empty
        if (-not [guid]::TryParseExact([string]$entry['Id'], 'D', [ref]$id) -or -not $ids.Add($id)) {
            throw [IO.InvalidDataException]::new("Invalid or duplicate ID in record $index.")
        }
        $name = $entry['Name']
        if ($name -isnot [string] -or [string]::IsNullOrWhiteSpace($name) -or $name.Length -gt 80 -or -not $names.Add($name.Trim())) {
            throw [IO.InvalidDataException]::new("Invalid or duplicate name in record $index.")
        }
        if ($entry['TargetName'] -isnot [string] -or $entry['TargetName'] -notmatch '\A(?i:PasswordAssistant):[^\p{C}]+\z' -or
            $entry['TargetName'].Length -gt 32767 -or -not $targets.Add($entry['TargetName'])) {
            throw [IO.InvalidDataException]::new("Invalid or duplicate storage target in record $index.")
        }
        if ($entry['Shortcut'] -and -not $shortcuts.Add([string]$entry.Shortcut)) {
            throw [IO.InvalidDataException]::new("Duplicate shortcut in record $index.")
        }
        if ($entry['Category'] -isnot [string] -or $entry.Category.Length -gt 60 -or
            ($entry.Contains('Shortcut') -and $entry.Shortcut -isnot [string]) -or
            ($entry.Contains('Revision') -and -not [guid]::TryParseExact([string]$entry.Revision,'D',[ref]$id))) {
            throw [IO.InvalidDataException]::new("Invalid category, shortcut or revision in record $index.")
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
            [System.IO.File]::Replace($temporaryPath, $Path, "$Path.bak")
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
            Revision   = [string]$_['Revision']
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
        [ValidatePattern('\A(?i:PasswordAssistant):[^\p{C}]+\z')]
        [ValidateLength(19,32767)]
        [string] $TargetName,

        [System.IO.FileStream] $WriteLock
    )

    if (-not $PSCmdlet.ShouldProcess($Name, 'Add credential metadata')) { return }
    $path = Get-PAMetadataPath
    if ([string]::IsNullOrWhiteSpace($Name)) { throw 'A credential name is required.' }
    if ($null -ne $WriteLock -and (-not $WriteLock.CanWrite -or $WriteLock.Name -ne (Join-Path (Split-Path $path) 'credentials.lock'))) {
        throw 'Invalid credential write lock.'
    }
    $ownsLock = $null -eq $WriteLock
    if ($ownsLock) { $WriteLock = Open-PACredentialWriteLock }
    try {
        $document = Read-PAMetadataDocument -Path $path

        if (@($document.Credentials | Where-Object { $_.TargetName -eq $TargetName }).Count -gt 0) {
            throw 'A credential with this storage target is already registered.'
        }

        if (@($document.Credentials | Where-Object { $_.Name -eq $Name.Trim() }).Count -gt 0) {
            throw 'A credential with this name already exists.'
        }

        $entry = [ordered]@{
            Id         = [guid]::NewGuid().ToString()
            Revision   = [guid]::NewGuid().ToString()
            Name       = $Name.Trim()
            Category   = $Category.Trim()
            TargetName = $TargetName
            Shortcut   = ''
        }

        $document.Credentials = @($document.Credentials) + @($entry)
        Write-PAMetadataDocument -Path $path -Document $document
        [pscustomobject]$entry
    }
    finally {
        if ($ownsLock) { $WriteLock.Dispose() }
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
        [string] $Category = '',

        [System.IO.FileStream] $WriteLock
    )

    if (-not $PSCmdlet.ShouldProcess($Name, 'Update credential metadata')) { return }
    $path = Get-PAMetadataPath
    if ([string]::IsNullOrWhiteSpace($Name)) { throw 'A credential name is required.' }
    if ($null -ne $WriteLock -and (-not $WriteLock.CanWrite -or $WriteLock.Name -ne (Join-Path (Split-Path $path) 'credentials.lock'))) {
        throw 'Invalid credential write lock.'
    }
    $ownsLock = $null -eq $WriteLock
    if ($ownsLock) { $WriteLock = Open-PACredentialWriteLock }
    try {
        $document = Read-PAMetadataDocument -Path $path
        $entry = @($document.Credentials | Where-Object { $_.Id -eq $Id.ToString() }) | Select-Object -First 1

        if ($null -eq $entry) {
            throw 'The selected credential metadata entry does not exist.'
        }

        if (@($document.Credentials | Where-Object { $_.Name -eq $Name.Trim() -and $_.Id -ne $Id.ToString() }).Count -gt 0) {
            throw 'A credential with this name already exists.'
        }

        $entry.Revision = [guid]::NewGuid().ToString()
        $entry.Name = $Name.Trim()
        $entry.Category = $Category.Trim()
        Write-PAMetadataDocument -Path $path -Document $document

        [pscustomobject]@{
            Revision   = $entry.Revision
            Id         = [string]$entry.Id
            Name       = [string]$entry.Name
            Category   = [string]$entry.Category
            TargetName = [string]$entry.TargetName
            Shortcut   = if ($entry.Contains('Shortcut')) { [string]$entry.Shortcut } else { '' }
        }
    }
    finally {
        if ($ownsLock) { $WriteLock.Dispose() }
    }
}

function Remove-PACredentialRecord {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)]
        [guid] $Id,

        [System.IO.FileStream] $WriteLock
    )

    if (-not $PSCmdlet.ShouldProcess($Id, 'Remove credential metadata')) { return $false }
    $path = Get-PAMetadataPath
    if ($null -ne $WriteLock -and (-not $WriteLock.CanWrite -or $WriteLock.Name -ne (Join-Path (Split-Path $path) 'credentials.lock'))) {
        throw 'Invalid credential write lock.'
    }
    $ownsLock = $null -eq $WriteLock
    if ($ownsLock) { $WriteLock = Open-PACredentialWriteLock }
    try {
        $document = Read-PAMetadataDocument -Path $path
        $remaining = @($document.Credentials | Where-Object { $_.Id -ne $Id.ToString() })

        if ($remaining.Count -eq @($document.Credentials).Count) {
            return $false
        }

        $document.Credentials = $remaining
        Write-PAMetadataDocument -Path $path -Document $document
        return $true
    }
    finally {
        if ($ownsLock) { $WriteLock.Dispose() }
    }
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

        $entry.Revision = [guid]::NewGuid().ToString()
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

function Get-PAMetadataStatus {
    [CmdletBinding()]
    param()
    $path = Get-PAMetadataPath
    foreach ($candidate in @($path, "$path.bak")) {
        $state = 'Missing'
        if ([IO.File]::Exists($candidate)) {
            try {
                $null = Read-PAMetadataDocument -Path $candidate
                $state = 'Valid'
            }
            catch { $state = 'Invalid' }
        }
        [pscustomobject]@{ Path = $candidate; State = $state }
    }
}

function Restore-PAMetadataBackup {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param()
    $path = Get-PAMetadataPath
    if (-not $PSCmdlet.ShouldProcess($path, 'Restore the previous metadata index')) { return }
    $lock = Open-PACredentialWriteLock
    try {
        if (-not [IO.File]::Exists("$path.bak")) { throw 'No metadata backup is available.' }
        $backup = Read-PAMetadataDocument -Path "$path.bak"
        foreach ($record in $backup.Credentials) {
            $record.Revision = [guid]::NewGuid().ToString()
        }
        $temporary = "$path.$([guid]::NewGuid()).tmp"
        try {
            Write-PAMetadataDocument -Path $temporary -Document $backup
            [IO.File]::Move($temporary, $path, $true)
        }
        finally { [IO.File]::Delete($temporary) }
    }
    finally { $lock.Dispose() }
}

Export-ModuleMember -Function @(
    'Get-PAMetadataStatus'
    'Restore-PAMetadataBackup'
    'Open-PACredentialWriteLock'
    'Get-PACredentialRecord'
    'Add-PACredentialRecord'
    'Update-PACredentialRecord'
    'Remove-PACredentialRecord'
    'Set-PACredentialShortcut'
)

Set-StrictMode -Version Latest

$script:MetadataSchemaVersion = 1
$script:issuedLocks = [Runtime.CompilerServices.ConditionalWeakTable[IO.FileStream,object]]::new()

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
    $stream = [System.IO.File]::Open($path, 'OpenOrCreate', 'ReadWrite', 'None')
    $script:issuedLocks.Add($stream, $path)
    return $stream
}

function Get-PAWriteLock {
    param([IO.FileStream] $Existing, [string] $MetadataPath)
    if ($null -eq $Existing) { return Open-PACredentialWriteLock }
    $issuedPath = $null
    if (-not $Existing.CanWrite -or -not $script:issuedLocks.TryGetValue($Existing, [ref]$issuedPath) -or
        $issuedPath -ne (Join-Path (Split-Path $MetadataPath) 'credentials.lock')) {
        throw 'Invalid credential write lock.'
    }
    return $Existing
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
        throw 'Use a shortcut such as Ctrl+Alt+Shift+F1.'
    }

    if ($parts.Count -ne 4) { throw 'Use Ctrl+Alt+Shift and one supported key.' }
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

    if ($modifiers -ne 7 -or $keyParts.Count -ne 1) {
        throw 'A shortcut must contain Ctrl+Alt+Shift and exactly one supported key.'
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

# Preserve JSON strings on every supported PowerShell version, including ISO dates.
function ConvertFrom-PAJsonElement {
    param([System.Text.Json.JsonElement] $Element)
    switch ($Element.ValueKind) {
        Object {
            $map = [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
            foreach ($property in $Element.EnumerateObject()) {
                $map.Add($property.Name, (ConvertFrom-PAJsonElement $property.Value))
            }
            return $map
        }
        Array {
            $values = [Collections.Generic.List[object]]::new()
            foreach ($item in $Element.EnumerateArray()) { $values.Add((ConvertFrom-PAJsonElement $item)) }
            return ,$values.ToArray()
        }
        String { return $Element.GetString() }
        Number { return $Element.GetInt64() }
        default { throw 'Unsupported metadata value.' }
    }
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
        $json = [System.Text.Json.JsonDocument]::Parse([IO.File]::ReadAllText($Path))
        try { $document = ConvertFrom-PAJsonElement $json.RootElement }
        finally { $json.Dispose() }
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
        $null = Read-PAMetadataDocument -Path $temporaryPath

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
    $ownsLock = $null -eq $WriteLock
    $WriteLock = Get-PAWriteLock -Existing $WriteLock -MetadataPath $path
    try {
        $document = Read-PAMetadataDocument -Path $path

        if (@($document.Credentials | Where-Object { $_.TargetName -eq $TargetName }).Count -gt 0) {
            throw 'A credential with this storage target is already registered.'
        }

        if (@($document.Credentials | Where-Object { [StringComparer]::OrdinalIgnoreCase.Equals($_.Name.Trim(), $Name.Trim()) }).Count -gt 0) {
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

        [switch] $VaultChanged,
        [System.IO.FileStream] $WriteLock
    )

    if (-not $PSCmdlet.ShouldProcess($Name, 'Update credential metadata')) { return }
    $path = Get-PAMetadataPath
    if ([string]::IsNullOrWhiteSpace($Name)) { throw 'A credential name is required.' }
    $ownsLock = $null -eq $WriteLock
    $WriteLock = Get-PAWriteLock -Existing $WriteLock -MetadataPath $path
    try {
        $document = Read-PAMetadataDocument -Path $path
        $entry = @($document.Credentials | Where-Object { $_.Id -eq $Id.ToString() }) | Select-Object -First 1

        if ($null -eq $entry) {
            throw 'The selected credential metadata entry does not exist.'
        }

        if (@($document.Credentials | Where-Object { [StringComparer]::OrdinalIgnoreCase.Equals($_.Name.Trim(), $Name.Trim()) -and $_.Id -ne $Id.ToString() }).Count -gt 0) {
            throw 'A credential with this name already exists.'
        }

        if ($VaultChanged -or $entry.Name -cne $Name.Trim() -or $entry.Category -cne $Category.Trim()) {
            $entry.Revision = [guid]::NewGuid().ToString()
            $entry.Name = $Name.Trim()
            $entry.Category = $Category.Trim()
            Write-PAMetadataDocument -Path $path -Document $document
        }

        [pscustomobject]@{
            Revision   = [string]$entry['Revision']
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
    $ownsLock = $null -eq $WriteLock
    $WriteLock = Get-PAWriteLock -Existing $WriteLock -MetadataPath $path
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

        if ($Shortcut.Length) {
            $Shortcut = (ConvertTo-PAHotkeyDefinition $Shortcut).Canonical
            foreach ($other in $document.Credentials) {
                if ($other.Id -eq $entry.Id -or -not $other['Shortcut']) { continue }
                try { $canonical = (ConvertTo-PAHotkeyDefinition $other.Shortcut).Canonical }
                catch { continue } # Older invalid bindings can be removed individually.
                if ($canonical -eq $Shortcut) { throw 'This keyboard shortcut is already assigned to another credential.' }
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
        $modified = $null
        $hash = 'missing'
        $count = 0
        $bindingIssue = ''
        if ([IO.File]::Exists($candidate)) {
            $modified = [IO.File]::GetLastWriteTimeUtc($candidate)
            $hash = (Get-FileHash -LiteralPath $candidate -Algorithm SHA256 -ErrorAction Stop).Hash
            try {
                $document = Read-PAMetadataDocument -Path $candidate
                $count = $document.Credentials.Count
                $state = 'Valid'
                $bindings = [Collections.Generic.HashSet[string]]::new()
                foreach ($record in $document.Credentials) {
                    if (-not $record['Shortcut']) { continue }
                    try {
                        $canonical = (ConvertTo-PAHotkeyDefinition $record.Shortcut).Canonical
                        if (-not $bindings.Add($canonical)) { throw 'Duplicate binding.' }
                    }
                    catch { $bindingIssue = "Reconfigure shortcut for record $($record.Id) using option 7."; break }
                }
            }
            catch { $state = 'Invalid' }
        }
        [pscustomobject]@{ Path = $candidate; State = $state; Count = $count; ModifiedUtc = $modified; Hash = $hash; ShortcutIssue = $bindingIssue }
    }
}

function Get-PAMetadataRecoveryPreview {
    [CmdletBinding()]
    param()
    $lock = Open-PACredentialWriteLock
    try {
        $status = @(Get-PAMetadataStatus)
        $changes = $null
        if ($status[0].State -eq 'Valid' -and $status[1].State -eq 'Valid') {
            $current = @{}
            foreach ($entry in (Read-PAMetadataDocument $status[0].Path).Credentials) { $current[$entry.Id] = $entry }
            $added = 0
            $updated = 0
            foreach ($previous in (Read-PAMetadataDocument $status[1].Path).Credentials) {
                $entry = $current[$previous.Id]
                if ($null -eq $entry) { $added++; continue }
                foreach ($key in 'Name','Category','TargetName','Shortcut') {
                    if ([string]$entry[$key] -cne [string]$previous[$key]) { $updated++; break }
                }
                $current.Remove($previous.Id)
            }
            $changes = [pscustomobject]@{ Added = $added; Updated = $updated; Removed = $current.Count }
        }
        [pscustomobject]@{ Files = $status; Changes = $changes }
    }
    finally { $lock.Dispose() }
}

function Restore-PAMetadataBackup {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param([string] $ExpectedCurrentHash, [string] $ExpectedBackupHash)
    $path = Get-PAMetadataPath
    if (-not $PSCmdlet.ShouldProcess($path, 'Restore the previous metadata index')) { return }
    $lock = Open-PACredentialWriteLock
    try {
        if (-not [IO.File]::Exists("$path.bak")) { throw 'No metadata backup is available.' }
        $state = @(Get-PAMetadataStatus)
        if (($ExpectedCurrentHash -and $ExpectedCurrentHash -ne $state[0].Hash) -or
            ($ExpectedBackupHash -and $ExpectedBackupHash -ne $state[1].Hash)) {
            throw 'The index or backup changed. Review the recovery preview again.'
        }
        $backup = Read-PAMetadataDocument -Path "$path.bak"
        foreach ($record in $backup.Credentials) {
            $record.Revision = [guid]::NewGuid().ToString()
        }
        $temporary = "$path.$([guid]::NewGuid()).tmp"
        try {
            Write-PAMetadataDocument -Path $temporary -Document $backup
            if ($state[0].State -eq 'Valid') {
                [IO.File]::Replace($temporary, $path, "$path.bak")
            }
            else { [IO.File]::Move($temporary, $path, $true) }
        }
        finally { [IO.File]::Delete($temporary) }
    }
    finally { $lock.Dispose() }
}

Export-ModuleMember -Function @(
    'ConvertTo-PAHotkeyDefinition'
    'Get-PAMetadataRecoveryPreview'
    'Get-PAMetadataStatus'
    'Restore-PAMetadataBackup'
    'Open-PACredentialWriteLock'
    'Get-PACredentialRecord'
    'Add-PACredentialRecord'
    'Update-PACredentialRecord'
    'Remove-PACredentialRecord'
    'Set-PACredentialShortcut'
)

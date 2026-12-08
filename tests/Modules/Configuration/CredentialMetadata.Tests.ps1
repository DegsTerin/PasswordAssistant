BeforeAll {
    $modulePath = Join-Path $PSScriptRoot '..\..\..\src\Modules\Configuration\CredentialMetadata.psm1'
    Import-Module $modulePath -Force
    $originalLocalAppData = $env:LOCALAPPDATA
}

AfterAll {
    $env:LOCALAPPDATA = $originalLocalAppData
    Remove-Module -Name CredentialMetadata -Force -ErrorAction SilentlyContinue
}

Describe 'Credential metadata repository' {
    BeforeEach {
        $env:LOCALAPPDATA = Join-Path $TestDrive ('local-app-data-' + [guid]::NewGuid().ToString('N'))
    }

    It 'returns an empty collection when no metadata file exists' {
        @(Get-PACredentialRecord).Count | Should -Be 0
    }

    It 'creates and retrieves non-secret metadata' {
        $entry = Add-PACredentialRecord -Name 'Development account' -Category 'Development' -TargetName 'PasswordAssistant:synthetic-one'

        $result = Get-PACredentialRecord
        $result.Count | Should -Be 1
        $result[0].Id | Should -Be $entry.Id
        $result[0].Name | Should -Be 'Development account'
        $result[0].Category | Should -Be 'Development'
        $result[0].TargetName | Should -Be 'PasswordAssistant:synthetic-one'

        $metadataPath = Join-Path $env:LOCALAPPDATA 'PasswordAssistant\credentials.json'
        $rawContent = Get-Content -LiteralPath $metadataPath -Raw
        $rawContent | Should -Not -Match '"Password"\s*:'
        $rawContent | Should -Not -Match 'Synthetic-Test-Password'
    }

    It 'rejects duplicate names' {
        Add-PACredentialRecord -Name 'Duplicate' -TargetName 'PasswordAssistant:one' | Out-Null

        { Add-PACredentialRecord -Name 'Duplicate' -TargetName 'PasswordAssistant:two' } |
            Should -Throw
    }

    It 'updates a credential label and category' {
        $entry = Add-PACredentialRecord -Name 'Old label' -Category 'Old' -TargetName 'PasswordAssistant:update'

        Update-PACredentialRecord -Id ([guid]$entry.Id) -Name 'New label' -Category 'Production' | Out-Null

        $result = Get-PACredentialRecord
        $result[0].Name | Should -Be 'New label'
        $result[0].Category | Should -Be 'Production'
        $result[0].TargetName | Should -Be 'PasswordAssistant:update'
    }

    It 'deletes a metadata entry' {
        $entry = Add-PACredentialRecord -Name 'Delete me' -TargetName 'PasswordAssistant:delete'

        Remove-PACredentialRecord -Id ([guid]$entry.Id) | Should -BeTrue
        @(Get-PACredentialRecord).Count | Should -Be 0
    }

    It 'assigns and removes a unique global shortcut' {
        $first = Add-PACredentialRecord -Name 'First shortcut' -TargetName 'PasswordAssistant:shortcut-one'
        $second = Add-PACredentialRecord -Name 'Second shortcut' -TargetName 'PasswordAssistant:shortcut-two'

        Set-PACredentialShortcut -Id ([guid]$first.Id) -Shortcut 'Ctrl+Alt+Shift+1' | Out-Null

        (Get-PACredentialRecord | Where-Object { $_.Id -eq $first.Id }).Shortcut |
            Should -Be 'Ctrl+Alt+Shift+1'

        { Set-PACredentialShortcut -Id ([guid]$second.Id) -Shortcut 'Ctrl+Alt+Shift+1' } |
            Should -Throw

        Set-PACredentialShortcut -Id ([guid]$first.Id) -Shortcut '' | Out-Null
        (Get-PACredentialRecord | Where-Object { $_.Id -eq $first.Id }).Shortcut |
            Should -Be ''
    }

    It 'rejects invalid fields before persisting them' {
        { Add-PACredentialRecord -Name '   ' -TargetName 'PasswordAssistant:synthetic' } | Should -Throw
        { Add-PACredentialRecord -Name 'Example' -TargetName 'OtherApp:synthetic' } | Should -Throw
        @(Get-PACredentialRecord).Count | Should -Be 0
    }

    It 'preserves a validated backup and restores it after index corruption' {
        $entry = Add-PACredentialRecord -Name 'Original' -TargetName 'PasswordAssistant:test'
        Update-PACredentialRecord -Id $entry.Id -Name 'New' | Out-Null
        $state = @(Get-PAMetadataStatus)
        $state[1].State | Should -Be 'Valid'
        Set-Content -LiteralPath $state[0].Path -Value 'invalid'
        (Get-PAMetadataStatus)[0].State | Should -Be 'Invalid'
        Restore-PAMetadataBackup -Confirm:$false
        (Get-PACredentialRecord).Name | Should -Be 'Original'
    }

    It 'rejects duplicate IDs and accepts legacy records without a revision or shortcut' {
        $entry = Add-PACredentialRecord -Name 'Legacy' -TargetName 'PasswordAssistant:test'
        $path = (Get-PAMetadataStatus)[0].Path
        $record = @{ Id = $entry.Id; Name = $entry.Name; Category = ''; TargetName = $entry.TargetName }
        $doc = @{ SchemaVersion = 1; Credentials = @($record) }
        $doc | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $path
        (Get-PACredentialRecord).Shortcut | Should -Be ''
        $doc.Credentials += $record
        $doc | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $path
        { Get-PACredentialRecord } | Should -Throw '*duplicate ID*'
    }

    It 'protects public metadata writers from competing writers' {
        $lock = Open-PACredentialWriteLock
        try {
            { Add-PACredentialRecord -Name 'Concurrent' -TargetName 'PasswordAssistant:test' } | Should -Throw
        }
        finally { $lock.Dispose() }
    }

    It 'preserves both changes after a competing process retries' {
        $entry = Add-PACredentialRecord -Name 'First' -TargetName 'PasswordAssistant:first'
        $lock = Open-PACredentialWriteLock
        $ready = Join-Path $TestDrive 'contended'
        $retry = Join-Path $TestDrive 'retry'
        $job = Start-Job -ArgumentList $modulePath,$env:LOCALAPPDATA,$ready,$retry -ScriptBlock {
            param($path,$data,$ready,$retry)
            $ErrorActionPreference = 'Stop'
            $env:LOCALAPPDATA = $data
            Import-Module $path
            try {
                $null = Add-PACredentialRecord -Name 'Second' -TargetName 'PasswordAssistant:second'
                throw 'The competing process acquired the lock.'
            }
            catch [IO.IOException] { [IO.File]::WriteAllText($ready, 'busy') }
            $deadline = [datetime]::UtcNow.AddSeconds(20)
            while (-not [IO.File]::Exists($retry)) {
                if ([datetime]::UtcNow -gt $deadline) { throw 'Retry timed out.' }
                Start-Sleep -Milliseconds 50
            }
            Add-PACredentialRecord -Name 'Second' -TargetName 'PasswordAssistant:second'
        }
        try {
            $deadline = [datetime]::UtcNow.AddSeconds(20)
            while (-not [IO.File]::Exists($ready)) {
                if ($job.State -ne 'Running' -or [datetime]::UtcNow -gt $deadline) { throw 'The second writer did not report contention.' }
                Start-Sleep -Milliseconds 50
            }
            $null = Update-PACredentialRecord -WriteLock $lock -Id $entry.Id -Name 'Edited first'
            $lock.Dispose()
            [IO.File]::WriteAllText($retry, 'retry')
            $null = Wait-Job $job -Timeout 20
            $job.State | Should -Be 'Completed'
            (Receive-Job $job -ErrorAction Stop).Name | Should -Be 'Second'
            (Get-PACredentialRecord).Name | Should -Be @('Edited first','Second')
        }
        finally { $lock.Dispose(); Remove-Job $job -Force }
    }

    It 'preserves ISO strings and rejects an array document without changing it' {
        $date = '2026-01-02T03:04:05Z'
        $entry = Add-PACredentialRecord -Name $date -Category $date -TargetName 'PasswordAssistant:date'
        (Get-PACredentialRecord).Category | Should -BeExactly $date
        $path = (Get-PAMetadataStatus)[0].Path
        $invalid = '[' + [IO.File]::ReadAllText($path) + ']'
        [IO.File]::WriteAllText($path, $invalid)
        { Update-PACredentialRecord -Id $entry.Id -Name 'Changed' } | Should -Throw
        [IO.File]::ReadAllText($path) | Should -BeExactly $invalid
    }

    It 'checks legacy padded names using the same comparison as the reader' {
        $entry = Add-PACredentialRecord -Name 'First' -TargetName 'PasswordAssistant:first'
        $path = (Get-PAMetadataStatus)[0].Path
        $json = [IO.File]::ReadAllText($path).Replace('"First"', '" First "')
        [IO.File]::WriteAllText($path, $json)
        { Add-PACredentialRecord -Name 'first' -TargetName 'PasswordAssistant:second' } | Should -Throw '*already exists*'
        [IO.File]::ReadAllText($path) | Should -BeExactly $json
    }

    It 'ignores unchanged edits and can undo index recovery' {
        $entry = Add-PACredentialRecord -Name 'Before' -TargetName 'PasswordAssistant:undo'
        $change = Update-PACredentialRecord -Id $entry.Id -Name 'After'
        $preview = @(Get-PAMetadataStatus)
        (Update-PACredentialRecord -Id $entry.Id -Name 'After').Revision | Should -Be $change.Revision
        (Get-PAMetadataStatus)[1].Hash | Should -Be $preview[1].Hash
        (Get-PAMetadataRecoveryPreview).Changes.Updated | Should -Be 1
        Restore-PAMetadataBackup -ExpectedCurrentHash $preview[0].Hash -ExpectedBackupHash $preview[1].Hash -Confirm:$false
        (Get-PACredentialRecord).Name | Should -Be 'Before'
        { Restore-PAMetadataBackup -ExpectedCurrentHash $preview[0].Hash -ExpectedBackupHash $preview[1].Hash -Confirm:$false } | Should -Throw '*changed*'
        Restore-PAMetadataBackup -Confirm:$false
        (Get-PACredentialRecord).Name | Should -Be 'After'
    }

    It 'normalises equivalent combinations and supports F12 and repairs invalid bindings' {
        $first = Add-PACredentialRecord -Name A -TargetName 'PasswordAssistant:one'
        $next = Add-PACredentialRecord -Name B -TargetName 'PasswordAssistant:two'
        (Set-PACredentialShortcut $first.Id 'Shift+Ctrl+Alt+L').Shortcut | Should -BeExactly 'Ctrl+Alt+Shift+L'
        { Set-PACredentialShortcut $next.Id 'Ctrl+Alt+Shift+L' } | Should -Throw '*already assigned*'
        (Set-PACredentialShortcut $next.Id 'Ctrl+Alt+Shift+F12').Shortcut | Should -Be 'Ctrl+Alt+Shift+F12'
        $path = (Get-PAMetadataStatus)[0].Path
        [IO.File]::WriteAllText($path, [IO.File]::ReadAllText($path).Replace('Shift+L','Shift+F13'))
        (Get-PAMetadataStatus)[0].ShortcutIssue | Should -Match $first.Id
        $null = Set-PACredentialShortcut $first.Id ''
        (Get-PAMetadataStatus)[0].ShortcutIssue | Should -BeNullOrEmpty
    }

    It 'rejects malformed metadata instead of overwriting it' {
        $metadataDirectory = Join-Path $env:LOCALAPPDATA 'PasswordAssistant'
        $null = New-Item -ItemType Directory -Path $metadataDirectory -Force
        Set-Content -LiteralPath (Join-Path $metadataDirectory 'credentials.json') -Value '{ invalid json'

        { Add-PACredentialRecord -Name 'Must not overwrite' -TargetName 'PasswordAssistant:bad-file' } |
            Should -Throw
    }
}

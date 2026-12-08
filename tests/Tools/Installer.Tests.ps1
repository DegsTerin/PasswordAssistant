Describe 'Standalone installer' {
    BeforeAll {
        $repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
        function Invoke-TestGit {
            param([string] $Directory, [string[]] $Arguments)
            $result = git -C $Directory @Arguments 2>&1
            if ($LASTEXITCODE -ne 0) { throw 'Fixture Git operation failed.' }
            $result
        }
        function Invoke-TestInstaller([string] $File) {
            $start = [Diagnostics.ProcessStartInfo]::new()
            if ($IsWindows) {
                $start.FileName = $env:ComSpec
                $start.WorkingDirectory = Split-Path -LiteralPath $File
                $start.Arguments = '/d /v:off /c "call .\Install-PasswordAssistant.cmd"'
            }
            else {
                # Exercise the identical bundled worker where the CMD entry point is unavailable.
                $worker = Join-Path $base 'test-worker.ps1'
                $lines = [IO.File]::ReadAllLines($File)
                $begin = [Array]::IndexOf($lines, '#requires -Version 7.4')
                if ($begin -lt 0) { throw 'Installer worker missing.' }
                [IO.File]::WriteAllLines($worker, $lines[$begin..($lines.Length - 1)])
                $start.FileName = (Get-Process -Id $PID).Path
                $start.ArgumentList.Add('-NoProfile')
                $start.ArgumentList.Add('-File')
                $start.ArgumentList.Add($worker)
                $start.Environment['INSTALL_DIRECTORY'] = Join-Path $env:LOCALAPPDATA 'Programs/PasswordAssistant'
                $start.Environment['REPOSITORY_URL'] = 'https://github.com/DegsTerin/PasswordAssistant.git'
                $start.Environment['POWERSHELL_EXE'] = $start.FileName
            }
            $start.UseShellExecute = $false
            $start.RedirectStandardInput = $true
            $start.RedirectStandardOutput = $true
            $start.RedirectStandardError = $true
            $process = [Diagnostics.Process]::Start($start)
            try {
                $process.StandardInput.Close()
                $stdout = $process.StandardOutput.ReadToEndAsync()
                $stderr = $process.StandardError.ReadToEndAsync()
                if (-not $process.WaitForExit(60000)) {
                    $process.Kill($true)
                    throw 'Installer timed out.'
                }
                $result = $stdout.Result + $stderr.Result
                Write-Host $result
                return [pscustomobject]@{ Code = $process.ExitCode; Text = $result }
            }
            finally { $process.Dispose() }
        }
    }
    BeforeEach {
        $oldAppData = $env:LOCALAPPDATA
        $oldConfig = $env:GIT_CONFIG_GLOBAL
        $oldProtocols = $env:GIT_ALLOW_PROTOCOL
        $env:GIT_ALLOW_PROTOCOL = 'file'
        $base = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        $origin = New-Item -ItemType Directory -Path (Join-Path $base 'origin') -Force
        $env:LOCALAPPDATA = Join-Path $base 'Local ! data'
        $env:GIT_CONFIG_GLOBAL = Join-Path $base 'gitconfig'
        $null = Invoke-TestGit $origin.FullName @('init','-b','main')
        $uri = [Uri]::new($origin.FullName, [UriKind]::Absolute).AbsoluteUri
        $null = Invoke-TestGit $origin.FullName @('config','--global',"url.$uri.insteadOf",'https://github.com/DegsTerin/PasswordAssistant.git')
        $null = Invoke-TestGit $origin.FullName @('config','--global','user.name','Installer Test')
        $null = Invoke-TestGit $origin.FullName @('config','--global','user.email','test@example.invalid')
        $null = New-Item -ItemType Directory -Path (Join-Path $origin.FullName 'tools')
        Copy-Item -LiteralPath "$repo/Install-PasswordAssistant.cmd" -Destination $origin.FullName
        $config = Join-Path $origin.FullName 'tools/Configure-PasswordAssistant.ps1'
        Set-Content -LiteralPath $config -Value 'param($ProjectPath) if (-not (Test-Path -LiteralPath "$ProjectPath/.git")) { exit 3 }; exit 0'
        $null = Invoke-TestGit $origin.FullName @('add','.')
        $null = Invoke-TestGit $origin.FullName @('commit','-m','Fixture version one')
        $installed = Join-Path $env:LOCALAPPDATA 'Programs/PasswordAssistant'
        $sourceInstaller = Join-Path $origin.FullName 'Install-PasswordAssistant.cmd'
        $installedInstaller = Join-Path $installed 'Install-PasswordAssistant.cmd'
    }
    AfterEach {
        $env:GIT_CONFIG_GLOBAL = $oldConfig
        $env:GIT_ALLOW_PROTOCOL = $oldProtocols
        $env:LOCALAPPDATA = $oldAppData
    }
    It 'clones, updates a running installer, preserves local work and hides unrelated origin details' {
        $first = Invoke-TestInstaller $sourceInstaller
        $first.Code | Should -Be 0
        $first.Text | Should -Match ([regex]::Escape($installed))
        Add-Content -LiteralPath $sourceInstaller -Value '# Second fixture version'
        $null = Invoke-TestGit $origin.FullName @('commit','-am','Fixture version two')
        $latest = Invoke-TestGit $origin.FullName @('rev-parse','HEAD')
        (Invoke-TestInstaller $installedInstaller).Code | Should -Be 0
        (Invoke-TestGit $installed @('rev-parse','HEAD')) | Should -Be $latest

        Set-Content -LiteralPath "$installed/local.txt" -Value 'Keep'
        (Invoke-TestInstaller $installedInstaller).Code | Should -Not -Be 0
        Get-Content -LiteralPath "$installed/local.txt" | Should -Be 'Keep'
        $null = Invoke-TestGit $installed @('add','local.txt')
        $null = Invoke-TestGit $installed @('commit','-m','Local work')
        (Invoke-TestInstaller $installedInstaller).Code | Should -Not -Be 0
        $null = Invoke-TestGit $installed @('remote','set-url','origin','https://private.invalid/synthetic-remote-detail')
        $wrong = Invoke-TestInstaller $installedInstaller
        $wrong.Code | Should -Not -Be 0
        $wrong.Text | Should -Not -Match 'synthetic-remote-detail'
    }
    It 'uses the real configurator and the same loaded pwa function before and after update' {
        $actualSetup = Join-Path $origin.FullName 'tools/FixtureSetup.ps1'
        Copy-Item "$repo/tools/Configure-PasswordAssistant.ps1" -Destination $actualSetup
        Set-Content $config @(
            'param($ProjectPath)'
            '$PROFILE = Join-Path $env:LOCALAPPDATA fixture-profile.ps1'
            '& "$PSScriptRoot/FixtureSetup.ps1" -ProjectPath $ProjectPath'
        )
        $src = New-Item -ItemType Directory -Path "$($origin.FullName)/src"
        $entry = Join-Path $src.FullName 'PasswordAssistant.ps1'
        Set-Content $entry "'First fixture'"
        $null = Invoke-TestGit $origin.FullName @('add','.')
        $null = Invoke-TestGit $origin.FullName @('commit','-m','Configure disposable profile')
        (Invoke-TestInstaller $sourceInstaller).Code | Should -Be 0
        $PROFILE = Join-Path $env:LOCALAPPDATA 'fixture-profile.ps1'
        . $PROFILE
        (pwa) | Should -BeExactly 'First fixture'
        Set-Content $entry "'Updated fixture'"
        $null = Invoke-TestGit $origin.FullName @('commit','-am','Change fixture entry point')
        (Invoke-TestInstaller $installedInstaller).Code | Should -Be 0
        (pwa) | Should -BeExactly 'Updated fixture'
        & "$installed/tools/FixtureSetup.ps1" -ProjectPath $installed -Remove
        [IO.File]::ReadAllText($PROFILE) | Should -Not -Match 'function pwa'
    }

    It 'reports an execution policy that blocks the worker' -Skip:(-not $IsWindows) {
        $originalPolicy = $env:PSExecutionPolicyPreference
        try {
            $env:PSExecutionPolicyPreference = 'Restricted'
            $result = Invoke-TestInstaller $sourceInstaller
        }
        finally { $env:PSExecutionPolicyPreference = $originalPolicy }
        $result.Code | Should -Not -Be 0
        $result.Text | Should -Match 'policy blocked'
        Test-Path -LiteralPath $installed | Should -BeFalse
    }

    It 'reports a failed setup and allows a clean retry' {
        Set-Content -LiteralPath $config -Value 'exit 9'
        $null = Invoke-TestGit $origin.FullName @('commit','-am','Simulate configuration error')
        (Invoke-TestInstaller $sourceInstaller).Code | Should -Not -Be 0
        Set-Content -LiteralPath $config -Value 'exit 0'
        $null = Invoke-TestGit $origin.FullName @('commit','-am','Repair configuration')
        (Invoke-TestInstaller $installedInstaller).Code | Should -Be 0
    }
    It 'preserves an unrelated folder and handles an unavailable remote' {
        $null = New-Item -ItemType Directory -Path $installed -Force
        Set-Content -LiteralPath "$installed/keep.txt" -Value 'Keep'
        (Invoke-TestInstaller $sourceInstaller).Code | Should -Not -Be 0
        Get-Content -LiteralPath "$installed/keep.txt" | Should -Be 'Keep'
        $env:LOCALAPPDATA = Join-Path $base 'other user'
        $null = Invoke-TestGit $origin.FullName @('config','--global','--unset-all',"url.$uri.insteadOf")
        $null = Invoke-TestGit $origin.FullName @('config','--global','url.file:///unavailable-passwordassistant-fixture.insteadOf','https://github.com/DegsTerin/PasswordAssistant.git')
        (Invoke-TestInstaller $sourceInstaller).Code | Should -Not -Be 0
    }
}

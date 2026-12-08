Describe 'Standalone Windows installer' -Skip:(-not $IsWindows) {
    BeforeAll {
        $repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
        function Invoke-TestGit {
            param([string] $Directory, [string[]] $Arguments)
            $result = git -C $Directory @Arguments 2>&1
            if ($LASTEXITCODE -ne 0) { throw 'Fixture Git operation failed.' }
            $result
        }
        function Invoke-TestInstaller([string] $File) {
            $result = & $env:ComSpec /d /v:off /c "`"`"$File`" <nul`"" 2>&1
            [pscustomobject]@{ Code = $LASTEXITCODE; Text = ($result -join [Environment]::NewLine) }
        }
    }
    BeforeEach {
        $oldAppData = $env:LOCALAPPDATA
        $oldConfig = $env:GIT_CONFIG_GLOBAL
        $base = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        $origin = New-Item -ItemType Directory -Path (Join-Path $base 'origin') -Force
        $env:LOCALAPPDATA = Join-Path $base 'Local ! data'
        $env:GIT_CONFIG_GLOBAL = Join-Path $base 'gitconfig'
        $null = Invoke-TestGit $origin.FullName @('init','-b','main')
        $uri = ([uri]$origin.FullName).AbsoluteUri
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
        $env:LOCALAPPDATA = $oldAppData
    }
    It 'clones, updates a running installer, preserves local work and hides unrelated origin details' {
        $first = Invoke-TestInstaller $sourceInstaller
        $first.Code | Should -Be 0
        $first.Text | Should -Match ([regex]::Escape($installed))
        Add-Content -LiteralPath $sourceInstaller -Value 'rem Second fixture version'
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

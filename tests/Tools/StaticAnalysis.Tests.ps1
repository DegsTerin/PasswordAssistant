Describe 'Static analysis result' {
    BeforeAll {
        $runner = (Resolve-Path "$PSScriptRoot/../../tools/Test-StaticAnalysis.ps1").Path
        $settings = (Resolve-Path "$PSScriptRoot/../../PSScriptAnalyzerSettings.psd1").Path
        $pwsh = (Get-Process -Id $PID).Path
    }
    It 'returns the combined result for <WarningFolder>' -ForEach @(
        @{ WarningFolder = 'src'; Code = 1 }
        @{ WarningFolder = 'tools'; Code = 1 }
        @{ WarningFolder = 'worker'; Code = 1 }
        @{ WarningFolder = 'neither'; Code = 0 }
    ) {
        $root = Join-Path $TestDrive $WarningFolder
        foreach ($dir in 'src','tools') {
            $null = New-Item -ItemType Directory -Path "$root/$dir" -Force
            $sample = if ($dir -eq $WarningFolder) { 'function Get-Demo { $unusedVariable = 1 }' } else { 'Get-Date' }
            Set-Content -LiteralPath "$root/$dir/demo.ps1" -Value $sample
        }
        $worker = if ($WarningFolder -eq 'worker') { 'function Get-Demo { $unusedVariable = 1 }' } else { 'Get-Date' }
        Set-Content "$root/Install-PasswordAssistant.cmd" @('@echo off','#requires -Version 7.4',$worker)
        Copy-Item -LiteralPath $settings -Destination $root
        & $pwsh -NoProfile -File $runner -Root $root | Out-Null
        $LASTEXITCODE | Should -Be $Code
    }
}

#requires -Version 7.4
[CmdletBinding()]
param([string] $Root = (Split-Path -Parent $PSScriptRoot))

$ErrorActionPreference = 'Stop'
Import-Module PSScriptAnalyzer -RequiredVersion 1.24.0
$settings = Join-Path $Root 'PSScriptAnalyzerSettings.psd1'
$issues = @(foreach ($directory in 'src', 'tools') {
    Invoke-ScriptAnalyzer -Path (Join-Path $Root $directory) -Recurse -Settings $settings
})
$installer = Join-Path $Root 'Install-PasswordAssistant.cmd'
$lines = [IO.File]::ReadAllLines($installer)
$start = [Array]::IndexOf($lines, '#requires -Version 7.4')
if ($start -lt 0) { throw 'The installer has no PowerShell worker.' }
$worker = [string]::Join([Environment]::NewLine, $lines[$start..($lines.Length - 1)])
$issues += @(Invoke-ScriptAnalyzer -ScriptDefinition $worker -Settings $settings)
if ($issues.Count) {
    $issues | Format-Table -AutoSize
    exit 1
}

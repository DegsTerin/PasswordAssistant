#requires -Version 7.4
[CmdletBinding()]
param([string] $Root = (Split-Path -Parent $PSScriptRoot))

$ErrorActionPreference = 'Stop'
Import-Module PSScriptAnalyzer -RequiredVersion 1.24.0
$settings = Join-Path $Root 'PSScriptAnalyzerSettings.psd1'
$issues = @(foreach ($directory in 'src', 'tools') {
    Invoke-ScriptAnalyzer -Path (Join-Path $Root $directory) -Recurse -Settings $settings
})
if ($issues.Count) {
    $issues | Format-Table -AutoSize
    exit 1
}

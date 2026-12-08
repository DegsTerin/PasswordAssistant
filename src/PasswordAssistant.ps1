#requires -Version 7.4

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$modulePath = Join-Path $PSScriptRoot 'Modules\UI\TerminalMenu.psm1'

try {
    if (-not $IsWindows) { throw 'PasswordAssistant requires Windows 10 or later.' }
    if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) { throw 'Start PasswordAssistant in an interactive terminal.' }
    Import-Module $modulePath -Force -ErrorAction Stop
    Invoke-PATerminalMenu
}
catch {
    Write-Error -Message ("PasswordAssistant stopped. Reason: {0}" -f $_.Exception.Message) -ErrorAction Continue
    exit 1
}

#requires -Version 7.4

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$modulePath = Join-Path $PSScriptRoot 'Modules\UI\TerminalMenu.psm1'

try {
    Import-Module $modulePath -Force -ErrorAction Stop
    Invoke-PATerminalMenu
}
catch {
    Write-Error -Message ("PasswordAssistant could not start. No credential data was changed. Reason: {0}" -f $_.Exception.Message) -ErrorAction Continue
    exit 1
}

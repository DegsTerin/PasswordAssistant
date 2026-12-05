#requires -Version 7.4

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Start-PasswordAssistant {
    [CmdletBinding()]
    param()

    Write-Host 'PasswordAssistant'
    Write-Host 'The application foundation is in place. Features will be added in planned stages.'
}

try {
    Start-PasswordAssistant
}
catch {
    Write-Error -Message 'PasswordAssistant could not start. No credential data was changed.'
    exit 1
}

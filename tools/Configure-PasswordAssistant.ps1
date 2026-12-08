#requires -Version 7.4

[CmdletBinding()]
param(
    [string] $ProjectPath = (Split-Path -Parent $PSScriptRoot)
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

try {
    if ($PSVersionTable.PSVersion -lt [version]'7.4') {
        throw 'PowerShell 7.4 or later is required. Run this setup from PowerShell 7.'
    }

    $resolvedProjectPath = (Resolve-Path -LiteralPath $ProjectPath -ErrorAction Stop).Path
    $applicationPath = Join-Path $resolvedProjectPath 'src\PasswordAssistant.ps1'

    if (-not (Test-Path -LiteralPath $applicationPath -PathType Leaf)) {
        throw "PasswordAssistant was not found at '$applicationPath'."
    }

    $profilePath = $PROFILE
    $profileDirectory = Split-Path -Parent $profilePath

    if (-not (Test-Path -LiteralPath $profileDirectory)) {
        New-Item -ItemType Directory -Path $profileDirectory -Force | Out-Null
    }

    $startMarker = '# BEGIN PasswordAssistant command'
    $endMarker = '# END PasswordAssistant command'
    $existingProfile = ''

    if (Test-Path -LiteralPath $profilePath) {
        $existingProfile = Get-Content -LiteralPath $profilePath -Raw
    }

    $escapedApplicationPath = $applicationPath.Replace("'", "''")
    $shellName = if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' }
    $profileBlock = @"
$startMarker
function pwa {
    & (Join-Path `$PSHOME '$shellName') -NoLogo -NoProfile -File '$escapedApplicationPath' @args
}
$endMarker
"@

    if ($existingProfile -match '(?s)# BEGIN PasswordAssistant command.*?# END PasswordAssistant command') {
        $updatedProfile = [regex]::Replace(
            $existingProfile,
            '(?s)# BEGIN PasswordAssistant command.*?# END PasswordAssistant command',
            [System.Text.RegularExpressions.MatchEvaluator] { param($matchedBlock) if ($matchedBlock.Success) { $profileBlock.TrimEnd() } }
        )
    }
    else {
        $updatedProfile = ([string]$existingProfile).TrimEnd()
        if (-not [string]::IsNullOrWhiteSpace($updatedProfile)) {
            $updatedProfile += [Environment]::NewLine + [Environment]::NewLine
        }
        $updatedProfile += $profileBlock
    }

    Set-Content -LiteralPath $profilePath -Value $updatedProfile -Encoding utf8

    Write-Host ''
    Write-Host 'PasswordAssistant command configured successfully.' -ForegroundColor Green
    Write-Host "Project: $resolvedProjectPath"
    Write-Host "Profile: $profilePath"
    Write-Host ''
    Write-Host 'On first setup, launcher migration or a change of folder, run . $PROFILE once in your PowerShell terminal.' -ForegroundColor Cyan
    Write-Host 'You can also run PasswordAssistant.cmd from the project folder.'
}
catch {
    Write-Error $_
    exit 1
}

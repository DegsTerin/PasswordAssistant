#requires -Version 7.4

[CmdletBinding()]
param(
    [string] $ProjectPath = (Split-Path -Parent $PSScriptRoot),
    [switch] $Remove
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
    $lock = [IO.File]::Open("$profilePath.PasswordAssistant.lock", 'OpenOrCreate', 'ReadWrite', 'None')
    $temporary = "$profilePath.$([guid]::NewGuid()).tmp"
    try {
        $exists = [IO.File]::Exists($profilePath)
        $existingProfile = if ($exists) { [IO.File]::ReadAllText($profilePath) } else { '' }
        $escapedApplicationPath = $applicationPath.Replace("'", "''")
        $shellName = if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' }
        $profileBlock = @"
$startMarker
function pwa {
    & (Join-Path `$PSHOME '$shellName') -NoLogo -NoProfile -File '$escapedApplicationPath' @args
}
$endMarker
"@

        $tokens = $null
        $errors = $null
        $ast = [Management.Automation.Language.Parser]::ParseInput($existingProfile, [ref]$tokens, [ref]$errors)
        if ($errors.Count) { throw 'The existing profile has invalid syntax. Review it before setup.' }
        $comments = @($tokens | Where-Object Kind -eq 'Comment')
        $begin = @($comments | Where-Object Text -ceq $startMarker)
        $end = @($comments | Where-Object Text -ceq $endMarker)
        if ($begin.Count -ne $end.Count -or $begin.Count -gt 1) {
            throw 'The profile contains ambiguous PasswordAssistant markers. Review the marked section.'
        }
        if ($begin.Count) {
            $start = $begin[0].Extent.StartOffset
            $finish = $end[0].Extent.EndOffset
            $length = $finish - $start
            $managed = @($ast.EndBlock.Statements | Where-Object {
                $_.Extent.StartOffset -gt $start -and $_.Extent.EndOffset -lt $finish
            })
            if ($length -le 0 -or $managed.Count -ne 1 -or
                $managed[0] -isnot [Management.Automation.Language.FunctionDefinitionAst] -or $managed[0].Name -ne 'pwa' -or
                $begin[0].Extent.StartScriptPosition.Line.Trim() -cne $startMarker -or
                $end[0].Extent.StartScriptPosition.Line.Trim() -cne $endMarker) {
                throw 'The managed profile block is ambiguous. Review it before setup.'
            }
            if ($Remove -and -not $existingProfile.Substring($start, $length).Contains("'$escapedApplicationPath'")) {
                throw 'The launcher belongs to a different installation.'
            }
            $block = if ($Remove) { '' } else { $profileBlock.TrimEnd() }
            $updatedProfile = $existingProfile.Remove($start, $length).Insert($start, $block)
        }
        elseif ($Remove) { return }
        else {
            $separator = if ($existingProfile.Length -and -not $existingProfile.EndsWith([char]10)) { [Environment]::NewLine } else { '' }
            $updatedProfile = $existingProfile + $separator + $profileBlock + [Environment]::NewLine
        }
        if ($updatedProfile -cne $existingProfile) {
            [IO.File]::WriteAllText($temporary, $updatedProfile, [Text.UTF8Encoding]::new($false))
            $tokens = $null
            $errors = $null
            $null = [Management.Automation.Language.Parser]::ParseInput($updatedProfile, [ref]$tokens, [ref]$errors)
            if ($errors.Count) { throw 'The resulting profile is invalid. Review the existing profile.' }
            if ($exists) {
                if ([IO.File]::ReadAllText($profilePath) -cne $existingProfile) { throw 'The profile changed during setup. Retry.' }
                [IO.File]::Replace($temporary, $profilePath, [System.Management.Automation.Language.NullString]::Value)
            }
            else { [IO.File]::Move($temporary, $profilePath) }
        }
    }
    finally {
        [IO.File]::Delete($temporary)
        $lock.Dispose()
    }
    if ($Remove) {
        Write-Host 'The profile launcher has been removed. Close this app and open a new shell.'
        return
    }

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

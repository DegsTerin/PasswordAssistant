@echo off
setlocal EnableExtensions DisableDelayedExpansion

set "REPOSITORY_URL=https://github.com/DegsTerin/PasswordAssistant.git"
set "INSTALL_DIRECTORY=%LOCALAPPDATA%\Programs\PasswordAssistant"
set "POWERSHELL_EXE="

for /f "delims=" %%I in ('where.exe pwsh.exe 2^>nul') do if not defined POWERSHELL_EXE set "POWERSHELL_EXE=%%I"

if not defined POWERSHELL_EXE if exist "%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe" set "POWERSHELL_EXE=%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe"

if not defined POWERSHELL_EXE (
    for /d %%D in ("%LOCALAPPDATA%\Microsoft\WindowsApps\Microsoft.PowerShell_*") do (
        if exist "%%~fD\pwsh.exe" set "POWERSHELL_EXE=%%~fD\pwsh.exe"
    )
)

if not defined POWERSHELL_EXE if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "POWERSHELL_EXE=%ProgramFiles%\PowerShell\7\pwsh.exe"

if not defined POWERSHELL_EXE (
    echo PowerShell 7.4 or later could not be located.
    echo Install or repair PowerShell 7, then run this installer again.
    pause
    exit /b 1
)

"%POWERSHELL_EXE%" -NoLogo -NoProfile -Command "exit [int]($PSVersionTable.PSVersion -lt [version]'7.4')" >nul 2>nul
if errorlevel 1 (
    echo PowerShell 7.4 or later is required.
    echo Update PowerShell 7, then run this installer again.
    pause
    exit /b 1
)

where.exe git.exe >nul 2>nul
if errorlevel 1 (
    echo Git for Windows is required.
    echo Install Git and run this installer again.
    pause
    exit /b 1
)

rem Read the bundled worker into a temporary file before the installed copy is updated.
set "PA_INSTALL_SOURCE=%~f0"
(
    "%POWERSHELL_EXE%" -NoLogo -NoProfile -Command "$ErrorActionPreference = 'Stop'; $lines = [IO.File]::ReadAllLines($env:PA_INSTALL_SOURCE); $start = [Array]::IndexOf($lines,'#requires -Version 7.4'); if ($start -lt 0) { throw 'Incomplete installer.' }; $dir = [IO.Directory]::CreateTempSubdirectory('PasswordAssistant-'); $file = Join-Path $dir.FullName 'worker.ps1'; try { [IO.File]::WriteAllLines($file,$lines[$start..($lines.Length-1)]); & $file } catch [System.Management.Automation.PSSecurityException] { [Console]::Error.WriteLine('PowerShell policy blocked the installer script. Use an installation method approved for this computer.'); exit 1 } catch { [Console]::Error.WriteLine($_.Exception.Message); exit 1 } finally { [IO.File]::Delete($file); $dir.Delete() }; exit 0"
    if errorlevel 1 (
        echo Installation did not complete.
        pause
        exit /b 1
    )
    pause
    exit /b 0
)

#requires -Version 7.4
$ErrorActionPreference = 'Stop'
$destination = $env:INSTALL_DIRECTORY
$repository = $env:REPOSITORY_URL

function Invoke-InstallGit {
    param([string[]] $Arguments)
    $output = & git @Arguments
    if ($LASTEXITCODE -ne 0) { throw 'Git could not complete the installation step.' }
    $output
}

if (Test-Path -LiteralPath $destination) {
    if (-not (Test-Path -LiteralPath (Join-Path $destination '.git'))) {
        throw 'The installation folder exists and is not a PasswordAssistant clone.'
    }
    $prefix = @('-C', $destination)
    $remote = Invoke-InstallGit ($prefix + @('config', '--get', 'remote.origin.url'))
    if ($remote -ne $repository) { throw 'The installation has a different Git origin.' }
    $branch = Invoke-InstallGit ($prefix + @('symbolic-ref', '--short', 'HEAD'))
    $changes = Invoke-InstallGit ($prefix + @('status', '--porcelain'))
    if ($branch -cne 'main' -or $changes) { throw 'The update requires a clean main branch.' }
    Invoke-InstallGit ($prefix + @('fetch', 'origin', 'main'))
    & git @prefix merge-base --is-ancestor HEAD FETCH_HEAD
    if ($LASTEXITCODE -ne 0) { throw 'The installation has local commits. Review them before updating.' }
    Invoke-InstallGit ($prefix + @('merge', '--ff-only', 'FETCH_HEAD'))
}
else {
    $parent = Split-Path -Parent $destination
    $null = [IO.Directory]::CreateDirectory($parent)
    $stage = Join-Path $parent ('.PasswordAssistant-' + [guid]::NewGuid().ToString('N'))
    try {
        Invoke-InstallGit @('clone', '--branch', 'main', '--single-branch', $repository, $stage)
        [IO.Directory]::Move($stage, $destination)
    }
    finally {
        if ([IO.Directory]::Exists($stage)) { Remove-Item -LiteralPath $stage -Recurse -Force }
    }
}
$version = Invoke-InstallGit @('-C', $destination, 'rev-parse', '--short', 'HEAD')
$configurator = Join-Path $destination 'tools\Configure-PasswordAssistant.ps1'
& $env:POWERSHELL_EXE -NoLogo -NoProfile -ExecutionPolicy Bypass -File $configurator -ProjectPath $destination
if ($LASTEXITCODE -ne 0) { throw 'Profile configuration failed. Correct the error and retry.' }

Write-Host "Installed folder: $destination"
Write-Host "Installed version: $version"
Write-Host 'On first setup, launcher migration or a change of folder, reload the profile once with . $PROFILE.'
Write-Host 'Exit PasswordAssistant and run pwa in the same terminal.'

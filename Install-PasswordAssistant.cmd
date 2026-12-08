@echo off
setlocal EnableExtensions DisableDelayedExpansion

set "REPOSITORY_URL=https://github.com/DegsTerin/PasswordAssistant.git"
set "INSTALL_DIRECTORY=%LOCALAPPDATA%\Programs\PasswordAssistant"
set "POWERSHELL_EXE="
set "CURRENT_BRANCH="
set "REMOTE_URL="
set "WORKTREE_STATUS="
set "CURRENT_COMMIT="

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

if /i "%~1"=="--worker" goto worker
set "PA_INSTALL_SOURCE=%~f0"
rem Run a private copy because the fast-forward can replace this CMD while it runs.
(
    "%POWERSHELL_EXE%" -NoLogo -NoProfile -Command "$d = [IO.Directory]::CreateTempSubdirectory('PasswordAssistant-'); $f = Join-Path $d.FullName 'install.cmd'; try { [IO.File]::Copy($env:PA_INSTALL_SOURCE,$f); & $f --worker; $result = $LASTEXITCODE } finally { [IO.File]::Delete($f); $d.Delete() }; exit $result"
    if errorlevel 1 exit /b 1
    exit /b 0
)

:worker
if not exist "%INSTALL_DIRECTORY%" goto clone
if not exist "%INSTALL_DIRECTORY%\.git" goto unrelated
git -C "%INSTALL_DIRECTORY%" config --get remote.origin.url | findstr /l /x /c:"%REPOSITORY_URL%" >nul
if errorlevel 1 goto unrelated
git -C "%INSTALL_DIRECTORY%" symbolic-ref --short HEAD | findstr /l /x /c:"main" >nul
if errorlevel 1 goto localwork
git -C "%INSTALL_DIRECTORY%" status --porcelain >nul
if errorlevel 1 goto failed
for /f "delims=" %%I in ('git -C "%INSTALL_DIRECTORY%" status --porcelain') do goto localwork
git -C "%INSTALL_DIRECTORY%" fetch origin main
if errorlevel 1 goto failed
git -C "%INSTALL_DIRECTORY%" merge-base --is-ancestor HEAD FETCH_HEAD
if errorlevel 1 goto localwork
git -C "%INSTALL_DIRECTORY%" merge --ff-only FETCH_HEAD
if errorlevel 1 goto failed
goto configuredestination

:clone
if not exist "%LOCALAPPDATA%\Programs" mkdir "%LOCALAPPDATA%\Programs"
git clone --branch main --single-branch "%REPOSITORY_URL%" "%INSTALL_DIRECTORY%"
if errorlevel 1 goto failed

:configuredestination
for /f "delims=" %%I in ('git -C "%INSTALL_DIRECTORY%" rev-parse --short HEAD') do set "CURRENT_COMMIT=%%I"
if not defined CURRENT_COMMIT goto failed
"%POWERSHELL_EXE%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%INSTALL_DIRECTORY%\tools\Configure-PasswordAssistant.ps1" -ProjectPath "%INSTALL_DIRECTORY%"
if errorlevel 1 goto failed
echo Installed folder: "%INSTALL_DIRECTORY%"
echo Installed version: %CURRENT_COMMIT%
echo After first setup, a launcher upgrade or a folder change, run . $PROFILE once.
echo Exit PasswordAssistant and run pwa in the same terminal.
pause
exit /b 0

:unrelated
echo The destination must be a PasswordAssistant clone with the expected GitHub origin.
goto failed

:localwork
echo The update requires a clean main branch equal to or behind origin/main. Review local work.
:failed
echo Installation did not complete. Review the previous steps before retrying.
pause
exit /b 1

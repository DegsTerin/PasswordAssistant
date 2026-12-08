@echo off
setlocal EnableExtensions DisableDelayedExpansion
cd /d "%~dp0"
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
    echo Install or repair PowerShell 7, then try again.
    pause
    exit /b 1
)

"%POWERSHELL_EXE%" -NoLogo -NoProfile -Command "exit [int]($PSVersionTable.PSVersion -lt [version]'7.4')" >nul 2>nul
if errorlevel 1 (
    echo PowerShell 7.4 or later is required.
    echo Update PowerShell 7, then try again.
    pause
    exit /b 1
)

"%POWERSHELL_EXE%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\Configure-PasswordAssistant.ps1"
if errorlevel 1 (
    echo.
    echo Setup did not complete. Review the error above.
    pause
    exit /b 1
)
echo.
echo Setup completed. In your PowerShell terminal, run . $PROFILE and then pwa.
pause
endlocal

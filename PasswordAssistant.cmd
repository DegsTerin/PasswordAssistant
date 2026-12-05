@echo off
setlocal
cd /d "%~dp0"
where pwsh.exe >nul 2>nul
if errorlevel 1 (
    echo PowerShell 7.4 or later was not found.
    echo Install PowerShell 7 and try again.
    pause
    exit /b 1
)
start "Password Assistant" pwsh.exe -NoLogo -NoProfile -NoExit -File "%~dp0src\PasswordAssistant.ps1"
endlocal

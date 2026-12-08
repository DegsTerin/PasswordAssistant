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
pwsh.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\Configure-PasswordAssistant.ps1"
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

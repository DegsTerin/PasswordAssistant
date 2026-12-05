@echo off
setlocal EnableExtensions
cd /d "%~dp0"

:menu
cls
echo ========================================
echo            PASSWORD ASSISTANT
echo ========================================
echo.
echo   1. Start PasswordAssistant
echo   2. Install PasswordAssistant
echo   Q. Exit
echo.
choice /c 12Q /n /m "Select an option [1, 2, Q]: "

if errorlevel 3 goto end
if errorlevel 2 goto install
if errorlevel 1 goto launch

:launch
call :find_pwsh
if errorlevel 1 (
    echo.
    echo PowerShell 7.4 or later could not be located.
    echo Install or repair PowerShell 7, then try again.
    pause
    goto menu
)

start "Password Assistant" "%POWERSHELL_EXE%" -NoLogo -NoProfile -NoExit -File "%~dp0src\PasswordAssistant.ps1"
goto end

:install
call "%~dp0Install-PasswordAssistant.cmd"
goto menu

:find_pwsh
set "POWERSHELL_EXE="

for /f "delims=" %%I in ('where.exe pwsh.exe 2^>nul') do if not defined POWERSHELL_EXE set "POWERSHELL_EXE=%%I"

if not defined POWERSHELL_EXE if exist "%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe" set "POWERSHELL_EXE=%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe"

if not defined POWERSHELL_EXE (
    for /d %%D in ("%LOCALAPPDATA%\Microsoft\WindowsApps\Microsoft.PowerShell_*") do (
        if exist "%%~fD\pwsh.exe" set "POWERSHELL_EXE=%%~fD\pwsh.exe"
    )
)

if not defined POWERSHELL_EXE if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "POWERSHELL_EXE=%ProgramFiles%\PowerShell\7\pwsh.exe"

if not defined POWERSHELL_EXE exit /b 1

"%POWERSHELL_EXE%" -NoLogo -NoProfile -Command "exit [int]($PSVersionTable.PSVersion -lt [version]'7.4')" >nul 2>nul
if errorlevel 1 exit /b 1

exit /b 0

:end
endlocal

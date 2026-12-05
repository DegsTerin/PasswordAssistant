@echo off
setlocal EnableExtensions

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

if exist "%INSTALL_DIRECTORY%\.git" (
    echo An existing PasswordAssistant repository was found.
) else (
    if exist "%INSTALL_DIRECTORY%" (
        echo The installation directory exists but is not a Git repository.
        echo Move or rename this directory, then run the installer again.
        pause
        exit /b 1
    )

    if not exist "%LOCALAPPDATA%\Programs" mkdir "%LOCALAPPDATA%\Programs"

    echo Cloning PasswordAssistant...
    git clone --branch main --single-branch "%REPOSITORY_URL%" "%INSTALL_DIRECTORY%"
    if errorlevel 1 (
        echo Repository download failed.
        pause
        exit /b 1
    )
)

echo.
echo Configuring the pa command...
"%POWERSHELL_EXE%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%INSTALL_DIRECTORY%\tools\Configure-PasswordAssistant.ps1" -ProjectPath "%INSTALL_DIRECTORY%"
if errorlevel 1 (
    echo.
    echo Configuration failed. Review the error above.
    pause
    exit /b 1
)

echo.
echo Installation and command configuration completed.
echo Open a new PowerShell 7 terminal and run: pa
echo Application launcher: "%INSTALL_DIRECTORY%\PasswordAssistant.cmd"
pause
endlocal

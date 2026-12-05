@echo off
setlocal EnableExtensions

set "REPOSITORY_URL=https://github.com/DegsTerin/PasswordAssistant.git"
set "INSTALL_DIRECTORY=%LOCALAPPDATA%\Programs\PasswordAssistant"

where pwsh.exe >nul 2>nul
if errorlevel 1 (
    echo PowerShell 7.4 or later is required.
    echo Install PowerShell 7 and run this installer again.
    pause
    exit /b 1
)

where git.exe >nul 2>nul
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
pwsh.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%INSTALL_DIRECTORY%\tools\Configure-PasswordAssistant.ps1" -ProjectPath "%INSTALL_DIRECTORY%"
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

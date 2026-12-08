@echo off
setlocal EnableExtensions EnableDelayedExpansion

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

if exist "%INSTALL_DIRECTORY%" (
    if not exist "%INSTALL_DIRECTORY%\.git" (
        echo The installation directory exists but is not a Git repository.
        echo Move or rename this directory, then run the installer again.
        pause
        exit /b 1
    )

    echo Checking the existing PasswordAssistant installation...

    for /f "delims=" %%I in ('git -C "%INSTALL_DIRECTORY%" rev-parse --is-inside-work-tree 2^>nul') do if "%%I"=="true" set "WORKTREE_STATUS=true"
    if not defined WORKTREE_STATUS (
        echo The existing directory is not a valid Git working tree.
        pause
        exit /b 1
    )

    for /f "delims=" %%I in ('git -C "%INSTALL_DIRECTORY%" remote get-url origin 2^>nul') do set "REMOTE_URL=%%I"
    if /i not "!REMOTE_URL!"=="%REPOSITORY_URL%" (
        echo The existing repository does not use the expected GitHub remote.
        echo Expected: %REPOSITORY_URL%
        echo Found: !REMOTE_URL!
        echo No files were changed.
        pause
        exit /b 1
    )

    for /f "delims=" %%I in ('git -C "%INSTALL_DIRECTORY%" branch --show-current 2^>nul') do set "CURRENT_BRANCH=%%I"
    if /i not "!CURRENT_BRANCH!"=="main" (
        echo The existing repository is not on the main branch.
        echo Current branch: !CURRENT_BRANCH!
        echo Switch to main and run the installer again.
        echo No files were changed.
        pause
        exit /b 1
    )

    for /f "delims=" %%I in ('git -C "%INSTALL_DIRECTORY%" status --porcelain 2^>nul') do set "WORKTREE_STATUS=dirty"
    if defined WORKTREE_STATUS if /i "!WORKTREE_STATUS!"=="dirty" (
        echo The existing repository contains local changes.
        echo Commit, stash, or review those changes before updating.
        echo The installer will not overwrite local work.
        pause
        exit /b 1
    )

    echo Downloading the latest main branch...
    git -C "%INSTALL_DIRECTORY%" fetch origin main
    if errorlevel 1 (
        echo The update check failed. The existing installation was not reset.
        pause
        exit /b 1
    )

    git -C "%INSTALL_DIRECTORY%" pull --ff-only origin main
    if errorlevel 1 (
        echo The update could not be applied as a fast-forward.
        echo Review the repository state before running the installer again.
        pause
        exit /b 1
    )

    echo PasswordAssistant has been updated.
) else (
    if not exist "%LOCALAPPDATA%\Programs" mkdir "%LOCALAPPDATA%\Programs"

    echo Cloning PasswordAssistant...
    git clone --branch main --single-branch "%REPOSITORY_URL%" "%INSTALL_DIRECTORY%"
    if errorlevel 1 (
        echo Repository download failed.
        pause
        exit /b 1
    )
)

for /f "delims=" %%I in ('git -C "%INSTALL_DIRECTORY%" rev-parse --short HEAD 2^>nul') do set "CURRENT_COMMIT=%%I"

echo.
echo Configuring the pwa command...
"%POWERSHELL_EXE%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%INSTALL_DIRECTORY%\tools\Configure-PasswordAssistant.ps1" -ProjectPath "%INSTALL_DIRECTORY%"
if errorlevel 1 (
    echo.
    echo Configuration failed. Review the error above.
    pause
    exit /b 1
)

echo.
echo Installation and command configuration completed.
echo Installed folder: "%INSTALL_DIRECTORY%"
echo Installed version: %CURRENT_COMMIT%
echo Exit PasswordAssistant and run pwa in the same terminal.
echo Application launcher: "%INSTALL_DIRECTORY%\PasswordAssistant.cmd"
pause
endlocal

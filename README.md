# PasswordAssistant

A Windows password automation utility built with PowerShell 7.

PasswordAssistant provides a terminal-based interface for managing credentials and global keyboard shortcuts. Passwords are stored in Windows Credential Manager. Non-sensitive application metadata and settings may be stored in JSON.

## Project status

The project is under active development. Current implementations include credential storage, terminal-based credential management, numbered credential selection, password input, and global shortcut mode. Windows runtime validation remains outstanding.

## Requirements

- Windows 10 or later.
- PowerShell 7.4 or later.
- Windows Credential Manager access.
- Terminal-based interface powered by PowerShell 7.

## Security

Passwords must never be stored in plain-text files, JSON, source control, or logs. See [Security](docs/SECURITY.md) for the project security requirements.

## Documentation

- [Architecture](docs/ARCHITECTURE.md)
- [Installation and launch options](docs/INSTALLATION.md)
- [Development guide](docs/DEVELOPMENT.md)
- [Security requirements](docs/SECURITY.md)
- [Roadmap](docs/ROADMAP.md)

## Quick start

From the repository root, run the application directly:

```powershell
pwsh -NoProfile -File ./src/PasswordAssistant.ps1
```

To launch the application by double-clicking, run `PasswordAssistant.cmd` from File Explorer.

On a new computer, save and run `Install-PasswordAssistant.cmd` to clone the repository into the current user's local Programs folder and configure the `pa` command. If the repository is already cloned, double-click `Setup-PasswordAssistant.cmd` from its folder. Open a new PowerShell 7 terminal after setup and run:

```powershell
pa
```

The setup launcher requires PowerShell 7.4 or later. It does not install PowerShell, change system-wide settings, or require administrator privileges. See [Installation and launch options](docs/INSTALLATION.md) for details.

## Credential selection

Credential lists display a sequential number and the full credential ID. Use the number when prompted to select a credential. Enter `0` to cancel. The credential ID remains available for diagnostics and internal operations.

## Global shortcuts

Configure shortcuts in the terminal menu. Select **Activate global shortcuts** to enter shortcut-listening mode. Press Escape in the terminal to stop that mode.

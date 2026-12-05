# PasswordAssistant

A Windows password automation utility built with PowerShell 7.

PasswordAssistant will provide a terminal-based interface for managing credentials and global keyboard shortcuts. Passwords will be stored in Windows Credential Manager. Non-sensitive application metadata and settings may be stored in JSON.

## Project status

The project is in the initial design and scaffolding phase. No password-management or keyboard-injection functionality is implemented yet.

## Requirements

- Windows 10 or later.
- PowerShell 7.4 or later.
- Windows Credential Manager access.
- Terminal-based interface powered by PowerShell 7.

## Security

Passwords must never be stored in plain-text files, JSON, source control, or logs. See [Security](docs/SECURITY.md) for the project security requirements.

## Documentation

- [Architecture](docs/ARCHITECTURE.md)
- [Development guide](docs/DEVELOPMENT.md)
- [Security requirements](docs/SECURITY.md)
- [Roadmap](docs/ROADMAP.md)

## Licence

No licence has been selected yet. All rights are reserved unless and until a licence is added.

# Architecture

## Goals

PasswordAssistant is a Windows utility that lets a user select a stored credential and type its password into the currently focused application. It can also associate credentials with global keyboard shortcuts.

The initial interface is an interactive PowerShell 7 terminal menu. The terminal interface is implemented directly in PowerShell 7.

## Architectural principles

- Keep the application modular and use PowerShell 7.
- Keep secrets in Windows Credential Manager.
- Store only non-sensitive metadata and settings in JSON.
- Separate credential storage, shortcut management, keyboard input, and user interaction.
- Make potentially destructive actions explicit.
- Never write passwords or other secrets to logs, test output, or error messages.
- Do not require administrative privileges for normal operation.

## Planned components

| Component | Responsibility |
|---|---|
| Application | Startup, shutdown, dependency checks, and orchestration |
| Terminal UI | Menus, prompts, search, and confirmation |
| Credential repository | Create, read, update, and delete Credential Manager entries |
| Metadata repository | Store credential labels, categories, and shortcut mappings |
| Hotkey manager | Register, dispatch, and unregister global keyboard shortcuts in explicit shortcut mode |
| Keyboard input | Send keystrokes to the intended foreground application |
| Validation | Validate input, configuration, and operating-system support |

## Planned repository layout

```text
PasswordAssistant/
├── src/
│   ├── PasswordAssistant.ps1
│   └── Modules/
│       ├── Configuration/
│       ├── Credentials/
│       ├── Hotkeys/
│       ├── Input/
│       └── UI/
├── tests/
├── docs/
├── installer/
├── .gitignore
├── PSScriptAnalyzerSettings.psd1
└── README.md
```

Directories will be populated as their components are implemented.

## Runtime model

The terminal interface and global shortcut listener have different runtime needs. A global shortcut requires a message-processing loop that remains active while the application is running. The implementation must not block the terminal UI in a way that prevents normal menu interaction.

The initial design will use a dedicated, well-defined listener mechanism and will release every registered shortcut during orderly shutdown. The exact implementation will be validated on supported Windows and PowerShell versions before it is adopted.

## Keyboard automation safeguards

Before sending input, the application must capture and validate the intended foreground window. If the foreground target changes during the operation, the application must cancel rather than send the password to an unexpected window.

The application must not attempt to bypass secure desktops, protected fields, application security controls, or Windows integrity boundaries. Windows User Interface Privilege Isolation (UIPI) may prevent input from reaching an elevated application when PasswordAssistant is not elevated. This limitation must be documented and reported without exposing the secret.

## Scope boundaries

The initial release targets Windows. Cross-platform support is not a goal.

A Windows system-tray interface is not part of the initial terminal-based design. The process must remain running for global shortcuts to work.

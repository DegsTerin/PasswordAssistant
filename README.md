# PasswordAssistant

A Windows password automation utility built with PowerShell 7.

PasswordAssistant provides a terminal-based interface for managing credentials and global keyboard shortcuts. Passwords are stored in Windows Credential Manager. Non-sensitive application metadata and settings may be stored in JSON.

## Terminal preview

![PasswordAssistant terminal interface](docs/assets/PasswordAssistant.png)

## Project status

The project is under active development. Current implementations include credential storage, terminal-based credential management, numbered credential selection, password input, and global shortcut mode. Windows CI exercises the native credential and shortcut integrations. Desktop focus and physical keyboard layouts also require interactive qualification.

## Requirements

- Windows 10 or later.
- PowerShell 7.4 or later.
- Git for Windows for the installation script.
- Windows Credential Manager access.

## Security

Passwords must never be stored in plain-text files, JSON, source control, or logs. See [Security](docs/SECURITY.md) for the project security requirements.

## Documentation

- [Architecture](docs/ARCHITECTURE.md)
- [Installation and launch options](docs/INSTALLATION.md)
- [Development guide](docs/DEVELOPMENT.md)
- [Security requirements](docs/SECURITY.md)
- [Roadmap](docs/ROADMAP.md)

## Installation and launch

There are three supported launch methods. You can also start installation from option 9 in the application menu.

### 1. Install on a new computer

Use `Install-PasswordAssistant.cmd` when PasswordAssistant is not yet cloned on the computer.

1. Install PowerShell 7.4 or later.
2. Install Git for Windows.
3. Download `Install-PasswordAssistant.cmd` from this repository.
4. Double-click the downloaded file.
5. Wait for the repository clone and profile configuration to finish.
6. Open a new PowerShell 7 terminal.
7. Run `pwa`.

The installer clones the `main` branch into:

```text
%LOCALAPPDATA%\\Programs\\PasswordAssistant
```

It then configures the `pwa` command in the current user's PowerShell profile. It does not install PowerShell or Git. It does not change the machine-wide PATH, change the execution policy permanently, or require administrator privileges.

If the installation directory already contains this repository, the installer updates the existing clean `main` branch with a verified fast-forward to the fetched commit before configuring the command. It checks the remote, branch, and working-tree status first. If local changes are present, or the directory belongs to another repository, the installer stops without overwriting files. It does not delete or recreate the installation directory.

After an update, select **0. Exit** and run `pwa` again in the same terminal. Each invocation starts a fresh PowerShell process in that terminal. When first installing this launcher, upgrading from the older launcher or changing the installation folder, run `. $PROFILE` once at the PowerShell prompt to load the new command.

If the destination directory exists but is not a Git repository, the installer stops. It does not overwrite that directory.

### 2. Open with PasswordAssistant.cmd

Use `PasswordAssistant.cmd` when the repository is already available on the computer and you want to start the application by double-clicking a file.

1. Open the repository folder in File Explorer.
2. Double-click `PasswordAssistant.cmd`.
3. A separate PowerShell 7 window opens and starts the application.
4. Use the terminal menu as usual.
5. Select `0` to exit the application.

The launcher checks that `pwsh.exe` is available. It starts PowerShell 7 without loading the user's profile. The window remains open after the application exits, so the final output can still be inspected.

The launcher uses the repository location. You can move the repository and continue to use this launcher from its new folder.

### 3. Configure the pwa command for an existing clone

Use `Setup-PasswordAssistant.cmd` if you have already cloned this repository and want to start the application by typing `pwa`.

1. Open the repository folder in File Explorer.
2. Double-click `Setup-PasswordAssistant.cmd`.
3. Wait for the profile configuration to finish.
4. Run `. $PROFILE` in the current PowerShell terminal.
5. Run:

```powershell
pwa
```

The setup script adds or updates a marked section in the current user's PowerShell 7 profile. The `pwa` function points to the application's script in this repository. Running setup again updates the existing section instead of adding duplicate entries.

The setup applies only to the current user. It does not install the application, clone the repository, or require administrator privileges. If you move the repository, run `Setup-PasswordAssistant.cmd` again from its new location.

### 4. Install from the application menu

If PasswordAssistant is already running, select **9. Install PasswordAssistant** from the terminal menu. The application explains what the installer will do and asks for confirmation before it starts.

The installer checks for PowerShell 7.4 or later and Git. It clones the `main` branch into `%LOCALAPPDATA%\\Programs\\PasswordAssistant` if the destination does not exist. If the destination already contains this repository, it checks the remote, branch, and working-tree status, then updates the clean `main` branch with a verified fast-forward to the fetched commit.

If local changes are present, or the directory belongs to another repository, the installer stops without overwriting files. It does not delete or recreate the installation directory.

Administrator privileges are not required. The installer preserves local commits ahead of or divergent from the published main. When setup succeeds, the installer displays the installed folder and Git commit. Exit the application and run `pwa` again.

### Launch method summary

| File or command | Purpose | When to use it |
| --- | --- | --- |
| `Install-PasswordAssistant.cmd` | Clones the repository and configures `pwa`. | First installation on a computer. |
| `PasswordAssistant.cmd` | Opens the application in a separate PowerShell 7 window. | Quick launch by double-clicking. |
| `Setup-PasswordAssistant.cmd` | Configures the `pwa` command in the current user's profile. | After cloning the repository manually. |
| `pwa` | Starts the application from PowerShell 7. | Everyday terminal use after setup. |

## Run directly from PowerShell

You can also start the application without a launcher:

```powershell
pwsh -NoProfile -File ./src/PasswordAssistant.ps1
```

## Credential selection

Credential lists display a sequential number and the full credential ID. Use the number when prompted to select a credential. Press `Escape` to cancel. After each menu action, press Enter to repeat that action or Escape to return to the main menu. The credential ID remains available for diagnostics and internal operations.

Option **5** searches names and categories literally, including brackets and punctuation. Select a filtered result by its displayed number, then choose to type its password or edit that record. When editing, Enter keeps the current field and `/clear` removes an optional value.

Option **10. Diagnostics and index recovery** shows the running folder, commit, shell version and index health. It shows the recovery preview and offers undo when replacing a valid index. Type TEST to check a destination with sample text or VAULT to compare entry counts. Vault passwords are managed separately. See the [installation, recovery and removal guide](docs/INSTALLATION.md).

## Global shortcuts

Select **Configure a global shortcut**, choose a credential, and press the desired key combination when prompted. Use **Ctrl+Alt+Shift** with exactly one primary key. Prefer **F1 through F11**, then **A through Z**, then **0 through 9**. All three modifiers are required. Do not type the shortcut name. Press Backspace during capture to remove the current shortcut, or Escape to cancel. A combination can be assigned to only one credential.

Select **Activate global shortcuts** to enter shortcut-listening mode. In Windows Terminal, keep the assistant tab focused until shortcuts are active, then switch to another tab (for example, Ubuntu/WSL) and focus its password prompt. Press the configured combination. Password input starts on the primary key-down event, without waiting for you to release the combination. A separate application window also works. Press Escape in the PasswordAssistant terminal to stop shortcut mode.

See [Keyboard Automation](docs/KEYBOARD-AUTOMATION.md) for supported keys, recommended combinations, keyboard layout requirements, and input limitations. No combination is guaranteed to be unused by every application or operating system.

## Running PasswordAssistant with elevated applications

Windows applies User Interface Privilege Isolation (UIPI) to processes that run at different integrity levels. This affects simulated keyboard input.

| PasswordAssistant | Target application | Expected behaviour |
| --- | --- | --- |
| Not elevated | Not elevated | Input is normally allowed. |
| Not elevated | Elevated (Run as administrator) | Windows can block input. |
| Elevated (Run as administrator) | Not elevated | Input is normally allowed. |
| Elevated (Run as administrator) | Elevated (Run as administrator) | Input is normally allowed. |

When PasswordAssistant runs without elevation and the target application runs as administrator, Windows may block the `SendInput` events. This affects both option 6 (manual password input) and option 8 (global-shortcut-triggered password input).

To send input to an elevated target application, run PasswordAssistant as administrator as well. Elevation is needed only for that use case. Do not run PasswordAssistant as administrator by default. For ordinary applications that run without elevation, run PasswordAssistant without elevation.

Matching privilege levels do not guarantee input in every protected context. Secure desktops, protected fields, remote sessions, and application-specific security controls may still reject simulated input.

## Troubleshooting

- If `pwsh.exe` is not found, install PowerShell 7.4 or later.
- If `git.exe` is not found when installing on a new computer, install Git for Windows.
- If `pwa` is not recognised, run `Setup-PasswordAssistant.cmd` and open a new PowerShell 7 terminal.
- If you move the repository, run `Setup-PasswordAssistant.cmd` again to update the path used by `pwa`.
- If a stored password is missing, select **3. Edit credential**, choose its entry and confirm the replacement. Enter the optional user name and the new password. The entry keeps its name, category and shortcut.
- If password input fails only when the target application is elevated, check the privilege levels described above. Do not elevate PasswordAssistant for routine use.

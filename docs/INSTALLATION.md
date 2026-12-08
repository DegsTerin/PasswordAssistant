# Installation and Launch Options

## Requirements

- Windows 10 or later.
- PowerShell 7.4 or later.
- A local clone of this repository.

PasswordAssistant does not need administrator privileges for normal operation. Credentials are stored in the current Windows user's Credential Manager.

## Option 1: Run from PowerShell

Open PowerShell 7, change to the repository directory, and run:

```powershell
Set-Location 'C:\Projects\PasswordAssistant'
pwsh -NoProfile -File .\src\PasswordAssistant.ps1
```

Adjust the project path if the repository is stored in another directory.

## Option 2: Double-click the launcher

Double-click `PasswordAssistant.cmd` in the repository directory.

The launcher starts a separate PowerShell 7 window. It keeps the terminal open after the application exits so that any final output remains visible. It does not request elevation.

## Option 3: Install on a new computer

For a new Windows computer, use `Install-PasswordAssistant.cmd`. Save the file from the repository to the computer and double-click it.

The installer:

1. Checks for PowerShell 7.4 or later.
2. Checks for Git.
3. Clones the `main` branch into `%LOCALAPPDATA%\Programs\PasswordAssistant`.
4. Runs the profile configuration script.
5. Prints the command to use after setup.

The installer works in the current user context. It does not require administrator privileges. It does not install PowerShell or Git. Install those prerequisites first.

If the target directory already contains this repository, the installer updates the existing clean `main` branch by fetching main and fast-forwarding to that commit. It verifies the repository remote and branch before updating. If the working tree contains local changes, the installer stops without overwriting them. If the directory exists but is not a Git repository, the installer also stops. It does not delete or recreate the installation directory.

The installer then configures the `pwa` command. Each invocation starts the application in a fresh PowerShell process in the same terminal. For first setup, migration from the old launcher or a change of folder, run `. $PROFILE` once to load the updated function.

## Option 4: Install from the application menu

If PasswordAssistant is already running, select **9. Install PasswordAssistant** from the terminal menu.

Before starting, the application explains the process and asks for confirmation. The installer then:

1. Checks for PowerShell 7.4 or later and Git.
2. Clones the `main` branch into `%LOCALAPPDATA%\\Programs\\PasswordAssistant` if the destination does not exist.
3. Updates an existing clean clone on `main` by fetching main and fast-forwarding to that commit.
4. Stops without overwriting local changes or an unrelated repository.
5. Configures the `pwa` command in the current user's PowerShell 7 profile.

The menu runs the installer from the current repository. It does not depend on the terminal's current directory. Administrator privileges are not required.

The installer displays the installed folder and Git commit after successful setup. Exit the application with **0** and run the following in the same terminal:

```powershell
pwa
```

If PowerShell 7.4 or later or Git is missing, install the prerequisite and run the installer again. The installer does not install these prerequisites.

## Option 5: Configure an existing clone

To add a short `pwa` command to the current user's PowerShell 7 profile:

1. Clone this repository on the Windows computer.
2. Make sure PowerShell 7.4 or later is installed.
3. Double-click `Setup-PasswordAssistant.cmd` in the repository directory.
4. Review the success message.
5. Run `. $PROFILE` in the current PowerShell 7 terminal.
6. Run `pwa`.

The setup launcher calls `tools/Configure-PasswordAssistant.ps1`. The configuration script:

- Verifies that it is running in PowerShell 7.4 or later.
- Checks that the application entry point exists.
- Adds or updates a marked section in the current user's PowerShell profile.
- Points the `pwa` function to the repository's current location.
- Avoids duplicate profile entries when setup is run again.

The setup affects only the current user's PowerShell profile. It does not modify the machine-wide PATH, install modules, change execution policy settings permanently, or request administrator privileges.

If the repository is moved to another directory, run `Setup-PasswordAssistant.cmd` again from its new location. The profile entry will be updated.

## Troubleshooting

### PowerShell 7 is not found

Install PowerShell 7.4 or later, open a new terminal, and run the setup launcher again. The launchers use `pwsh.exe`.

### The pwa command is not recognised

Confirm that setup completed successfully. Open a new PowerShell 7 terminal because profile changes are loaded when the shell starts.

To load the profile in the current session, run:

```powershell
. $PROFILE
```

Then verify the command:

```powershell
Get-Command pwa
```

### The project was moved

Run `Setup-PasswordAssistant.cmd` again from the new repository directory. This refreshes the path stored in the profile.

### The application cannot type into another application

Do not run PasswordAssistant as administrator by default. Windows security boundaries can prevent input into an elevated target process when PasswordAssistant is not elevated. Secure desktop fields may also reject simulated input. See [Keyboard Automation](KEYBOARD-AUTOMATION.md).

## Files

| File | Purpose |
| --- | --- |
| `PasswordAssistant.cmd` | Opens the application in a separate PowerShell 7 window. |
| `Install-PasswordAssistant.cmd` | Clones the repository to the current user's local Programs folder and configures `pwa`. |
| `Setup-PasswordAssistant.cmd` | Configures the `pwa` command for an existing local clone. |
| `tools/Configure-PasswordAssistant.ps1` | Performs the profile configuration and can be run directly from PowerShell 7. |


## Diagnostics, removal and releases

Option 10 identifies the running checkout and the installed revision. It reports index and backup health without listing accounts. Type RESTORE only to replace the current metadata with the previous validated index. Passwords remain in Windows Credential Manager.

To uninstall, exit the application and run the following from the installed folder in PowerShell 7:

```powershell
.\tools\Configure-PasswordAssistant.ps1 -Remove
```

This removes the managed function from the profile. Open a new shell to apply removal. After inspecting the folder for your own files, remove the application folder through File Explorer. Keep the separate local application data folder and Windows Credential Manager entries. Use option 4 before uninstalling only for individual credentials you explicitly wish to delete.

For a release, tag the exact commit that passed both CI jobs and interactive desktop qualification. Publish the tag with release notes listing the commit, migration steps and supported layouts. Existing installations track main; a fixed-version installation can use a separate checkout of a published tag. To return to a previous version, select its tag in a separate checkout, check schema compatibility, then run its setup launcher. Preserve the current installation and metadata during verification.


Option 10 identifies the session commit, the on-disk commit, branch, local changes and the option 9 destination. During recovery it shows record counts. An intervening write invalidates the preview. Restoring over a valid index saves it as the backup so the next restore can undo the operation. Restoring over an unreadable index keeps the validated backup.

The standalone installer runs a temporary PowerShell script. If organisational policy blocks that script, consult the policy administrator about an approved installation method.

In option 10, TEST sends the sample TabTest42 using the normal focus protection. Use an empty test field. VAULT compares the index with the application's generic Credential Manager entries and displays the counts of missing and unindexed entries. Both checks leave stored credentials unchanged.

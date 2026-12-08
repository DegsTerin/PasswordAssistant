# Security Requirements

## Secret storage

- Store passwords only in Windows Credential Manager.
- Never store passwords in JSON, TXT, XML, CSV, environment files, source code, or command-line arguments.
- Never commit real credentials, test credentials, exports, or local user data.
- Do not include passwords in exception messages, verbose output, debug output, transcripts, or logs.
- Do not display a password unless a future, explicitly reviewed requirement needs it.

## Credential metadata

JSON may contain non-sensitive metadata such as an internal identifier, display name, category, Credential Manager target name, and shortcut association.

Metadata must not contain the password, a reversible password representation, or a password-derived value.

## Input handling

- Avoid unnecessary copies of secret strings.
- Keep secret values in memory only for the shortest practical time.
- Do not write secrets to temporary files or the clipboard.
- Do not send input until the target window has been checked.
- Cancel if the target window changes before or during the operation.
- Leave form submission to the user. Reject control characters before sending the sequence.
- Never attempt to bypass protected fields, secure desktops, or application security controls.

PowerShell and .NET strings are immutable. The implementation must document this limitation and minimise the lifetime and number of copies of secret values.

## Global shortcuts

- Detect shortcut registration conflicts.
- Allow users to disable or remove shortcuts.
- Unregister all shortcuts during orderly shutdown.
- Do not register shortcuts that could unexpectedly interfere with common system or application workflows without clear user confirmation.

## Privileges and Windows security boundaries

PasswordAssistant must not request elevation by default.

Windows UIPI may block simulated input from a non-elevated process to an elevated target. The application must explain this limitation. It must not silently elevate itself or weaken Windows security settings.

## Testing

Automated tests must use synthetic credentials only. Tests must not read, modify, or delete real user credentials.

Test output and CI logs must be checked for accidental secret disclosure.

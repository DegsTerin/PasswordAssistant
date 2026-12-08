# Windows Credential Manager

## Overview

PasswordAssistant stores credential secrets as Windows Generic Credentials. The initial integration uses the Windows Credential Manager APIs through a small .NET interoperability layer compiled at runtime by PowerShell.

The application interface and business logic remain in PowerShell 7.

## API operations

The credential module exposes:

- \`Set-PAStoredCredential\`: create or replace a Generic Credential.
- \`Get-PAStoredCredential\`: retrieve a credential as a SecureString.
- \`Remove-PAStoredCredential\`: delete a credential, with PowerShell confirmation support.

Credential targets should use the application namespace, for example \`PasswordAssistant:<guid>\`. Human-readable labels and categories belong in the metadata index under the current user’s local application data.

## Persistence

Credentials use the Windows Credential Manager local-machine persistence setting. Windows protects access within the current user's credential context. This does not mean that the credential is available to every user on the machine.

## Limits and security notes

- Windows Generic Credential blobs have a maximum size of 2,560 bytes.
- Passwords are passed to the native write API through unmanaged memory allocated from a SecureString. The unmanaged buffer is zeroed and released after the write operation.
- Reads return a SecureString. PowerShell and .NET still have memory-management limitations, and the application cannot guarantee that every transient copy is immediately erased.
- The module does not log or display password values.
- The module does not store credentials in files.
- Tests use synthetic credentials with a dedicated test target prefix and remove them after execution.

## Manual smoke test

Run the following from PowerShell 7 on Windows. Use only a synthetic password:

\`\`\`powershell
Import-Module ./src/Modules/Credentials/CredentialManager.psm1 -Force

$securePassword = Read-Host 'Synthetic test password' -AsSecureString
$target = 'PasswordAssistant:ManualTest'

Set-PAStoredCredential -TargetName $target -UserName 'test-user' -Password $securePassword

$stored = Get-PAStoredCredential -TargetName $target
$stored.UserName
$stored.Password.GetType().FullName

Remove-PAStoredCredential -TargetName $target
\`\`\`

Do not use a real production password for manual or automated tests.


## Metadata recovery

Every successful replacement of the validated index retains its previous contents in `credentials.json.bak`. The index contains labels, categories, storage identifiers, revisions and shortcuts. Option 10 reports the status of the current file and backup. Restoring requires typing RESTORE and affects the index only. A restored record whose vault entry is missing can be recovered from option 3 with a replacement password. A vault entry created since the backup can lose its index association when an older index is restored.

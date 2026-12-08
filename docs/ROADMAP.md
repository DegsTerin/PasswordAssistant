# Roadmap

This roadmap is provisional. Each stage requires review before the next stage expands the application's capabilities.

## Stage 1: Project foundation

- [x] Define the initial architecture.
- [x] Define security requirements.
- [x] Define development standards.
- [x] Establish the repository structure and ignore rules.

## Stage 2: Credential storage

- [x] Implement a Windows Credential Manager integration.
- [x] Add safe create, read, update, and delete operations.
- [x] Add automated tests using synthetic credentials.
- [ ] Verify that secrets never enter metadata files or logs.

## Stage 3: Credential management

- [x] Add credential listing and search.
- [x] Add categories.
- [x] Add credential creation, editing, and deletion.
- [x] Add confirmation and validation.

## Stage 4: Terminal interface

- [x] Implement the initial interactive terminal menu.
- [x] Add initial success and error messages.
- [x] Add initial input validation and cancellation paths.

## Stage 5: Keyboard automation

- [x] Implement initial foreground-window validation.
- [x] Implement keyboard input through supported Windows APIs.
- [x] Check foreground-window identity before and after password input.
- [x] Leave form submission to the user and reject control characters.
- [x] Document UIPI and protected-field limitations.

## Stage 6: Global shortcuts

- [x] Implement global shortcut registration.
- [x] Associate shortcuts with credentials.
- [x] Detect registration conflicts and invalid combinations.
- [x] Support shortcut assignment, replacement, and removal.
- [x] Release registrations when shortcut mode stops.

## Stage 7: Hardening and packaging

- [x] Cover rollback, stale assignments, index recovery and the installer with synthetic Pester fixtures.
- [x] Add PSScriptAnalyzer configuration and CI checks.
- [ ] Review secret lifetime and error handling.
- [x] Support installation, clean fast-forward updates and removal of the managed profile launcher.
- [x] Document installation, operation, and metadata recovery.
- [ ] Qualify foreground input interactively on ABNT2 and US layouts before a tagged release.

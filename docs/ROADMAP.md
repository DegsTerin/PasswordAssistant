# Roadmap

This roadmap is provisional. Each stage requires review before the next stage expands the application's capabilities.

## Stage 1: Project foundation

- [x] Define the initial architecture.
- [x] Define security requirements.
- [x] Define development standards.
- [x] Establish the repository structure and ignore rules.

## Stage 2: Credential storage

- [ ] Implement a Windows Credential Manager integration.
- [ ] Add safe create, read, update, and delete operations.
- [ ] Add automated tests using synthetic credentials.
- [ ] Verify that secrets never enter metadata files or logs.

## Stage 3: Credential management

- [ ] Add credential listing and search.
- [ ] Add categories.
- [ ] Add credential creation, editing, and deletion.
- [ ] Add confirmation and validation.

## Stage 4: Terminal interface

- [ ] Implement the interactive terminal menu.
- [ ] Add clear success and error messages.
- [ ] Add input validation and cancellation paths.

## Stage 5: Keyboard automation

- [ ] Evaluate and implement foreground-window validation.
- [ ] Implement keyboard input through supported Windows APIs.
- [ ] Cancel on focus changes.
- [ ] Send Enter only after successful password input.
- [ ] Document UIPI and protected-field limitations.

## Stage 6: Global shortcuts

- [ ] Implement global shortcut registration.
- [ ] Associate shortcuts with credentials.
- [ ] Detect conflicts and invalid combinations.
- [ ] Support enable, disable, edit, and remove operations.
- [ ] Release registrations during shutdown.

## Stage 7: Hardening and packaging

- [ ] Add broader Pester coverage.
- [ ] Add PSScriptAnalyzer checks.
- [ ] Review secret lifetime and error handling.
- [ ] Add installer and uninstall behaviour.
- [ ] Document installation, operation, and recovery.

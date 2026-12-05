# Development Guide

## Prerequisites

- Windows 10 or later.
- PowerShell 7.4 or later.
- Git.
- Pester 5 or later for tests.
- PSScriptAnalyzer for static analysis.

## Language and naming

All project content must use British English (en-GB), including source code, comments, documentation, tests, workflow files, user-facing messages, and commit messages.

Use approved PowerShell verbs for function names. Use descriptive names and keep functions focused on one responsibility.

## Quality requirements

- Use strict mode where compatible with the application design.
- Validate external input and configuration.
- Use structured error handling.
- Avoid global mutable state where practical.
- Keep operating-system interop behind dedicated module functions.
- Add Pester tests for new behaviour and regression fixes.
- Run PSScriptAnalyzer before submitting changes.
- Do not add dependencies without documenting the reason and maintenance impact.

## Security review

Every change that handles credentials, global shortcuts, or simulated keyboard input requires a security review. Tests must use synthetic data.

## Pull requests

Pull requests should explain the change, list validation performed, identify known limitations, and confirm that no secrets or personal data were added.

## Run tests and static analysis

Install the development tools:

```powershell
Install-Module -Name Pester -MinimumVersion 5.0.0 -Scope CurrentUser
Install-Module -Name PSScriptAnalyzer -Scope CurrentUser
```

Run the test suite and static analysis from the repository root:

```powershell
Invoke-Pester -Path ./tests -CI
Invoke-ScriptAnalyzer -Path ./src -Recurse -Settings ./PSScriptAnalyzerSettings.psd1 -EnableExit
```

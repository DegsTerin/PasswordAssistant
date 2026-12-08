# Testing

CI runs Pester 5.7.1 and PSScriptAnalyzer 1.24.0 on Windows with PowerShell 7.4 and the hosted stable version. Each job publishes its NUnit report. Use isolated test data and synthetic credentials. The standalone installer tests use a temporary Git origin and a fixture configurator. Profile configuration is tested separately against temporary profiles.

## Interactive Windows qualification

Record the commit from option 10, Windows and PowerShell versions, layout and pass/fail for each case. Use an ordinary, non-elevated terminal and two separate empty test windows. Use only a dedicated synthetic credential.

1. In option 6 keep the terminal focused, then repeat with a test editor focused. Confirm cancellation in the terminal and exact synthetic text in the editor.
2. In option 8 change focus before releasing the registered combination. Check both windows for unwanted text. Repeat at stable focus and verify the exact text.
3. While the listener is active, remove or reassign the shortcut in a second terminal. Confirm the old listener declines it. Queue several activations and press Escape in the terminal. Confirm input stops.
4. Repeat on US and Brazilian ABNT2 with Caps Lock on/off, upper/lowercase, directly supported accents and AltGr characters. Verify that holding either Windows key prevents entry. Check rejection of an unavailable character or a control character before any input. Clear the test field between runs.
5. Update the installed application from option 9. Compare its displayed commit to option 10 after restarting pwa. Confirm other PowerShell tabs remain usable.

Use synthetic test assertions for partial delivery since it cannot be induced reliably by changing desktop focus.

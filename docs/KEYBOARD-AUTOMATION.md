# Keyboard Automation

## Password input workflow

The manual terminal workflow (option 6) allows the user to select a credential and request password input. After any menu action, press Enter to repeat the selected action or Escape to return to the main menu. Credential-selection prompts also accept Escape to cancel the selection.

The application then:

1. Records the terminal window.
2. Asks the user to press Enter in the terminal and then switch to the intended password field.
3. Waits for the three-second countdown, then retrieves the password as a SecureString.
4. Captures the foreground window and its active keyboard layout.
5. In the same Windows Terminal window, permits input only when a different tab is selected and its terminal pane has focus. The original tab, tab headers, search boxes and unidentified targets are blocked. Other terminal hosts retain the window-level check.
6. Maps each password character to a virtual key and the required modifier keys for the target keyboard layout.
7. Sends key-down and key-up events through the Windows SendInput API.
8. Checks that the foreground window has not changed.

The application does not press Enter or submit the form. The user remains in control of the next action.

The password is not copied to the clipboard. The input sequence does not use Unicode packet events. It uses virtual-key events so that console applications can process the input as keyboard activity.

## Ubuntu / WSL in another Windows Terminal tab

Keep the assistant tab focused while starting option 6 or 8. For option 8, wait for the activation message, select the Ubuntu tab and focus the password prompt. Press the configured shortcut; password input starts on key-down, so you do not need to release the combination first. For option 6, switch tabs during the countdown. At a sudo prompt, typed characters normally remain invisible. Press Enter yourself to submit.

Windows UI Automation identifies the selected tab and its focused terminal pane. Setup briefly writes a random marker to the assistant console to verify which tab owns it. Matching tab titles are supported. If the assistant cannot verify its terminal, keep the tab focused and retry. A second Windows Terminal window also requires an identified destination tab and pane. Turn off Windows Terminal broadcast input before typing a password in a split tab. Stop the listener before moving its tab to another window, then reactivate it there.

## Keyboard layout support

Password characters must be directly available through the keyboard layout active in the target window. The application uses the target window's input locale to map characters to virtual keys and modifier states.

If a character cannot be mapped by that layout, the application cancels before sending any part of the password. It does not fall back to Unicode packet input because that input method is not handled consistently by console applications and terminal sessions.

The application also accounts for Caps Lock when mapping letters. For manual password input (option 6), release the Windows keys, Ctrl, Alt, and Shift before input begins. Global shortcut input (option 8) is different: it starts on the shortcut key-down event and sends key-up events for any Ctrl, Alt, or Shift keys that are still held before sending password characters. The Windows keys must still be released.

## Windows API

The implementation uses the Windows SendInput API with virtual-key events. It does not use the clipboard.

Password characters are read from SecureString into a short-lived unmanaged buffer. The buffer is zeroed and released in a finally block. The managed input arrays are cleared after use.

## Important limitations

- Windows does not provide an atomic operation that binds SendInput to a specific window handle. A foreground-window change can still occur between validation and input. The application checks the target before and after password input, but this cannot eliminate every focus-change race.
- If the target changes during password input, the application reports the focus change. Some or all of the password may already have reached the target application.
- Windows applies User Interface Privilege Isolation (UIPI) to processes that run at different integrity levels. A process that runs without elevation cannot reliably send simulated keyboard input to a target process that runs as administrator. Windows may block the SendInput events.
- This UIPI restriction affects both manual password input (option 6) and global-shortcut-triggered password input (option 8). For example, if PasswordAssistant runs in a normal PowerShell window and the target is an elevated PowerShell window, input may be blocked.
- To send input to an elevated target application, run PasswordAssistant as administrator too. This is required only for that use case. Do not run PasswordAssistant as administrator by default. For ordinary applications that run without elevation, run PasswordAssistant without elevation.
- Running PasswordAssistant as administrator does not guarantee input in every protected context. Secure desktops, protected fields, remote sessions, and application-specific security controls may still reject simulated input.
- Some keyboard layouts use dead keys, multi-character mappings, or input methods that do not map a password character to one virtual key. Those characters are not supported by this input method.
- The application does not inspect the target field or verify that the target is a password field.

Use this feature only when the intended application and input field are visible and ready. Do not use it on an untrusted or shared computer.

## Global shortcuts

1. Select **Configure a global shortcut** in the terminal menu.
2. Choose a credential.
3. When prompted, press the desired key combination. Ctrl, Alt, and Shift are all required. Use exactly one primary key: F1-F11, A-Z, or 0-9. Prefer F1-F11, then A-Z, then 0-9.
4. Check the detected combination before it is saved.
5. Press Backspace during capture to remove the current shortcut. Press Escape to cancel. During credential selection, press Escape to cancel.
6. Select **Activate global shortcuts**.
7. Focus the intended input field in the target application.
8. Press the configured shortcut. PasswordAssistant starts processing it when Windows reports the key-down event; it does not wait for the physical keys to be released. The listener records the active window when it receives the shortcut. In the assistant’s Windows Terminal window it also records the selected tab and focused pane, and checks both again before sending. A different window at the start of input cancels the operation. Immediately before input, PasswordAssistant sends key-up events for the Ctrl, Alt, and Shift modifiers that are still pressed. This prevents those modifiers from changing the password characters. Keep the Windows keys released. The primary shortcut key can remain physically pressed while password input starts.
9. Press Escape in the PasswordAssistant terminal to unregister shortcuts and return to the menu.

A global shortcut can be assigned to only one credential at a time. The listener is active only while shortcut mode is running. The terminal menu is paused during shortcut mode. Shortcuts saved by earlier versions that do not include all three modifiers must be configured again using Ctrl+Alt+Shift.

## Recommended shortcut combinations

There is no key combination that is guaranteed to be unused by every Windows application, Linux desktop environment, or other program. Applications can register their own shortcuts, and system shortcuts vary by operating system and desktop environment.

Prefer these combinations, in this order:

1. **Ctrl+Alt+Shift+F1 through Ctrl+Alt+Shift+F11.**
2. **Ctrl+Alt+Shift+A through Ctrl+Alt+Shift+Z.**
3. **Ctrl+Alt+Shift+0 through Ctrl+Alt+Shift+9.**

All three modifiers are mandatory. Using Ctrl+Alt+Shift reduces the chance of accidental activation. Function keys F1-F11 are the preferred starting point. The letter and number combinations are alternatives when those function-key combinations are already in use.

These are recommendations, not a guarantee that a combination is free on every computer. Check shortcuts used by Windows, the active terminal, desktop environments, and other applications. Test each combination before relying on it.

Avoid common system and application shortcuts, including:

- Alt+Tab and Alt+F4.
- Windows-key combinations.
- Ctrl+C, Ctrl+V, and Ctrl+X.
- Ctrl+Shift+Esc.
- Ctrl+Alt+Delete.
- Ctrl+Alt+F1 through Ctrl+Alt+F6, which are commonly used to switch virtual consoles in Linux environments.
- Ctrl+Alt+T, which is commonly used to open a terminal in Linux desktop environments.

PasswordAssistant registers its global shortcuts on the Windows computer where it runs. When you use SSH to access a Linux system, the shortcut is still handled by the local Windows system. The Linux system's desktop shortcuts do not register the PasswordAssistant hotkey, but shortcuts that are handled by the local Windows system or the active terminal application can still conflict.

If a combination is already registered by Windows or another application, registration may fail or the other application may receive the shortcut. Choose another combination in that case.

## Global shortcut changes and partial input

Activations queued for more than a second expire. The application checks for Escape between activations and before reading the password. It revalidates the saved assignment before reading the password. Reactivate shortcuts after changing an assignment in another session.

Control characters cannot be entered through keyboard automation. If Windows accepts only part of a sequence, check and clear the destination field before retrying. Use the interactive qualification steps in the [testing guide](../tests/README.md) for each keyboard layout.

Windows reserves F12 for debugging. Reassign any saved F12 shortcut with option 7. Option 10 identifies bindings that require attention.

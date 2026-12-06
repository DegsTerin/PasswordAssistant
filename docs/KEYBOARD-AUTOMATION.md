# Keyboard Automation

## Password input workflow

The terminal menu allows the user to select a credential and request password input.

The application then:

1. Retrieves the password from Windows Credential Manager as a SecureString.
2. Asks the user to switch to the intended application.
3. Waits for a three-second countdown.
4. Captures the foreground window and its active keyboard layout.
5. Cancels if the PasswordAssistant process is still the foreground process.
6. Maps each password character to a virtual key and the required modifier keys for the target keyboard layout.
7. Sends key-down and key-up events through the Windows SendInput API.
8. Checks that the foreground window has not changed.

The application does not press Enter or submit the form. The user remains in control of the next action.

The password is not copied to the clipboard. The input sequence does not use Unicode packet events. It uses virtual-key events so that console applications can process the input as keyboard activity.

## Keyboard layout support

Password characters must be directly available through the keyboard layout active in the target window. The application uses the target window's input locale to map characters to virtual keys and modifier states.

If a character cannot be mapped by that layout, the application cancels before sending any part of the password. It does not fall back to Unicode packet input because that input method is not handled consistently by console applications and terminal sessions.

The application also accounts for Caps Lock when mapping letters. Release Ctrl, Alt, and Shift before the countdown finishes. The application stops if a modifier key is still held when input begins.

## Windows API

The implementation uses the Windows SendInput API with virtual-key events. It does not use the clipboard.

Password characters are read from SecureString into a short-lived unmanaged buffer. The buffer is zeroed and released in a finally block. The managed input arrays are cleared after use.

## Important limitations

- Windows does not provide an atomic operation that binds SendInput to a specific window handle. A foreground-window change can still occur between validation and input. The application checks the target before and after password input, but this cannot eliminate every focus-change race.
- If the target changes during password input, the application reports the focus change. Some or all of the password may already have reached the target application.
- Windows applies User Interface Privilege Isolation (UIPI) to processes that run with different integrity levels. When PasswordAssistant runs without elevation and the target application runs as administrator, Windows can block the `SendInput` events. Password input and global-shortcut-triggered input may therefore fail in this situation.
- To send input to an elevated target application, run PasswordAssistant as administrator too. This is required only when the target application is elevated. Do not run PasswordAssistant as administrator by default. When both applications run without elevation, PasswordAssistant should also run without elevation.
- Running PasswordAssistant as administrator does not guarantee input will work in every protected context. Secure desktops, protected fields, remote sessions, and application-specific security controls may still reject simulated input.
- Secure desktops, protected fields, remote sessions, and application-specific security controls may reject simulated input.
- Some keyboard layouts use dead keys, multi-character mappings, or input methods that do not map a password character to one virtual key. Those characters are not supported by this input method.
- The application does not inspect the target field or verify that the target is a password field.

Use this feature only when the intended application and input field are visible and ready. Do not use it on an untrusted or shared computer.

## Global shortcuts

1. Select **Configure a global shortcut** in the terminal menu.
2. Choose a credential.
3. When prompted, press the desired key combination. Supported modifier keys are Ctrl, Alt, and Shift. Supported primary keys are A-Z, 0-9, and F1-F12.
4. Check the detected combination before it is saved.
5. Press Backspace during capture to remove the current shortcut. Press Escape to cancel.
6. Select **Activate global shortcuts**.
7. Focus the intended input field in the target application.
8. Press the configured shortcut. Password input starts after a three-second delay.
9. Press Escape in the PasswordAssistant terminal to unregister shortcuts and return to the menu.

A global shortcut can be assigned to only one credential at a time. The listener is active only while shortcut mode is running. The terminal menu is paused during shortcut mode.

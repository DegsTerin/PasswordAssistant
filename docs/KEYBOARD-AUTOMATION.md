# Keyboard Automation

## Current workflow

The terminal menu allows the user to select a credential and request password input.

The application then:

1. Retrieves the password from Windows Credential Manager as a SecureString.
2. Asks the user to switch to the intended application.
3. Waits for a three-second countdown.
4. Captures the foreground window.
5. Cancels if the terminal itself is still the foreground process.
6. Sends the password as Unicode keyboard input.
7. Checks that the foreground window has not changed.
8. Sends Enter only after the password input call reports success and the foreground window still matches.

The password is not copied to the clipboard.

## Windows API

The current implementation uses the Windows SendInput API. Password characters are converted from SecureString into a short-lived unmanaged buffer. The buffer is zeroed and released in a finally block. The managed input array is cleared after use.

## Important limitations

- Windows does not provide an atomic operation that binds SendInput to a specific window handle. A foreground-window change can still occur between validation and input. The application checks the target before and after password input, but this cannot eliminate every focus-change race.
- If the target changes after the password is sent, Enter is not sent. The password may already have reached the wrong application if focus changed during the SendInput call.
- UIPI can block input to an elevated application when PasswordAssistant is not elevated.
- Secure desktops, protected fields, remote sessions, and application-specific security controls may reject simulated input.
- The application does not inspect the target field or verify that the target is a password field.

Use this feature only when the intended application and input field are visible and ready. Do not use it on an untrusted or shared computer.

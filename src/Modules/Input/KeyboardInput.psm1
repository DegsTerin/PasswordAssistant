Set-StrictMode -Version Latest

$nativeSource = @'
using System;
using System.ComponentModel;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Security;
using System.Diagnostics;
using System.Threading;

namespace PasswordAssistant.Input
{
    // These messages are safe to display during password entry.
    public class PasswordInputException : InvalidOperationException
    {
        public PasswordInputException(string message) : base(message) {}
    }

    public sealed class PasswordFocusException : PasswordInputException
    {
        public PasswordFocusException(string message) : base(message) {}
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct KeyboardInput
    {
        public UInt16 VirtualKey;
        public UInt16 ScanCode;
        public UInt32 Flags;
        public UInt32 Time;
        public UIntPtr ExtraInfo;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct MouseInput
    {
        public Int32 X;
        public Int32 Y;
        public UInt32 MouseData;
        public UInt32 Flags;
        public UInt32 Time;
        public UIntPtr ExtraInfo;
    }

    [StructLayout(LayoutKind.Explicit)]
    internal struct InputUnion
    {
        [FieldOffset(0)]
        public KeyboardInput Keyboard;

        [FieldOffset(0)]
        public MouseInput Mouse;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct NativeInput
    {
        public UInt32 Type;
        public InputUnion Data;
    }

    public static class KeyboardAutomation
    {
        private const UInt32 InputKeyboard = 1;
        private const UInt32 KeyEventKeyUp = 0x0002;

        private const UInt16 VirtualKeyShift = 0x10;
        private const UInt16 VirtualKeyControl = 0x11;
        private const UInt16 VirtualKeyMenu = 0x12;
        private const UInt16 VirtualKeyRightMenu = 0xA5;
        private const UInt16 VirtualKeyCapital = 0x14;

        private const Int16 ShiftStateShift = 0x01;
        private const Int16 ShiftStateControl = 0x02;
        private const Int16 ShiftStateAlt = 0x04;

        [DllImport("user32.dll")]
        public static extern IntPtr GetForegroundWindow();

        [DllImport("kernel32.dll")]
        private static extern UInt32 GetCurrentProcessId();

        [DllImport("user32.dll", SetLastError = true)]
        private static extern UInt32 GetWindowThreadProcessId(IntPtr window, out UInt32 processId);

        [DllImport("user32.dll")]
        private static extern IntPtr GetKeyboardLayout(UInt32 threadId);

        [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "VkKeyScanExW", SetLastError = true)]
        private static extern Int16 VkKeyScanEx(Char character, IntPtr keyboardLayout);

        [DllImport("user32.dll")]
        private static extern Int16 GetKeyState(Int32 virtualKey);

        [DllImport("user32.dll")]
        private static extern Int16 GetAsyncKeyState(Int32 virtualKey);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern UInt32 SendInput(UInt32 inputCount, NativeInput[] inputs, Int32 inputSize);

        private static NativeInput CreateInput(UInt16 virtualKey, bool keyUp)
        {
            NativeInput input = new NativeInput();
            input.Type = InputKeyboard;
            input.Data.Keyboard = new KeyboardInput();
            input.Data.Keyboard.VirtualKey = virtualKey;
            input.Data.Keyboard.Flags = keyUp ? KeyEventKeyUp : 0;
            return input;
        }

        private static void AppendInput(
            NativeInput[] inputs,
            ref Int32 inputCount,
            UInt16 virtualKey,
            bool keyUp)
        {
            if (inputCount >= inputs.Length)
                throw new InvalidOperationException("The keyboard input sequence exceeded its allocated capacity.");

            inputs[inputCount++] = CreateInput(virtualKey, keyUp);
        }

        private static void AppendCharacter(
            NativeInput[] inputs,
            ref Int32 inputCount,
            Char character,
            IntPtr keyboardLayout,
            bool capsLockEnabled)
        {
            if (Char.IsControl(character))
                throw new PasswordInputException("Passwords containing control characters cannot be typed safely.");

            Int16 mapping = VkKeyScanEx(character, keyboardLayout);

            if (mapping == -1)
                throw new NotSupportedException("A password character cannot be produced by the active keyboard layout. No password input was sent.");

            UInt16 mappedValue = unchecked((UInt16)mapping);
            UInt16 virtualKey = (UInt16)(mappedValue & 0x00FF);
            Int16 shiftState = (Int16)((mappedValue >> 8) & 0x00FF);

            if ((shiftState & ~0x07) != 0)
                throw new NotSupportedException("The active keyboard layout requires an unsupported modifier state. No password input was sent.");

            if (capsLockEnabled && Char.IsLetter(character))
                shiftState ^= ShiftStateShift;

            UInt16[] modifiers = new UInt16[3];
            Int32 modifierCount = 0;

            bool requiresControl = (shiftState & ShiftStateControl) != 0;
            bool requiresAlt = (shiftState & ShiftStateAlt) != 0;

            if (requiresControl && requiresAlt)
            {
                modifiers[modifierCount++] = 0xA2; // Left Control
                modifiers[modifierCount++] = VirtualKeyRightMenu;
            }
            else
            {
                if (requiresControl)
                    modifiers[modifierCount++] = VirtualKeyControl;

                if (requiresAlt)
                    modifiers[modifierCount++] = VirtualKeyMenu;
            }

            if ((shiftState & ShiftStateShift) != 0)
                modifiers[modifierCount++] = VirtualKeyShift;

            for (Int32 index = 0; index < modifierCount; index++)
                AppendInput(inputs, ref inputCount, modifiers[index], false);

            AppendInput(inputs, ref inputCount, virtualKey, false);
            AppendInput(inputs, ref inputCount, virtualKey, true);

            for (Int32 index = modifierCount - 1; index >= 0; index--)
                AppendInput(inputs, ref inputCount, modifiers[index], true);

            Array.Clear(modifiers, 0, modifiers.Length);
        }

        private static void EnsureModifierKeysAreReleased()
        {
            UInt16[] modifierKeys = new UInt16[]
            {
                VirtualKeyShift,
                VirtualKeyControl,
                VirtualKeyMenu,
                0x5B, 0x5C // Windows keys
            };

            try
            {
                foreach (UInt16 virtualKey in modifierKeys)
                {
                    if ((GetAsyncKeyState(virtualKey) & 0x8000) != 0)
                        throw new InvalidOperationException("Release all modifier keys before password input begins.");
                }
            }
            finally
            {
                Array.Clear(modifierKeys, 0, modifierKeys.Length);
            }
        }

        private static bool AreHotkeyKeysPressed(UInt16 primaryKey)
        {
            UInt16[] hotkeyKeys = new UInt16[]
            {
                VirtualKeyShift,
                VirtualKeyControl,
                VirtualKeyMenu,
                primaryKey
            };

            try
            {
                foreach (UInt16 virtualKey in hotkeyKeys)
                {
                    if ((GetAsyncKeyState(virtualKey) & 0x8000) != 0)
                        return true;
                }

                return false;
            }
            finally
            {
                Array.Clear(hotkeyKeys, 0, hotkeyKeys.Length);
            }
        }

        public static void WaitForHotkeyKeysToBeReleased(UInt32 primaryVirtualKey)
        {
            if (primaryVirtualKey == 0 || primaryVirtualKey > UInt16.MaxValue)
                throw new ArgumentOutOfRangeException("primaryVirtualKey");

            const Int64 timeoutMilliseconds = 2000;
            const Int32 pollIntervalMilliseconds = 10;
            Stopwatch stopwatch = Stopwatch.StartNew();
            UInt16 primaryKey = (UInt16)primaryVirtualKey;

            while (AreHotkeyKeysPressed(primaryKey))
            {
                if (stopwatch.ElapsedMilliseconds >= timeoutMilliseconds)
                    throw new TimeoutException("The shortcut keys remained pressed. Release Ctrl, Alt, Shift, and the primary shortcut key, then try again.");

                Thread.Sleep(pollIntervalMilliseconds);
            }
        }

        private static void WrapShortcutModifiers(NativeInput[] inputs, ref int count)
        {
            if ((GetAsyncKeyState(0x5B) & 0x8000) != 0 || (GetAsyncKeyState(0x5C) & 0x8000) != 0)
                throw new PasswordInputException("Release the Windows key before using the shortcut.");

            var held = new List<ushort>(6);
            foreach (ushort key in new ushort[] { 0xA0, 0xA1, 0xA4, 0xA5, 0xA2, 0xA3 })
                if ((GetAsyncKeyState(key) & 0x8000) != 0) held.Add(key);

            // Submit modifier ups, the complete password, and matching downs in one
            // SendInput batch so the foreground application receives ordinary text.
            Array.Copy(inputs, 0, inputs, held.Count, count);
            count += held.Count;
            for (int i = 0; i < held.Count; i++)
            {
                ushort key = held[i];
                var up = CreateInput(key, true);
                var down = CreateInput(key, false);
                if (key == 0xA5 || key == 0xA3)
                {
                    up.Data.Keyboard.Flags |= 1;
                    down.Data.Keyboard.Flags |= 1;
                }
                inputs[i] = up;
                inputs[count + held.Count - 1 - i] = down;
            }
            count += held.Count;
        }

        private static void SendOrThrow(NativeInput[] inputs, Int32 inputCount)
        {
            UInt32 sent = SendInput(
                (UInt32)inputCount,
                inputs,
                Marshal.SizeOf(typeof(NativeInput)));

            CheckInputResult(sent, (UInt32)inputCount, Marshal.GetLastWin32Error());
        }

        public static void CheckInputResult(UInt32 sent, UInt32 inputCount, Int32 errorCode)
        {
            if (sent > 0 && sent < inputCount)
                throw new PasswordInputException("Some input was sent. Check and clear the target field before retrying.");

            if (sent != inputCount)
            {
                throw new Win32Exception(
                    errorCode,
                    "Windows did not accept the complete keyboard input sequence. Check the target application's security level and input restrictions.");
            }
        }

        public static void TypePassword(SecureString password)
        {
            TypePassword(password, IntPtr.Zero);
        }

        public static void TypePassword(SecureString password, IntPtr expectedWindow)
        {
            TypePassword(password, expectedWindow, null, null);
        }

        public static void CheckTab(string expected, string current)
        {
            if (String.IsNullOrEmpty(expected) || expected != current)
                throw new PasswordFocusException("The target terminal tab or pane changed or could not be identified. Password input cancelled.");
        }

        public static void TypePassword(SecureString password, IntPtr expectedWindow,
                                        Func<IntPtr, string> readTab, string expectedTab, bool hotkey = false)
        {
            if (password == null)
                throw new ArgumentNullException("password");

            if (password.Length == 0)
                throw new ArgumentException("The password cannot be empty.", "password");

            if (!hotkey) EnsureModifierKeysAreReleased();

            IntPtr targetWindow = GetForegroundWindow();

            if (targetWindow == IntPtr.Zero)
                throw new InvalidOperationException("There is no active target window.");

            if (expectedWindow != IntPtr.Zero && targetWindow != expectedWindow)
                throw new PasswordFocusException("The target window changed before password input.");

            UInt32 targetProcessId;
            UInt32 targetThreadId = GetWindowThreadProcessId(targetWindow, out targetProcessId);

            if (targetThreadId == 0 || targetProcessId == 0)
                throw new InvalidOperationException("The active target window could not be identified.");

            if (targetProcessId == GetCurrentProcessId())
                throw new PasswordFocusException("The PasswordAssistant terminal is still active. Switch to the target application before typing.");

            IntPtr keyboardLayout = GetKeyboardLayout(targetThreadId);

            if (keyboardLayout == IntPtr.Zero)
                throw new InvalidOperationException("The target keyboard layout could not be identified.");

            bool capsLockEnabled = (GetKeyState(VirtualKeyCapital) & 0x0001) != 0;
            IntPtr passwordPointer = IntPtr.Zero;
            NativeInput[] passwordInputs = null;
            Int32 passwordInputCount = 0;

            try
            {
                passwordPointer = Marshal.SecureStringToBSTR(password);
                Int32 maximumInputCount = checked(password.Length * 8 + 12);
                passwordInputs = new NativeInput[maximumInputCount];

                for (Int32 index = 0; index < password.Length; index++)
                {
                    Char character = (Char)Marshal.ReadInt16(passwordPointer, index * 2);
                    AppendCharacter(
                        passwordInputs,
                        ref passwordInputCount,
                        character,
                        keyboardLayout,
                        capsLockEnabled);
                }

                if (GetForegroundWindow() != targetWindow)
                    throw new PasswordFocusException("The target window changed before password input. Operation cancelled.");

                if (readTab != null) CheckTab(expectedTab, readTab(targetWindow));
                if (hotkey) WrapShortcutModifiers(passwordInputs, ref passwordInputCount);
                else EnsureModifierKeysAreReleased();
                if (GetForegroundWindow() != targetWindow)
                    throw new PasswordFocusException("The target window changed before password input.");
                SendOrThrow(passwordInputs, passwordInputCount);

                if (GetForegroundWindow() != targetWindow || (readTab != null && readTab(targetWindow) != expectedTab))
                    throw new PasswordFocusException("The target window or tab changed during password input. Some or all of the password may already have been typed.");
            }
            finally
            {
                if (passwordPointer != IntPtr.Zero)
                    Marshal.ZeroFreeBSTR(passwordPointer);

                if (passwordInputs != null)
                    Array.Clear(passwordInputs, 0, passwordInputs.Length);
            }
        }
    }
}
'@

if (-not ('PasswordAssistant.Input.KeyboardAutomation' -as [type])) {
    Add-Type -TypeDefinition $nativeSource -Language CSharp -ErrorAction Stop
}

function Wait-PAHotkeyKeysReleased {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateRange(1, 65535)]
        [uint32] $PrimaryVirtualKey
    )

    [PasswordAssistant.Input.KeyboardAutomation]::WaitForHotkeyKeysToBeReleased($PrimaryVirtualKey)
}

function Get-PAActiveWindow {
    [CmdletBinding()]
    param()

    $window = [PasswordAssistant.Input.KeyboardAutomation]::GetForegroundWindow()
    if ($window -eq [IntPtr]::Zero) {
        throw 'The active window could not be identified.'
    }

    $window
}

function Initialize-PAWindowsTerminalTabProvider {
    if ('PasswordAssistant.Input.WindowsTerminalTabs' -as [type]) { return }
    $desktop = foreach ($name in 'WindowsBase', 'UIAutomationTypes', 'UIAutomationClient') {
        [Reflection.Assembly]::Load($name).Location
    }
    $references = @(Get-ChildItem (Join-Path $PSHOME 'ref/*.dll') | Where-Object BaseName -ne 'WindowsBase' | Select-Object -ExpandProperty FullName)
    Add-Type -Path (Join-Path $PSScriptRoot 'WindowsTerminalTabs.cs') -ReferencedAssemblies ($references + $desktop) -ErrorAction Stop
}

function Get-PATerminalTabReader {
    [CmdletBinding()]
    param([IntPtr] $Window)
    if (-not $IsWindows) { return }
    try {
        Initialize-PAWindowsTerminalTabProvider
        $consoleReader = [PasswordAssistant.Input.WindowsTerminalTabs]::BindConsole($Window)
        if ($null -ne $consoleReader) { return $consoleReader }
        # Prove the selected tab belongs to our output stream, even if the user
        # switches tabs while activating shortcuts. Remove the transient marker.
        $marker = [guid]::NewGuid().ToString('N')
        try {
            [Console]::Write("`e[?1049h`e[2J`e[H$marker")
            foreach ($attempt in 1..4) {
                $reader = [PasswordAssistant.Input.WindowsTerminalTabs]::Bind($Window, $marker)
                if ($null -ne $reader) { return $reader }
                Start-Sleep -Milliseconds 50
            }
        }
        finally { [Console]::Write("`e[?1049l") }
    }
    catch { Write-Verbose 'Windows Terminal tab identification is unavailable.' }
    throw [PasswordAssistant.Input.PasswordFocusException]::new('Could not verify the assistant terminal. Keep its tab focused and try again.')
}

function Send-PAPassword {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Security.SecureString] $Password,

        [IntPtr] $TerminalWindow = [IntPtr]::Zero,

        [IntPtr] $ExpectedWindow,

        [Func[IntPtr,string]] $TabReader,

        [string] $ExpectedTab,
        [switch] $FromShortcut
    )

    $hasExpectedWindow = $PSBoundParameters.ContainsKey('ExpectedWindow')
    if ($hasExpectedWindow -and $ExpectedWindow -eq [IntPtr]::Zero) {
        throw [PasswordAssistant.Input.PasswordFocusException]::new('No active target window was identified when the shortcut was received.')
    }

    $targetWindow = [IntPtr]::Zero
    if ($TerminalWindow -ne [IntPtr]::Zero -or $hasExpectedWindow) {
        $targetWindow = Get-PAActiveWindow
        if ($targetWindow -eq $TerminalWindow -and $null -eq $TabReader) {
            throw [PasswordAssistant.Input.PasswordFocusException]::new('The PasswordAssistant terminal is still active. Try again and switch to the intended password field.')
        }
        if ($hasExpectedWindow -and $targetWindow -ne $ExpectedWindow) {
            throw [PasswordAssistant.Input.PasswordFocusException]::new('The target window changed after the shortcut was received. Password input cancelled.')
        }
    }

    if ($null -ne $TabReader) {
        $current = $TabReader.Invoke($targetWindow)
        if (-not $hasExpectedWindow) { $ExpectedTab = $current }
        [PasswordAssistant.Input.KeyboardAutomation]::CheckTab($ExpectedTab, $current)
        [PasswordAssistant.Input.KeyboardAutomation]::TypePassword($Password, $targetWindow, $TabReader, $ExpectedTab, $FromShortcut.IsPresent)
    }
    else { [PasswordAssistant.Input.KeyboardAutomation]::TypePassword($Password, $targetWindow, $null, $null, $FromShortcut.IsPresent) }
}

Export-ModuleMember -Function 'Get-PAActiveWindow', 'Get-PATerminalTabReader', 'Wait-PAHotkeyKeysReleased', 'Send-PAPassword'

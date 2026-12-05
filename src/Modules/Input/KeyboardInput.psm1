Set-StrictMode -Version Latest

$nativeSource = @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Security;

namespace PasswordAssistant.Input
{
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
        private const UInt32 KeyEventUnicode = 0x0004;
        private const UInt32 KeyEventKeyUp = 0x0002;
        private const UInt16 VirtualKeyReturn = 0x000D;

        [DllImport("user32.dll")]
        private static extern IntPtr GetForegroundWindow();

        [DllImport("kernel32.dll")]
        private static extern UInt32 GetCurrentProcessId();

        [DllImport("user32.dll", SetLastError = true)]
        private static extern UInt32 GetWindowThreadProcessId(IntPtr window, out UInt32 processId);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern UInt32 SendInput(UInt32 inputCount, NativeInput[] inputs, Int32 inputSize);

        private static NativeInput CreateInput(UInt16 scanCode, UInt32 flags)
        {
            NativeInput input = new NativeInput();
            input.Type = InputKeyboard;
            input.Data.Keyboard = new KeyboardInput();
            input.Data.Keyboard.ScanCode = scanCode;
            input.Data.Keyboard.Flags = flags;
            return input;
        }

        private static void SendOrThrow(NativeInput[] inputs)
        {
            UInt32 sent = SendInput((UInt32)inputs.Length, inputs, Marshal.SizeOf(typeof(NativeInput)));

            if (sent != inputs.Length)
                throw new Win32Exception(Marshal.GetLastWin32Error(), "Windows did not accept the complete keyboard input sequence.");
        }

        public static void TypePassword(SecureString password)
        {
            if (password == null)
                throw new ArgumentNullException("password");

            if (password.Length == 0)
                throw new ArgumentException("The password cannot be empty.", "password");

            IntPtr targetWindow = GetForegroundWindow();

            if (targetWindow == IntPtr.Zero)
                throw new InvalidOperationException("There is no active target window.");

            UInt32 targetProcessId;
            GetWindowThreadProcessId(targetWindow, out targetProcessId);

            if (targetProcessId == GetCurrentProcessId())
                throw new InvalidOperationException("The terminal window is still active. Switch to the target application before typing.");

            IntPtr passwordPointer = IntPtr.Zero;
            NativeInput[] passwordInputs = null;

            try
            {
                passwordPointer = Marshal.SecureStringToGlobalAllocUnicode(password);
                int inputCount = checked(password.Length * 2);
                passwordInputs = new NativeInput[inputCount];

                for (int index = 0; index < password.Length; index++)
                {
                    UInt16 character = (UInt16)Marshal.ReadInt16(passwordPointer, index * 2);
                    passwordInputs[index * 2] = CreateInput(character, KeyEventUnicode);
                    passwordInputs[index * 2 + 1] = CreateInput(character, KeyEventUnicode | KeyEventKeyUp);
                }

                if (GetForegroundWindow() != targetWindow)
                    throw new InvalidOperationException("The target window changed before password input. Operation cancelled.");

                SendOrThrow(passwordInputs);

                if (GetForegroundWindow() != targetWindow)
                    throw new InvalidOperationException("The target window changed after password input. Enter was not sent.");

                NativeInput[] enterInputs = new NativeInput[2];
                enterInputs[0] = CreateInput(VirtualKeyReturn, 0);
                enterInputs[1] = CreateInput(VirtualKeyReturn, KeyEventKeyUp);
                SendOrThrow(enterInputs);
            }
            finally
            {
                if (passwordPointer != IntPtr.Zero)
                    Marshal.ZeroFreeGlobalAllocUnicode(passwordPointer);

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

function Send-PAPassword {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Security.SecureString] $Password
    )

    [PasswordAssistant.Input.KeyboardAutomation]::TypePassword($Password)
}

Export-ModuleMember -Function 'Send-PAPassword'

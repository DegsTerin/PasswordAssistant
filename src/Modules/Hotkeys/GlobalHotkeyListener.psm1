Set-StrictMode -Version Latest

$nativeSource = @'
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Threading;

namespace PasswordAssistant.Hotkeys
{
    [StructLayout(LayoutKind.Sequential)]
    internal struct NativePoint
    {
        public Int32 X;
        public Int32 Y;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct NativeMessage
    {
        public IntPtr Window;
        public UInt32 Message;
        public UIntPtr WParam;
        public IntPtr LParam;
        public UInt32 Time;
        public NativePoint Point;
        public UInt32 Private;
    }

    public sealed class GlobalHotkeyListener : IDisposable
    {
        private const UInt32 HotkeyMessage = 0x0312;
        private const UInt32 QuitMessage = 0x0012;
        private const UInt32 PeekNoRemove = 0x0000;
        private const UInt32 ModifierNoRepeat = 0x4000;

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool RegisterHotKey(IntPtr window, Int32 id, UInt32 modifiers, UInt32 virtualKey);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool UnregisterHotKey(IntPtr window, Int32 id);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern Int32 GetMessage(out NativeMessage message, IntPtr window, UInt32 minimum, UInt32 maximum);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool PeekMessage(out NativeMessage message, IntPtr window, UInt32 minimum, UInt32 maximum, UInt32 remove);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool PostThreadMessage(UInt32 threadId, UInt32 message, UIntPtr wParam, IntPtr lParam);

        [DllImport("user32.dll")]
        private static extern IntPtr GetForegroundWindow();

        [DllImport("kernel32.dll")]
        private static extern UInt32 GetCurrentThreadId();

        private readonly Int32[] _ids;
        private readonly UInt32[] _modifiers;
        private readonly UInt32[] _keys;
        private readonly ConcurrentQueue<(Int32 Id, IntPtr Window)> _events = new ConcurrentQueue<(Int32 Id, IntPtr Window)>();
        private readonly ManualResetEventSlim _ready = new ManualResetEventSlim(false);
        private readonly Thread _thread;
        private UInt32 _threadId;
        private Exception _startupError;
        private bool _disposed;

        public GlobalHotkeyListener(Int32[] ids, UInt32[] modifiers, UInt32[] keys)
        {
            if (ids == null || modifiers == null || keys == null ||
                ids.Length == 0 || ids.Length != modifiers.Length || ids.Length != keys.Length)
                throw new ArgumentException("Hotkey registration data is invalid.");

            _ids = (Int32[])ids.Clone();
            _modifiers = (UInt32[])modifiers.Clone();
            _keys = (UInt32[])keys.Clone();

            _thread = new Thread(MessageLoop);
            _thread.IsBackground = true;
            _thread.Name = "PasswordAssistant.GlobalHotkeys";
            _thread.Start();

            if (!_ready.Wait(5000))
            {
                Dispose();
                throw new TimeoutException("The global shortcut listener did not start.");
            }

            if (_startupError != null)
            {
                Dispose();
                throw _startupError;
            }
        }

        private void MessageLoop()
        {
            _threadId = GetCurrentThreadId();
            NativeMessage message;
            PeekMessage(out message, IntPtr.Zero, 0, 0, PeekNoRemove);

            List<Int32> registered = new List<Int32>();

            try
            {
                for (int index = 0; index < _ids.Length; index++)
                {
                    if (!RegisterHotKey(IntPtr.Zero, _ids[index], _modifiers[index] | ModifierNoRepeat, _keys[index]))
                        throw new Win32Exception(Marshal.GetLastWin32Error(), "A global keyboard shortcut is already in use or could not be registered.");

                    registered.Add(_ids[index]);
                }
            }
            catch (Exception error)
            {
                _startupError = error;

                foreach (Int32 id in registered)
                    UnregisterHotKey(IntPtr.Zero, id);

                _ready.Set();
                return;
            }

            _ready.Set();

            try
            {
                Int32 result;
                while ((result = GetMessage(out message, IntPtr.Zero, 0, 0)) > 0)
                {
                    if (message.Message == HotkeyMessage)
                        _events.Enqueue((unchecked((Int32)message.WParam.ToUInt32()), GetForegroundWindow()));
                }

                if (result == -1)
                    _startupError = new Win32Exception(Marshal.GetLastWin32Error(), "The global shortcut message loop failed.");
            }
            finally
            {
                foreach (Int32 id in registered)
                    UnregisterHotKey(IntPtr.Zero, id);
            }
        }

        public bool TryDequeue(out Int32 id)
        {
            return TryDequeue(out id, out _);
        }

        public bool TryDequeue(out Int32 id, out IntPtr window)
        {
            bool available = _events.TryDequeue(out var activation);
            id = activation.Id;
            window = activation.Window;
            return available;
        }

        public void Dispose()
        {
            if (_disposed)
                return;

            _disposed = true;

            if (_threadId != 0 && _thread.IsAlive)
                PostThreadMessage(_threadId, QuitMessage, UIntPtr.Zero, IntPtr.Zero);

            if (_thread.IsAlive)
                _thread.Join(3000);

            _ready.Dispose();
        }
    }
}
'@

if (-not ('PasswordAssistant.Hotkeys.GlobalHotkeyListener' -as [type])) {
    Add-Type -TypeDefinition $nativeSource -Language CSharp -ErrorAction Stop
}

function Start-PAGlobalHotkeyListener {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)]
        [int[]] $Ids,

        [Parameter(Mandatory)]
        [uint32[]] $Modifiers,

        [Parameter(Mandatory)]
        [uint32[]] $VirtualKeys
    )

    if ($PSCmdlet.ShouldProcess('Windows desktop', 'Register global keyboard shortcuts')) {
        [PasswordAssistant.Hotkeys.GlobalHotkeyListener]::new($Ids, $Modifiers, $VirtualKeys)
    }
}

Export-ModuleMember -Function 'Start-PAGlobalHotkeyListener'

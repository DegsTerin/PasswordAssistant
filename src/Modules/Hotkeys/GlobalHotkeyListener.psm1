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
        private const UInt32 RemoveMessage = 0x0001;
        private const UInt32 ModifierNoRepeat = 0x4000;

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool RegisterHotKey(IntPtr window, Int32 id, UInt32 modifiers, UInt32 virtualKey);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool UnregisterHotKey(IntPtr window, Int32 id);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool PeekMessage(out NativeMessage message, IntPtr window, UInt32 minimum, UInt32 maximum, UInt32 remove);

        [DllImport("user32.dll")]
        private static extern IntPtr GetForegroundWindow();

        private readonly Int32[] _ids;
        private readonly UInt32[] _modifiers;
        private readonly UInt32[] _keys;
        private readonly ConcurrentQueue<(Int32 Id, IntPtr Window, string Tab, UInt32 Time)> _events = new ConcurrentQueue<(Int32 Id, IntPtr Window, string Tab, UInt32 Time)>();
        private readonly ManualResetEventSlim _ready = new ManualResetEventSlim(false);
        private readonly Thread _thread;
        private readonly ManualResetEventSlim _stop = new ManualResetEventSlim(false);
        private volatile Exception _startupError;
        private readonly Func<IntPtr,string> _readTab;
        private bool _disposed;

        public GlobalHotkeyListener(Int32[] ids, UInt32[] modifiers, UInt32[] keys, Func<IntPtr,string> readTab = null)
        {
            _readTab = readTab;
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
            List<Int32> registered = new List<Int32>();
            try
            {
                for (int index = 0; index < _ids.Length; index++)
                {
                    if (!RegisterHotKey(IntPtr.Zero, _ids[index], _modifiers[index] | ModifierNoRepeat, _keys[index]))
                    {
                        string key = ((ConsoleKey)_keys[index]).ToString();
                        throw new Win32Exception(Marshal.GetLastWin32Error(), "Could not register Ctrl+Alt+Shift+" + key + ". Choose another combination.");
                    }
                    registered.Add(_ids[index]);
                }
                _ready.Set();
                while (!_stop.IsSet)
                {
                    NativeMessage message;
                    if (!PeekMessage(out message, IntPtr.Zero, 0, 0, RemoveMessage))
                    {
                        _stop.Wait(10);
                        continue;
                    }
                    if (message.Message == QuitMessage) break;
                    if (message.Message == HotkeyMessage && !HasExpired(message.Time))
                    {
                        var window = GetForegroundWindow();
                        _events.Enqueue((unchecked((Int32)message.WParam.ToUInt32()), window, _readTab?.Invoke(window), message.Time));
                    }
                }
            }
            catch (Exception error)
            {
                _startupError = error;
            }
            finally
            {
                foreach (Int32 id in registered)
                    UnregisterHotKey(IntPtr.Zero, id);
                _ready.Set();
            }
        }

        private static bool HasExpired(UInt32 time)
        {
            return unchecked((UInt32)Environment.TickCount - time) > 1000;
        }

        public bool TryDequeue(out Int32 id)
        {
            return TryDequeue(out id, out _);
        }

        public bool TryDequeue(out Int32 id, out IntPtr window)
        {
            return TryDequeue(out id, out window, out _);
        }

        public bool TryDequeue(out Int32 id, out IntPtr window, out string tab)
        {
            if (_startupError != null) throw _startupError;
            if (!_thread.IsAlive && !_disposed)
                throw new InvalidOperationException("The shortcut listener stopped. Activate shortcuts again.");
            while (_events.TryDequeue(out var activation))
            {
                if (HasExpired(activation.Time)) continue;
                tab = activation.Tab;
                id = activation.Id;
                window = activation.Window;
                return true;
            }
            tab = null;
            id = 0;
            window = IntPtr.Zero;
            return false;
        }

        public void Dispose()
        {
            if (_disposed)
                return;

            _stop.Set();
            if (!_thread.Join(3000))
                throw new TimeoutException("The shortcut listener did not stop in time.");
            _disposed = true;
            _events.Clear();
            _stop.Dispose();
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
        [uint32[]] $VirtualKeys,

        [Func[IntPtr,string]] $TabReader
    )

    if ($PSCmdlet.ShouldProcess('Windows desktop', 'Register global keyboard shortcuts')) {
        [PasswordAssistant.Hotkeys.GlobalHotkeyListener]::new($Ids, $Modifiers, $VirtualKeys, $TabReader)
    }
}

Export-ModuleMember -Function 'Start-PAGlobalHotkeyListener'

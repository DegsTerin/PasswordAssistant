using System;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Automation;

namespace PasswordAssistant.Input
{
    public static class WindowsTerminalTabs
    {
        [DllImport("user32.dll")]
        private static extern IntPtr GetForegroundWindow();

        private static readonly Condition TabItem = new PropertyCondition(
            AutomationElement.ControlTypeProperty, ControlType.TabItem);

        // A focus token includes the selected tab and its focused terminal pane.
        // Never use the title: different profiles and tabs can have identical names.
        private static string Snapshot(IntPtr window, string origin, string marker, out string selected)
        {
            selected = null;
            if (window == IntPtr.Zero || GetForegroundWindow() != window) return null;
            try
            {
                var root = AutomationElement.FromHandle(window);
                if (root.Current.ClassName != "CASCADIA_HOSTING_WINDOW_CLASS") return null;
                var focus = AutomationElement.FocusedElement;
                if (focus == null || focus.Current.ClassName != "TermControl" ||
                    focus.Current.ProcessId != root.Current.ProcessId) return null;

                // Multiple Terminal windows can share a process. Prove ancestry as well.
                var parent = focus;
                while (parent != null && !Automation.Compare(parent, root))
                    parent = TreeWalker.RawViewWalker.GetParent(parent);
                if (parent == null) return null;

                bool foundOrigin = false;
                foreach (AutomationElement tab in root.FindAll(TreeScope.Descendants, TabItem))
                {
                    var id = string.Join(".", tab.GetRuntimeId());
                    if (id.Length == 0) return null;
                    if (id == origin) foundOrigin = true;
                    if (tab.TryGetCurrentPattern(SelectionItemPattern.Pattern, out var pattern) &&
                        ((SelectionItemPattern)pattern).Current.IsSelected)
                    {
                        if (selected != null) return null;
                        selected = id;
                    }
                }
                if (selected == null || (origin != null && (!foundOrigin || selected == origin))) return null;

                if (marker != null)
                {
                    if (!focus.TryGetCurrentPattern(TextPattern.Pattern, out var text)) return null;
                    bool found = false;
                    // The challenge is placed at the start of the alternate screen.
                    // Some Terminal providers return a range even for an absent FindText
                    // query. Verify the actual bounded text instead of trusting a hit.
                    foreach (var range in ((TextPattern)text).GetVisibleRanges())
                        if (String.Equals(range.GetText(marker.Length), marker, StringComparison.Ordinal))
                        {
                            found = true;
                            break;
                        }
                    if (!found) return null;
                }

                var pane = string.Join(".", focus.GetRuntimeId());
                if (pane.Length == 0 || GetForegroundWindow() != window ||
                    !Automation.Compare(focus, AutomationElement.FocusedElement)) return null;
                return selected + "/" + pane;
            }
            // A provider can disappear on tab close, reload, focus change or process exit.
            catch (Exception) { return null; }
        }

        private static string ReadTarget(IntPtr host, string origin, IntPtr candidate)
        {
            if (candidate == host) return Snapshot(host, origin, null, out _);
            if (candidate == IntPtr.Zero || GetForegroundWindow() != candidate) return null;
            // If the assistant tab was moved, its new window must never be treated
            // as an unrelated application. Require the original tab to still exist.
            try
            {
                var root = AutomationElement.FromHandle(host);
                foreach (AutomationElement tab in root.FindAll(TreeScope.Descendants, TabItem))
                    if (string.Join(".", tab.GetRuntimeId()) == origin)
                    {
                        return ExternalTarget(candidate);
                    }
            }
            catch (Exception) { }
            return null;
        }

        private static string ExternalTarget(IntPtr candidate)
        {
            if (candidate == IntPtr.Zero || GetForegroundWindow() != candidate) return null;
            try
            {
                var destination = AutomationElement.FromHandle(candidate);
                if (destination.Current.ClassName == "CASCADIA_HOSTING_WINDOW_CLASS")
                    return Snapshot(candidate, null, null, out _);
                return GetForegroundWindow() == candidate ? "external-window" : null;
            }
            catch (Exception) { return null; }
        }

        [DllImport("kernel32.dll")]
        private static extern IntPtr GetConsoleWindow();

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern int GetClassName(IntPtr window, StringBuilder name, int capacity);

        public static Func<IntPtr, string> BindConsole(IntPtr window)
        {
            if (window == IntPtr.Zero || GetConsoleWindow() != window || GetForegroundWindow() != window) return null;
            var className = new StringBuilder(64);
            if (GetClassName(window, className, className.Capacity) == 0 || className.ToString() != "ConsoleWindowClass") return null;
            return candidate => candidate == window ? null : ExternalTarget(candidate);
        }

        public static Func<IntPtr, string> Bind(IntPtr window, string marker)
        {
            if (string.IsNullOrEmpty(marker)) return null;
            if (Snapshot(window, null, marker, out var origin) == null) return null;
            return candidate => ReadTarget(window, origin, candidate);
        }
    }
}

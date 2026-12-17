function Start-CleanmgrWindowKeepAlive {
    <#
    .SYNOPSIS
        Startet einen Hintergrund-Impulsgeber fuer das cleanmgr-Fenster.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. cleanmgr /sagerun bleibt auf
        Windows 10/11 bekanntlich am Fortschrittsfenster haengen, bis das
        Fenster neu gezeichnet oder die Maus bewegt wird; ohne sichtbares
        Fenster (versteckter Schrittprozess) kann das bis zum Watchdog-Timeout
        dauern. Ein .NET-Timer sendet deshalb waehrend des cleanmgr-Laufs
        regelmaessig WM_MOUSEMOVE und stoesst per RedrawWindow ein
        Neuzeichnen aller Top-Level-Fenster von cleanmgr an. Das ist eine
        bestmoegliche Abhilfe; bleibt cleanmgr aus einem anderen Grund
        haengen, greift weiterhin der Watchdog.

        Die Funktion kompiliert den kleinen Win32-Helfer einmal pro Prozess
        und liefert ein Objekt fuer Stop-CleanmgrWindowKeepAlive.

    .PARAMETER ProcessName
        Prozessname ohne .exe, Standard cleanmgr.

    .PARAMETER IntervalMilliseconds
        Abstand zwischen zwei Impulsen; mindestens 250 ms, Standard 2000 ms.

    .EXAMPLE
        $keepAlive = Start-CleanmgrWindowKeepAlive
        # ... cleanmgr ausfuehren ...
        $summary = Stop-CleanmgrWindowKeepAlive -KeepAlive $keepAlive

    .OUTPUTS
        PSCustomObject mit Refresher, ProcessName und IntervalMilliseconds.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Interner Timer-Helfer; die aufrufende Wartungsfunktion prueft ShouldProcess.')]
    param(
        [string]$ProcessName = 'cleanmgr',

        [int]$IntervalMilliseconds = 2000
    )

    $typeName = 'WinMaintenance.CleanmgrWindowRefresher'
    if ($null -eq ($typeName -as [type])) {
        $typeDefinition = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;

namespace WinMaintenance
{
    public sealed class CleanmgrWindowRefresher
    {
        private readonly string processName;
        private readonly int intervalMilliseconds;
        private Timer timer;
        private int stopped;
        private int impulseCount;
        private int windowTouchCount;
        private int lastWindowCount;
        private string lastError = string.Empty;

        [DllImport("user32.dll")]
        private static extern bool EnumWindows(EnumWindowsProc callback, IntPtr lParam);

        private delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

        [DllImport("user32.dll")]
        private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);

        [DllImport("user32.dll")]
        private static extern bool RedrawWindow(IntPtr hWnd, IntPtr lprcUpdate, IntPtr hrgnUpdate, uint flags);

        [DllImport("user32.dll")]
        private static extern bool PostMessage(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);

        [DllImport("user32.dll")]
        private static extern bool GetClientRect(IntPtr hWnd, out RECT rect);

        [StructLayout(LayoutKind.Sequential)]
        private struct RECT
        {
            public int Left;
            public int Top;
            public int Right;
            public int Bottom;
        }

        public CleanmgrWindowRefresher(string processName, int intervalMilliseconds)
        {
            this.processName = string.IsNullOrEmpty(processName) ? "cleanmgr" : processName;
            this.intervalMilliseconds = intervalMilliseconds < 250 ? 250 : intervalMilliseconds;
        }

        public int ImpulseCount
        {
            get { return Volatile.Read(ref this.impulseCount); }
        }

        public int WindowTouchCount
        {
            get { return Volatile.Read(ref this.windowTouchCount); }
        }

        public int LastWindowCount
        {
            get { return Volatile.Read(ref this.lastWindowCount); }
        }

        public string LastError
        {
            get { return this.lastError; }
        }

        public void Start()
        {
            if (this.timer != null)
            {
                return;
            }
            this.timer = new Timer(new TimerCallback(this.OnTick), null, this.intervalMilliseconds, this.intervalMilliseconds);
        }

        public void Stop()
        {
            if (Interlocked.Exchange(ref this.stopped, 1) == 0)
            {
                Timer current = this.timer;
                if (current != null)
                {
                    current.Dispose();
                }
            }
        }

        private void OnTick(object state)
        {
            if (Volatile.Read(ref this.stopped) != 0)
            {
                return;
            }
            try
            {
                this.RefreshOnce();
            }
            catch (Exception ex)
            {
                if (string.IsNullOrEmpty(this.lastError))
                {
                    this.lastError = ex.Message;
                }
            }
        }

        public int RefreshOnce()
        {
            HashSet<int> processIds = new HashSet<int>();
            foreach (Process process in Process.GetProcessesByName(this.processName))
            {
                try
                {
                    processIds.Add(process.Id);
                }
                finally
                {
                    process.Dispose();
                }
            }
            if (processIds.Count == 0)
            {
                return 0;
            }

            int touched = 0;
            EnumWindowsProc callback = delegate(IntPtr hWnd, IntPtr lParam)
            {
                uint windowProcessId;
                GetWindowThreadProcessId(hWnd, out windowProcessId);
                if (!processIds.Contains((int)windowProcessId))
                {
                    return true;
                }

                // RDW_INVALIDATE | RDW_ERASE | RDW_ALLCHILDREN | RDW_UPDATENOW | RDW_FRAME
                RedrawWindow(hWnd, IntPtr.Zero, IntPtr.Zero, 0x0585);

                RECT rect;
                if (GetClientRect(hWnd, out rect))
                {
                    int x = (rect.Right - rect.Left) / 2;
                    int y = (rect.Bottom - rect.Top) / 2;
                    IntPtr lParamValue = (IntPtr)((y << 16) | (x & 0xFFFF));
                    PostMessage(hWnd, 0x0200, IntPtr.Zero, lParamValue); // WM_MOUSEMOVE
                }
                touched++;
                return true;
            };

            EnumWindows(callback, IntPtr.Zero);
            if (touched > 0)
            {
                Interlocked.Increment(ref this.impulseCount);
                Interlocked.Add(ref this.windowTouchCount, touched);
            }
            Volatile.Write(ref this.lastWindowCount, touched);
            return touched;
        }
    }
}
'@
        try {
            Add-Type -TypeDefinition $typeDefinition -Language CSharp -ErrorAction Stop
        }
        catch {
            # Parallele Pester-Runspaces koennen denselben Typ gleichzeitig
            # anlegen; entscheidend ist, dass er danach verfuegbar ist.
            if ($null -eq ($typeName -as [type])) {
                throw
            }
        }
    }

    $refresher = New-Object -TypeName $typeName -ArgumentList @($ProcessName, $IntervalMilliseconds)
    $refresher.Start()

    [pscustomobject]@{
        Refresher = $refresher
        ProcessName = $ProcessName
        IntervalMilliseconds = $IntervalMilliseconds
    }
}

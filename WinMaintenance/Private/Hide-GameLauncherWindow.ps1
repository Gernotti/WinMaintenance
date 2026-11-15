function Hide-GameLauncherWindow {
    <#
    .SYNOPSIS
        Blendet die Fenster laufender Spiel-Launcher aus.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Zaehlt die sichtbaren
        Hauptfenster der genannten Prozesse auf und blendet sie mit
        ShowWindow(SW_HIDE) aus. Ubisoft Connect zeigt trotz
        'UbisoftConnect.exe -uplay_silent' kurz ein Fenster; waehrend der
        Wartezeit im Sekundentakt aufgerufen bleibt es unsichtbar.

        Auftretende Fehler (z. B. ein Fenster, das im selben Moment
        verschwindet) werden nur als Verbose-Meldung behandelt: Die
        Ausblendung ist eine Kosmetik-Hilfe und darf die Wartung nicht
        aufhalten.

    .PARAMETER ProcessName
        Prozessnamen, deren Fenster ausgeblendet werden.

    .EXAMPLE
        Hide-GameLauncherWindow -ProcessName 'UbisoftConnect', 'upc'

    .OUTPUTS
        Int32. Anzahl der ausgeblendeten Fenster.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$ProcessName
    )

    $processIds = @(Get-Process -Name $ProcessName -ErrorAction SilentlyContinue |
            ForEach-Object { [uint32]$_.Id })
    if ($processIds.Count -eq 0) { return 0 }

    if ($null -eq ('WinMaintenance.NativeWindow' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace WinMaintenance
{
    public static class NativeWindow
    {
        private delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

        [DllImport("user32.dll")]
        private static extern bool EnumWindows(EnumWindowsProc callback, IntPtr lParam);

        [DllImport("user32.dll")]
        private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);

        [DllImport("user32.dll")]
        private static extern bool IsWindowVisible(IntPtr hWnd);

        [DllImport("user32.dll")]
        private static extern bool ShowWindow(IntPtr hWnd, int command);

        public static int Hide(uint[] processIds)
        {
            HashSet<uint> targets = new HashSet<uint>(processIds);
            int hidden = 0;
            EnumWindows(delegate(IntPtr hWnd, IntPtr lParam)
            {
                uint processId;
                GetWindowThreadProcessId(hWnd, out processId);
                if (targets.Contains(processId) && IsWindowVisible(hWnd))
                {
                    // SW_HIDE = 0; der Rueckgabewert nennt die vorherige Sichtbarkeit.
                    if (ShowWindow(hWnd, 0))
                    {
                        hidden++;
                    }
                }
                return true;
            }, IntPtr.Zero);
            return hidden;
        }
    }
}
'@
    }

    try {
        return [int][WinMaintenance.NativeWindow]::Hide([uint32[]]$processIds)
    }
    catch {
        Write-Verbose "Fenster der Launcher nicht ausblendbar: $($_.Exception.Message)"
        return 0
    }
}

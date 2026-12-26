function Set-MaintenanceProgressHostColor {
    <#
    .SYNOPSIS
        Faerbt die klassische Fortschrittsanzeige und stellt die Farben wieder her.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. In der klassischen Fortschritts-
        anzeige (Windows PowerShell 5.1 und PowerShell 7 mit Ansicht Classic)
        faerbt Write-Progress die gesamte Fortschrittsflaeche ueber
        $Host.PrivateData.ProgressForegroundColor und
        ProgressBackgroundColor einheitlich. Rot wird weiss auf rot, Orange
        schwarz auf Dunkelgelb dargestellt. Weil die Farbtabelle der
        Windows-PowerShell-Konsole den Eintrag DarkYellow (Index 6) auf
        manchen Rechnern nahezu weiss darstellt, wird dieser Paletteneintrag
        fuer Orange zusaetzlich temporaer auf ein echtes Orange gesetzt und
        bei Rot/None wieder exakt aus der gespeicherten Originalfarbe
        hergestellt. Nicht-Konsolenhosts und Tests mit eigenem PrivateData
        bleiben bei den Host-Farben. Die Originalfarben werden beim ersten
        Eingriff im Fortschrittszustand gespeichert und bei 'None' exakt
        wiederhergestellt.

    .PARAMETER State
        Fortschrittszustand ($script:ProgressState) mit den gespeicherten
        Originalfarben.

    .PARAMETER Color
        None (Originalfarben), Red oder Orange.

    .PARAMETER PrivateData
        Optionales Host-Objekt mit ProgressForegroundColor und
        ProgressBackgroundColor; fuer Tests. Ohne Angabe $Host.PrivateData.

    .EXAMPLE
        Set-MaintenanceProgressHostColor -State $script:ProgressState -Color 'Red'
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Aendert nur die Hostdarstellung der Fortschrittsanzeige im laufenden Prozess; keine Systemaenderung.')]
    [CmdletBinding()]
    param(
        $State = $null,

        [ValidateSet('None', 'Red', 'Orange')]
        [string]$Color = 'None',

        $PrivateData = $null
    )

    if ($null -eq $State) { return }

    foreach ($propertyName in @('ClassicHostColorsSaved', 'OriginalProgressForegroundColor', 'OriginalProgressBackgroundColor', 'ClassicConsolePaletteSaved', 'OriginalConsolePaletteColor6')) {
        if ($null -eq $State.PSObject.Properties[$propertyName]) {
            $defaultValue = if ($propertyName -in @('ClassicHostColorsSaved', 'ClassicConsolePaletteSaved')) { $false } else { $null }
            $State | Add-Member -NotePropertyName $propertyName -NotePropertyValue $defaultValue
        }
    }

    $useConsolePalette = -not $PSBoundParameters.ContainsKey('PrivateData')

    if ($null -eq $PrivateData) {
        try {
            $PrivateData = $Host.PrivateData
        }
        catch {
            Write-Verbose "Host-PrivateData nicht verfuegbar: $($_.Exception.Message)"
            return
        }
    }
    if ($null -eq $PrivateData) { return }
    if ($null -eq $PrivateData.PSObject.Properties['ProgressForegroundColor'] -or
        $null -eq $PrivateData.PSObject.Properties['ProgressBackgroundColor']) {
        return
    }

    try {
        # Klassische PS5-Konsole: DarkYellow (Index 6) kann in der
        # Konsolen-Farbtabelle nahezu weiss sein. Fuer Orange den
        # Paletteneintrag 6 voruebergehend auf das PS7-Orange (255,135,0)
        # setzen und bei Rot/None aus dem gespeicherten Original
        # wiederherstellen. Andere Hosts und Test-Doubles nutzen nur die
        # Host-Farben.
        if ($useConsolePalette) {
            try {
                if ($Color -ne 'Orange' -and $State.ClassicConsolePaletteSaved) {
                    $originalPalette = $State.OriginalConsolePaletteColor6
                    if ($null -ne $originalPalette -and @($originalPalette).Count -ge 3) {
                        $null = [WinMaintenanceConsolePalette]::RestoreColor(
                            6, [int]$originalPalette[0], [int]$originalPalette[1], [int]$originalPalette[2])
                    }
                    $State.ClassicConsolePaletteSaved = $false
                    $State.OriginalConsolePaletteColor6 = $null
                }
                elseif ($Color -eq 'Orange' -and -not $State.ClassicConsolePaletteSaved) {
                    if (-not ('WinMaintenanceConsolePalette' -as [type])) {
                        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class WinMaintenanceConsolePalette {
    [StructLayout(LayoutKind.Sequential)] struct COORD { public short X, Y; }
    [StructLayout(LayoutKind.Sequential)] struct SMALL_RECT { public short L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)] struct COLORREF { public byte R, G, B, Pad; }
    [StructLayout(LayoutKind.Sequential)] struct CSBIEX {
        public uint cbSize;
        public COORD Size; public COORD Cursor; public ushort Attr;
        public SMALL_RECT Win; public COORD Max;
        public ushort PopupAttr; public int Fullscreen;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 16)] public COLORREF[] ColorTable;
    }
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern SafeFileHandle CreateFile(string n, uint a, uint s, IntPtr sa, uint c, uint f, IntPtr t);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool GetConsoleScreenBufferInfoEx(SafeFileHandle h, ref CSBIEX i);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool SetConsoleScreenBufferInfoEx(SafeFileHandle h, ref CSBIEX i);
    public static int[] SetColor(int index, int red, int green, int blue) {
        if (index < 0 || index > 15) { return null; }
        using (SafeFileHandle h = CreateFile("CONOUT$", 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
            if (h.IsInvalid) { return null; }
            CSBIEX info = new CSBIEX();
            info.cbSize = (uint)Marshal.SizeOf(typeof(CSBIEX));
            info.ColorTable = new COLORREF[16];
            if (!GetConsoleScreenBufferInfoEx(h, ref info)) { return null; }
            int[] old = new int[] { info.ColorTable[index].R, info.ColorTable[index].G, info.ColorTable[index].B };
            info.ColorTable[index].R = (byte)red;
            info.ColorTable[index].G = (byte)green;
            info.ColorTable[index].B = (byte)blue;
            if (!SetConsoleScreenBufferInfoEx(h, ref info)) { return null; }
            return old;
        }
    }
    public static bool RestoreColor(int index, int red, int green, int blue) {
        if (index < 0 || index > 15) { return false; }
        using (SafeFileHandle h = CreateFile("CONOUT$", 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
            if (h.IsInvalid) { return false; }
            CSBIEX info = new CSBIEX();
            info.cbSize = (uint)Marshal.SizeOf(typeof(CSBIEX));
            info.ColorTable = new COLORREF[16];
            if (!GetConsoleScreenBufferInfoEx(h, ref info)) { return false; }
            info.ColorTable[index].R = (byte)red;
            info.ColorTable[index].G = (byte)green;
            info.ColorTable[index].B = (byte)blue;
            return SetConsoleScreenBufferInfoEx(h, ref info);
        }
    }
}
'@
                    }
                    $originalPalette = [WinMaintenanceConsolePalette]::SetColor(6, 255, 135, 0)
                    if ($null -ne $originalPalette) {
                        $State.OriginalConsolePaletteColor6 = $originalPalette
                        $State.ClassicConsolePaletteSaved = $true
                    }
                }
            }
            catch {
                Write-Verbose "Konsolen-Palette fuer Orange nicht setzbar: $($_.Exception.Message)"
            }
        }

        if ($Color -eq 'None') {
            if ($State.ClassicHostColorsSaved) {
                $PrivateData.ProgressForegroundColor = $State.OriginalProgressForegroundColor
                $PrivateData.ProgressBackgroundColor = $State.OriginalProgressBackgroundColor
                $State.ClassicHostColorsSaved = $false
            }
            return
        }

        if (-not $State.ClassicHostColorsSaved) {
            $State.OriginalProgressForegroundColor = $PrivateData.ProgressForegroundColor
            $State.OriginalProgressBackgroundColor = $PrivateData.ProgressBackgroundColor
            $State.ClassicHostColorsSaved = $true
        }

        if ($Color -eq 'Red') {
            $PrivateData.ProgressForegroundColor = [System.ConsoleColor]::White
            $PrivateData.ProgressBackgroundColor = [System.ConsoleColor]::Red
        }
        elseif ($Color -eq 'Orange') {
            $PrivateData.ProgressForegroundColor = [System.ConsoleColor]::Black
            $PrivateData.ProgressBackgroundColor = [System.ConsoleColor]::DarkYellow
        }
    }
    catch {
        Write-Verbose "Fortschrittsfarben nicht setzbar: $($_.Exception.Message)"
    }
}

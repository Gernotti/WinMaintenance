<#
.SYNOPSIS
    Zeichenbausteine und Bildaufbau der TUI.

.DESCRIPTION
    Wird von 'TUI.ps1' dot-sourced. Enthaelt die Bausteine fuer die Ausgabe
    (Segmente und Zeilen), den Aufbau des sichtbaren Bildes in 'ConvertTo-TuiScreen'
    und das inkrementelle Schreiben in 'Write-TuiScreen'.

    Nur 'Write-TuiScreen' greift auf die Konsole zu. 'ConvertTo-TuiScreen' ist frei
    davon und wird in den Pester-Tests ohne Terminal geprueft; dadurch faellt
    auf, wenn eine Zeile oder eine Unteroption nicht mehr gezeichnet wird.
#>

function New-Seg {
    <#
    .SYNOPSIS
        Erzeugt ein farbiges Textsegment einer TUI-Zeile.

    .EXAMPLE
        New-Seg 'SFC' 'White' $null
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Erzeugt nur ein Ausgabeobjekt.')]
    [CmdletBinding()]
    param(
        [string]$Text = '',
        [string]$ForegroundColor = 'White',
        [string]$BackgroundColor
    )

    return [pscustomobject]@{
        text = $Text
        fg = $ForegroundColor
        bg = $BackgroundColor
        sig = "$ForegroundColor|$BackgroundColor|$Text"
    }
}

function New-Row {
    <#
    .SYNOPSIS
        Erzeugt eine TUI-Zeile aus einem einzelnen Segment.

    .EXAMPLE
        New-Row 'Start der Wartung in 10 Sekunden ...' 'Yellow'
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Erzeugt nur ein Ausgabeobjekt.')]
    [CmdletBinding()]
    param(
        [string]$Text = '',
        [string]$ForegroundColor = 'White',
        [string]$BackgroundColor
    )

    $seg = New-Seg $Text $ForegroundColor $BackgroundColor
    return [pscustomobject]@{ segments = @($seg); sig = $seg.sig }
}

function New-SegmentRow {
    <#
    .SYNOPSIS
        Erzeugt eine TUI-Zeile aus mehreren Segmenten.

    .EXAMPLE
        New-SegmentRow @((New-Seg ' a '), (New-Seg ' b ' 'Black' 'Cyan'))
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Erzeugt nur ein Ausgabeobjekt.')]
    [CmdletBinding()]
    param(
        [object[]]$Segments = @()
    )

    $sig = ($Segments | ForEach-Object { $_.sig }) -join '||'
    return [pscustomobject]@{ segments = @($Segments); sig = $sig }
}

function ConvertTo-TuiScreen {
    <#
    .SYNOPSIS
        Baut das komplette TUI-Bild als Liste von Zeilenobjekten.

    .DESCRIPTION
        Reine Berechnung ohne Konsolenzugriff. Width und Height werden
        uebergeben, damit die Tests mit fester Groesse arbeiten koennen.

        CountdownSeconds kleiner 0 blendet den Countdown aus. Sind JsonLines
        gesetzt, wird statt der Schrittliste die JSON-Vorschau gezeigt.
        NoticeLines sind dauerhafte Hinweiszeilen ueber der Statuszeile
        (z. B. ein ausstehender Neustart).

    .EXAMPLE
        $rows = ConvertTo-TuiScreen -State $state -Width 100 -Height 30 -Title 'Titel'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [int]$Width = 100,

        [int]$Height = 30,

        [string]$Title = '',

        [int]$CountdownSeconds = -1,

        [switch]$ShowSaved,

        [switch]$ShowCancelled,

        [string]$StatusMessage = '',

        [string]$StatusColor = 'Yellow',

        [string[]]$NoticeLines,

        [string[]]$JsonLines,

        [double]$JsonProgress = 0
    )

    $w = [Math]::Max(20, $Width)
    $bar = '=' * ([Math]::Max(10, $w - 1))

    $rows = @()
    $rows += New-Row $bar 'DarkCyan'
    $rows += New-Row $Title 'Cyan'
    $rows += New-Row $bar 'DarkCyan'

    if ($null -ne $JsonLines) {
        $visible = [Math]::Max(5, $Height - 11)
        $progress = [Math]::Min(1.0, [Math]::Max(0.0, $JsonProgress))
        $maxOffset = [Math]::Max(0, $JsonLines.Count - $visible)
        $offset = [int]($progress * $maxOffset)
        $rows += New-Row ' JSON-Vorschau (scrollt...)' 'DarkCyan'
        for ($li = $offset; $li -lt [Math]::Min($JsonLines.Count, $offset + $visible); $li++) {
            $rows += New-Row $JsonLines[$li] 'DarkGray'
        }
    }
    else {
        # Ueberschriftenzeile (Tab in Legendenfarbe)
        $hdrSegs = @(
            (New-Seg (" {0,2} | {1,-5} | {2,-30} | {3,5}       Unteroptionen (" -f '#', 'aktiv', 'Wartungsschritt', 'Timeout') 'Yellow'),
            (New-Seg 'Tab' 'DarkCyan'),
            (New-Seg ')' 'Yellow')
        )
        $rows += New-SegmentRow $hdrSegs
        $i = 0
        foreach ($s in $State.steps) {
            $available = Test-TuiStepAvailable -State $State -Index $i
            $effectiveEnabled = [bool]$s.enabled -and $available
            $mark = if ($effectiveEnabled) { ' [x]' } else { ' [ ]' }
            $to = if ($s.timeout -eq 0) { 'kein' } else { "$($s.timeout)m" }
            $leftPrefix = (" {0,2} | {1,-5} | {2,-30} | " -f ($i + 1), $mark, $s.name)
            $timeoutText = ("{0,5}" -f $to)
            $leftLine = $leftPrefix + $timeoutText
            $watchdogDisabled = [bool]$State.watchdogDisabled
            $rightText = ''
            $isOptRow = $false
            $optOn = $false
            $descriptor = Get-TuiOptionDescriptor -State $State -Index $i
            if ($null -ne $descriptor) {
                $optEffective = [bool]$descriptor.Effective
                $om = if ($optEffective) { '[x]' } else { '[ ]' }
                $rightText = "       $om $($descriptor.Label)"
                $isOptRow = $true
                $optOn = $optEffective
            }
            $leftFg = if ($effectiveEnabled) { 'White' } else { 'DarkGray' }
            $rightFg = if ($optOn) { 'White' } else { 'DarkGray' }
            $leftHighlighted = ($State.pane -eq 0 -and $i -eq $State.cursor)
            $rightHighlighted = ($State.pane -eq 1 -and $isOptRow -and $i -eq $State.cursor)
            $segs = @()
            if ($watchdogDisabled) {
                # Zeitlimits sind in diesem Lauf fest: Der Wert wird
                # ausgegraut, die Auswahlhervorhebung bleibt auf dem
                # uebrigen Zeilenteil.
                $prefixFg = if ($leftHighlighted) { 'Black' } else { $leftFg }
                $prefixBg = if ($leftHighlighted) { 'Cyan' } else { $null }
                $segs += New-Seg $leftPrefix $prefixFg $prefixBg
                $segs += New-Seg $timeoutText 'DarkGray' $prefixBg
            }
            elseif ($leftHighlighted) {
                # Linke Auswahl immer exakt auf den Hauptteil begrenzen, damit
                # die Laenge nicht davon abhaengt, ob eine Unteroption existiert.
                $segs += New-Seg $leftLine 'Black' 'Cyan'
            }
            else {
                $segs += New-Seg $leftLine $leftFg $null
            }
            if ($rightText -ne '') {
                if ($rightHighlighted) {
                    $segs += New-Seg $rightText 'Black' 'Cyan'
                }
                else {
                    $segs += New-Seg $rightText $rightFg $null
                }
            }
            $rows += New-SegmentRow $segs
            $i++
        }
    }

    $rows += New-Row ''
    if (-not $State.elevationAvailable) {
        $rows += New-Row 'Ohne UAC (Admin-Freigabe) benoetigte Schritte werden beim Start uebersprungen; die Auswahl bleibt aenderbar.' 'Yellow'
    }
    # Dauerhafte Hinweise (z. B. ausstehender Neustart) stehen ueber der
    # Statuszeile und bleiben waehrend der gesamten Auswahl sichtbar.
    foreach ($noticeLine in @($NoticeLines)) {
        if (-not [string]::IsNullOrWhiteSpace($noticeLine)) {
            $rows += New-Row $noticeLine 'Yellow'
        }
    }
    $statusText = ''
    $statusColor = 'White'
    if (-not [string]::IsNullOrWhiteSpace($StatusMessage)) {
        $statusText = $StatusMessage
        $statusColor = $StatusColor
    }
    elseif ($CountdownSeconds -ge 0) {
        $statusText = "Start der Wartung in {0} Sekunden ..." -f $CountdownSeconds
        $statusColor = 'Yellow'
    }
    elseif ($ShowSaved) {
        $statusText = 'Konfiguration gespeichert (F2).'
        $statusColor = 'Green'
    }
    elseif ($ShowCancelled) {
        $statusText = 'Countdown abgebrochen.'
        $statusColor = 'DarkGray'
    }

    # Ohne Meldung bleibt es bei einer Leerzeile, damit die abschliessende
    # Legendenzeile im Fenster Platz hat.
    if ($statusText -ne '') {
        $rows += New-Row $statusText $statusColor
        $rows += New-Row ''
    }
    # Keine Zeile darf breiter als das Fenster werden (kein Umbruch).
    $maxLength = $w - 1

    # Legende der Normalansicht als Rahmen. Beide senkrechten Begrenzungen
    # stehen links und rechts am Fensterrand; alle Zeilen enden damit in
    # derselben Spalte. Passt der vollstaendige Text nicht in eine Zeile, wird
    # er an der Tastengruppe geteilt, damit kein Hinweis (etwa
    # 'J=JSON-Vorschau') abgeschnitten wird. Bei sehr schmalen Fenstern
    # entfaellt der Rahmen, damit die Begrenzung nicht in die Kuerzung laeuft.
    $legendKeys = if ([bool]$State.startBlocked) {
        ' Enter=Start gesperrt Esc/C=Abbruch F2=Sichern F5=Standard'
    }
    else {
        ' Enter=Start Esc/C=Abbruch F2=Sichern F5=Standard'
    }
    $timeoutLegend = ', ←/→ = Timeout'
    if ([bool]$State.watchdogDisabled) {
        # Keine Timeout-Bearbeitung in diesem Lauf: Der Hinweis wird durch
        # gleich viele Leerzeichen ersetzt, damit das Layout unveraendert bleibt.
        $timeoutLegend = ' ' * $timeoutLegend.Length
    }
    $legendActions = ' ↑/↓/Tab + Leer = Auswahl' + $timeoutLegend + ' | J=JSON-Vorschau'
    $legendInner = $maxLength - 2
    $legendBox = $legendInner -ge [Math]::Max($legendKeys.Length, $legendActions.Length)

    if ($legendBox) {
        $legendRule = '|' + ('=' * $legendInner) + '|'
        $rows += New-Row $legendRule 'DarkCyan'
        if (($legendKeys.Length + 2 + $legendActions.Length) -le $legendInner) {
            $rows += New-Row ('|' + ($legendKeys + ' |' + $legendActions).PadRight($legendInner) + '|') 'DarkCyan'
        }
        else {
            $rows += New-Row ('|' + $legendKeys.PadRight($legendInner) + '|') 'DarkCyan'
            $rows += New-Row ('|' + $legendActions.PadRight($legendInner) + '|') 'DarkCyan'
        }
        $rows += New-Row $legendRule 'DarkCyan'
    }
    else {
        $rows += New-Row $bar 'DarkCyan'
        if (($legendKeys.Length + 2 + $legendActions.Length) -le $maxLength) {
            $rows += New-Row ($legendKeys + ' |' + $legendActions) 'DarkCyan'
        }
        else {
            $rows += New-Row $legendKeys 'DarkCyan'
            $rows += New-Row $legendActions 'DarkCyan'
        }
        $rows += New-Row $bar 'DarkCyan'
    }
    $begrenzt = @()
    foreach ($row in $rows) {
        $begrenzt += Limit-TuiRow -Segments $row.segments -MaxLength $maxLength
    }

    return $begrenzt
}

function Limit-TuiText {
    <#
    .SYNOPSIS
        Kuerzt einen Text auf die angegebene Laenge.

    .DESCRIPTION
        Laengere Texte werden mit '...' abgeschnitten. So kann keine Zeile
        breiter als das Konsolenfenster werden und umbrechen; ein Umbruch
        wuerde das inkrementelle Neuzeichnen durcheinanderbringen.

    .EXAMPLE
        Limit-TuiText -Text 'Store-fremde Apps' -MaxLength 10
    #>
    [CmdletBinding()]
    param(
        [string]$Text = '',

        [int]$MaxLength = 0
    )

    if ($MaxLength -le 0) { return '' }
    if ($Text.Length -le $MaxLength) { return $Text }
    if ($MaxLength -le 3) { return $Text.Substring(0, $MaxLength) }
    return $Text.Substring(0, $MaxLength - 3) + '...'
}

function Limit-TuiRow {
    <#
    .SYNOPSIS
        Begrenzt eine TUI-Zeile auf die angegebene Breite.

    .EXAMPLE
        $row = Limit-TuiRow -Segments $segs -MaxLength 79
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Erzeugt nur ein Ausgabeobjekt.')]
    [CmdletBinding()]
    param(
        [object[]]$Segments = @(),

        [int]$MaxLength = 0
    )

    $gekuerzt = @()
    $rest = [Math]::Max(0, $MaxLength)
    foreach ($seg in $Segments) {
        if ($rest -le 0) { break }
        $text = Limit-TuiText -Text $seg.text -MaxLength $rest
        if ($text.Length -eq 0) { continue }
        $gekuerzt += New-Seg $text $seg.fg $seg.bg
        $rest -= $text.Length
    }
    return New-SegmentRow $gekuerzt
}

function Get-TuiConsoleSize {
    <#
    .SYNOPSIS
        Liest Breite und Hoehe des Konsolenfensters mit Rueckfallwerten.

    .EXAMPLE
        $size = Get-TuiConsoleSize
    #>
    [CmdletBinding()]
    param(
        [int]$DefaultWidth = 100,
        [int]$DefaultHeight = 30
    )

    try {
        $width = [Console]::WindowWidth
        $height = [Console]::WindowHeight
    }
    catch {
        return [pscustomobject]@{ Width = $DefaultWidth; Height = $DefaultHeight }
    }
    if ($width -le 0) { $width = $DefaultWidth }
    if ($height -le 0) { $height = $DefaultHeight }
    return [pscustomobject]@{ Width = $width; Height = $height }
}

function Write-TuiScreen {
    <#
    .SYNOPSIS
        Schreibt die Zeilen inkrementell auf die Konsole.

    .DESCRIPTION
        Es werden nur Zeilen neu geschrieben, deren Signatur sich geaendert
        hat. Kuerzere Bilder loeschen die ueberzaehligen Zeilen.

    .EXAMPLE
        Write-TuiScreen -Rows (ConvertTo-TuiScreen -State $state)
    #>
    [CmdletBinding()]
    param(
        [object[]]$Rows = @()
    )

    $size = Get-TuiConsoleSize
    $w = $size.Width
    $prev = @($script:prevRows)
    $bufferHeight = 0
    try { $bufferHeight = [Console]::BufferHeight } catch { $bufferHeight = 0 }
    if ($bufferHeight -le 0) { $bufferHeight = [Math]::Max($prev.Count, $Rows.Count) + 1 }

    $max = [Math]::Min($bufferHeight - 1, [Math]::Max($prev.Count, $Rows.Count))
    for ($i = 0; $i -lt $max; $i++) {
        if ($i -ge $Rows.Count) {
            # Ueberzaehlige Zeile des vorherigen Bildes leeren
            [Console]::SetCursorPosition(0, $i)
            Write-Host (' ' * ($w - 1)) -NoNewline
        }
        else {
            $row = $Rows[$i]
            $oldSig = if ($i -lt $prev.Count) { $prev[$i].sig } else { '' }
            if ($row.sig -ne $oldSig) {
                [Console]::SetCursorPosition(0, $i)
                $col = 0
                foreach ($seg in $row.segments) {
                    if ($seg.bg) {
                        Write-Host $seg.text -ForegroundColor $seg.fg -BackgroundColor $seg.bg -NoNewline
                    }
                    else {
                        Write-Host $seg.text -ForegroundColor $seg.fg -NoNewline
                    }
                    $col += $seg.text.Length
                }
                if ($col -lt ($w - 1)) { Write-Host (' ' * ($w - 1 - $col)) -NoNewline }
            }
        }
    }
    $script:prevRows = $Rows
}

function Initialize-TuiWindowType {
    <#
    .SYNOPSIS
        Stellt die Win32-Aufrufe fuer das TUI-Konsolenfenster bereit.

    .DESCRIPTION
        Laedt bei Bedarf den Typ 'WinMaintenance.TuiWindow' mit den
        user32-/kernel32-Aufrufen. Die beiden Fensterfunktionen
        (Set-TuiWindowActive, Test-TuiWindowActive) teilen sich diesen Typ;
        ein zweiter Add-Type-Aufruf wuerde fehlschlagen.

    .EXAMPLE
        Initialize-TuiWindowType
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Definiert nur einen Typ im Prozess, keine Systemaenderung.')]
    [CmdletBinding()]
    param()

    if ('WinMaintenance.TuiWindow' -as [type]) { return }

    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

namespace WinMaintenance {
    public static class TuiWindow {
        [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
        [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
        [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
        [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
        [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr hWnd);
        [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);
        [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, IntPtr processId);
        [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);
        [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
        [DllImport("user32.dll")] public static extern void SwitchToThisWindow(IntPtr hWnd, bool fAltTab);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr hWnd, System.Text.StringBuilder lpString, int nMaxCount);

        public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
        [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

        // Sucht ein sichtbares Fenster mit exakt diesem Titel. FindWindow
        // vergleicht den intern gespeicherten Fensternamen und findet das
        // Fenster von Windows Terminal nicht zuverlaessig, weil dessen Titel
        // dynamisch aus dem aktiven Tab kommt. EnumWindows mit GetWindowText
        // liefert den aktuellen Text.
        public static IntPtr FindVisibleWindowByTitle(string title) {
            IntPtr found = IntPtr.Zero;
            EnumWindows(delegate(IntPtr hWnd, IntPtr lParam) {
                if (!IsWindowVisible(hWnd)) { return true; }
                System.Text.StringBuilder sb = new System.Text.StringBuilder(512);
                GetWindowText(hWnd, sb, sb.Capacity);
                if (string.Equals(sb.ToString(), title, StringComparison.Ordinal)) {
                    found = hWnd;
                    return false;
                }
                return true;
            }, IntPtr.Zero);
            return found;
        }
    }
}
"@
}

function Get-TuiHostWindow {
    <#
    .SYNOPSIS
        Liefert das sichtbare Fenster, das die TUI-Konsole anzeigt.

    .DESCRIPTION
        Bei einer klassischen Konsole (conhost) ist das Konsolenfenster selbst
        das sichtbare Fenster. Laeuft die Konsole in einer Pseudokonsole
        (Windows Terminal, 'PseudoConsoleWindow'), liefert GetConsoleWindow nur
        ein verstecktes Hilfsfenster; das sichtbare Fenster gehoert dem
        Terminal-Host und traegt den Konsolentitel. Die Funktion sucht es
        ueber diesen Titel (EnumWindows, weil FindWindow den dynamischen Titel
        von Windows Terminal nicht zuverlaessig findet) und faellt sonst auf
        das Konsolenfenster zurueck.

        Die TUI setzt vorher einen eindeutigen Fenstertitel
        ('WinMaintenance v<Version>'), damit die Suche nicht auf ein anderes
        Fenster mit demselben Standardtitel trifft.

    .EXAMPLE
        Get-TuiHostWindow

    .OUTPUTS
        System.IntPtr - Fensterhandle oder [IntPtr]::Zero ohne Konsolenfenster.
    #>
    [CmdletBinding()]
    [OutputType([IntPtr])]
    param()

    Initialize-TuiWindowType

    $consoleWindow = [WinMaintenance.TuiWindow]::GetConsoleWindow()
    if ($consoleWindow -eq [IntPtr]::Zero) { return $consoleWindow }

    try {
        $title = [Console]::Title
    }
    catch {
        return $consoleWindow
    }

    if ([string]::IsNullOrWhiteSpace($title)) { return $consoleWindow }

    $hostWindow = [WinMaintenance.TuiWindow]::FindVisibleWindowByTitle($title)
    if ($hostWindow -ne [IntPtr]::Zero) { return $hostWindow }

    return $consoleWindow
}

function Set-TuiWindowActive {
    <#
    .SYNOPSIS
        Holt das Fenster der TUI in den Vordergrund.

    .DESCRIPTION
        Ein per UAC oder aus einem Skript gestartetes Konsolenfenster erhaelt
        nicht immer den Tastaturfokus. Die Funktion aktiviert das
        Konsolenfenster (SetForegroundWindow mit AttachThreadInput), damit
        Cursor-, Leertaste und Enter sofort ankommen. Ein minimiertes Fenster
        wird vorher wiederhergestellt.

        Verweigert Windows den Wechsel (das Fenster wurde gerade erst erzeugt
        oder der Aufrufer ist nicht im Vordergrund), folgt
        'SwitchToThisWindow' als Rueckfall. Damit kommt das TUI-Fenster auch
        nach dem ersten Bild zuverlaessig nach vorn; ein Tastendruck beendet
        den Countdown, ohne dass der Nutzer erst mit der Maus das Fenster
        aktivieren muss.

        Ob der Fokus tatsaechlich angekommen ist, prueft Test-TuiWindowActive.
        Ist das Fenster nicht sichtbar (z. B. eine versteckte Pseudokonsole),
        bleibt es unveraendert.

    .EXAMPLE
        Set-TuiWindowActive
    #>
    # Setzt nur den Fensterfokus, keine Systemaenderung.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Setzt nur den Fensterfokus, keine Systemaenderung.')]
    [CmdletBinding()]
    param()

    try {
        Initialize-TuiWindowType

        # Bei einer Pseudokonsole (Windows Terminal) ist das sichtbare Fenster
        # der Terminal-Host, nicht das Hilfsfenster von GetConsoleWindow.
        $windowHandle = Get-TuiHostWindow
        if ($windowHandle -eq [IntPtr]::Zero) { return }
        if (-not [WinMaintenance.TuiWindow]::IsWindowVisible($windowHandle)) { return }

        # Minimiertes Fenster wiederherstellen, danach den Fokus erzwingen.
        [void][WinMaintenance.TuiWindow]::ShowWindow($windowHandle, 9)

        $foregroundWindow = [WinMaintenance.TuiWindow]::GetForegroundWindow()
        $foregroundThread = [WinMaintenance.TuiWindow]::GetWindowThreadProcessId($foregroundWindow, [IntPtr]::Zero)
        $currentThread = [WinMaintenance.TuiWindow]::GetCurrentThreadId()

        $attached = $false
        if ($foregroundThread -ne 0 -and $foregroundThread -ne $currentThread) {
            $attached = [WinMaintenance.TuiWindow]::AttachThreadInput($currentThread, $foregroundThread, $true)
        }

        # BringWindowToTop und SetWindowPos ergaenzen SetForegroundWindow:
        # Windows verweigert den Fokuswechsel sonst gelegentlich, wenn das
        # Fenster gerade erst erzeugt wurde oder der Aufrufer nicht im
        # Vordergrund ist.
        [void][WinMaintenance.TuiWindow]::BringWindowToTop($windowHandle)
        [void][WinMaintenance.TuiWindow]::SetWindowPos($windowHandle, [IntPtr]::Zero, 0, 0, 0, 0, 0x0043)
        [void][WinMaintenance.TuiWindow]::SetForegroundWindow($windowHandle)

        if ($attached) {
            [void][WinMaintenance.TuiWindow]::AttachThreadInput($currentThread, $foregroundThread, $false)
        }

        # Letzter Rueckfall: SwitchToThisWindow ist an die Vordergrund-Sperre
        # von Windows nicht gebunden und wirkt auch bei einem frisch
        # erzeugten Fenster.
        if ([WinMaintenance.TuiWindow]::GetForegroundWindow() -ne $windowHandle) {
            [WinMaintenance.TuiWindow]::SwitchToThisWindow($windowHandle, $true)
        }
    }
    catch {
        Write-Verbose "Fenster konnte nicht in den Vordergrund geholt werden: $($_.Exception.Message)"
    }
}

function Test-TuiWindowActive {
    <#
    .SYNOPSIS
        Prueft, ob das TUI-Konsolenfenster das aktive Fenster ist.

    .DESCRIPTION
        Liefert $true, wenn das Konsolenfenster den Vordergrund besitzt. Auch
        ohne eigenes sichtbares Fenster (Pseudokonsole von Windows Terminal,
        umgeleitete Ausgabe) ist das Ergebnis $true: Dort kommen die Tasten
        ueber das Terminal an, und es gibt nichts zu aktivieren. Im Zweifel
        (Fehler beim Abfragen) meldet die Funktion $true, damit die TUI nicht
        dauerhaft den Fokus anfordert.

    .EXAMPLE
        Test-TuiWindowActive
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        Initialize-TuiWindowType

        $windowHandle = Get-TuiHostWindow
        if ($windowHandle -eq [IntPtr]::Zero) { return $true }
        if (-not [WinMaintenance.TuiWindow]::IsWindowVisible($windowHandle)) { return $true }

        return ([WinMaintenance.TuiWindow]::GetForegroundWindow() -eq $windowHandle)
    }
    catch {
        Write-Verbose "Fensterfokus nicht abfragbar: $($_.Exception.Message)"
        return $true
    }
}

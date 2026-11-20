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
            $mark = if ($s.enabled) { ' [x]' } else { ' [ ]' }
            $to = if ($s.timeout -eq 0) { 'kein' } else { "$($s.timeout)m" }
            $leftLine = (" {0,2} | {1,-5} | {2,-30} | {3,5}" -f ($i + 1), $mark, $s.name, $to)
            $rightText = ''
            $isOptRow = $false
            $optOn = $false
            $descriptor = Get-TuiOptionDescriptor -State $State -Index $i
            if ($null -ne $descriptor) {
                $om = if ($descriptor.Enabled) { '[x]' } else { '[ ]' }
                $rightText = "       $om $($descriptor.Label)"
                $isOptRow = $true
                $optOn = $descriptor.Enabled
            }
            $leftFg = if ($s.enabled) { 'White' } else { 'DarkGray' }
            $rightFg = if ($optOn) { 'White' } else { 'DarkGray' }
            $leftHighlighted = ($State.pane -eq 0 -and $i -eq $State.cursor)
            $rightHighlighted = ($State.pane -eq 1 -and $isOptRow -and $i -eq $State.cursor)
            $segs = @()
            if ($leftHighlighted) {
                # Linke Auswahl immer exakt auf den Hauptteil begrenzen, damit
                # die Laenge nicht davon abhaengt, ob eine Unteroption existiert.
                $segs += New-Seg $leftLine 'Black' 'Cyan'
                if ($rightText -ne '') {
                    $segs += New-Seg $rightText $rightFg $null
                }
            }
            elseif ($rightHighlighted) {
                $segs += New-Seg $leftLine $leftFg $null
                $segs += New-Seg $rightText 'Black' 'Cyan'
            }
            else {
                $segs += New-Seg $leftLine $leftFg $null
                if ($rightText -ne '') {
                    $segs += New-Seg $rightText $rightFg $null
                }
            }
            $rows += New-SegmentRow $segs
            $i++
        }
    }

    $rows += New-Row ''
    $statusText = ''
    $statusColor = 'White'
    if ($CountdownSeconds -ge 0) {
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
    elseif ($State.shutdownAfterRun) {
        $statusText = 'Shutdown nach Abschluss aktiv (S zum Abwaehlen).'
        $statusColor = 'Yellow'
    }
    # Ohne Meldung bleibt es bei einer Leerzeile, damit die abschliessende
    # Legendenzeile im Fenster Platz hat.
    if ($statusText -ne '') {
        $rows += New-Row $statusText $statusColor
        $rows += New-Row ''
    }
    $rows += New-Row $bar 'DarkCyan'
    $shutdownMark = if ($State.shutdownAfterRun) { '[x]' } else { '[ ]' }
    $rows += New-Row (" Enter=Start Esc/C=Abbruch F2=Sichern F5=Standard S=Shutdown {0}" -f $shutdownMark) 'DarkCyan'
    $rows += New-Row ' ↑/↓ Auswahl Leertaste ←/→ Timeout J=JSON-Vorschau' 'DarkCyan'
    $rows += New-Row $bar 'DarkCyan'

    # Keine Zeile darf breiter als das Fenster werden (kein Umbruch).
    $maxLength = $w - 1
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

function Set-TuiWindowActive {
    <#
    .SYNOPSIS
        Holt das Fenster der TUI beim Erscheinen einmalig in den Vordergrund.

    .DESCRIPTION
        Ein per UAC oder aus einem Skript gestartetes Konsolenfenster erhaelt
        nicht immer den Tastaturfokus. Die Funktion aktiviert das
        Konsolenfenster einmalig (SetForegroundWindow mit AttachThreadInput),
        damit Cursor-, Leertaste und Enter sofort ankommen. Ein minimiertes
        Fenster wird vorher wiederhergestellt. Ist das Fenster nicht sichtbar
        (z. B. eine versteckte Pseudokonsole), bleibt es unveraendert.

    .EXAMPLE
        Set-TuiWindowActive
    #>
    # Setzt nur den Fensterfokus, keine Systemaenderung.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Setzt nur den Fensterfokus, keine Systemaenderung.')]
    [CmdletBinding()]
    param()

    try {
        if (-not ('WinMaintenance.TuiWindow' -as [type])) {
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
    }
}
"@
        }

        $windowHandle = [WinMaintenance.TuiWindow]::GetConsoleWindow()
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
    }
    catch {
        Write-Verbose "Fenster konnte nicht in den Vordergrund geholt werden: $($_.Exception.Message)"
    }
}

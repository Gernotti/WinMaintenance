<#
.SYNOPSIS
    TUI-Mockup J - verfeinerte Variante I (Countdown, Hold-JSON, Enter=Start).
.DESCRIPTION
    - Normalansicht: Auswahlmenue. Cursor hoch/runter, Leertaste toggle, Links/Rechts Timeout +/-.
    - Enter: Konfiguration speichern + Wartung starten.
    - Esc: abbrechen (kein Speichern, kein Start).
    - F2: nur speichern.
    - F5: Standardwerte wiederherstellen.
    - 'J' (gehalten): JSON-Vorschau einblenden und ueber 5 s zum Ende scrollen.
    - Solange keine Taste gedrueckt: Countdown 'Start der Wartung in ... Sekunden' (10 s).
    - Inkrementelles Neuzeichnen: nur geaenderte Zeilen werden aktualisiert.

    Zustand, Tastenlogik und Konfigurationsdatei liegen in 'TUI.State.ps1'
    (ohne Konsolenzugriff) und werden hier nur gerendert.
#>
param(
    [string]$ConfigPath,
    [switch]$WslPasswordRequired
)
if (-not $ConfigPath) { $ConfigPath = Join-Path $PSScriptRoot 'WinMaintenance.mock.json' }

. (Join-Path $PSScriptRoot 'TUI.State.ps1')

$state = New-TuiState
Import-TuiConfig -State $state -Path $ConfigPath
# Nach dem Laden der Konfiguration Abhaengigkeiten anwenden
Update-TuiDependency -State $state

$showSaved = $false

# WSL-Passwort vor dem TUI abfragen/speichern, falls erforderlich
if ($WslPasswordRequired) {
    $modulePath = Join-Path $PSScriptRoot '..\WinMaintenance\WinMaintenance.psd1'
    if (Test-Path -LiteralPath $modulePath) {
        try {
            Import-Module $modulePath -Force -ErrorAction SilentlyContinue
            $null = Confirm-WslSudoCredential
        } catch {
            Write-Verbose "WSL-Passwort konnte nicht vorab hinterlegt werden: $($_.Exception.Message)"
        }
    }
}

# Wenn Ubuntu-Update aktiviert ist, Cursor dorthin setzen und Countdown abbrechen
$wslIndex = Find-TuiStepIndex -State $state -Id 'Wsl'
if ($wslIndex -ge 0 -and $state.steps[$wslIndex].enabled) {
    $state.cursor = $wslIndex
    $state.pane = 0
    $countdownActive = $false
} else {
    $countdownActive = $true
}
$countdownEnd = (Get-Date).AddSeconds(10)
$jsonLastKey = [DateTime]::MinValue
$jsonScrollStart = (Get-Date)
$jsonHolding = $false
$showCancelled = $false
$showSaved = $false
$script:cancelled = $false
$started = $false

[Console]::CursorVisible = $false

while (-not $started -and -not $script:cancelled) {
    $now = Get-Date
    $jsonHold = ($now - $jsonLastKey).TotalSeconds -lt 0.4
    if ($jsonHold -and -not $jsonHolding) {
        $jsonHolding = $true
        $jsonScrollStart = $now
    }
    if (-not $jsonHold) { $jsonHolding = $false }

    if ($countdownActive -and $now -ge $countdownEnd) {
        Export-TuiConfig -State $state -Path $ConfigPath
        $started = $true
        break
    }

    $remaining = if ($countdownActive) { [int][Math]::Ceiling(($countdownEnd - $now).TotalSeconds) } else { -1 }
    if ($remaining -lt 0) { $remaining = 0 }

    # Build rows
    $rows = @()
    $w = [Console]::WindowWidth
    $bar = '=' * ([Math]::Max(10, $w - 1))
    $rows += New-Row $bar 'DarkCyan'
    $rows += New-Row ("  WinMaintenance TUI  v0.27.0   config: {0}" -f $ConfigPath) 'Cyan'
    $rows += New-Row $bar 'DarkCyan'
    $rows += New-Row ''

    if ($jsonHold) {
        $lines = @((ConvertTo-TuiConfigObject -State $state | ConvertTo-Json -Depth 5) -split "`r?`n")
        $visible = [Math]::Max(5, [Console]::WindowHeight - 8)
        $progress = [Math]::Min(1.0, ($now - $jsonScrollStart).TotalSeconds / 5.0)
        $maxOffset = [Math]::Max(0, $lines.Count - $visible)
        $offset = [int]($progress * $maxOffset)
        $rows += New-Row ' JSON-Vorschau (scrollt...)' 'DarkCyan'
        for ($li = $offset; $li -lt [Math]::Min($lines.Count, $offset + $visible); $li++) {
            $rows += New-Row $lines[$li] 'DarkGray'
        }
    } else {
        # Ueberschriftenzeile (Tab in Legendenfarbe)
        $hdrSegs = @(
            (New-Seg (" {0,2} | {1,-4} | {2,-30} | {3,5}   Unteroptionen (" -f '#', 'aktiv', 'Wartungsschritt', 'Timeout') 'Yellow'),
            (New-Seg 'Tab' 'DarkCyan'),
            (New-Seg ')' 'Yellow')
        )
        $rows += New-RowSegs $hdrSegs
        $rows += New-Row (" {0}" -f ('-' * 78)) 'DarkGray'
        $i = 0
        foreach ($s in $state.steps) {
            $mark = if ($s.enabled) { '[x]' } else { '[ ]' }
            $to = if ($s.timeout -eq 0) { 'kein' } else { "$($s.timeout)m" }
            $leftLine = (" {0,2} | {1,-4} | {2,-30} | {3,5}" -f ($i + 1), $mark, $s.name, $to)
            $rightText = ''
            $isOptRow = $false
            $optOn = $false
            $descriptor = Get-TuiOptionDescriptor -State $state -Index $i
            if ($null -ne $descriptor) {
                $om = if ($descriptor.Enabled) { '[x]' } else { '[ ]' }
                $rightText = "       $om $($descriptor.Label)"
                $isOptRow = $true
                $optOn = $descriptor.Enabled
            }
            $leftFg = if ($s.enabled) { 'White' } else { 'DarkGray' }
            $rightFg = if ($optOn) { 'White' } else { 'DarkGray' }
            $leftHighlighted = ($state.pane -eq 0 -and $i -eq $state.cursor)
            $rightHighlighted = ($state.pane -eq 1 -and $isOptRow -and $i -eq $state.cursor)
            $segs = @()
            if ($leftHighlighted) {
                # Linke Auswahl immer exakt auf den Hauptteil begrenzen, damit
                # die Laenge nicht davon abhaengt, ob eine Unteroption existiert.
                $segs += New-Seg $leftLine 'Black' 'Cyan'
                if ($rightText -ne '') {
                    $segs += New-Seg $rightText $rightFg $null
                }
            } elseif ($rightHighlighted) {
                $segs += New-Seg $leftLine $leftFg $null
                $segs += New-Seg $rightText 'Black' 'Cyan'
            } else {
                $segs += New-Seg $leftLine $leftFg $null
                if ($rightText -ne '') {
                    $segs += New-Seg $rightText $rightFg $null
                }
            }
            $rows += New-RowSegs $segs
            $i++
        }
    }

    $rows += New-Row ''
    if ($countdownActive) {
        $rows += New-Row ("Start der Wartung in {0} Sekunden ..." -f $remaining) 'Yellow'
    } elseif ($showSaved) {
        $rows += New-Row 'Konfiguration gespeichert (F2).' 'Green'
    } elseif ($showCancelled) {
        $rows += New-Row 'Countdown abgebrochen.' 'DarkGray'
    } else {
        $rows += New-Row ''
    }
    $rows += New-Row ''
    $rows += New-Row $bar 'DarkCyan'
    $rows += New-Row ' Enter=Speichern+Start  Esc=Abbrechen  F2=Nur speichern  F5=Standardwerte  |  Up/Down  Space  Left/Right Timeout  J (halten)=JSON' 'DarkCyan'
    $rows += New-Row $bar 'DarkCyan'

    Render-Screen $rows

    # Input polling
    $waited = 0
    while (-not [Console]::KeyAvailable -and $waited -lt 100) {
        Start-Sleep -Milliseconds 10
        $waited += 10
        if ($countdownActive -and (Get-Date) -ge $countdownEnd) { break }
    }
    if ($countdownActive -and (Get-Date) -ge $countdownEnd) { continue }

    if (-not [Console]::KeyAvailable) { continue }

    $key = [Console]::ReadKey($true)

    $showSaved = $false

    $action = Invoke-TuiKey -State $state -Key $key

    if ($countdownActive) {
        # Jede Taste beendet den Countdown; Enter startet sofort.
        $countdownActive = $false
        $showCancelled = $true
    }

    switch ($action) {
        'json' { $jsonLastKey = Get-Date; $showCancelled = $false }
        'speichern' {
            Export-TuiConfig -State $state -Path $ConfigPath
            $showSaved = $true
            $showCancelled = $false
        }
        'start' {
            Export-TuiConfig -State $state -Path $ConfigPath
            $showCancelled = $false
            $started = $true
        }
        'abbrechen' { $script:cancelled = $true }
        'weiter' { $showCancelled = $false }
    }
    if ($script:cancelled) { break }
}

[Console]::CursorVisible = $true
[Console]::Clear()
if ($started) {
    Write-Host "Konfiguration gespeichert. Wartung wird gestartet." -ForegroundColor Green
    Write-Host "Config: $ConfigPath" -ForegroundColor DarkGray
    exit 0
} else {
    Write-Host "Abgebrochen (keine Aenderungen gespeichert, kein Start)." -ForegroundColor Yellow
    exit 1
}

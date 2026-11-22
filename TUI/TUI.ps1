<#
.SYNOPSIS
    TUI-Mockup J - verfeinerte Variante I (Countdown, Hold-JSON, Enter=Start).
.DESCRIPTION
    - Normalansicht: Auswahlmenue. Auswahl ↑/↓, Leertaste toggle, ←/→ Timeout +/-, J=JSON-Vorschau.
    - Enter: Konfiguration speichern + Wartung starten.
    - Esc: abbrechen (kein Speichern, kein Start).
    - F2: nur speichern.
    - F5: Standardwerte wiederherstellen.
    - 'J' (gehalten): JSON-Vorschau einblenden und ueber 5 s zum Ende scrollen.
    - Solange keine Taste gedrueckt: Countdown 'Start der Wartung in ... Sekunden' (10 s).
      Er entfaellt nur, wenn das Ubuntu-Update aktiv ist und sein sudo-Passwort fehlt.
    - Inkrementelles Neuzeichnen: nur geaenderte Zeilen werden aktualisiert.

    Zustand, Tastenlogik und Konfigurationsdatei liegen in 'TUI.State.ps1',
    die Zeichenbausteine und der Bildaufbau in 'TUI.Render.ps1'. Diese Datei
    steuert nur noch Ablauf, Countdown und Tastaturabfrage.
#>
param(
    [string]$ConfigPath,
    [switch]$WslPasswordRequired
)
if (-not $ConfigPath) { $ConfigPath = Join-Path $PSScriptRoot 'WinMaintenance.mock.json' }

. (Join-Path $PSScriptRoot 'TUI.State.ps1')
. (Join-Path $PSScriptRoot 'TUI.Render.ps1')

# Version aus dem Modulmanifest lesen, damit die Titelzeile nicht driftet.
# Resolve-TuiModuleManifest findet das Manifest im Repository und im Bundle.
$scriptVersion = '0.0.0'
$manifestPath = Resolve-TuiModuleManifest -TuiRoot $PSScriptRoot
if ($manifestPath) {
    try {
        $scriptVersion = [string](Import-PowerShellDataFile -LiteralPath $manifestPath).ModuleVersion
        $scriptVersion += Get-TuiBuildSuffix -ModuleManifest $manifestPath
    } catch {
        Write-Verbose "Version konnte nicht aus dem Manifest gelesen werden: $($_.Exception.Message)"
    }
}

$state = New-TuiState
Import-TuiConfig -State $state -Path $ConfigPath
# Nach dem Laden der Konfiguration Abhaengigkeiten anwenden
Update-TuiDependency -State $state

$showSaved = $false

# WSL-Schritt und Passwortbedarf vorab bestimmen: Passwortabfrage und
# angehaltener Countdown sind nur noetig, wenn das Ubuntu-Update wirklich laeuft.
$wslIndex = Find-TuiStepIndex -State $state -Id 'Wsl'
$wslStepEnabled = ($wslIndex -ge 0 -and [bool]$state.steps[$wslIndex].enabled)

# WSL-Passwort vor dem TUI abfragen/speichern, falls erforderlich
if ($WslPasswordRequired -and $wslStepEnabled) {
    $modulePath = $manifestPath
    if ($modulePath -and (Test-Path -LiteralPath $modulePath)) {
        try {
            Import-Module $modulePath -Force -ErrorAction SilentlyContinue
            $null = Confirm-WslSudoCredential
        } catch {
            Write-Verbose "WSL-Passwort konnte nicht vorab hinterlegt werden: $($_.Exception.Message)"
        }
    }
}

# Wenn Ubuntu-Update aktiviert ist, Cursor dorthin setzen.
if ($wslStepEnabled) {
    $state.cursor = $wslIndex
    $state.pane = 0
}

# Countdown: laeuft immer, ausser das Ubuntu-Update ist aktiv und sein
# sudo-Passwort fehlt (dann muss der Nutzer ohnehin sofort eingeben).
$countdownActive = Test-TuiCountdownActive -State $state -WslPasswordRequired:$WslPasswordRequired
$countdownEnd = (Get-Date).AddSeconds(10)
$jsonLastKey = [DateTime]::MinValue
$jsonScrollStart = (Get-Date)
$jsonHolding = $false
$showCancelled = $false
$showSaved = $false
$script:cancelled = $false
$started = $false
$configSaved = $false

[Console]::CursorVisible = $false
# Eindeutiger Fenstertitel: Ueber ihn findet die Fokuspruefung auch das
# sichtbare Fenster einer Pseudokonsole (Windows Terminal), deren
# GetConsoleWindow nur ein verstecktes Hilfsfenster ist.
try { $host.UI.RawUI.WindowTitle = "WinMaintenance v$scriptVersion" } catch { Write-Verbose "Fenstertitel nicht setzbar: $($_.Exception.Message)" }
# Vor dem ersten Bild loeschen: Sonst bleiben Zeilen des vorherigen
# Konsoleninhalts zwischen den TUI-Zeilen stehen (z. B. Reste der
# Engine-/Passwortmeldungen des Wartungsskripts).
try { [Console]::Clear() } catch { Clear-Host }
Set-TuiWindowActive
$script:prevRows = @()
$focusApplied = $false
# Der Fokus wird nach dem ersten Bild bestaetigt. Fehlt er dann noch, fordert
# die Warteschleife ihn in den ersten Sekunden erneut an: Windows verweigert
# den Wechsel gelegentlich, wenn das Fenster gerade erst erzeugt wurde. Ohne
# Vordergrund kommen Tastendruecke nicht an und der Countdown liesse sich
# nicht ohne Mausklick beenden.
$focusConfirmed = $false
$focusRetryAt = (Get-Date)
$focusRetryDeadline = (Get-Date).AddSeconds(10)
# Strg+C als Tastatureingabe empfangen, damit es wie 'c' behandelt wird.
try { [Console]::TreatControlCAsInput = $true } catch { Write-Verbose "Strg+C-Verhalten nicht umstellbar: $($_.Exception.Message)" }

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

    # Bildaufbau (reine Berechnung, siehe TUI.Render.ps1)
    $size = Get-TuiConsoleSize
    $jsonProgress = 0.0
    $jsonLines = $null
    if ($jsonHold) {
        $jsonLines = @((ConvertTo-TuiConfigObject -State $state | ConvertTo-Json -Depth 5) -split "`r?`n")
        $jsonProgress = [Math]::Min(1.0, ($now - $jsonScrollStart).TotalSeconds / 5.0)
    }
    $countdownSeconds = if ($countdownActive) { $remaining } else { -1 }

    $rows = ConvertTo-TuiScreen -State $state `
        -Width $size.Width -Height $size.Height `
        -Title ("  WinMaintenance TUI v{0}   config: {1}" -f $scriptVersion, $ConfigPath) `
        -CountdownSeconds $countdownSeconds `
        -ShowSaved:$showSaved -ShowCancelled:$showCancelled `
        -JsonLines $jsonLines -JsonProgress $jsonProgress

    Write-TuiScreen -Rows $rows

    # Nach dem ersten gezeichneten Bild den Fokus erneut anfordern und
    # bestaetigen: Der erste Aufruf vor dem Zeichnen greift bei einem gerade
    # erzeugten Fenster noch nicht immer.
    if (-not $focusApplied) {
        Set-TuiWindowActive
        $focusApplied = $true
        $focusConfirmed = Test-TuiWindowActive
        $focusRetryAt = $now.AddSeconds(1)
    }
    elseif (-not $focusConfirmed -and $now -ge $focusRetryAt -and $now -le $focusRetryDeadline) {
        # Noch kein Vordergrund: In den ersten Sekunden erneut anfordern,
        # damit der Countdown mit einer echten Taste endet. Sobald der Fokus
        # bestaetigt ist, wird er nicht mehr angetastet.
        Set-TuiWindowActive
        $focusConfirmed = Test-TuiWindowActive
        $focusRetryAt = $now.AddSeconds(1)
    }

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
            $configSaved = $true
            $showSaved = $true
            $showCancelled = $false
        }
        'start' {
            Export-TuiConfig -State $state -Path $ConfigPath
            $configSaved = $true
            $showCancelled = $false
            $started = $true
        }
        'abbrechen' { $script:cancelled = $true }
        'weiter' { $showCancelled = $false }
    }
    if ($script:cancelled) { break }
}

try { [Console]::TreatControlCAsInput = $false } catch { Write-Verbose "Strg+C-Verhalten nicht zuruecksetzbar: $($_.Exception.Message)" }
[Console]::CursorVisible = $true
[Console]::Clear()
if ($started) {
    Write-Host "Konfiguration gespeichert. Wartung wird gestartet. WinMaintenance v$scriptVersion" -ForegroundColor Green
    Write-Host "Config: $ConfigPath" -ForegroundColor DarkGray
    Write-Host "Mit 'c' (gestuft) oder Strg+C kann der Wartungslauf abgebrochen werden; Esc nimmt einen Abbruch zurueck." -ForegroundColor Yellow
    Write-Host "Mit Taste 's' kann der PC nach Wartungsende heruntergefahren werden (auch bei Fehlern; nochmal 's' nimmt das zurueck)." -ForegroundColor Yellow
    Write-Host "Mit Taste 'r' kann der PC nach Wartungsende neu gestartet werden (auch bei Fehlern; nochmal 'r' nimmt das zurueck)." -ForegroundColor Yellow
    Write-Host "'s' und 'r' schliessen sich aus." -ForegroundColor Yellow
    exit 0
} else {
    if ($configSaved) {
        Write-Host "Abgebrochen (Konfiguration wurde gespeichert, kein Start)." -ForegroundColor Yellow
    }
    else {
        Write-Host "Abgebrochen (keine Aenderungen gespeichert, kein Start)." -ForegroundColor Yellow
    }
    exit 1
}

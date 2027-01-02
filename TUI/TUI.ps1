<#
.SYNOPSIS
    TUI-Mockup J - verfeinerte Variante I (Countdown, Hold-JSON, Enter=Start).
.DESCRIPTION
    - Normalansicht: Auswahlmenue. Auswahl ↑/↓ oder Tab + Leer, ←/→ Timeout +/-, J=JSON-Vorschau.
      Bild↓ oeffnet die Detaileinstellungen des markierten Punkts (Details-Spalte);
      dort waehlen ↑/↓ eine Option, Leer schaltet, Bild↓ springt zum naechsten
      feinkonfigurierbaren Punkt, Bild↑ kehrt zurueck, Ende (halten) zeigt den
      Detailblock rechts.
      Mit -DisableWatchdog sind die Timeout-Werte ausgegraut und fest.
    - Enter: Konfiguration speichern + Wartung starten.
    - Esc: abbrechen (kein Speichern, kein Start).
    - F2: nur speichern.
    - F3: im Verzeichnis-Editor Modus je Eintrag umschalten (samt Inhalt / falls leer).
    - F5: Standardwerte wiederherstellen.
    - 'J' (gehalten): JSON-Vorschau einblenden und ueber 5 s zum Ende scrollen.
    - Solange keine Taste gedrueckt: Countdown 'Start der Wartung in ... Sekunden' (10 s).
    - Inkrementelles Neuzeichnen: nur geaenderte Zeilen werden aktualisiert.

    Zustand, Tastenlogik und Konfigurationsdatei liegen in 'TUI.State.ps1',
    die Zeichenbausteine und der Bildaufbau in 'TUI.Render.ps1'. Diese Datei
    steuert nur noch Ablauf, Countdown und Tastaturabfrage.
#>
param(
    [string]$ConfigPath,
    [switch]$WslPasswordRequired,
    [switch]$WslUnavailable,
    [string]$WslBlockedReason,
    [switch]$SkipElevation,
    [switch]$DisableWatchdog,
    [string]$PendingRebootReason = '',
    [switch]$ServicingActive,
    [string]$ServicingActiveReason = '',
    [switch]$MikTexNoElevation,
    [switch]$ActiveRun,
    [string]$ActiveRunMessage = ''
)
if (-not $ConfigPath) { $ConfigPath = Join-Path $PSScriptRoot 'WinMaintenance.mock.json' }
if (-not $WslBlockedReason -and $WslUnavailable) {
    $WslBlockedReason = 'WSL mit einem apt-gesteuerten Unix ist nicht verfuegbar.'
}

# Dauerhafter Hinweis im Auswahlbild: Der Neustart-Status wird vor dem Start
# des TUI ermittelt und hier angezeigt, damit die Warnung nicht erst im
# bereits laufenden Wartungsskript erscheint.
$noticeLines = @()
if (-not [string]::IsNullOrWhiteSpace($PendingRebootReason)) {
    $noticeLines += "Neustart ausstehend: $PendingRebootReason."
    $noticeLines += 'Ein Neustart vor dem Lauf wird empfohlen (Installer-Updates: 1618/3010).'
}
if ($ServicingActive) {
    $noticeLines += 'Windows-Servicing ist aktiv: SFC ScanNow und DISM sind deaktiviert, ebenso die WinSxS-Bereinigung.'
    if (-not [string]::IsNullOrWhiteSpace($ServicingActiveReason)) {
        $noticeLines += "Grund: $ServicingActiveReason. Nach einem Neustart stehen sie wieder zur Verfuegung."
    }
    else {
        $noticeLines += 'Nach einem Neustart stehen sie wieder zur Verfuegung.'
    }
}
# Bei aktivem Servicing bleiben die Reparaturschritte in der Anzeige gesperrt.
# Entwickler-Caches leeren hat keinen eigenen TUI-Eintrag: der Punkt laeuft
# automatisch mit der Datentraegerbereinigung, sobald diese aktiv ist.
# Die gespeicherte Auswahl wird nicht veraendert; sie gilt beim naechsten Lauf
# ohne aktives Servicing wieder.
$blockedSteps = @{}
if ($ServicingActive) {
    foreach ($blockedStepId in @('Sfc1', 'Dism', 'Sfc2', 'ComponentCleanup')) {
        $blockedSteps[$blockedStepId] = $ServicingActiveReason
    }
}
if ($ActiveRun) {
    if ([string]::IsNullOrWhiteSpace($ActiveRunMessage)) {
        $ActiveRunMessage = 'Die gestartete Vollwartung ist noch aktiv.'
    }
    $noticeLines += $ActiveRunMessage
    $noticeLines += 'Konfigurationsaenderungen sind moeglich (F2); ein neuer Lauf ist waehrenddessen gesperrt.'
}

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

# Gemeinsamer Programmkatalog aus dem Modul, damit die Detailseite von #3
# dieselben stabilen Ids verwendet wie die spaetere Ausfuehrung.
$additionalProgramCatalog = @()
if ($manifestPath -and (Test-Path -LiteralPath $manifestPath)) {
    try {
        $loadedModule = Import-Module $manifestPath -Force -PassThru -ErrorAction Stop
        $additionalProgramCatalog = @(& $loadedModule { @(Get-AdditionalProgramCatalog) })
    }
    catch {
        Write-Verbose "Programmkatalog konnte nicht geladen werden: $($_.Exception.Message)"
    }
}

$state = New-TuiState -ElevationAvailable:(-not $SkipElevation) -WslAvailable:([string]::IsNullOrWhiteSpace($WslBlockedReason)) -WslPasswordRequired:$WslPasswordRequired -WslBlockedReason $WslBlockedReason -DisableWatchdog:$DisableWatchdog -BlockedSteps $blockedSteps -MikTexRequiresElevation:(-not $MikTexNoElevation) -StartBlocked:$ActiveRun -StartBlockedReason $ActiveRunMessage -AdditionalProgramCatalog $additionalProgramCatalog
$configImport = Import-TuiConfig -State $state -Path $ConfigPath
if ($null -ne $configImport -and $configImport.Invalid) {
    $noticeLines += [string]$configImport.Message
}
# Nach dem Laden der Konfiguration Abhaengigkeiten anwenden
Update-TuiDependency -State $state

$showSaved = $false

# Der Countdown laeuft im normalen Modus immer; bei einem aktiven
# parallelen Lauf ist der Start gesperrt und es gibt keinen Countdown.
$countdownActive = -not $ActiveRun
$countdownEnd = (Get-Date).AddSeconds(10)
$jsonLastKey = [DateTime]::MinValue
$jsonScrollStart = (Get-Date)
$jsonHolding = $false
$detailLastKey = [DateTime]::MinValue
$showCancelled = $false
$showSaved = $false
# Kurze Statuszeile im TUI (z. B. WSL-Passwortpruefung).
$statusMessage = ''
$statusColor = 'Yellow'
$script:cancelled = $false
$started = $false
$configSaved = $false
# Fuer die Zeitmessung im Hauptskript: Zeitstempel des ersten gezeichneten
# Bildes in UTC-Ticks in die von dort vorgegebene Datei schreiben.
$tuiTimingFile = $env:WINMAINTENANCE_TUI_TIMING_FILE
$tuiTimingWritten = $false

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

    if ($countdownActive -and $null -eq $state.editor -and $now -ge $countdownEnd) {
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
    $showDetailBlock = ([string]$state.page -eq 'detail') -and (($now - $detailLastKey).TotalSeconds -lt 0.8)

    $rows = ConvertTo-TuiScreen -State $state `
        -Width $size.Width -Height $size.Height `
        -Title ("  WinMaintenance TUI v{0}   config: {1}" -f $scriptVersion, $ConfigPath) `
        -CountdownSeconds $countdownSeconds `
        -ShowSaved:$showSaved -ShowCancelled:$showCancelled `
        -StatusMessage $statusMessage -StatusColor $statusColor `
        -NoticeLines $noticeLines `
        -JsonLines $jsonLines -JsonProgress $jsonProgress `
        -ShowDetailBlock:$showDetailBlock

    Write-TuiScreen -Rows $rows
    if (-not $tuiTimingWritten -and -not [string]::IsNullOrWhiteSpace($tuiTimingFile)) {
        try {
            [IO.File]::WriteAllText($tuiTimingFile, [DateTime]::UtcNow.Ticks.ToString([Globalization.CultureInfo]::InvariantCulture), (New-Object Text.UTF8Encoding($false)))
        }
        catch {
            Write-Verbose "TUI-Zeitstempel nicht schreibbar: $($_.Exception.Message)"
        }
        $tuiTimingWritten = $true
    }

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
        if ($countdownActive -and $null -eq $state.editor -and (Get-Date) -ge $countdownEnd) { break }
    }
    if ($countdownActive -and $null -eq $state.editor -and (Get-Date) -ge $countdownEnd) { continue }

    if (-not [Console]::KeyAvailable) { continue }

    $key = [Console]::ReadKey($true)

    $showSaved = $false
    $statusMessage = ''

    if ($null -ne $state.editor) {
        $editorAction = Invoke-TuiEditorKey -State $state -Key $key
        if ($editorAction -eq 'editor-apply') {
            $statusMessage = 'Liste übernommen - F2 speichert die Konfiguration.'
            $statusColor = 'Green'
        }
        elseif ($editorAction -eq 'editor-cancel') {
            $statusMessage = 'Bearbeitung verworfen.'
            $statusColor = 'Yellow'
        }
        $showCancelled = $false
        continue
    }

    $action = Invoke-TuiKey -State $state -Key $key

    if ($countdownActive) {
        # Jede Taste beendet den Countdown; Enter startet sofort.
        $countdownActive = $false
        $showCancelled = $true
    }

    switch ($action) {
        'json' { $jsonLastKey = Get-Date; $showCancelled = $false }
        'detail-block' { $detailLastKey = Get-Date; $showCancelled = $false }
        'detail-edit' {
            $null = Open-TuiDirectoryEditor -State $state
            $showCancelled = $false
        }
        'detail-missing' {
            $missingStep = $state.steps[$state.cursor]
            $statusMessage = "Keine Detaileinstellungen: #$($state.cursor + 1) $($missingStep.name) hat keine Unterpunkte."
            $statusColor = 'Yellow'
            $showCancelled = $false
        }
        'detail-suggestion' {
            $statusMessage = 'Vorschlag: Definitionen-Update mit aktiviert.'
            $statusColor = 'Green'
            $showCancelled = $false
        }
        'start-blocked' {
            $blockedText = [string]$state.startBlockedReason
            if ([string]::IsNullOrWhiteSpace($blockedText)) {
                $blockedText = 'Die gestartete Vollwartung ist noch aktiv.'
            }
            $statusMessage = "Start nicht moeglich: $blockedText"
            $statusColor = 'Yellow'
            $showCancelled = $false
        }
        'wsl-prompt' {
            # Aktivieren von Linux-Systeme mit fehlendem WSL-Passwort:
            # sofortige Passwortabfrage.
            $credential = $null
            if ($manifestPath -and (Test-Path -LiteralPath $manifestPath)) {
                try {
                    Import-Module $manifestPath -Force -ErrorAction Stop
                    # Fuer die Passwortabfrage den normalen Konsolenmodus
                    # herstellen (Cursor sichtbar, Strg+C bricht ab).
                    try { [Console]::TreatControlCAsInput = $false } catch { Write-Verbose "Strg+C nicht umstellbar: $($_.Exception.Message)" }
                    [Console]::CursorVisible = $true
                    $credential = Confirm-WslSudoCredential
                }
                catch {
                    $credential = $null
                }
                finally {
                    [Console]::CursorVisible = $false
                    try { [Console]::TreatControlCAsInput = $true } catch { Write-Verbose "Strg+C nicht zuruecksetzbar: $($_.Exception.Message)" }
                }
            }

            $linuxStepIndex = Find-TuiStepIndex -State $state -Id 'LinuxSystems'
            if ($null -ne $credential -and $credential.Success) {
                if ($linuxStepIndex -ge 0) { $state.steps[$linuxStepIndex].enabled = $true }
                $state.wslPasswordRequired = $false
                $statusMessage = 'sudo-Passwort geprueft; Linux-Systeme aktiviert.'
                $statusColor = 'Green'
            }
            else {
                if ($linuxStepIndex -ge 0) { $state.steps[$linuxStepIndex].enabled = $false }
                if ($null -ne $credential) {
                    $statusMessage = "Linux-Systeme deaktiviert: $($credential.Message)"
                }
                else {
                    $statusMessage = 'Linux-Systeme deaktiviert: Passwortpruefung nicht moeglich.'
                }
                $statusColor = 'Yellow'
            }
            $showCancelled = $false

            # Die Passwortabfrage schreibt unter das TUI; neu zeichnen.
            try { [Console]::Clear() } catch { Clear-Host }
            $script:prevRows = @()
        }
        'wsl-unavailable' {
            $statusMessage = if (-not [string]::IsNullOrWhiteSpace($state.wslBlockedReason)) {
                $state.wslBlockedReason
            }
            else {
                'WSL mit einem apt-gesteuerten Unix ist nicht verfuegbar.'
            }
            $statusColor = 'Yellow'
            $showCancelled = $false
        }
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
    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        # Windows PowerShell 5.1 zeichnet Write-Progress klassisch in den
        # oberen Fensterzeilen (ab Zeile 3, etwa 8 Zeilen hoch) und wuerde
        # sonst die Steuerungshinweise ueberdecken. Die Leerzeilen schieben
        # den Hinweisblock unter den Fortschrittsbereich; PowerShell 7 bleibt
        # unveraendert.
        for ($blankLine = 0; $blankLine -lt 8; $blankLine++) {
            Write-Host ''
        }
    }
    Write-Host "Das laufende Wartungsskript kann weiterhin manuell beeinflusst werden:" -ForegroundColor Yellow
    Write-Host "Die Taste 't' schaltet den Watchdog (Zeitbegrenzung je Schritt) aus- und wieder ein." -ForegroundColor Yellow
    Write-Host "Die Taste 'n' ueberspringt den aktuellen Wartungsabschnitt und setzt beim naechsten fort. 1 x 'n' bewirkt einen `"sanften`" Abbruch der aktuellen Taetigkeit, 2 x 'n' einen harten Abbruch." -ForegroundColor Yellow
    Write-Host "Die Taste 'c' beendet den aktuellen Wartungsschritt und im Anschluss das gesamte Wartungsskript. 1 x 'c' bis 4 x 'c' staffelt hierbei die Drastik und Schnelle des Beendens. Strg+c entspricht 4 x 'c'." -ForegroundColor Yellow
    Write-Host "Esc nimmt ein Ueberspringen bzw. Beenden zurueck, solange dies noch moeglich ist." -ForegroundColor Yellow
    Write-Host "Ein 'c' im Ueberspringmodus wechselt zum Abbruch, ein 'n' im Abbruchmodus zum Ueberspringen - solange der Wechsel noch moeglich ist." -ForegroundColor Yellow
    Write-Host "Das Verhalten des Rechners nach Abschluss der Wartung wird mit den Tasten 'r' (Reboot/Neustart) und 's' (Shutdown/Herunterfahren) gesteuert. Ein zweiter Tastendruck nimmt die Einstellung wieder zurueck." -ForegroundColor Yellow
    if ($DisableWatchdog) {
        Write-Host "Der Watchdog ist fuer diesen Lauf bereits deaktiviert (-DisableWatchdog); 't' aktiviert ihn wieder." -ForegroundColor Yellow
    }
    exit 0
} else {
    if ($configSaved) {
        Write-Host "WinMaintenance v$scriptVersion abgebrochen (Konfiguration wurde gespeichert, kein Start)." -ForegroundColor Yellow
    }
    else {
        Write-Host "WinMaintenance v$scriptVersion abgebrochen (keine Aenderungen gespeichert, kein Start)." -ForegroundColor Yellow
    }
    exit 1
}

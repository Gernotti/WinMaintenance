function Write-MaintenanceProgress {
    <#
    .SYNOPSIS
        Aktualisiert die beiden Fortschrittsbalken der Vollwartung.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Zeigt waehrend eines Wartungslaufs
        zwei Balken an:

        - Id 1: Gesamtfortschritt ueber alle Schritte.
        - Id 2: Fortschritt des aktuellen Schritts.

        Die Funktion schreibt nur, wenn das aufrufende Skript einen
        Fortschrittszustand gesetzt hat ('$script:ProgressState'); ohne
        Zustand oder bei deaktivierter Anzeige kehrt sie sofort zurueck.

        Der Zeitfortschritt des aktuellen Schritts folgt einer asymptotischen
        Kurve: Bei der erwarteten Dauer steht der Balken etwa bei 71 %, danach
        naehert er sich langsam 99 %. So bleibt die Anzeige auch bei
        unbekannten Verlaeufen in Bewegung, ohne vorzeitig 100 % zu behaupten.

        Drei Zwischenergebnisse korrigieren den Balken nach oben:

        - ein vom Werkzeug gemeldeter Prozentwert (z. B. sfc/DISM),
        - der Abschluss eines Unterabschnitts (z. B. Steam innerhalb von
          'Spiele aktualisieren'), dessen historischer Zeitanteil aus den
          Tageslogs stammt,
        - die tatsaechliche Dauer bereits erledigter Schritte im Gesamtbalken.

        Der angezeigte Prozentwert faellt nie zurueck.

    .PARAMETER StepName
        Beginnt einen neuen Schritt: setzt Name, erwartete Dauer und
        Startzeit. Ohne Angabe wird der laufende Schritt aktualisiert.

    .PARAMETER ExpectedSeconds
        Erwartete Dauer des Schritts in Sekunden (Median aus den Tageslogs
        oder Vorgabewert).

    .PARAMETER StepIndex
        Position des Schritts im Ablauf (nur fuer die Statuszeile).

    .PARAMETER SubSteps
        Unterabschnitte des aktuellen Schritts mit ihrem historischen
        Zeitanteil (0..1). Leer, wenn keine Daten vorliegen.

    .PARAMETER StepPercent
        Prozentwert des aktuellen Schritts (0-100). Werte kleiner 0
        bedeuten "unbekannt" und aktivieren den Zeitfortschritt.

    .PARAMETER CompleteStep
        Schliesst den aktuellen Schritt ab: Balken Id 2 wird entfernt und die
        tatsaechliche Dauer als erledigt gezaehlt.

    .EXAMPLE
        Write-MaintenanceProgress -StepName 'SFC' -ExpectedSeconds 300 -StepIndex 2

    .EXAMPLE
        Write-MaintenanceProgress -StepPercent 42

    .EXAMPLE
        Write-MaintenanceProgress -CompleteStep
    #>
    [CmdletBinding()]
    param(
        [string]$StepName,

        [double]$ExpectedSeconds = 0,

        [int]$StepIndex = 0,

        [System.Collections.IDictionary]$SubSteps = $null,

        [double]$StepPercent = -1,

        [switch]$CompleteStep
    )

    $state = $script:ProgressState
    if ($null -eq $state -or -not $state.Enabled) {
        return
    }

    # Fehlende Eigenschaften aelterer Aufrufer und Testzustaende ergaenzen.
    $defaults = @{
        TotalExpectedSeconds = 0.0
        CompletedSeconds = 0.0
        CurrentExpectedSeconds = 0.0
        StepStart = $null
        StepPercent = -1.0
        StepName = ''
        StepIndex = 0
        StepCount = 0
        StepSubSteps = $null
        StepCompletedShare = 0.0
        StepLogOffset = 0L
        StepPartialLine = ''
        CompletedSubSteps = @{}
        CompletedStepNames = @()
        StepExpectedSeconds = @{}
        ActiveStepNames = @()
        OverallPercent = 0
    }
    foreach ($key in $defaults.Keys) {
        if ($null -eq $state.PSObject.Properties[$key]) {
            $state | Add-Member -NotePropertyName $key -NotePropertyValue $defaults[$key]
        }
    }

    if ($StepName) {
        $state.StepName = $StepName
        $state.CurrentExpectedSeconds = if ($ExpectedSeconds -gt 0) { $ExpectedSeconds } else { 60 }
        $state.StepStart = [datetime]::UtcNow
        $state.StepPercent = -1
        $state.StepCompletedShare = 0.0
        $state.StepSubSteps = $SubSteps
        $state.CompletedSubSteps = @{}
        $state.StepPartialLine = ''
        $state.StepLogOffset = 0L
        if (-not [string]::IsNullOrWhiteSpace($script:MaintenanceLogFile) -and
            (Test-Path -LiteralPath $script:MaintenanceLogFile)) {
            try {
                $state.StepLogOffset = [long](Get-Item -LiteralPath $script:MaintenanceLogFile).Length
            }
            catch {
                $state.StepLogOffset = 0L
            }
        }
        if ($StepIndex -gt 0) {
            $state.StepIndex = $StepIndex
        }
    }

    if ($CompleteStep) {
        $elapsed = 0.0
        if ($null -ne $state.StepStart) {
            $elapsed = ([datetime]::UtcNow - [datetime]$state.StepStart).TotalSeconds
        }
        if ($elapsed -lt 0) {
            $elapsed = 0
        }

        $completedNames = @($state.CompletedStepNames)
        if (-not [string]::IsNullOrWhiteSpace($state.StepName) -and $completedNames -notcontains $state.StepName) {
            $state.CompletedSeconds = [double]$state.CompletedSeconds + $elapsed
            $state.CompletedStepNames = @($completedNames + $state.StepName)
        }

        Write-Progress -Id 2 -Activity $state.StepName -Completed
        $state.CurrentExpectedSeconds = 0
        $state.StepPercent = -1
        $state.StepCompletedShare = 0
        $state.StepSubSteps = $null
        $state.StepPartialLine = ''
        $state.StepName = ''
        $state.StepStart = $null
        return
    }

    if (-not $state.StepName) {
        return
    }

    # Abgeschlossene Unterabschnitte aus der laufenden Logdatei nachziehen.
    Update-MaintenanceProgressSubStep -State $state -LogPath $script:MaintenanceLogFile

    $elapsedSeconds = 0.0
    if ($null -ne $state.StepStart) {
        $elapsedSeconds = ([datetime]::UtcNow - [datetime]$state.StepStart).TotalSeconds
    }
    if ($elapsedSeconds -lt 0) {
        $elapsedSeconds = 0
    }
    $expected = [math]::Max([double]$state.CurrentExpectedSeconds, 1.0)

    # Asymptotische Zeitkurve: 1 - exp(-1,25 * verstrichen / erwartet).
    # Bei 100 % der erwarteten Dauer sind das rund 71 %; danach naehert sich
    # der Wert 99 %. Der Balken bleibt dadurch auch bei Ueberziehung bewegt.
    $timeShare = 1 - [math]::Exp(-1.25 * ($elapsedSeconds / $expected))
    $timeShare = [math]::Min([math]::Max($timeShare, 0), 0.99)

    # Vom Werkzeug gemeldeter Prozentwert; nur der hoechste zaehlt.
    if ($StepPercent -ge 0) {
        if ($StepPercent -gt $state.StepPercent) {
            $state.StepPercent = $StepPercent
        }
    }
    $reportedShare = -1.0
    if ($state.StepPercent -ge 0) {
        $reportedShare = [math]::Min([double]$state.StepPercent / 100, 1.0)
    }

    # Der hoechste der drei Naeherungswerte gewinnt: Zeitkurve,
    # abgeschlossene Unterabschnitte, gemeldeter Prozentwert.
    $stepShare = [math]::Max($timeShare, [double]$state.StepCompletedShare)
    if ($reportedShare -ge 0) {
        $stepShare = [math]::Max($stepShare, $reportedShare)
    }
    $stepShare = [math]::Min([math]::Max($stepShare, 0), 0.99)

    # Gesamtbalken: erledigte Schritte mit ihrer tatsaechlichen Dauer, der
    # laufende Schritt mit erwarteter Dauer (oder verstrichener Zeit, wenn er
    # sein Budget ueberschreitet), die folgenden Schritte als Reserve.
    $upcomingSeconds = 0.0
    $expectedMap = $state.StepExpectedSeconds
    if ($null -ne $expectedMap -and $expectedMap -is [System.Collections.IDictionary]) {
        foreach ($name in @($state.ActiveStepNames)) {
            if ($name -eq $state.StepName) {
                continue
            }
            if (@($state.CompletedStepNames) -contains $name) {
                continue
            }
            if ($expectedMap.Contains($name)) {
                $upcomingSeconds += [double]$expectedMap[$name]
            }
        }
    }

    $currentSpan = [math]::Max([double]$state.CurrentExpectedSeconds, $elapsedSeconds)
    $denominator = [double]$state.CompletedSeconds + $currentSpan + $upcomingSeconds
    if (@($state.ActiveStepNames).Count -eq 0) {
        # Aeltere Aufrufer (und Tests) kennen keine aktive Schrittliste;
        # dann gilt weiter die feste Gesamtschaetzung.
        $denominator = [math]::Max([double]$state.TotalExpectedSeconds, 1.0)
    }
    elseif ($denominator -le 0) {
        $denominator = [math]::Max([double]$state.TotalExpectedSeconds, 1.0)
    }

    $overallFraction = ([double]$state.CompletedSeconds + ($currentSpan * $stepShare)) / $denominator
    $overallPercent = [int][math]::Round([math]::Min([math]::Max($overallFraction, 0), 1) * 100)
    if ($overallPercent -lt [int]$state.OverallPercent) {
        $overallPercent = [int]$state.OverallPercent
    }
    else {
        $state.OverallPercent = $overallPercent
    }
    $overallPercent = [math]::Min($overallPercent, 99)

    $stepPercentRounded = [int][math]::Round($stepShare * 100)
    if ($stepPercentRounded -gt 99) {
        $stepPercentRounded = 99
    }

    $overallStatus = "Schritt $($state.StepIndex)/$($state.StepCount): $($state.StepName)"
    Write-Progress -Id 1 -Activity 'Windows-Vollwartung' -Status $overallStatus -PercentComplete $overallPercent

    $stepStatus = "$stepPercentRounded %"
    if ($reportedShare -lt 0) {
        $stepStatus += ' (geschaetzt)'
    }
    Write-Progress -Id 2 -ParentId 1 -Activity $state.StepName -Status $stepStatus -PercentComplete $stepPercentRounded
}

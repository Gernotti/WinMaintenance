function Write-MaintenanceProgress {
    <#
    .SYNOPSIS
        Aktualisiert die beiden Fortschrittsbalken der Vollwartung.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Zeigt waehrend eines Wartungslaufs
        zwei Balken an:

        - Id 1: Gesamtfortschritt ueber alle Schritte, gewichtet nach den
          erwarteten Laufzeiten.
        - Id 2: Fortschritt des aktuellen Schritts.

        Die Funktion schreibt nur, wenn das aufrufende Skript einen
        Fortschrittszustand gesetzt hat ('$script:ProgressState'); ohne
        Zustand oder bei deaktivierter Anzeige kehrt sie sofort zurueck.

        Der Prozentwert des aktuellen Schritts kommt entweder aus der Ausgabe
        des Werkzeugs (z. B. 'Ueberpruefung 31 % abgeschlossen.' von sfc bzw.
        dem Fortschrittsbalken von DISM) oder aus dem Verhaeltnis von
        verstrichener Zeit zur erwarteten Dauer. Ein gemeldeter Prozentwert
        hat Vorrang.

    .PARAMETER StepName
        Beginnt einen neuen Schritt: setzt Name, erwartete Dauer und
        Startzeit. Ohne Angabe wird der laufende Schritt aktualisiert.

    .PARAMETER ExpectedSeconds
        Erwartete Dauer des Schritts in Sekunden (fuer den Zeitfortschritt).

    .PARAMETER StepIndex
        Position des Schritts im Ablauf (nur fuer die Statuszeile).

    .PARAMETER StepPercent
        Prozentwert des aktuellen Schritts (0-100). Werte kleiner 0
        bedeuten "unbekannt" und aktivieren den Zeitfortschritt.

    .PARAMETER CompleteStep
        Schliesst den aktuellen Schritt ab: Balken Id 2 wird entfernt und die
        erwartete Dauer als erledigt gezaehlt.

    .EXAMPLE
        Write-MaintenanceProgress -StepName 'SFC (erste Runde)' -ExpectedSeconds 300 -StepIndex 2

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

        [double]$StepPercent = -1,

        [switch]$CompleteStep
    )

    $state = $script:ProgressState
    if ($null -eq $state -or -not $state.Enabled) {
        return
    }

    if ($StepName) {
        $state.StepName = $StepName
        $state.CurrentExpectedSeconds = if ($ExpectedSeconds -gt 0) { $ExpectedSeconds } else { 60 }
        $state.StepStart = [datetime]::UtcNow
        $state.StepPercent = 0
        if ($StepIndex -gt 0) {
            $state.StepIndex = $StepIndex
        }
    }

    if ($CompleteStep) {
        Write-Progress -Id 2 -Activity $state.StepName -Completed
        $state.CompletedSeconds += $state.CurrentExpectedSeconds
        $state.CurrentExpectedSeconds = 0
        $state.StepPercent = -1
        return
    }

    if ($StepPercent -ge 0 -and $state.StepName) {
        if ($StepPercent -gt $state.StepPercent) {
            $state.StepPercent = $StepPercent
        }
    }

    if (-not $state.StepName) {
        return
    }

    # Anteil des aktuellen Schritts: gemeldeter Prozentwert vor Zeitfortschritt.
    $stepFraction = 0
    if ($state.StepPercent -ge 0) {
        $stepFraction = [math]::Min($state.StepPercent / 100, 1)
    }
    elseif ($state.CurrentExpectedSeconds -gt 0 -and $state.StepStart) {
        $elapsedSeconds = ([datetime]::UtcNow - $state.StepStart).TotalSeconds
        # Zeitfortschritt nie auf 100 % laufen lassen; der Abschluss setzt ihn.
        $stepFraction = [math]::Min($elapsedSeconds / $state.CurrentExpectedSeconds, 0.99)
    }

    $overallFraction = 0
    if ($state.TotalExpectedSeconds -gt 0) {
        $overallFraction = ($state.CompletedSeconds + ($state.CurrentExpectedSeconds * $stepFraction)) / $state.TotalExpectedSeconds
    }
    $overallPercent = [int][math]::Round([math]::Min([math]::Max($overallFraction, 0), 1) * 100)
    $stepPercentRounded = [int][math]::Round($stepFraction * 100)

    $overallStatus = "Schritt $($state.StepIndex)/$($state.StepCount): $($state.StepName)"
    Write-Progress -Id 1 -Activity 'Windows-Vollwartung' -Status $overallStatus -PercentComplete $overallPercent

    $stepStatus = "$stepPercentRounded %"
    if ($state.StepPercent -lt 0) {
        $stepStatus += ' (geschaetzt)'
    }
    Write-Progress -Id 2 -ParentId 1 -Activity $state.StepName -Status $stepStatus -PercentComplete $stepPercentRounded
}

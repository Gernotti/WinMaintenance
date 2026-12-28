function Write-MaintenanceProgress {
    <#
    .SYNOPSIS
        Aktualisiert die beiden Fortschrittsbalken der Vollwartung.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Zeigt waehrend eines Wartungslaufs
        zwei Balken an:

        - Id 1: Gesamtfortschritt ueber alle Schritte. Die Aktivitaet heisst
          'Windows-Wartung', im Balken stehen links 'ca. <Prozent>%  |
          Schritt <n>/<gesamt>:' und rechts der Name des aktuellen Schritts.
        - Id 2: Fortschritt des aktuellen Schritts. Die Aktivitaet heisst
          'Hauptschritt #<n>'; im Balken stehen links 'ca. <Prozent>%  |
          Unterpunkt <i>/<gesamt>:' und rechts der aktuelle Unterpunkt. Ohne
          Unterabschnitte bleibt der rechte Teil leer.

        Beide Balken sind gleich lang und beginnen an derselben Spalte; Id 2
        ist deshalb kein Kindbalken von Id 1 mehr. Die Fuellung des Balkens
        selbst folgt unveraendert dem uebergebenen Prozentwert.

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
        PowerActionState = $null
        SkipState = $null
        AbortState = $null
        ClassicHostColorsSaved = $false
        OriginalProgressForegroundColor = $null
        OriginalProgressBackgroundColor = $null
    }
    foreach ($key in $defaults.Keys) {
        if ($null -eq $state.PSObject.Properties[$key]) {
            $state | Add-Member -NotePropertyName $key -NotePropertyValue $defaults[$key]
        }
    }

    $powerAction = 'None'
    if ($null -ne $state.PowerActionState) {
        if ($state.PowerActionState -is [System.Collections.IDictionary] -and $state.PowerActionState.Contains('Value')) {
            $powerAction = [string]$state.PowerActionState['Value']
        }
        elseif ($null -ne $state.PowerActionState.PSObject.Properties['Value']) {
            $powerAction = [string]$state.PowerActionState.Value
        }
    }
    $skipStage = 0
    if ($null -ne $state.SkipState) {
        if ($state.SkipState -is [System.Collections.IDictionary] -and $state.SkipState.Contains('stage')) {
            $skipStage = [int]$state.SkipState['stage']
        }
        elseif ($null -ne $state.SkipState.PSObject.Properties['stage']) {
            $skipStage = [int]$state.SkipState.stage
        }
    }
    $abortStage = 0
    if ($null -ne $state.AbortState) {
        if ($state.AbortState -is [System.Collections.IDictionary] -and $state.AbortState.Contains('stage')) {
            $abortStage = [int]$state.AbortState['stage']
        }
        elseif ($null -ne $state.AbortState.PSObject.Properties['stage']) {
            $abortStage = [int]$state.AbortState.stage
        }
    }

    $styleVariable = Get-Variable -Name PSStyle -ValueOnly -ErrorAction SilentlyContinue
    $ansiView = $false
    if ($null -ne $styleVariable -and $null -ne $styleVariable.Progress) {
        $ansiView = ([string]$styleVariable.Progress.View -eq 'Minimal')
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
        # Ohne aktiven Schritt gibt es nichts abzuschliessen. Der Aufruf muss
        # idempotent sein: Write-Progress lehnt unter Windows PowerShell 5.1
        # eine leere Activity ab (ParameterArgumentValidationErrorEmptyStringNotAllowed).
        if ([string]::IsNullOrWhiteSpace($state.StepName)) {
            return
        }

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

        if (-not $ansiView) {
            $completedStyle = Get-MaintenanceProgressVisualStyle -PowerAction $powerAction -SkipStage 0 -AbortStage 0
            Set-MaintenanceProgressHostColor -State $state -Color $completedStyle.ClassicColor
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

    # Aktuellen Unterpunkt bestimmen: der erste noch nicht abgeschlossene
    # Eintrag in der historischen Reihenfolge. Ohne Unterabschnitte bleibt
    # der rechte Teil des zweiten Balkens leer.
    $subStepCount = 0
    $subStepIndex = 0
    $subStepName = ''
    if ($null -ne $state.StepSubSteps -and $state.StepSubSteps.Count -gt 0) {
        $subStepNames = @($state.StepSubSteps.Keys)
        $subStepCount = $subStepNames.Count
        for ($subIndex = 0; $subIndex -lt $subStepCount; $subIndex++) {
            $candidate = [string]$subStepNames[$subIndex]
            if (-not $state.CompletedSubSteps.ContainsKey($candidate)) {
                $subStepIndex = $subIndex + 1
                $subStepName = $candidate
                break
            }
        }
        if ($subStepIndex -eq 0) {
            # Alle Unterpunkte abgeschlossen: den letzten stehen lassen.
            $subStepIndex = $subStepCount
            $subStepName = [string]$subStepNames[$subStepCount - 1]
        }
    }

    # Beide Balken beginnen an derselben Spalte und sind gleich lang. Die
    # Marker fuer Sonderzustaende erhalten in beiden Balken denselben Platz;
    # Id 2 ist kein Kindbalken mehr (kein zusaetzlicher Einzug).
    $style = Get-MaintenanceProgressVisualStyle -PowerAction $powerAction -SkipStage $skipStage -AbortStage $abortStage
    if (-not $ansiView) {
        Set-MaintenanceProgressHostColor -State $state -Color $style.ClassicColor
    }

    $stepActivityText = if ($state.StepIndex -gt 0) { 'Hauptschritt #{0}' -f $state.StepIndex } else { 'Hauptschritt' }
    $mainActivityText = 'Windows-Wartung'
    $activityWidth = [math]::Max($mainActivityText.Length, $stepActivityText.Length)
    $mainActivity = Format-MaintenanceProgressActivity -Text $mainActivityText -Width $activityWidth -AnsiColor $style.GlobalAnsiColor -AnsiView:$ansiView
    $stepActivity = Format-MaintenanceProgressActivity -Text $stepActivityText -Width $activityWidth -AnsiColor $style.StepAnsiColor -AnsiView:$ansiView

    # In der ANSI-Ansicht von PowerShell 7 steht der Statustext im Balken.
    # Die nutzbare Breite entspricht der Rechnung des Hosts:
    # maxWidth - Aktivitaet - 2 Klammern - 2 Abstaende; ein Zeichen bleibt
    # fuer die Restzeit reserviert. Die klassische Ansicht zeigt den
    # Statustext ausserhalb des Balkens und bekommt keine Auffuellung.
    $statusWidth = 0
    if ($ansiView) {
        $maxWidth = 0
        if ([int]$styleVariable.Progress.MaxWidth -gt 0) {
            $maxWidth = [int]$styleVariable.Progress.MaxWidth
        }
        try {
            $bufferWidth = [int]$Host.UI.RawUI.BufferSize.Width
            if ($bufferWidth -gt 0 -and ($maxWidth -le 0 -or $bufferWidth -lt $maxWidth)) {
                $maxWidth = $bufferWidth
            }
        }
        catch {
            # Nicht-interaktiver Host: bei der konfigurierten Breite bleiben.
            Write-Verbose "Konsolenbreite nicht ermittelbar: $($_.Exception.Message)"
        }
        if ($maxWidth -le 0) {
            $maxWidth = 120
        }
        $statusWidth = $maxWidth - $activityWidth - 4 - 1
        if ($statusWidth -lt 10) {
            $statusWidth = 0
        }
    }

    $overallLabel = ' ca. {0}%  |  Schritt {1}/{2}: ' -f $overallPercent, $state.StepIndex, $state.StepCount
    $overallStatus = Format-MaintenanceProgressStatus -Label $overallLabel -Description ($state.StepName + ' ') -Width $statusWidth

    $stepPrefix = if ($reportedShare -lt 0) { 'ca. ' } else { '' }
    if ($subStepCount -gt 0) {
        $stepLabel = ' {0}{1}%  |  Unterpunkt {2}/{3}: ' -f $stepPrefix, $stepPercentRounded, $subStepIndex, $subStepCount
        $stepDescription = $subStepName + ' '
    }
    else {
        $stepLabel = ' {0}{1}% ' -f $stepPrefix, $stepPercentRounded
        $stepDescription = ''
    }
    $stepStatus = Format-MaintenanceProgressStatus -Label $stepLabel -Description $stepDescription -Width $statusWidth

    # Sonderzustaende: Marker rechtsbuendig in den Balken (Status) integrieren.
    # Kein neuer Parameter an Format-MaintenanceProgressStatus: Die
    # Markierungslogik bleibt in Get-MaintenanceProgressVisualStyle, hier wird
    # die Statusbreite vorab um ' {X} ' reduziert und der Marker anschliessend
    # mit je einem Leerzeichen links und rechts angehaengt. In der klassischen
    # Ansicht (statusWidth 0) entfaellt die Breitenreduktion; der Marker steht
    # dann rechtsbuendig am Ende der Statuszeile.
    if (-not [string]::IsNullOrWhiteSpace($style.GlobalMarker)) {
        $markerSuffix = ' ' + $style.GlobalMarker + ' '
        $baseStatusWidth = if ($statusWidth -gt 0) { [math]::Max(1, $statusWidth - $markerSuffix.Length) } else { 0 }
        $overallStatus = (Format-MaintenanceProgressStatus -Label $overallLabel -Description $state.StepName -Width $baseStatusWidth) + $markerSuffix
    }
    if (-not [string]::IsNullOrWhiteSpace($style.StepMarker)) {
        $markerSuffix = ' ' + $style.StepMarker + ' '
        $baseStatusWidth = if ($statusWidth -gt 0) { [math]::Max(1, $statusWidth - $markerSuffix.Length) } else { 0 }
        $markerDescription = if ($subStepCount -gt 0) { $subStepName } else { '' }
        $stepStatus = (Format-MaintenanceProgressStatus -Label $stepLabel -Description $markerDescription -Width $baseStatusWidth) + $markerSuffix
    }

    Write-Progress -Id 1 -Activity $mainActivity -Status $overallStatus -PercentComplete $overallPercent
    Write-Progress -Id 2 -Activity $stepActivity -Status $stepStatus -PercentComplete $stepPercentRounded
}

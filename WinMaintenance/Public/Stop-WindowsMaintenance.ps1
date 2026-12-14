function Stop-WindowsMaintenance {
    <#
    .SYNOPSIS
        Beendet eine Windows-Wartungssitzung.

    .DESCRIPTION
        Protokolliert die Zusammenfassung inklusive Exit-Code (EventID 1999)
        und gibt den Zusammenfassungstext zurueck. Die Dauer wird entweder
        aus der uebergebenen Stopwatch oder aus dem Parameter Elapsed
        bestimmt. Die Zusammenfassung wird zusaetzlich an die Logdatei
        angehaengt.

        Der Text unterscheidet den Ausgang: Exit-Code 0 ergibt
        'Vollwartung ohne Fehler abgeschlossen in <Dauer>.', jeder andere Code
        'Vollwartung mit Fehlercode <Code> abgeschlossen in <Dauer>.'

        Der Aufruf erfolgt ohne erhoehte Rechte; das Wartungsskript fuehrt
        diesen Schritt in einem de-elevierten Kindprozess aus.

    .PARAMETER Stopwatch
        Die aus Start-WindowsMaintenance stammende Gesamtstoppuhr.

    .PARAMETER Elapsed
        Bereits ermittelte Gesamtdauer (Alternative zu Stopwatch).

    .PARAMETER ExitCode
        Der Exit-Code der Wartung (0 = Erfolg).

    .PARAMETER FailedStep
        Optional die gescheiterten Schritte in der Form 'Name (Code n)'. Sie
        werden an die Zusammenfassung angehaengt, damit auch mehrere
        fehlgeschlagene Schritte sichtbar bleiben; der Exit-Code nennt nur
        den zuletzt gesetzten Schritt.

    .PARAMETER LogPath
        Zieldatei fuer die Zusammenfassung. Ohne Angabe wird die
        Logdatei des Moduls verwendet.

    .EXAMPLE
        Stop-WindowsMaintenance -Stopwatch $session.Stopwatch -ExitCode 0

    .EXAMPLE
        Stop-WindowsMaintenance -Elapsed ([TimeSpan]::FromMinutes(42)) -ExitCode 0

    .OUTPUTS
        System.String mit der Zusammenfassung.
    #>
    # Protokolliert nur die Zusammenfassung im EventLog und im Logfile; der
    # Systemzustand wird nicht veraendert. Daher bewusst ohne ShouldProcess.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding(DefaultParameterSetName = 'Stopwatch')]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'Stopwatch')]
        [System.Diagnostics.Stopwatch]$Stopwatch,

        [Parameter(Mandatory = $true, ParameterSetName = 'Elapsed')]
        [TimeSpan]$Elapsed,

        [int]$ExitCode = 0,

        [string[]]$FailedStep = @(),

        # Anzahl der ausgefuehrten Schritte und Namen der uebersprungenen
        # Schritte fuer die Bilanz in der Zusammenfassung.
        [int]$ExecutedStep = -1,

        [string[]]$SkippedStep = @(),

        [string]$LogPath = $script:MaintenanceLogFile
    )

    if ($PSCmdlet.ParameterSetName -eq 'Stopwatch') {
        $Stopwatch.Stop()
        $duration = $Stopwatch.Elapsed
    }
    else {
        $duration = $Elapsed
    }

    if ($ExitCode -eq 0) {
        $summary = "Vollwartung ohne Fehler abgeschlossen in $($duration.ToString())."
    }
    else {
        $summary = "Vollwartung mit Fehlercode $ExitCode abgeschlossen in $($duration.ToString())."
    }

    # Bei mehreren gescheiterten Schritten nennt der Exit-Code nur den
    # zuletzt gesetzten. Die Zusammenfassung listet deshalb alle auf.
    $uniqueFailedSteps = @($FailedStep | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
    if ($uniqueFailedSteps.Count -gt 0) {
        $summary = "$summary Gescheiterte Schritte: $($uniqueFailedSteps -join ', ')."
    }

    # Bilanz: Auch uebersprungene Schritte sind Teil des Laufs, tauchen aber
    # nicht im Exit-Code auf (Lauf 14.12.2026: Exit 0 bei 14 Uebersprungenen).
    $uniqueSkippedSteps = @($SkippedStep | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
    if ($ExecutedStep -ge 0 -or $uniqueSkippedSteps.Count -gt 0) {
        $executedText = if ($ExecutedStep -ge 0) { [string]$ExecutedStep } else { 'unbekannt' }
        $summary = "$summary Ausgefuehrt: $executedText, uebersprungen: $($uniqueSkippedSteps.Count)."
    }
    # Kosmetische Leerzeile vor der Zusammenfassung.
    if (Test-Path -LiteralPath $LogPath) {
        [IO.File]::AppendAllText($LogPath, [Environment]::NewLine, (New-Object Text.UTF8Encoding($true)))
    }
    Write-MaintenanceLogSection -Name 'Zusammenfassung' -LogPath $LogPath | Out-Null
    $summary | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
    Write-MaintenanceEvent -Message $summary -EventID 1999
    return $summary
}

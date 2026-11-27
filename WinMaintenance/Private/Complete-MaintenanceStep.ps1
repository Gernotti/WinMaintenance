function Complete-MaintenanceStep {
    <#
    .SYNOPSIS
        Beendet die Zeitmessung eines Wartungsschritts.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Stoppt die uebergebene Stopwatch,
        protokolliert den Abschluss mit der Abschluss-EventID des Schritts
        (Get-MaintenanceStepEventId) und schreibt eine Abschlusszeile in die
        Tageslogdatei.

        Mit -Status uebersprungen wird der Schritt als uebersprungen
        protokolliert (EventID-Art Skipped). Mit -Status abgebrochen wird ein
        vom Benutzer abgebrochener Schritt (ShouldProcess/WhatIf) ebenfalls
        als Skipped gekennzeichnet.

    .PARAMETER Name
        Der Anzeigename des Wartungsschritts.

    .PARAMETER StepId
        Position des Schritts im Wartungslauf (1 bis 89).

    .PARAMETER Stopwatch
        Die von Start-MaintenanceStep erzeugte Stopwatch.

    .PARAMETER Status
        Ergebnis fuer EventLog und Logdatei: erledigt (Standard),
        uebersprungen oder abgebrochen.

    .PARAMETER Reason
        Optionaler Grund, der bei 'uebersprungen' oder 'abgebrochen' in die
        Logdatei geschrieben wird.

    .PARAMETER LogPath
        Zieldatei fuer die Abschlusszeile. Ohne Angabe wird die Tageslogdatei
        des Moduls verwendet.

    .PARAMETER SkipLogOutcome
        Schreibt keine Abschlusszeile in die Logdatei. Wird fuer untergeordnete
        Telemetrie-Eintraege (z. B. Retrim je Laufwerk) genutzt.

    .EXAMPLE
        Complete-MaintenanceStep -Name 'SFC' -StepId 2 -Stopwatch $sw

    .EXAMPLE
        Complete-MaintenanceStep -Name 'Ubuntu-Update (WSL)' -StepId 16 -Stopwatch $sw -Status uebersprungen

    .EXAMPLE
        Complete-MaintenanceStep -Name 'SFC' -StepId 2 -Stopwatch $sw -Status abgebrochen -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [ValidateRange(1, 89)]
        [int]$StepId,

        [Parameter(Mandatory = $true)]
        [System.Diagnostics.Stopwatch]$Stopwatch,

        [ValidateSet('erledigt', 'uebersprungen', 'abgebrochen')]
        [string]$Status = 'erledigt',

        [string]$Reason,

        [string]$LogPath = $script:MaintenanceLogFile,

        [switch]$SkipLogOutcome
    )

    $Stopwatch.Stop()

    switch ($Status) {
        'uebersprungen' {
            $message = "$Name uebersprungen."
        }
        'abgebrochen' {
            $message = "$Name abgebrochen."
        }
        default {
            $message = "$Name abgeschlossen in $($Stopwatch.Elapsed.ToString())."
        }
    }

    $eventKind = if ($Status -eq 'erledigt') { 'Complete' } else { 'Skipped' }
    Write-Verbose $message
    Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId $StepId -Kind $eventKind)

    # Der Elternprozess erkennt ueber den Marker, dass der Schritt seine
    # Arbeit selbst abgeschlossen hat (siehe Add-MaintenanceStepCompletionMarker).
    # War beim Abschluss bereits ein Ueberspringen angefordert, traegt die
    # Zeile 'skip'; der Elternprozess wertet den Schritt dann weiterhin als
    # uebersprungen.
    if ($Status -eq 'erledigt') {
        Add-MaintenanceStepCompletionMarker -Name $Name -SkipActive:(Test-MaintenanceAbortRequested)
    }

    if (-not $SkipLogOutcome) {
        if ($Status -eq 'erledigt') {
            Write-MaintenanceStepOutcome -Name $Name -Status 'erledigt' -ElapsedSeconds $Stopwatch.Elapsed.TotalSeconds -LogPath $LogPath
        }
        else {
            Write-MaintenanceStepOutcome -Name $Name -Status $Status -Reason $Reason -LogPath $LogPath
        }
    }
}

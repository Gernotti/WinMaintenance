function Complete-MaintenanceStep {
    <#
    .SYNOPSIS
        Beendet die Zeitmessung eines Wartungsschritts.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Stoppt die uebergebene Stopwatch,
        protokolliert den Abschluss samt Dauer (EventID 2001) und schreibt
        eine Abschlusszeile in die Tageslogdatei.

        Mit -Status uebersprungen wird der Schritt als uebersprungen
        protokolliert (ohne Dauer im Log). Mit -Status abgebrochen wird ein
        vom Benutzer abgebrochener Schritt (ShouldProcess/WhatIf) entsprechend
        gekennzeichnet.

    .PARAMETER Name
        Der Anzeigename des Wartungsschritts.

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
        Complete-MaintenanceStep -Name 'SFC' -Stopwatch $sw

    .EXAMPLE
        Complete-MaintenanceStep -Name 'Ubuntu-Update (WSL)' -Stopwatch $sw -Status uebersprungen

    .EXAMPLE
        Complete-MaintenanceStep -Name 'SFC' -Stopwatch $sw -Status abgebrochen -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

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

    Write-Verbose $message
    Write-MaintenanceEvent -Message $message -EventID 2001

    if (-not $SkipLogOutcome) {
        if ($Status -eq 'erledigt') {
            Write-MaintenanceStepOutcome -Name $Name -Status 'erledigt' -ElapsedSeconds $Stopwatch.Elapsed.TotalSeconds -LogPath $LogPath
        }
        else {
            Write-MaintenanceStepOutcome -Name $Name -Status $Status -Reason $Reason -LogPath $LogPath
        }
    }
}

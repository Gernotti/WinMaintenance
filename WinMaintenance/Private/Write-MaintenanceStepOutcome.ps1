function Write-MaintenanceStepOutcome {
    <#
    .SYNOPSIS
        Schreibt eine Abschlusszeile eines Wartungsschritts in die Logdatei.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Haengt eine Zeile der Form
        '=== <Name> <Status> nach <Dauer> | <Zeitstempel> ===' an die
        Tageslogdatei an. Bei Bedarf wird vorher ein Grund (bei
        'uebersprungen') bzw. eine Fehlermeldung (bei 'gescheitert' oder
        'abgebrochen') protokolliert, damit im Log erkennbar ist, warum ein
        Schritt nicht ausgefuehrt wurde.

        Ohne Dauer entfaellt der Teil 'nach <Dauer>'; das wird fuer
        uebersprungene Schritte genutzt, die nie gestartet wurden.

    .PARAMETER Name
        Anzeigename des Schritts.

    .PARAMETER Status
        Ergebnis des Schritts: erledigt, uebersprungen, abgebrochen oder
        gescheitert.

    .PARAMETER ElapsedSeconds
        Laufzeit in Sekunden. Negative Werte (Standard) blenden die Dauer aus.

    .PARAMETER Reason
        Optionaler Grund fuer 'uebersprungen', 'abgebrochen' oder
        'gescheitert'.

    .PARAMETER LogPath
        Zieldatei. Ohne Angabe wird die Tageslogdatei des Moduls verwendet.

    .EXAMPLE
        Write-MaintenanceStepOutcome -Name 'Datentraegerbereinigung' -Status erledigt -ElapsedSeconds 74.5

    .EXAMPLE
        Write-MaintenanceStepOutcome -Name 'Windows Update' -Status uebersprungen -Reason 'PSWindowsUpdate fehlt.'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [ValidateSet('erledigt', 'uebersprungen', 'abgebrochen', 'gescheitert')]
        [string]$Status,

        [double]$ElapsedSeconds = -1,

        [string]$Reason,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    if (-not [string]::IsNullOrWhiteSpace($Reason)) {
        if ($Status -eq 'gescheitert') {
            "Fehler: $Reason" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            "Grund: $Reason" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
    }

    $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'

    if ($ElapsedSeconds -ge 0) {
        $elapsed = [TimeSpan]::FromSeconds([math]::Round($ElapsedSeconds, 1))
        $duration = '{0:00}:{1:00}:{2:00}.{3}' -f [int][math]::Floor($elapsed.TotalHours), $elapsed.Minutes, $elapsed.Seconds, [int][math]::Floor($elapsed.Milliseconds / 100)
        $line = "`n=== $Name $Status nach $duration | $timestamp ==="
    }
    else {
        $line = "`n=== $Name $Status | $timestamp ==="
    }

    $line | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
}

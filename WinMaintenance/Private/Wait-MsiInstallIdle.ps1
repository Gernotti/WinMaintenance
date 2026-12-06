function Wait-MsiInstallIdle {
    <#
    .SYNOPSIS
        Wartet, bis kein Windows-Installer-Vorgang mehr laeuft.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Prueft den Windows-Installer
        (Mutex 'Global\_MSIExecute' und msiexec.exe) und wartet bis zu
        TimeoutSeconds auf dessen Ende. Ist der Installer danach weiterhin
        aktiv, liefert die Funktion $false; der Aufrufer ueberspringt dann
        seinen Schritt, statt ihn scheitern zu lassen.

        Die Wartemeldungen werden in die Logdatei geschrieben.

    .PARAMETER TimeoutSeconds
        Maximale Wartezeit in Sekunden. 0 prueft nur einmal und wartet nicht.

    .PARAMETER PollSeconds
        Abstand zwischen zwei Pruefungen in Sekunden.

    .PARAMETER LogPath
        Zieldatei fuer die Wartemeldungen. Ohne Angabe die Logdatei des Moduls.

    .PARAMETER Context
        Name des wartenden Schritts fuer die Logmeldung.

    .OUTPUTS
        Boolean. $true, wenn der Installer frei ist (oder war); sonst $false.

    .EXAMPLE
        if (-not (Wait-MsiInstallIdle -TimeoutSeconds 60 -Context 'Temp-Bereinigung')) {
            return
        }
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [ValidateRange(0, 3600)]
        [int]$TimeoutSeconds = 60,

        [ValidateRange(1, 60)]
        [int]$PollSeconds = 5,

        [string]$LogPath = $script:MaintenanceLogFile,

        [string]$Context = 'Wartung'
    )

    # Integrationstests duerfen nicht von einem echten Installer auf dem
    # Build-Rechner abhaengen.
    if ($env:WINMAINTENANCE_TEST_NO_MSI_WAIT -eq '1') {
        return $true
    }

    $state = Test-MsiInstallInProgress
    if (-not $state.InProgress) {
        return $true
    }

    "Windows Installer aktiv: $($state.Reason) Warte bis zu $TimeoutSeconds Sekunden auf das Ende." |
        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    while ($stopwatch.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        $remaining = [int][Math]::Ceiling($TimeoutSeconds - $stopwatch.Elapsed.TotalSeconds)
        $sleepSeconds = [Math]::Max(1, [Math]::Min($PollSeconds, $remaining))
        Start-Sleep -Seconds $sleepSeconds

        $state = Test-MsiInstallInProgress
        if (-not $state.InProgress) {
            "Windows Installer ist frei; $Context wird fortgesetzt (gewartet: $([math]::Round($stopwatch.Elapsed.TotalSeconds, 1)) s)." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            return $true
        }
    }

    "Windows Installer weiterhin aktiv: $($state.Reason) Nach $TimeoutSeconds Sekunden Wartezeit wird $Context uebersprungen." |
        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
    return $false
}

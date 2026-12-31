function Wait-DefenderScanCompletion {
    <#
    .SYNOPSIS
        Wartet auf den Abschluss einer bereits laufenden Defender-Ueberpruefung.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Prueft regelmaessig ueberwiegend
        im Defender-Ereignisprotokoll (Rueckfall Get-MpComputerStatus), ob
        noch eine Ueberpruefung laeuft, und kehrt zurueck, sobald keine mehr
        laeuft, das Zeitlimit erreicht ist, ein Benutzerabbruch angefordert
        wurde oder der Status nicht lesbar ist. Ein laufender Scan wird
        nicht gestartet oder unterbrochen.

    .PARAMETER TimeoutSeconds
        Maximale Wartezeit in Sekunden.

    .PARAMETER PollSeconds
        Abstand zwischen zwei Statusabfragen in Sekunden.

    .OUTPUTS
        PSCustomObject mit Completed, Status und Reason ('Completed',
        'Timeout', 'Aborted', 'StatusError').

    .EXAMPLE
        Wait-DefenderScanCompletion -TimeoutSeconds 240 -PollSeconds 5
    #>
    [CmdletBinding()]
    param(
        [int]$TimeoutSeconds = 240,

        [int]$PollSeconds = 5
    )

    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $eventLogAvailable = $true
    $status = $null
    while ($true) {
        if (Test-MaintenanceAbortRequested) {
            return [pscustomobject]@{
                Completed = $false
                Status = $null
                Reason = 'Aborted'
            }
        }

        if ($eventLogAvailable) {
            $activeScan = Get-DefenderRunningScanFromEventLog
            if (-not $activeScan.Available) {
                $eventLogAvailable = $false
            }
            elseif (-not $activeScan.Running) {
                $status = $null
                try {
                    $status = Get-MpComputerStatus -ErrorAction Stop
                }
                catch {
                    Write-Verbose "Defender-Status nach abgeschlossener Ueberpruefung nicht lesbar: $($_.Exception.Message)"
                }
                return [pscustomobject]@{
                    Completed = $true
                    Status = $status
                    Reason = 'Completed'
                }
            }
        }

        if (-not $eventLogAvailable) {
            try {
                $status = Get-MpComputerStatus -ErrorAction Stop
            }
            catch {
                Write-Verbose "Defender-Status nicht lesbar: $($_.Exception.Message)"
                return [pscustomobject]@{
                    Completed = $false
                    Status = $null
                    Reason = 'StatusError'
                }
            }

            if ((Get-DefenderRunningScanKind -Status $status) -eq '') {
                return [pscustomobject]@{
                    Completed = $true
                    Status = $status
                    Reason = 'Completed'
                }
            }
        }

        if ($watch.Elapsed.TotalSeconds -ge $TimeoutSeconds) {
            return [pscustomobject]@{
                Completed = $false
                Status = $status
                Reason = 'Timeout'
            }
        }

        $remaining = [int][Math]::Max(1, [Math]::Min([double]$PollSeconds, [Math]::Ceiling($TimeoutSeconds - $watch.Elapsed.TotalSeconds)))
        Start-Sleep -Seconds $remaining
    }
}

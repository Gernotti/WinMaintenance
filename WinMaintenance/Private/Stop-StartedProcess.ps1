function Stop-StartedProcess {
    <#
    .SYNOPSIS
        Beendet Prozesse, die seit einem Zeitpunkt von diesem Lauf gestartet wurden.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Es werden ausschliesslich Prozesse
        beendet, die nach dem uebergebenen Zeitpunkt gestartet wurden. Eine
        bereits laufende Sitzung des Benutzers bleibt damit unangetastet.

        Zuerst wird ein normales Fensterschliessen versucht
        (CloseMainWindow). Bleibt der Prozess danach stehen, wird er nach
        Ablauf der Karenzzeit beendet. Das ist zulaessig, weil der Prozess
        von diesem Wartungslauf gestartet wurde.

        Verwendet von den Spiel-Launchern (Steam, Ubisoft, Epic, Knossos.NET,
        Rai Pal) und von Stop-InstallerStartedApplication nach einem
        Paket-Upgrade.

    .PARAMETER ProcessName
        Prozessnamen, die beendet werden sollen.

    .PARAMETER StartedAfter
        Zeitpunkt, ab dem ein Prozess als von diesem Lauf gestartet gilt.

    .PARAMETER GraceSeconds
        Wartezeit nach CloseMainWindow, bevor hart beendet wird.

    .PARAMETER GracefulOnly
        Versucht nur ein normales Fensterschliessen. Bleibt der Prozess
        stehen, laeuft er weiter (z. B. waehrend eines laufenden Downloads).

    .EXAMPLE
        Stop-StartedProcess -ProcessName 'EpicGamesLauncher' -StartedAfter $start

    .OUTPUTS
        PSCustomObject mit Closed und Forced.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Beendet ausschliesslich Prozesse, die dieser Wartungslauf selbst gestartet hat.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$ProcessName,

        [Parameter(Mandatory = $true)]
        [datetime]$StartedAfter,

        [int]$GraceSeconds = 10,

        [switch]$GracefulOnly
    )

    $threshold = $StartedAfter.AddSeconds(-5)
    $targets = @()

    foreach ($process in @(Get-Process -Name $ProcessName -ErrorAction SilentlyContinue)) {
        try {
            if ($process.StartTime -ge $threshold) {
                $targets += $process
            }
        }
        catch {
            # Ohne lesbare Startzeit wird der Prozess nicht angefasst.
            Write-Verbose "Startzeit von $($process.ProcessName) nicht lesbar: $($_.Exception.Message)"
        }
    }

    $closed = 0
    $forced = 0
    if ($targets.Count -eq 0) {
        return [pscustomobject]@{ Closed = 0; Forced = 0 }
    }

    foreach ($process in $targets) {
        try {
            if ($process.CloseMainWindow()) { $closed++ }
        }
        catch {
            # Kein Hauptfenster (z. B. Hintergrundprozess).
            Write-Verbose "CloseMainWindow fuer $($process.ProcessName) nicht moeglich: $($_.Exception.Message)"
        }
    }

    $deadline = (Get-Date).AddSeconds([Math]::Max(1, $GraceSeconds))
    while ((Get-Date) -lt $deadline) {
        $remaining = @($targets | Where-Object {
                try { $null -ne (Get-Process -Id $_.Id -ErrorAction SilentlyContinue) }
                catch { $false }
            })
        if ($remaining.Count -eq 0) { break }
        Start-Sleep -Milliseconds 500
    }

    if (-not $GracefulOnly) {
        foreach ($process in $targets) {
            try {
                if ($null -ne (Get-Process -Id $process.Id -ErrorAction SilentlyContinue)) {
                    Stop-Process -Id $process.Id -Force -ErrorAction Stop
                    $forced++
                }
            }
            catch {
                Write-Verbose "Prozess $($process.ProcessName) ($($process.Id)) konnte nicht beendet werden: $($_.Exception.Message)"
            }
        }
    }
    else {
        foreach ($process in $targets) {
            if ($null -ne (Get-Process -Id $process.Id -ErrorAction SilentlyContinue)) {
                Write-Verbose "Prozess $($process.ProcessName) ($($process.Id)) laeuft weiter (GracefulOnly)."
            }
        }
    }

    [pscustomobject]@{
        Closed = $closed
        Forced = $forced
    }
}

function Stop-StartedProcess {
    <#
    .SYNOPSIS
        Beendet Prozesse, die seit einem Zeitpunkt von diesem Lauf gestartet wurden.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Es werden ausschliesslich Prozesse
        beendet, die nach dem uebergebenen Zeitpunkt gestartet wurden. Eine
        bereits laufende Sitzung des Benutzers bleibt damit unangetastet.

        Zuerst wird ein normales Fensterschliessen versucht
        (CloseMainWindow). Blieb das fuer mindestens einen Prozess
        erfolgreich, wird bis zum Ablauf der Karenzzeit auf das Ende gewartet.
        Danach wird jeder noch stehende Prozess beendet, bevorzugt per
        'taskkill /PID <id> /T /F' samt Kindprozessen (z. B. WebView2 des
        neuen Epic Launchers); anschliessend wird bis zu 6 Sekunden geprueft,
        bis Windows den Prozess aus der Prozessliste entfernt hat. Das ist
        zulaessig, weil der Prozess von diesem Wartungslauf gestartet wurde.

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
    $targetIds = @($targets | ForEach-Object { [int]$_.Id })

    foreach ($process in $targets) {
        try {
            if ($process.CloseMainWindow()) { $closed++ }
        }
        catch {
            # Kein Hauptfenster (z. B. Hintergrundprozess).
            Write-Verbose "CloseMainWindow fuer $($process.ProcessName) nicht moeglich: $($_.Exception.Message)"
        }
    }

    $grace = [Math]::Max(1, $GraceSeconds)
    if ($closed -gt 0) {
        $deadline = (Get-Date).AddSeconds($grace)
        while ((Get-Date) -lt $deadline) {
            $remaining = @(Get-Process -Name $ProcessName -ErrorAction SilentlyContinue |
                    Where-Object { $targetIds -contains [int]$_.Id })
            if ($remaining.Count -eq 0) { break }
            Start-Sleep -Milliseconds 500
        }
    }

    if (-not $GracefulOnly) {
        $taskkill = Get-Command -Name 'taskkill.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        foreach ($process in $targets) {
            try {
                if ($null -ne (Get-Process -Id $process.Id -ErrorAction SilentlyContinue)) {
                    if ($null -ne $taskkill) {
                        # /T beendet auch Kindprozesse des selbst gestarteten
                        # Launchers (z. B. die WebView2-Prozesse des neuen Epic
                        # Games Launchers), die sonst noch kurz weiterlaufen.
                        & $taskkill.Source /PID $process.Id /T /F *> $null
                        if ($LASTEXITCODE -ne 0 -and $null -ne (Get-Process -Id $process.Id -ErrorAction SilentlyContinue)) {
                            Stop-Process -Id $process.Id -Force -ErrorAction Stop
                        }
                    }
                    else {
                        Stop-Process -Id $process.Id -Force -ErrorAction Stop
                    }
                    $forced++
                    Write-Verbose "Prozess $($process.ProcessName) ($($process.Id)) zwangsweise beendet."
                }
            }
            catch {
                Write-Verbose "Prozess $($process.ProcessName) ($($process.Id)) konnte nicht beendet werden: $($_.Exception.Message)"
            }
        }
        # Windows fuehrt einen beendeten Prozess kurz weiter in der Prozessliste,
        # solange Kindprozesse (z. B. WebView2 des neuen Epic Launchers) noch
        # Handles halten. Bis zu 6 Sekunden warten, damit Aufrufer den Erfolg
        # nicht als 'laeuft weiter' werten.
        $exitDeadline = (Get-Date).AddSeconds(6)
        while ((Get-Date) -lt $exitDeadline) {
            $stillPresent = @(Get-Process -Name $ProcessName -ErrorAction SilentlyContinue |
                    Where-Object { $targetIds -contains [int]$_.Id })
            if ($stillPresent.Count -eq 0) { break }
            Start-Sleep -Milliseconds 100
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

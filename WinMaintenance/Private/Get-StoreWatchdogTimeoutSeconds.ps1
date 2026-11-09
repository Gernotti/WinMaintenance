function Get-StoreWatchdogTimeoutSeconds {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Mehrzahl ist Teil des Funktionsnamens.')]
    <#
    .SYNOPSIS
        Berechnet das Store-Zeitlimit aus einer einmalig geschriebenen Update-Anzahl.
    .DESCRIPTION
        Liest nur Daten; fehlende Zustandsdateien ergeben das Basislimit.
        Es werden weder externe Zeitstempel noch vorgegebene Deadlines akzeptiert.
        Der Aufrufer liest den Zustand genau einmal und misst ab Prozessstart.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$WatchdogStatePath,

        [ValidateRange(1, 1000)]
        [int]$BaseTimeoutSeconds = 240
    )

    if (-not (Test-Path -LiteralPath $WatchdogStatePath)) { return $BaseTimeoutSeconds }
    # Die Datei enthaelt nur die Anzahl, kein Heartbeat. Kleine Obergrenze auch
    # fuer die Dateigroesse, bevor Daten in den Speicher eingelesen werden.
    $stateFile = Get-Item -LiteralPath $WatchdogStatePath -ErrorAction Stop
    if ($stateFile.PSIsContainer -or $stateFile.Length -gt 4) {
        throw 'Ungueltiger Store-Watchdog-Zustand: erwartet wird eine Anzahl von 1 bis 1000.'
    }
    $value = [IO.File]::ReadAllText($WatchdogStatePath)
    $count = 0
    if ($value -notmatch '\A[1-9][0-9]{0,3}\z' -or -not [int]::TryParse($value, [ref]$count) -or $count -gt 1000) {
        throw 'Ungueltiger Store-Watchdog-Zustand: erwartet wird eine Anzahl von 1 bis 1000.'
    }
    return [int]($BaseTimeoutSeconds + 180 * $count)
}

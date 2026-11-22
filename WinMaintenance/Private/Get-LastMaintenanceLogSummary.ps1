function Get-LastMaintenanceLogSummary {
    <#
    .SYNOPSIS
        Liest den letzten Wartungslauf aus den Logdateien.

    .DESCRIPTION
        Sucht im angegebenen Verzeichnis die neueste WinMaintenance_*.log
        Datei und wertet sie aus. Startfehler-Protokolle
        (*_Startfehler.log) bleiben unberuecksichtigt: Sie gehoeren zu keinem
        Wartungslauf.

        Ist der Lauf abgeschlossen (Zusammenfassung und Abschlusszeile
        vorhanden), liefert die Funktion Exit-Code und Abschlusszeit.

        Fehlt die Abschlusszeit oder der abschliessende Error-Code, gilt der
        Lauf als unvollstaendig (harter, unkontrollierter Abbruch): Als
        Zeitstempel dient der Startzeitpunkt aus der Kopfzeile, als Exit-Code
        21 (Zusammenfassung nicht erreicht). Fehlt auch die Kopfzeile, ist die
        Datei stark beschaedigt; dann dient das Erstellungsdatum der Datei im
        Dateisystem als Zeitstempel. In beiden Faellen ist 'Incomplete' wahr,
        'Complete' falsch; 'Damaged' kennzeichnet die fehlende Kopfzeile.

    .PARAMETER Directory
        Verzeichnis mit den Logdateien; Standard ist das Benutzerprofil.

    .EXAMPLE
        Get-LastMaintenanceLogSummary -Directory $env:USERPROFILE

    .OUTPUTS
        PSCustomObject mit LogPath, ExitCode, CompletedAt, Elapsed,
        ElapsedText, Complete, Incomplete und Damaged - oder $null, wenn keine
        auswertbare Logdatei vorliegt.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Directory = $env:USERPROFILE
    )

    if ([string]::IsNullOrWhiteSpace($Directory)) { return $null }

    # Nur echte Wartungslaeufe bewerten. Eine Startfehler-Datei entsteht,
    # wenn die Erhoehung abgebrochen oder fehlgeschlagen ist; sie hat weder
    # Kopfzeile noch Zusammenfassung und wuerde sonst als "stark beschaedigt"
    # gemeldet.
    $logs = @(Get-ChildItem -LiteralPath $Directory -Filter 'WinMaintenance_*.log' -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -notlike '*_Startfehler.log' } |
            Sort-Object LastWriteTime -Descending)
    if ($logs.Count -eq 0) { return $null }

    $log = $logs[0]
    $text = Get-Content -LiteralPath $log.FullName -Raw -ErrorAction SilentlyContinue
    if ([string]::IsNullOrWhiteSpace($text)) { $text = '' }

    # Startzeitpunkt aus der Kopfzeile: Bezug fuer unvollstaendige Laeufe.
    $startTime = $null
    $startMatch = [regex]::Match($text, '=== Windows-Wartung .*?gestartet: (?<time>\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}) ===')
    if ($startMatch.Success) {
        try {
            $startTime = [datetime]::ParseExact($startMatch.Groups['time'].Value, 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
        }
        catch {
            $startTime = $null
        }
    }

    $summaryMatch = [regex]::Matches($text, '=== Zusammenfassung \| (?<time>\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}) ===') | Select-Object -Last 1
    $exitMatch = [regex]::Matches($text, 'Vollwartung (?:ohne Fehler|mit Fehlercode (?<code>\d+)) abgeschlossen') | Select-Object -Last 1

    $incomplete = ($null -eq $summaryMatch -or $null -eq $exitMatch)
    $damaged = $false

    if ($incomplete) {
        # Harter Abbruch: Die Zusammenfassung wurde nicht erreicht.
        $exitCode = 21
        if ($null -ne $startTime) {
            $completedAt = $startTime
        }
        else {
            # Stark beschaedigte Datei ohne Kopfzeile: Erstellungsdatum.
            $completedAt = $log.CreationTime
            $damaged = $true
        }
    }
    else {
        $exitCode = 0
        if ($exitMatch.Groups['code'].Success) { $exitCode = [int]$exitMatch.Groups['code'].Value }
        $completedAt = [datetime]::ParseExact($summaryMatch.Groups['time'].Value, 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
    }

    $elapsed = (Get-Date) - $completedAt
    if ($elapsed.TotalSeconds -lt 0) { $elapsed = [TimeSpan]::Zero }

    return [pscustomobject]@{
        LogPath = $log.FullName
        ExitCode = $exitCode
        CompletedAt = $completedAt
        Elapsed = $elapsed
        ElapsedText = Format-MaintenanceElapsed -Elapsed $elapsed
        Complete = -not $incomplete
        Incomplete = $incomplete
        Damaged = $damaged
    }
}

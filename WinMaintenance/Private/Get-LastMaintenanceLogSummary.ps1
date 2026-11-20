function Get-LastMaintenanceLogSummary {
    <#
    .SYNOPSIS
        Liest den letzten abgeschlossenen Wartungslauf aus den Logdateien.

    .DESCRIPTION
        Sucht im angegebenen Verzeichnis die neuesten WinMaintenance_*.log
        Dateien und wertet die letzte Zusammenfassung aus. Liefert Exit-Code,
        Abschlusszeit und die formatierte Zeitdifferenz. Dateien ohne
        Zusammenfassung (z. B. abgebrochene Laeufe) werden uebersprungen.
        Existiert keine auswertbare Datei, ist das Ergebnis $null.

    .PARAMETER Directory
        Verzeichnis mit den Logdateien; Standard ist das Benutzerprofil.

    .EXAMPLE
        Get-LastMaintenanceLogSummary -Directory $env:USERPROFILE

    .OUTPUTS
        PSCustomObject mit LogPath, ExitCode, CompletedAt, Elapsed und
        ElapsedText oder $null.
    #>
    [CmdletBinding()]
    param(
        [string]$Directory = $env:USERPROFILE
    )

    if ([string]::IsNullOrWhiteSpace($Directory)) { return $null }

    $logs = @(Get-ChildItem -LiteralPath $Directory -Filter 'WinMaintenance_*.log' -File -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending)
    if ($logs.Count -eq 0) { return $null }

    foreach ($log in $logs) {
        $text = Get-Content -LiteralPath $log.FullName -Raw -ErrorAction SilentlyContinue
        if ([string]::IsNullOrWhiteSpace($text)) { continue }

        $summaryMatch = [regex]::Matches($text, '=== Zusammenfassung \| (?<time>\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}) ===') | Select-Object -Last 1
        if ($null -eq $summaryMatch) { continue }

        $exitMatch = [regex]::Matches($text, 'Vollwartung (?:ohne Fehler|mit Fehlercode (?<code>\d+)) abgeschlossen') | Select-Object -Last 1
        if ($null -eq $exitMatch) { continue }

        $exitCode = 0
        if ($exitMatch.Groups['code'].Success) { $exitCode = [int]$exitMatch.Groups['code'].Value }

        $completedAt = [datetime]::ParseExact($summaryMatch.Groups['time'].Value, 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
        $elapsed = (Get-Date) - $completedAt
        if ($elapsed.TotalSeconds -lt 0) { $elapsed = [TimeSpan]::Zero }

        return [pscustomobject]@{
            LogPath = $log.FullName
            ExitCode = $exitCode
            CompletedAt = $completedAt
            Elapsed = $elapsed
            ElapsedText = Format-MaintenanceElapsed -Elapsed $elapsed
        }
    }

    return $null
}

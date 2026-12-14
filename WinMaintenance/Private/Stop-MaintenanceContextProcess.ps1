function Stop-MaintenanceContextProcess {
    <#
    .SYNOPSIS
        Beendet verwaiste Prozessbaeume aus dem Benutzerkontext.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Der Wrapper fuer einen
        Kontextwechsel schreibt seine Prozess-ID in eine Datei
        'WinMaintenance_ContextPid_<Laufkennung>_<Zufall>.pid'. Wird der
        aufrufende Wartungsprozess abgebrochen oder geschlossen, laeuft die
        temporaere Aufgabe sonst als verwaister Prozess weiter (Lauf
        10.12.2026: Spiele-Launcher liefen nach dem Schliessen des
        PowerShell-Fensters weiter).

        Die Funktion liest alle PID-Dateien der Laufkennung, beendet die
        zugehoerigen Prozessbaeume mit 'taskkill /T /F' und entfernt die
        Dateien. Sie versucht es mehrfach kurz hintereinander, damit auch ein
        Wrapper erfasst wird, der gerade erst gestartet ist.

    .PARAMETER RunId
        Laufkennung aus WINMAINTENANCE_RUN_ID. Ohne Angabe gilt die
        Umgebungsvariable; fehlt auch sie, werden alle PID-Dateien dieses
        Musters verarbeitet.

    .PARAMETER MaxAttempts
        Anzahl der Durchlaeufe (Standard 3).

    .PARAMETER DelayMilliseconds
        Wartezeit zwischen den Durchlaeufen in Millisekunden (Standard 500).

    .EXAMPLE
        Stop-MaintenanceContextProcess -RunId 'abc123'

    .OUTPUTS
        PSCustomObject mit Killed (Anzahl beendeter Prozessbaeume) und
        Remaining (Anzahl nicht lesbarer/verbliebener PID-Dateien).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Sicherheitsnetz beim Abbruch; die aufrufende Wartung wurde bereits bestaetigt.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$RunId = $env:WINMAINTENANCE_RUN_ID,

        [int]$MaxAttempts = 3,

        [int]$DelayMilliseconds = 500
    )

    $attempts = [Math]::Max(1, $MaxAttempts)
    $delay = [Math]::Max(0, $DelayMilliseconds)
    $pattern = if ([string]::IsNullOrWhiteSpace($RunId)) {
        'WinMaintenance_ContextPid_*.pid'
    }
    else {
        'WinMaintenance_ContextPid_' + $RunId + '_*.pid'
    }

    $killed = 0
    $remaining = 0

    for ($attempt = 1; $attempt -le $attempts; $attempt++) {
        $pidFiles = @(Get-ChildItem -LiteralPath (Get-MaintenanceTempRoot) -Filter $pattern -File -ErrorAction SilentlyContinue)
        if ($pidFiles.Count -eq 0) {
            $remaining = 0
            break
        }

        $remaining = 0
        foreach ($pidFile in $pidFiles) {
            $childPid = 0
            try {
                $childPid = [int]((Get-Content -LiteralPath $pidFile.FullName -Raw).Trim())
            }
            catch {
                Write-Verbose "PID-Datei '$($pidFile.Name)' nicht lesbar: $($_.Exception.Message)"
            }

            if ($childPid -gt 0) {
                try {
                    & taskkill.exe /PID $childPid /T /F *> $null
                    $killed++
                }
                catch {
                    Write-Verbose "Prozessbaum $childPid nicht beendbar: $($_.Exception.Message)"
                    $remaining++
                }
            }

            Remove-Item -LiteralPath $pidFile.FullName -Force -ErrorAction SilentlyContinue
        }

        if ($remaining -eq 0) {
            break
        }
        if ($attempt -lt $attempts -and $delay -gt 0) {
            Start-Sleep -Milliseconds $delay
        }
    }

    return [pscustomobject]@{
        Killed = $killed
        Remaining = $remaining
    }
}

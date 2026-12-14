function Remove-MaintenanceLogArchive {
    <#
    .SYNOPSIS
        Loescht alte WinMaintenance-Logs und Diagnose-ZIPs im Benutzerprofil.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Loescht im angegebenen Verzeichnis
        (Standard: Benutzerprofil, nicht rekursiv) alle Dateien
        'WinMaintenance_*.log' und 'WinMaintenance_*.zip' sowie die
        Aufzeichnungen von Start-RecordedRun.ps1:
        'WinMaintenance-ConPTY_*.log', 'WinMaintenance-ConPTY-RawANSI_*.log'
        und 'WinMaintenance-Mitschnitt-*.log'. Ausgenommen sind die Logdatei
        des laufenden Laufs und ihre Begleit-ZIP; geloescht werden
        ausschliesslich alte Dateien.

        Eine Aufzeichnung des laufenden Laufs ist waehrend des Laufs geoeffnet
        oder wird gerade fortgeschrieben und damit nicht sicher loeschbar.
        Solche Dateien (geoeffnet oder in den letzten zehn Minuten geaendert)
        zaehlen als uebersprungen statt als Fehler, damit die eingeschaltete
        Bereinigung keinen falschen Warnhinweis erzeugt. Fremde Dateien und
        Unterordner bleiben unberuehrt.

        Die Funktion wirft nicht: Eine nicht loeschbare Datei wird gezaehlt
        und im Ergebnis gemeldet; der aufrufende Schritt laeuft weiter.

    .PARAMETER Directory
        Zielverzeichnis. Standard ist das Benutzerprofil.

    .PARAMETER KeepPath
        Logdatei, die erhalten bleibt. Standard ist die Logdatei des
        Moduls.

    .EXAMPLE
        Remove-MaintenanceLogArchive -Directory $env:USERPROFILE

    .OUTPUTS
        PSCustomObject mit RemovedLog, RemovedZip, RemovedRecording, Skipped,
        Failed, FreedBytes und FreedMegabytes.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Interner Helfer; die aufrufende Wartungsfunktion prueft ShouldProcess.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Directory = $env:USERPROFILE,

        [string]$KeepPath = $script:MaintenanceLogFile
    )

    $result = [pscustomobject]@{
        RemovedLog = 0
        RemovedZip = 0
        RemovedRecording = 0
        Skipped = 0
        Failed = 0
        FreedBytes = [long]0
        FreedMegabytes = 0.0
    }

    if ([string]::IsNullOrWhiteSpace($Directory) -or -not (Test-Path -LiteralPath $Directory)) {
        return $result
    }

    # Die laufende Datei und ihre Begleit-ZIP werden ueber den vollstaendigen
    # Pfad erkannt, nicht ueber Zeitstempel oder Namen.
    $keepLog = ''
    $keepZip = ''
    if (-not [string]::IsNullOrWhiteSpace($KeepPath)) {
        try {
            $keepLog = [IO.Path]::GetFullPath($KeepPath)
            $keepZip = [IO.Path]::ChangeExtension($keepLog, '.zip')
        }
        catch {
            $keepLog = $KeepPath
            $keepZip = [IO.Path]::ChangeExtension($KeepPath, '.zip')
        }
    }

    $files = @(Get-ChildItem -LiteralPath $Directory -File -ErrorAction SilentlyContinue |
            Where-Object {
                $_.Name -like 'WinMaintenance_*.log' -or
                $_.Name -like 'WinMaintenance_*.zip' -or
                $_.Name -like 'WinMaintenance-ConPTY_*.log' -or
                $_.Name -like 'WinMaintenance-ConPTY-RawANSI_*.log' -or
                $_.Name -like 'WinMaintenance-Mitschnitt-*.log'
            })

    # Aufzeichnungen, die in den letzten zehn Minuten geschrieben wurden,
    # gehoeren zum laufenden Lauf.
    $recordingThreshold = (Get-Date).AddMinutes(-10)

    foreach ($file in $files) {
        $fullName = $file.FullName
        if ($fullName -eq $keepLog -or $fullName -eq $keepZip) { continue }

        # Aufzeichnungen des laufenden Laufs bleiben auch dann erhalten, wenn
        # die Datei gerade nicht geoeffnet ist: Der Plain-Recorder oeffnet die
        # Konsolenaufzeichnung nur je Zeile. Frische Aufzeichnungen gelten als
        # zum laufenden Lauf gehoerend.
        $isRecording = ($file.Extension -eq '.log') -and ($file.Name -notlike 'WinMaintenance_*.log')
        if ($isRecording -and $file.LastWriteTime -ge $recordingThreshold) {
            $result.Skipped++
            Write-Verbose "Frische Aufzeichnung '$fullName' bleibt erhalten."
            continue
        }

        try {
            $size = [long]$file.Length
            Remove-Item -LiteralPath $fullName -Force -ErrorAction Stop
            $result.FreedBytes += $size
            if ($file.Extension -eq '.zip') {
                $result.RemovedZip++
            }
            elseif ($file.Name -like 'WinMaintenance_*.log') {
                $result.RemovedLog++
            }
            else {
                $result.RemovedRecording++
            }
        }
        catch {
            # Eine Aufzeichnung des laufenden Laufs ist geoeffnet und deshalb
            # nicht loeschbar. Sie gehoert zum Lauf und bleibt ohne Warnung.
            $inUse = $false
            try {
                $probe = [IO.File]::Open($fullName, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
                $probe.Dispose()
            }
            catch [System.IO.IOException] {
                $inUse = $true
            }
            catch {
                $inUse = $false
            }

            if ($inUse) {
                $result.Skipped++
                Write-Verbose "Datei '$fullName' ist in Benutzung und bleibt erhalten."
            }
            else {
                $result.Failed++
                Write-Verbose "Alte Logdatei '$fullName' nicht loeschbar: $($_.Exception.Message)"
            }
        }
    }

    $result.FreedMegabytes = [Math]::Round($result.FreedBytes / 1MB, 1)
    return $result
}

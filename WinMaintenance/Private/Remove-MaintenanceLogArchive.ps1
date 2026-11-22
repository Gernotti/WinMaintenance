function Remove-MaintenanceLogArchive {
    <#
    .SYNOPSIS
        Loescht alte WinMaintenance-Logs und Diagnose-ZIPs im Benutzerprofil.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Loescht im angegebenen Verzeichnis
        (Standard: Benutzerprofil, nicht rekursiv) alle Dateien
        'WinMaintenance_*.log' und 'WinMaintenance_*.zip'. Ausgenommen sind
        die Logdatei des laufenden Laufs und ihre Begleit-ZIP; geloescht
        werden ausschliesslich alte Dateien. Fremde Dateien und Unterordner
        bleiben unberuehrt.

        Die Funktion wirft nicht: Eine nicht loeschbare Datei wird gezaehlt
        und im Ergebnis gemeldet; der aufrufende Schritt laeuft weiter.

    .PARAMETER Directory
        Zielverzeichnis. Standard ist das Benutzerprofil.

    .PARAMETER KeepPath
        Logdatei, die erhalten bleibt. Standard ist die Tageslogdatei des
        Moduls.

    .EXAMPLE
        Remove-MaintenanceLogArchive -Directory $env:USERPROFILE

    .OUTPUTS
        PSCustomObject mit RemovedLog, RemovedZip, Failed, FreedBytes und
        FreedMegabytes.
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
            Where-Object { $_.Name -like 'WinMaintenance_*.log' -or $_.Name -like 'WinMaintenance_*.zip' })

    foreach ($file in $files) {
        $fullName = $file.FullName
        if ($fullName -eq $keepLog -or $fullName -eq $keepZip) { continue }

        try {
            $size = [long]$file.Length
            Remove-Item -LiteralPath $fullName -Force -ErrorAction Stop
            $result.FreedBytes += $size
            if ($file.Extension -eq '.zip') {
                $result.RemovedZip++
            }
            else {
                $result.RemovedLog++
            }
        }
        catch {
            $result.Failed++
            Write-Verbose "Alte Logdatei '$fullName' nicht loeschbar: $($_.Exception.Message)"
        }
    }

    $result.FreedMegabytes = [Math]::Round($result.FreedBytes / 1MB, 1)
    return $result
}

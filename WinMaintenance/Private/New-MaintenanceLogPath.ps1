function New-MaintenanceLogPath {
    <#
    .SYNOPSIS
        Liefert den Pfad einer neuen, freien Logdatei fuer einen Wartungslauf.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Jeder Lauf erhaelt ein eigenes Log
        nach dem Schema

          WinMaintenance_YYYY-MM-DD_HH-mm.log

        (Jahr-Monat-Tag_Stunde-Minute). Der Name entsteht aus dem
        Startzeitpunkt und ist damit ohne Umbenennen bestehender Dateien
        eindeutig. Nur wenn in derselben Minute bereits ein Log oder eine
        Begleit-ZIP liegt, wird die Sekunde ergaenzt
        ('..._HH-mm-ss.log') und bei Bedarf ein Zaehler angehaengt. Vorhandene
        Dateien werden nie verschoben oder umbenannt.

    .PARAMETER Directory
        Zielverzeichnis; Standard ist das Benutzerprofil.

    .PARAMETER Timestamp
        Startzeitpunkt des Laufs; Standard ist der aktuelle Zeitpunkt.

    .EXAMPLE
        New-MaintenanceLogPath -Directory $env:USERPROFILE
        # C:\Users\Michael\WinMaintenance_2026-11-28_23-58.log

    .OUTPUTS
        System.String mit dem vollstaendigen Pfad der neuen Logdatei.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Ermittelt nur einen freien Dateinamen; keine Datei wird angelegt oder geaendert.')]
    param(
        [string]$Directory = $env:USERPROFILE,

        [datetime]$Timestamp = (Get-Date)
    )

    if ([string]::IsNullOrWhiteSpace($Directory)) {
        $Directory = $env:USERPROFILE
    }

    $minuteName = 'WinMaintenance_{0}' -f $Timestamp.ToString('yyyy-MM-dd_HH-mm')
    $secondName = 'WinMaintenance_{0}' -f $Timestamp.ToString('yyyy-MM-dd_HH-mm-ss')

    $index = 0
    while ($index -lt 1000) {
        if ($index -eq 0) {
            $baseName = $minuteName
        }
        elseif ($index -eq 1) {
            $baseName = $secondName
        }
        else {
            $baseName = '{0}_{1}' -f $secondName, $index
        }

        $logPath = Join-Path -Path $Directory -ChildPath ($baseName + '.log')
        $zipPath = [IO.Path]::ChangeExtension($logPath, '.zip')

        # Auch eine vorhandene Begleit-ZIP belegt den Namen: Log und ZIP
        # bleiben so immer eindeutig gepaart.
        if (-not (Test-Path -LiteralPath $logPath) -and -not (Test-Path -LiteralPath $zipPath)) {
            return $logPath
        }

        $index++
    }

    throw "Fuer '$Directory' wurde kein freier Logname gefunden."
}

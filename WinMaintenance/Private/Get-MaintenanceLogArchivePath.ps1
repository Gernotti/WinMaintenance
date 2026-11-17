function Get-MaintenanceLogArchivePath {
    <#
    .SYNOPSIS
        Ermittelt den naechsten freien Archivnamen fuer eine Tageslogdatei.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liefert zum uebergebenen Pfad einer
        Tageslogdatei den ersten freien Archivpfad im selben Verzeichnis. Der
        Archivname entsteht durch Anhaengen eines Suffixes vor der Dateiendung:
        'a', 'b', ... 'z', danach 'aa', 'ab', ... (Excel-Spaltenstil).

        Beispiel: 'WinMaintenance_2026-10-26.log' -> 'WinMaintenance_2026-10-26a.log',
        sofern dieser Name noch nicht belegt ist.

        Mit '-CompanionExtension' gilt ein Suffix auch dann als belegt, wenn
        die zugehoerige Begleitdatei existiert (im Wartungslauf die
        Diagnose-ZIP '.zip'). So bleiben Log und ZIP immer eindeutig gepaart:
        neben 'WinMaintenance_2026-10-26a.log' liegt hoechstens
        'WinMaintenance_2026-10-26a.zip'.

    .PARAMETER LogPath
        Vollstaendiger Pfad der Tageslogdatei.

    .PARAMETER CompanionExtension
        Optionale Begleitendung, z. B. '.zip'. Ist sie gesetzt, muss auch der
        gleichnamige Begleitpfad frei sein.

    .EXAMPLE
        Get-MaintenanceLogArchivePath -LogPath 'C:\Users\Michael\WinMaintenance_2026-10-26.log'

    .EXAMPLE
        Get-MaintenanceLogArchivePath -LogPath 'C:\Users\Michael\WinMaintenance_2026-10-26.log' -CompanionExtension '.zip'

    .OUTPUTS
        String mit dem vollstaendigen Pfad der naechsten freien Archivdatei.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$LogPath,

        [string]$CompanionExtension
    )

    $directory = Split-Path -Parent -Path $LogPath
    if (-not $directory) {
        $directory = (Get-Location).Path
    }

    $baseName = [IO.Path]::GetFileNameWithoutExtension($LogPath)
    $extension = [IO.Path]::GetExtension($LogPath)

    $index = 0
    while ($index -lt 100000) {
        $suffix = ''
        $value = $index
        do {
            $suffix = [string][char](97 + ($value % 26)) + $suffix
            $value = [int][math]::Floor($value / 26) - 1
        } while ($value -ge 0)

        $candidate = Join-Path -Path $directory -ChildPath ($baseName + $suffix + $extension)
        $candidateFree = -not (Test-Path -LiteralPath $candidate)

        if ($candidateFree -and -not [string]::IsNullOrWhiteSpace($CompanionExtension)) {
            $companionCandidate = [IO.Path]::ChangeExtension($candidate, $CompanionExtension)
            $candidateFree = -not (Test-Path -LiteralPath $companionCandidate)
        }

        if ($candidateFree) {
            return $candidate
        }

        $index++
    }

    throw "Fuer '$LogPath' wurde kein freier Archivname gefunden."
}

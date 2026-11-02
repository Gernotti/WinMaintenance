function Write-MaintenanceLogOutput {
    <#
    .SYNOPSIS
        Haengt Pipeline-Ausgaben bereinigt als UTF-8 an die Logdatei an.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Schreibt jedes Pipeline-Objekt als
        Textzeile in die Logdatei und reicht das Objekt unveraendert weiter.
        Die Datei wird als UTF-8 mit BOM angelegt; weitere Ausgaben werden
        ohne erneutes BOM angehaengt.

        Vor dem Schreiben werden NUL-Zeichen entfernt, Fortschrittsbalken
        (z. B. von DISM) verworfen und aufeinanderfolgende Leerzeilen
        zusammengefasst.

    .PARAMETER InputObject
        Das zu protokollierende Pipeline-Objekt.

    .PARAMETER LogPath
        Zieldatei. Ohne Angabe wird die Tageslogdatei des Moduls verwendet.

    .EXAMPLE
        'Meldung' | Write-MaintenanceLogOutput
    #>
    [CmdletBinding()]
    param(
        [Parameter(ValueFromPipeline = $true)]
        $InputObject,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    begin {
        $encoding = New-Object Text.UTF8Encoding($true)
        $hasWrittenLine = $false
        $pendingBlank = $false
        $maxPercent = -1
        $hasPercentLine = $false
    }

    process {
        if ($null -eq $InputObject) {
            return
        }

        if ($InputObject -is [string]) {
            $rawText = $InputObject
        }
        else {
            $rawText = ($InputObject | Out-String -Width 4096)
        }

        $rawText = $rawText.Replace(([char]0).ToString(), '')
        $lines = $rawText -split "`r`n|`n|`r"

        foreach ($line in $lines) {
            if ($line -match '^\s*\[[=\s]*\d+([.,]\d+)?%[=\s]*\]\s*$') {
                continue
            }

            # SFC/DISM Fortschrittszeilen wie "Überprüfung 0 % abgeschlossen." oder "Überprüfung 31 % abgeschlossen."
            if ($line -match '([0-9]+)\s*%') {
                $percent = [int]$Matches[1]
                if ($percent -gt $maxPercent) {
                    $maxPercent = $percent
                }
                $hasPercentLine = $true
                continue
            }

            if ([string]::IsNullOrWhiteSpace($line)) {
                if ($hasWrittenLine) {
                    $pendingBlank = $true
                }
                continue
            }

            if ($pendingBlank) {
                [IO.File]::AppendAllText($LogPath, [Environment]::NewLine, $encoding)
                $pendingBlank = $false
            }

            [IO.File]::AppendAllText($LogPath, $line + [Environment]::NewLine, $encoding)
            $hasWrittenLine = $true
        }

        $InputObject
    }

    end {
        if ($hasPercentLine -and $maxPercent -ge 0 -and $maxPercent -lt 100) {
            $percentLine = "Überprüfung $maxPercent % abgeschlossen."
            if ($pendingBlank) {
                [IO.File]::AppendAllText($LogPath, [Environment]::NewLine, $encoding)
                $pendingBlank = $false
            }
            [IO.File]::AppendAllText($LogPath, $percentLine + [Environment]::NewLine, $encoding)
            $hasWrittenLine = $true
        }
    }
}

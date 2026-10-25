function Write-MaintenanceLogOutput {
    <#
    .SYNOPSIS
        Haengt Pipeline-Ausgaben als UTF-8 an die Logdatei an.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Schreibt jedes Pipeline-Objekt als
        Textzeile in die Logdatei und reicht das Objekt unveraendert weiter.
        Die Datei wird als UTF-8 mit BOM angelegt; weitere Ausgaben werden
        ohne erneutes BOM angehaengt.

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
    }

    process {
        if ($null -eq $InputObject) {
            return
        }

        if ($InputObject -is [string]) {
            $text = $InputObject + [Environment]::NewLine
        }
        else {
            $text = ($InputObject | Out-String -Width 4096)
        }

        [IO.File]::AppendAllText($LogPath, $text, $encoding)
        $InputObject
    }
}

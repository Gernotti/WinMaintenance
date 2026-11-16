function Get-MaintenanceFailureSummary {
    <#
    .SYNOPSIS
        Liest die Fehlermeldung eines Kindprozesses aus seiner Ausgabe.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Sucht in einem Text oder einer Datei
        die letzte Zeile mit dem Marker von 'Get-MaintenanceFailureMarker' und
        liefert den Text dahinter. So kann der Elternprozess die Meldung eines
        Kindprozesses unveraendert in der Konsole ausgeben, ohne die
        formatierte PowerShell-Fehlerausgabe zu uebernehmen.

    .PARAMETER Text
        Bereits eingelesene Ausgabe (z. B. der Standardfehlerstrom).

    .PARAMETER Path
        Datei mit der Ausgabe des Kindprozesses.

    .EXAMPLE
        Get-MaintenanceFailureSummary -Text $capturedError

    .OUTPUTS
        System.String oder nichts.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$Text,

        [string]$Path
    )

    $content = $Text
    if ([string]::IsNullOrWhiteSpace($content) -and
        -not [string]::IsNullOrWhiteSpace($Path) -and
        (Test-Path -LiteralPath $Path)) {
        $content = [IO.File]::ReadAllText($Path)
    }
    if ([string]::IsNullOrWhiteSpace($content)) {
        return $null
    }

    $marker = Get-MaintenanceFailureMarker
    # Der Marker kann am Zeilenanfang stehen (direkte Standardfehlerausgabe)
    # oder hinter einem Praefix wie "powershell.exe : " (Ausgabe eines
    # Kindprozesses). Die von PowerShell zusaetzlich erzeugten Zeilen
    # 'CategoryInfo'/'FullyQualifiedErrorId' enthalten den Marker nur
    # abgeschnitten und werden ignoriert.
    $candidates = @($content -split "`r?`n" | Where-Object {
            $_.Contains($marker) -and
            $_ -notmatch 'CategoryInfo' -and
            $_ -notmatch 'FullyQualifiedErrorId'
        })
    if ($candidates.Count -eq 0) {
        return $null
    }

    $line = $candidates[0]
    $index = $line.IndexOf($marker)
    return $line.Substring($index + $marker.Length).Trim()
}

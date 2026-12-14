function Get-MaintenanceTempRoot {
    <#
    .SYNOPSIS
        Liefert die Basis fuer temporaere Dateien des Wartungslaufs.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Bevorzugt den in
        WINMAINTENANCE_TEMP_ROOT hinterlegten Pfad (im Wartungslauf das
        Verzeichnis 'temp_WinMaintenance' neben dem Hauptskript bzw. der
        Rueckfall im systemeigenen Temp-Verzeichnis). Ohne gesetzte
        Umgebungsvariable gilt wie bisher das systemeigene Temp-Verzeichnis,
        damit Einzelfunktionen auch ausserhalb eines Wartungslaufs nutzbar
        bleiben.

        Das Verzeichnis wird bei Bedarf angelegt, falls es zwischenzeitlich
        entfernt wurde.

    .EXAMPLE
        $root = Get-MaintenanceTempRoot

    .OUTPUTS
        System.String (vollstaendiger Pfad).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $root = $null
    if (-not [string]::IsNullOrWhiteSpace($env:WINMAINTENANCE_TEMP_ROOT)) {
        $root = $env:WINMAINTENANCE_TEMP_ROOT
    }
    elseif (-not [string]::IsNullOrWhiteSpace($script:MaintenanceTempRoot)) {
        $root = $script:MaintenanceTempRoot
    }
    else {
        $root = [IO.Path]::GetTempPath()
    }

    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        try {
            New-Item -ItemType Directory -Path $root -Force -ErrorAction Stop | Out-Null
        }
        catch {
            Write-Verbose "Temporaeres Arbeitsverzeichnis '$root' nicht anlegbar: $($_.Exception.Message)"
        }
    }

    return $root
}

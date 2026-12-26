function Test-MaintenanceStepCompletionMarker {
    <#
    .SYNOPSIS
        Prueft, ob ein Wartungsschritt seinen Abschluss bereits gemeldet hat.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest die Markerdatei, die
        Add-MaintenanceStepCompletionMarker fuellt, und sucht eine Zeile mit
        dem angegebenen Schrittnamen und dem Zustand 'clean'.

        Eine Zeile mit 'skip' bedeutet, dass beim Abschluss bereits ein
        Ueberspringen oder Abbruch angefordert war; der Schritt hat dann
        gegebenenfalls nur einen Teil seiner Unterpunkte erledigt und gilt
        nicht als regulaer abgeschlossen. Zeilen mit 'partial' (Unterpunkt
        uebersprungen, optional mit Grund im vierten Feld) zaehlen ebenfalls
        nicht als regulaerer Abschluss.

        Der Elternprozess nutzt das, um ein bereits abgeschlossenes Ergebnis
        nicht nachtraeglich als 'uebersprungen' zu protokollieren (Lauf
        26.11.2026, 'Spiele aktualisieren').

    .PARAMETER Name
        Anzeigename des Schritts.

    .PARAMETER Path
        Markerdatei. Ohne Angabe die Umgebungsvariable
        WINMAINTENANCE_STEP_DONE_MARKER.

    .EXAMPLE
        Test-MaintenanceStepCompletionMarker -Name 'Spiele aktualisieren'

    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [string]$Path = $env:WINMAINTENANCE_STEP_DONE_MARKER
    )

    if ([string]::IsNullOrWhiteSpace($Path) -or [string]::IsNullOrWhiteSpace($Name)) {
        return $false
    }
    if (-not (Test-Path -LiteralPath $Path)) {
        return $false
    }

    try {
        foreach ($line in [IO.File]::ReadAllLines($Path)) {
            $parts = $line -split "`t", 4
            if ($parts.Count -ge 3 -and $parts[1].Trim() -eq $Name -and $parts[2].Trim() -eq 'clean') {
                return $true
            }
        }
    }
    catch {
        Write-Verbose "Abschlussmarker nicht lesbar: $($_.Exception.Message)"
    }

    return $false
}

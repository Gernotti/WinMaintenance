function Get-MaintenanceStepPartialSkip {
    <#
    .SYNOPSIS
        Liest den Grund einer Teilueberspringung aus der Markerdatei eines Schritts.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Add-MaintenanceStepCompletionMarker
        schreibt bei einem bewusst uebersprungenen Unterpunkt eine Zeile
        '<Zeitstempel> <TAB> <Schrittname> <TAB> partial <TAB> <Grund>'.
        Diese Funktion liefert den Grund der letzten passenden Zeile fuer den
        angegebenen Schrittnamen zurueck; ohne Treffer oder ohne Datei bleibt
        das Ergebnis leer. Der Elternprozess nutzt den Text fuer eine
        wahrheitsgemaesse Abschlussmeldung (z. B. Windows Update mit
        uebersprungenen Windows-Updates).

    .PARAMETER Name
        Anzeigename des Wartungsschritts.

    .PARAMETER Path
        Markerdatei. Ohne Angabe die Umgebungsvariable
        WINMAINTENANCE_STEP_DONE_MARKER.

    .EXAMPLE
        Get-MaintenanceStepPartialSkip -Name 'Windows Update'

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [string]$Path = $env:WINMAINTENANCE_STEP_DONE_MARKER
    )

    if ([string]::IsNullOrWhiteSpace($Path) -or [string]::IsNullOrWhiteSpace($Name)) {
        return ''
    }
    if (-not (Test-Path -LiteralPath $Path)) {
        return ''
    }

    $reason = ''
    try {
        foreach ($line in [IO.File]::ReadAllLines($Path)) {
            $parts = $line -split "`t", 4
            if ($parts.Count -ge 3 -and
                $parts[1].Trim() -eq $Name -and
                $parts[2].Trim() -eq 'partial') {
                $reason = if ($parts.Count -ge 4) { $parts[3].Trim() } else { 'Unterpunkt uebersprungen' }
            }
        }
    }
    catch {
        Write-Verbose "Abschlussmarker nicht lesbar: $($_.Exception.Message)"
    }

    return $reason
}

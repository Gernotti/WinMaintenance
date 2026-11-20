function Format-MaintenanceElapsed {
    <#
    .SYNOPSIS
        Formatiert eine Zeitspanne als deutsche Angabe fuer den Start-Hinweis.

    .DESCRIPTION
        Liefert hoechstens Tage, Stunden und Minuten. Bei weniger als einer
        Minute erscheint 'weniger als einer Minute'. Die Tage werden nur
        genannt, wenn sie groesser null sind.

    .PARAMETER Elapsed
        Die Zeitspanne seit dem Abschluss des letzten Laufs.

    .EXAMPLE
        Format-MaintenanceElapsed -Elapsed ([TimeSpan]::FromMinutes(325))

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [TimeSpan]$Elapsed
    )

    $totalMinutes = [int][Math]::Floor($Elapsed.TotalMinutes)
    if ($totalMinutes -lt 1) { return 'weniger als einer Minute' }

    $days = [int][Math]::Floor($totalMinutes / 1440)
    $hours = [int][Math]::Floor(($totalMinutes % 1440) / 60)
    $minutes = $totalMinutes % 60

    $parts = @()
    if ($days -gt 0) {
        $parts += if ($days -eq 1) { '1 Tag' } else { "$days Tagen" }
    }
    if ($hours -gt 0) {
        $parts += if ($hours -eq 1) { '1 Stunde' } else { "$hours Stunden" }
    }
    if ($minutes -gt 0 -and $days -eq 0) {
        $parts += if ($minutes -eq 1) { '1 Minute' } else { "$minutes Minuten" }
    }

    if ($parts.Count -eq 0) { return 'weniger als einer Minute' }
    if ($parts.Count -eq 1) { return $parts[0] }
    return (($parts[0..($parts.Count - 2)] -join ', ') + ' und ' + $parts[-1])
}

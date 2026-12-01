function Get-MaintenanceMedian {
    <#
    .SYNOPSIS
        Liefert den Median einer Zahlenfolge.

    .DESCRIPTION
        Interne Hilfsfunktion. Begrenzt die Werte auf die ersten
        MaxSamples (die Aufrufer uebergeben sie in der Reihenfolge
        "neuester Lauf zuerst"), sortiert sie und bildet bei gerader
        Anzahl das Mittel der beiden mittleren Werte. Leere oder
        ungueltige Folgen ergeben 0.

    .PARAMETER Values
        Laufzeiten in Sekunden. Werte kleiner oder gleich 0 werden
        ignoriert.

    .PARAMETER MaxSamples
        Hoechstzahl der beruecksichtigten Werte (rollierendes Fenster).

    .EXAMPLE
        Get-MaintenanceMedian -Values @(120, 100, 140) -MaxSamples 10
    #>
    [CmdletBinding()]
    [OutputType([double])]
    param(
        [double[]]$Values = @(),

        [int]$MaxSamples = 10
    )

    $limit = [math]::Max(1, $MaxSamples)
    $samples = @($Values | Where-Object { $_ -gt 0 } | Select-Object -First $limit)
    if ($samples.Count -eq 0) {
        return 0
    }

    $sorted = @($samples | Sort-Object)
    $middle = [int][math]::Floor($sorted.Count / 2)
    if ($sorted.Count % 2 -eq 1) {
        return [double]$sorted[$middle]
    }

    return ([double]$sorted[$middle - 1] + [double]$sorted[$middle]) / 2
}

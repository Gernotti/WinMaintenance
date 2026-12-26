function Get-GameLauncherTimeoutPlan {
    <#
    .SYNOPSIS
        Teilt das Zeitlimit des Schritts 'Spiele aktualisieren' auf.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Der Schritt hat einen gemeinsamen
        Watchdog (Standard 29 Minuten). Steam benoetigt wegen Anmeldung und
        Client-Update-Check 9 Minuten Standardanteil; die sechs weiteren
        Anbieter bekommen einen kleinen, festen Anteil. Der Rest bleibt als
        Reserve fuer Start, Protokollierung und das Beenden der Prozesse.

        Die Aufteilung ist bewusst konservativ: Steam erhaelt hoechstens
        'Gesamtzeit minus 20 Minuten', die uebrigen Anbieter hoechstens sechs
        Minuten. Bei sehr kleinen Gesamtzeiten werden die Anteile so verkleinert,
        dass die Summe die Gesamtzeit nicht ueberschreitet.

    .PARAMETER TimeoutMinutes
        Gesamtzeit des Schritts in Minuten (Standard 29).

    .EXAMPLE
        Get-GameLauncherTimeoutPlan -TimeoutMinutes 29

    .OUTPUTS
        PSCustomObject mit Steam, Auxiliary und Reserved (Minuten).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [int]$TimeoutMinutes = 29
    )

    $total = [Math]::Max(5, $TimeoutMinutes)
    $steam = [Math]::Max(5, $total - 20)

    # Sechs Anbieter (Ubisoft, Epic, Knossos, Meta Horizon, SideQuest, Rai Pal)
    # teilen sich den Rest. Ein Minimum von einer Minute je Anbieter ist
    # besser als ein sofortiger Abbruch; bei der Vorgabe von 29 Minuten
    # bleiben drei Minuten je Anbieter und zwei Minuten Reserve.
    $auxiliaryCount = 6
    $remaining = [Math]::Max($auxiliaryCount, $total - $steam)
    $auxiliary = [int][Math]::Floor($remaining / $auxiliaryCount)
    if ($auxiliary -lt 1) { $auxiliary = 1 }
    if ($auxiliary -gt 6) { $auxiliary = 6 }

    $reserved = $total - $steam - ($auxiliaryCount * $auxiliary)
    if ($reserved -lt 0) {
        $auxiliary = [Math]::Max(1, [int][Math]::Floor(($total - $steam) / $auxiliaryCount))
        $reserved = $total - $steam - ($auxiliaryCount * $auxiliary)
    }

    [pscustomobject]@{
        Steam = $steam
        Auxiliary = $auxiliary
        Reserved = [Math]::Max(0, $reserved)
    }
}

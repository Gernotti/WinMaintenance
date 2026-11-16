function Test-SteamAppDeferred {
    <#
    .SYNOPSIS
        Erkennt ein von Steam bewusst zurueckgestelltes Spiel-Update.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Steam plant ausstehende Updates
        selbst ein und protokolliert im Content-Log 'Update delayed for
        <Sekunden>'. Steht 'ScheduledAutoUpdate' im App-Manifest hinter dem
        Ende des Wartungsfensters, wurde noch kein Byte geladen und laeuft
        auch keine Update-Phase, ist das Update fuer diesen Lauf nicht
        erreichbar: Steam holt es spaeter selbst. Solche Apps gelten als
        uebersprungen, nicht als fehlgeschlagen.

        Liegt der geplante Zeitpunkt innerhalb des Wartungsfensters oder
        wurde bereits geladen, ist die App nicht zurueckgestellt und wird
        weiter beobachtet.

    .PARAMETER App
        Eintrag aus 'Get-SteamAppState'.

    .PARAMETER Deadline
        Ende des Wartungsfensters (lokal).

    .EXAMPLE
        Test-SteamAppDeferred -App $app -Deadline (Get-Date).AddMinutes(20)

    .OUTPUTS
        System.DateTime (geplanter Zeitpunkt) oder nichts.
    #>
    [CmdletBinding()]
    [OutputType([datetime])]
    param(
        [Parameter(Mandatory = $true)]
        [object]$App,

        [Parameter(Mandatory = $true)]
        [datetime]$Deadline
    )

    $scheduled = [long]0
    $property = $App.PSObject.Properties['ScheduledAutoUpdate']
    if ($null -ne $property) {
        $scheduled = [long]$property.Value
    }
    if ($scheduled -le 0) {
        return $null
    }

    $deadlineUnix = [DateTimeOffset]::new($Deadline.ToUniversalTime()).ToUnixTimeSeconds()
    if ($scheduled -le $deadlineUnix) {
        return $null
    }

    $downloaded = [long]0
    $property = $App.PSObject.Properties['BytesDownloaded']
    if ($null -ne $property) {
        $downloaded = [long]$property.Value
    }
    if ($downloaded -gt 0) {
        return $null
    }

    # Laufende Update-, Validierungs- oder Commit-Phasen schliessen ein
    # blosses Zurueckstellen aus.
    $activeMask = 256 -bor 1024 -bor 2048 -bor 8192 -bor 16384 -bor 32768 -bor 65536 -bor 131072 -bor 262144 -bor 524288 -bor 1048576
    $flags = [int]0
    $property = $App.PSObject.Properties['StateFlags']
    if ($null -ne $property) {
        $flags = [int]$property.Value
    }
    if (($flags -band $activeMask) -ne 0) {
        return $null
    }

    return [DateTimeOffset]::FromUnixTimeSeconds($scheduled).LocalDateTime
}

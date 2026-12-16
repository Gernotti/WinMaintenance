function Get-SteamAdaptiveTimeout {
    <#
    .SYNOPSIS
        Berechnet das Steam-Zeitbudget aus der Restdownloadmenge.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Grundzeit plus fuenf Minuten je
        angefangenem GB Restdownload (dezimal, 1 GB = 1.000.000.000 Byte),
        mindestens der uebergebene Standardwert. Es gibt bewusst keine
        zusaetzliche Obergrenze: Liegen reale Downloads vor, waechst das
        Budget mit der Restmenge. Die Formel mit vier Minuten Grundzeit und
        fuenf Minuten je angefangenem GB ergibt bei einem GB genau die neun
        Standardminuten.

    .PARAMETER RemainingBytes
        Noch ausstehende Downloadmenge in Byte.

    .PARAMETER MinimumMinutes
        Bisheriger Standardanteil fuer Steam, der nie unterschritten wird.

    .EXAMPLE
        Get-SteamAdaptiveTimeout -RemainingBytes 1804707680 -MinimumMinutes 9

    .OUTPUTS
        System.Int32 - Steam-Zeitbudget in Minuten.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [long]$RemainingBytes = 0,

        [int]$MinimumMinutes = 9
    )

    $minimum = [Math]::Max(1, $MinimumMinutes)
    if ($RemainingBytes -le 0) { return $minimum }

    $startedGigabytes = [Math]::Ceiling([double]$RemainingBytes / 1000000000.0)
    $calculated = 4 + (5 * [int]$startedGigabytes)
    return [Math]::Max($minimum, $calculated)
}

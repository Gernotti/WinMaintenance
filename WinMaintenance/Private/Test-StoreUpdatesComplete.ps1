function Test-StoreUpdatesComplete {
    <#
    .SYNOPSIS
        Prueft, ob eine Store-Nachkontrolle den Abschluss bestaetigt.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Wertet die Ausgabe von
        'store updates' aus:
        - keine Updates: abgeschlossen,
        - nur externe Anwendungen: abgeschlossen (die CLI installiert sie nicht),
        - veraltete Angebote (installierte Version gleich oder neuer):
          abgeschlossen,
        - echte oder nicht zuordenbare Angebote: nicht abgeschlossen,
        - unbekannte Antwort: nicht abgeschlossen.

        Die Funktion dient der Warteschleife nach 'store updates --apply'.
        Sie ersetzt nicht die abschliessende Fehlerbewertung; diese prueft
        die letzte Antwort weiterhin mit denselben konservativen Regeln.

    .PARAMETER Output
        Rohausgabe der Store-CLI.

    .OUTPUTS
        Boolean. $true nur bei belegtem Abschluss.

    .EXAMPLE
        Test-StoreUpdatesComplete -Output $verify.Output
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Output
    )

    $ansiPattern = "$([char]27)\[[0-?]*[ -/]*[@-~]"
    $text = $Output -replace $ansiPattern, ''
    if ([string]::IsNullOrWhiteSpace($text)) {
        return $false
    }

    $noUpdatesPattern = '(?im)^\s*(?:No updates (?:were )?found[.!]?|Keine (?:Updates|Aktualisierungen)(?: gefunden| verfuegbar| verfügbar)[.!]?)\s*$'
    if ($text -match $noUpdatesPattern) {
        return $true
    }

    try {
        $counts = Get-StoreUpdateCount -Output $Output
    }
    catch {
        return $false
    }

    if ($counts.InstallableCount -lt 1) {
        # Nur externe Anwendungen: die Store-CLI installiert hier nichts.
        return $true
    }

    $offers = @(Get-StoreManagedUpdateOffer -Output $Output)
    if ($offers.Count -eq 0) {
        return $false
    }

    try {
        $installedPackages = @(Get-AppxPackage -ErrorAction Stop)
    }
    catch {
        return $false
    }

    foreach ($offer in $offers) {
        if (-not (Test-StoreUpdateOfferStale -Name $offer.Name -Version $offer.Version -InstalledPackage $installedPackages)) {
            return $false
        }
    }

    return $true
}

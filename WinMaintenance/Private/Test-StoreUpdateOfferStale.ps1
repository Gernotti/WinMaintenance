function Test-StoreUpdateOfferStale {
    <#
    .SYNOPSIS
        Prueft, ob ein Store-Update-Angebot gegenueber der Installation veraltet ist.
    .DESCRIPTION
        Vergleicht ein Angebot (Name + Version) aus der Store-CLI-Tabelle mit
        den installierten Appx-Paketen. Der Angebotsname wird normalisiert
        (Kleinbuchstaben, nur alphanumerische Zeichen) und als Teilstring in
        den Paketnamen gesucht (z. B. Angebot "PowerShell" passt auf Paket
        "Microsoft.PowerShell").

        $true wird nur geliefert, wenn mindestens ein Paket eindeutig genug
        zuordnet werden kann UND jedes zugeordnete Paket eine Version gleich
        oder neuer als das Angebot hat. Dann ist das Angebot ein veralteter
        Cache-Eintrag der Store-CLI (Stale-Cache), der nicht installierbar
        ist. Laesst sich das Angebot nicht zuordnen oder ist irgendein
        zugeordnetes Paket aelter, gilt es konservativ als echt ($false).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Version,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$InstalledPackage
    )

    $offerVersion = $null
    if (-not [version]::TryParse($Version, [ref]$offerVersion)) {
        return $false
    }
    $offerNormalized = ($Name -replace '[^A-Za-z0-9]', '').ToLowerInvariant()
    if ($offerNormalized.Length -lt 3) {
        return $false
    }

    $matched = $false
    foreach ($package in $InstalledPackage) {
        $packageName = $null
        $packageVersion = $null
        if ($package.PSObject.Properties['Name']) { $packageName = [string]$package.Name }
        if ($package.PSObject.Properties['Version']) { $packageVersion = [string]$package.Version }
        if ([string]::IsNullOrWhiteSpace($packageName)) {
            continue
        }
        $packageNormalized = ($packageName -replace '[^A-Za-z0-9]', '').ToLowerInvariant()
        if (-not ($packageNormalized.Contains($offerNormalized) -or $offerNormalized.Contains($packageNormalized))) {
            continue
        }

        $matched = $true
        $parsedPackageVersion = $null
        if (-not [version]::TryParse($packageVersion, [ref]$parsedPackageVersion)) {
            # Nicht vergleichbare Paketversion: konservativ als echtes Angebot werten.
            return $false
        }
        if ($parsedPackageVersion -lt $offerVersion) {
            return $false
        }
    }

    return $matched
}

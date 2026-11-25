function Get-CliToolVersion {
    <#
    .SYNOPSIS
        Liest die installierte oder die verfuegbare Version eines CLI-Werkzeugs.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Fuehrt den in 'VersionCheck' eines
        Eintrags aus 'Get-CliToolDefinition' hinterlegten Befehl aus und liefert
        die erste Version, die auf das zugehoerige Muster passt. Mit -Kind
        'Installed' wird der Befehl fuer die installierte, mit -Kind 'Latest'
        der Befehl fuer die verfuegbare Version verwendet.

        Schlaegt der Aufruf fehl, liefert das Werkzeug keine Ausgabe oder passt
        kein Muster, ist das Ergebnis $null. 'Update-CliTool' wertet das als
        "Versionspruefung nicht moeglich" und fuehrt die Aktualisierung wie
        bisher aus; die Pruefung darf den Wartungslauf also nie blockieren.

    .PARAMETER VersionCheck
        Objekt mit den Eigenschaften InstalledCommand, InstalledArguments,
        InstalledPattern, LatestCommand, LatestArguments und LatestPattern.
        Arguments und Pattern sind optional.

    .PARAMETER Kind
        'Installed' fuer die installierte, 'Latest' fuer die verfuegbare Version.

    .EXAMPLE
        $check = (Get-CliToolDefinition | Where-Object Name -eq 'openspec').VersionCheck
        Get-CliToolVersion -VersionCheck $check -Kind 'Latest'

    .OUTPUTS
        String mit der gefundenen Version oder $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [object]$VersionCheck,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Installed', 'Latest')]
        [string]$Kind
    )

    $commandProperty = "${Kind}Command"
    $argumentsProperty = "${Kind}Arguments"
    $patternProperty = "${Kind}Pattern"

    $propertyNames = @($VersionCheck.PSObject.Properties.Name)
    if ($propertyNames -notcontains $commandProperty) {
        return $null
    }

    $command = [string]$VersionCheck.$commandProperty
    if ([string]::IsNullOrWhiteSpace($command)) {
        return $null
    }

    $arguments = @()
    if ($propertyNames -contains $argumentsProperty) {
        $arguments = @($VersionCheck.$argumentsProperty)
    }

    # Vorgabe fuer uebliche SemVer-Angaben; je Eintrag ueberschreibbar.
    $pattern = '([0-9]+\.[0-9]+\.[0-9]+[0-9A-Za-z.+-]*)'
    if ($propertyNames -contains $patternProperty) {
        $configuredPattern = [string]$VersionCheck.$patternProperty
        if (-not [string]::IsNullOrWhiteSpace($configuredPattern)) {
            $pattern = $configuredPattern
        }
    }

    try {
        $output = @(Get-NativeCommandOutput -FilePath $command -ArgumentList $arguments)
    }
    catch {
        Write-Verbose "Versionspruefung fehlgeschlagen ($Kind, $command): $($_.Exception.Message)"
        return $null
    }

    $text = ($output | ForEach-Object { [string]$_ }) -join "`n"
    if ([string]::IsNullOrWhiteSpace($text)) {
        return $null
    }

    $match = [regex]::Match($text, $pattern)
    if (-not $match.Success) {
        return $null
    }

    if ($match.Groups.Count -gt 1 -and $match.Groups[1].Success) {
        return $match.Groups[1].Value.Trim()
    }

    return $match.Value.Trim()
}

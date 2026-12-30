function Get-ReaAgentsFridaReadiness {
    <#
    .SYNOPSIS
        Liefert den Frida-Eintrag aus optionalProviderReadiness eines rea-update-Berichts.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Sucht im geparsten Bericht von
        'rea update --json' unter optionalProviderReadiness den Eintrag mit
        provider 'frida' und scope 'native-module'. Ist keiner vorhanden,
        wird $null zurueckgegeben.

    .PARAMETER UpdateReport
        Geparster Bericht von 'rea update --json'.

    .OUTPUTS
        PSCustomObject oder $null.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$UpdateReport
    )

    if ($null -eq $UpdateReport) {
        return $null
    }
    if ($UpdateReport.PSObject.Properties.Name -notcontains 'optionalProviderReadiness') {
        return $null
    }

    foreach ($entry in @($UpdateReport.optionalProviderReadiness)) {
        if ($null -eq $entry) {
            continue
        }
        $provider = if ($entry.PSObject.Properties['provider']) { [string]$entry.provider } else { '' }
        $scope = if ($entry.PSObject.Properties['scope']) { [string]$entry.scope } else { '' }
        if ($provider -eq 'frida' -and $scope -eq 'native-module') {
            return $entry
        }
    }

    return $null
}

function Get-BloatwareOptionalFeatureState {
    <#
    .SYNOPSIS
        Liest den tatsaechlichen Zustand von Windows-Optionalfeatures.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Fragt die CIM-Klasse
        'Win32_OptionalFeature' nach dem InstallState der angegebenen
        Feature-Namen ab. Das ist deutlich schneller als der DISM-Aufruf
        von 'Get-WindowsOptionalFeature' und trifft den tatsaechlichen
        Feature-Zustand, nicht nur das Vorhandensein eines CBS-Pakets.

        Anlass: Das Restpaket 'Microsoft-Windows-PowerShell-V2-Client-Package'
        liegt auch ohne aktives Feature in der CBS-Registry. Die fruehere
        CBS-Vorpruefung hielt PowerShell 2.0 deshalb fuer vorhanden und
        loeste eine DISM-Abfrage aus, die am haengenden DismHost 4:24
        Minuten wartete.

        Die Ergebniswerte werden im optionalen InventoryCache unter
        'OptionalFeatureStates' gesammelt, damit ein Lauf jede Abfrage nur
        einmal ausfuehrt. Scheitert die CIM-Abfrage, liefert die Funktion
        $null; der Aufrufer verwendet dann den bisherigen Weg ueber
        CBS-Paketpruefung und DISM.

    .PARAMETER Names
        Zu pruefende Feature-Namen.

    .PARAMETER InventoryCache
        Optionaler Zwischenspeicher aus 'Remove-Bloatware'.

    .EXAMPLE
        Get-BloatwareOptionalFeatureState -Names 'MicrosoftWindowsPowerShellV2Root'

    .OUTPUTS
        Hashtable (Feature-Name -> Enabled/Disabled/Absent/Unknown) oder
        $null, wenn die CIM-Abfrage nicht moeglich ist.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string[]]$Names = @(),

        [psobject]$InventoryCache = $null
    )

    $requested = @($Names | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
    if ($requested.Count -eq 0) {
        return @{}
    }

    $cacheMap = $null
    if ($null -ne $InventoryCache) {
        if ($null -eq $InventoryCache.PSObject.Properties['OptionalFeatureStates']) {
            $InventoryCache | Add-Member -NotePropertyName 'OptionalFeatureStates' -NotePropertyValue $null -Force
        }
        if ($InventoryCache.OptionalFeatureStates -eq $false) {
            return $null
        }
        if ($InventoryCache.OptionalFeatureStates -is [System.Collections.IDictionary]) {
            $cacheMap = $InventoryCache.OptionalFeatureStates
        }
    }

    $states = @{}
    if ($null -ne $cacheMap) {
        foreach ($key in @($cacheMap.Keys)) {
            $states[[string]$key] = [string]$cacheMap[$key]
        }
    }

    $missing = @($requested | Where-Object { -not $states.ContainsKey($_) })
    if ($missing.Count -gt 0) {
        $filter = (@($missing | ForEach-Object { "Name='" + ($_ -replace "'", "''") + "'" }) -join ' OR ')
        try {
            $entries = @(Get-CimInstance -ClassName 'Win32_OptionalFeature' -Filter $filter -ErrorAction Stop)
        }
        catch {
            if ($null -ne $InventoryCache) {
                $InventoryCache.OptionalFeatureStates = $false
            }
            Write-Verbose "OptionalFeature-Zustand nicht per CIM lesbar: $($_.Exception.Message)"
            return $null
        }

        $stateNames = @{
            1 = 'Enabled'
            2 = 'Disabled'
            3 = 'Absent'
            4 = 'Unknown'
        }
        foreach ($name in $missing) {
            $entry = @($entries | Where-Object { [string]$_.Name -ieq $name }) | Select-Object -First 1
            if ($null -eq $entry) {
                $states[$name] = 'Absent'
                continue
            }
            $installState = 0
            try {
                $installState = [int]$entry.InstallState
            }
            catch {
                $installState = 0
            }
            if ($stateNames.ContainsKey($installState)) {
                $states[$name] = $stateNames[$installState]
            }
            else {
                $states[$name] = 'Unknown'
            }
        }

        if ($null -ne $InventoryCache) {
            $InventoryCache.OptionalFeatureStates = $states
        }
    }

    return $states
}

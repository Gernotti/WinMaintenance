function Test-BloatwareCbsPackagePresent {
    <#
    .SYNOPSIS
        Prueft schnell, ob ein CBS-Paket zu einem Capability- oder Feature-Namen existiert.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. 'Get-WindowsCapability -Online' und
        'Get-WindowsOptionalFeature -Online' lesen den Komponentenspeicher per
        DISM. Im Lauf 13.12.2026 dauerte allein das Capability-Inventar 4:24
        Minuten, obwohl WordPad auf dem System gar nicht vorhanden war. Der
        Bloatware-Schritt lief deshalb in das Zeitlimit.

        Diese Vorpruefung liest die CBS-Paketnamen aus der Registry und sucht
        nach einem aus dem Capability-/Feature-Namen abgeleiteten Suchwort.
        Fehlt jedes Paket, ist der Eintrag sicher nicht installiert und der
        teure DISM-Aufruf entfaellt. Findet sich ein Paket oder ist die
        Registry nicht lesbar, bleibt der bisherige DISM-Weg aktiv.

    .PARAMETER Names
        Capability- oder Feature-Namen aus der Bloatware-Definition.

    .PARAMETER InventoryCache
        Optionaler Zwischenspeicher aus 'Remove-Bloatware'. Er haelt die
        normalisierten CBS-Paketnamen in der Eigenschaft 'CbsPackages' fest.

    .PARAMETER CbsPackageIndex
        Optionaler, bereits normalisierter Paketindex (nur fuer Tests).

    .EXAMPLE
        Test-BloatwareCbsPackagePresent -Names 'Microsoft.Windows.WordPad~~~~0.0.1.0'

    .OUTPUTS
        System.Boolean. $true bedeutet: DISM befragen. $false bedeutet: kein
        passendes CBS-Paket vorhanden, Eintrag sicher nicht installiert.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [string[]]$Names = @(),

        [psobject]$InventoryCache = $null,

        [string[]]$CbsPackageIndex
    )

    if ($Names.Count -eq 0) {
        return $true
    }

    $index = $null
    if ($PSBoundParameters.ContainsKey('CbsPackageIndex')) {
        $index = @($CbsPackageIndex)
    }
    elseif ($null -ne $InventoryCache) {
        if ($null -eq $InventoryCache.PSObject.Properties['CbsPackages']) {
            $InventoryCache | Add-Member -NotePropertyName 'CbsPackages' -NotePropertyValue $null -Force
        }

        if ($null -eq $InventoryCache.CbsPackages) {
            try {
                $InventoryCache.CbsPackages = @(Get-BloatwareCbsPackageIndex)
            }
            catch {
                # Ohne lesbaren Index keine schnelle Entscheidung: DISM fragen.
                $InventoryCache.CbsPackages = $false
            }
        }

        if ($InventoryCache.CbsPackages -is [array]) {
            $index = @($InventoryCache.CbsPackages)
        }
    }
    else {
        try {
            $index = @(Get-BloatwareCbsPackageIndex)
        }
        catch {
            return $true
        }
    }

    if ($null -eq $index -or $index.Count -eq 0) {
        # Ohne Index keine sichere Aussage: den bisherigen DISM-Weg gehen.
        return $true
    }

    $tokens = @($Names |
            ForEach-Object { ConvertTo-BloatwareCbsToken -Name $_ } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

    if ($tokens.Count -eq 0) {
        return $true
    }

    foreach ($package in $index) {
        if ([string]::IsNullOrWhiteSpace($package)) {
            continue
        }
        foreach ($token in $tokens) {
            if ($package.Contains($token)) {
                return $true
            }
        }
    }

    return $false
}

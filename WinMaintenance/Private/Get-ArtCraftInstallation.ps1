function Get-ArtCraftInstallation {
    <#
    .SYNOPSIS
        Ermittelt die installierten ArtCraft-Anwendungen.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest die Deinstallationseintraege
        der 64-Bit- und 32-Bit-Registrierung sowie des Benutzerkontos und
        ordnet sie den Eintraegen aus 'Get-ArtCraftDefinition' zu.

        Im Integrationstest (WINMAINTENANCE_TEST_ARTCRAFT=1) wird eine leere
        Liste geliefert, damit der Wartungslauf keine echten Downloads oder
        Installationen ausloest.

    .EXAMPLE
        Get-ArtCraftInstallation

    .OUTPUTS
        PSCustomObject[] mit Name, Id, Repo, ProcessName, Kind, Installer, Version,
        ProductCode, Scope und InstallSource.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    if ($env:WINMAINTENANCE_TEST_ARTCRAFT -eq '1') {
        return
    }

    $definitions = @(Get-ArtCraftDefinition)
    $roots = @(
        [pscustomobject]@{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'; Scope = 'PerMachine' },
        [pscustomobject]@{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'; Scope = 'PerMachine' },
        [pscustomobject]@{ Path = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'; Scope = 'PerUser' }
    )

    $seen = @{}
    foreach ($root in $roots) {
        $entries = @(Get-ItemProperty -Path $root.Path -ErrorAction SilentlyContinue)
        foreach ($entry in $entries) {
            $displayName = $null
            if ($null -ne $entry.PSObject.Properties['DisplayName']) {
                $displayName = $entry.DisplayName
            }
            if ([string]::IsNullOrWhiteSpace($displayName)) {
                continue
            }

            $definition = $definitions | Where-Object { $_.Name -eq $displayName } | Select-Object -First 1
            if ($null -eq $definition) {
                continue
            }
            if ($seen.ContainsKey($definition.Name)) {
                continue
            }
            $seen[$definition.Name] = $true

            $version = ''
            if ($null -ne $entry.PSObject.Properties['DisplayVersion']) {
                $version = [string]$entry.DisplayVersion
            }
            $productCode = ''
            if ($null -ne $entry.PSObject.Properties['PSChildName']) {
                $productCode = [string]$entry.PSChildName
            }
            $installSource = ''
            if ($null -ne $entry.PSObject.Properties['InstallSource']) {
                $installSource = [string]$entry.InstallSource
            }

            [pscustomobject]@{
                Name = $definition.Name
                Id = $definition.Id
                Repo = $definition.Repo
                ProcessName = $definition.ProcessName
                Kind = $definition.Kind
                Installer = if ($definition.PSObject.Properties['Installer'] -and -not [string]::IsNullOrWhiteSpace([string]$definition.Installer)) { [string]$definition.Installer } else { 'Msi' }
                Version = $version
                ProductCode = $productCode
                Scope = $root.Scope
                InstallSource = $installSource
            }
        }
    }
}

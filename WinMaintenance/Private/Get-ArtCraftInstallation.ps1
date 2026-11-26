function Get-ArtCraftInstallation {
    <#
    .SYNOPSIS
        Ermittelt die installierten ArtCraft-Anwendungen.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest die Deinstallationseintraege
        der 64-Bit- und 32-Bit-Registrierung sowie des Benutzerkontos und
        ordnet sie den Eintraegen aus 'Get-ArtCraftDefinition' zu.

        Zu einer Anwendung koennen mehrere Eintraege existieren, etwa wenn der
        Launcher eine neue MSI-Version neben einer alten installiert hat. Dann
        gilt der Eintrag mit der hoechsten Version; abweichende Eintraege
        werden protokolliert, sofern ein Logpfad angegeben ist.

        Im Integrationstest (WINMAINTENANCE_TEST_ARTCRAFT=1) wird eine leere
        Liste geliefert, damit der Wartungslauf keine echten Downloads oder
        Installationen ausloest.

    .PARAMETER LogPath
        Optionale Protokolldatei fuer Hinweise auf doppelte Eintraege.

    .EXAMPLE
        Get-ArtCraftInstallation

    .EXAMPLE
        Get-ArtCraftInstallation -LogPath $LogPath

    .OUTPUTS
        PSCustomObject[] mit Name, Id, Repo, ProcessName, Kind, Installer, Version,
        ProductCode, Scope und InstallSource.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$LogPath
    )

    if ($env:WINMAINTENANCE_TEST_ARTCRAFT -eq '1') {
        return
    }

    $definitions = @(Get-ArtCraftDefinition)
    $roots = @(
        [pscustomobject]@{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'; Scope = 'PerMachine' },
        [pscustomobject]@{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'; Scope = 'PerMachine' },
        [pscustomobject]@{ Path = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'; Scope = 'PerUser' }
    )

    $candidates = @{}
    $names = New-Object System.Collections.Generic.List[string]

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

            $candidate = [pscustomobject]@{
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

            if (-not $candidates.ContainsKey($definition.Name)) {
                $candidates[$definition.Name] = $candidate
                $names.Add($definition.Name)
                continue
            }

            $existing = $candidates[$definition.Name]
            $comparison = Compare-ApplicationVersion -Left $candidate.Version -Right $existing.Version
            if (-not [string]::IsNullOrWhiteSpace($LogPath)) {
                $kept = if ($comparison -gt 0) { $candidate.Version } else { $existing.Version }
                "$($definition.Name): mehrere Uninstall-Eintraege ($($existing.Version), $($candidate.Version)) - es gilt die hoechste Version $kept." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            if ($comparison -gt 0) {
                $candidates[$definition.Name] = $candidate
            }
        }
    }

    foreach ($name in $names) {
        $candidates[$name]
    }
}

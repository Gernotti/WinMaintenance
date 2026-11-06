function Get-BloatwareInstallation {
    <#
    .SYNOPSIS
        Prueft, ob ein Bloatware-Eintrag installiert ist.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Ermittelt fuer eine Definition aus
        'Get-BloatwareDefinition' alle vorhandenen Installationen. Liefert ein
        leeres Array, wenn der Eintrag nicht installiert ist. Das ist kein
        Fehler.

        Je Typ werden unterschiedliche Quellen verwendet:

            Registry  Uninstall-Schluessel von HKLM (64/32 Bit) und HKCU,
                      gefiltert ueber die regulaeren Ausdruecke in 'Match'.
            Appx      'Get-AppxPackage' fuer die Paketnamen in 'Match'.
            Service   'Get-Service' fuer die Dienstnamen in 'Match'.

    .PARAMETER Definition
        Ein Eintrag aus 'Get-BloatwareDefinition'.

    .EXAMPLE
        Get-BloatwareInstallation -Definition (Get-BloatwareDefinition)[0]

    .OUTPUTS
        PSCustomObject[] mit DefinitionName, Type und typspezifischen Feldern.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Definition
    )

    $patterns = @($Definition.Match)

    switch ($Definition.Type) {
        'Registry' {
            $registryPaths = @(
                'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
                'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
                'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
            )

            $seen = @{}
            foreach ($registryPath in $registryPaths) {
                $items = @(Get-ItemProperty -Path $registryPath -ErrorAction SilentlyContinue)
                foreach ($item in $items) {
                    # Unter StrictMode werfen fehlende Registrierungswerte eine
                    # Exception; deshalb Eigenschaften vor dem Zugriff pruefen.
                    $displayName = $null
                    if ($item.PSObject.Properties['DisplayName']) {
                        $displayName = $item.DisplayName
                    }
                    if ([string]::IsNullOrWhiteSpace($displayName)) {
                        continue
                    }

                    $matchesDefinition = $false
                    foreach ($pattern in $patterns) {
                        if ($displayName -match $pattern) {
                            $matchesDefinition = $true
                            break
                        }
                    }
                    if (-not $matchesDefinition) {
                        continue
                    }

                    $uninstallString = $null
                    if ($item.PSObject.Properties['UninstallString']) {
                        $uninstallString = $item.UninstallString
                    }
                    $quietUninstallString = $null
                    if ($item.PSObject.Properties['QuietUninstallString']) {
                        $quietUninstallString = $item.QuietUninstallString
                    }

                    $key = "$displayName|$uninstallString"
                    if ($seen.ContainsKey($key)) {
                        continue
                    }
                    $seen[$key] = $true

                    [pscustomobject]@{
                        DefinitionName = $Definition.Name
                        Type = 'Registry'
                        DisplayName = $displayName
                        UninstallString = $uninstallString
                        QuietUninstallString = $quietUninstallString
                        Source = $registryPath
                    }
                }
            }
        }
        'Appx' {
            foreach ($packageName in $patterns) {
                $packages = @(Get-AppxPackage -Name $packageName -ErrorAction SilentlyContinue)
                foreach ($package in $packages) {
                    [pscustomobject]@{
                        DefinitionName = $Definition.Name
                        Type = 'Appx'
                        DisplayName = $package.Name
                        PackageName = $package.Name
                        PackageFullName = $package.PackageFullName
                    }
                }
            }
        }
        'Service' {
            foreach ($serviceName in $patterns) {
                $service = Get-Service -Name $serviceName -ErrorAction SilentlyContinue
                if ($null -eq $service) {
                    continue
                }

                [pscustomobject]@{
                    DefinitionName = $Definition.Name
                    Type = 'Service'
                    DisplayName = $service.Name
                    ServiceName = $service.Name
                    Status = $service.Status
                }
            }
        }
        default {
            throw "Unbekannter Bloatware-Typ '$($Definition.Type)' fuer '$($Definition.Name)'. Gueltig sind: Registry, Appx, Service."
        }
    }
}

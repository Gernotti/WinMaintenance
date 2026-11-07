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
            Autostart Run-/RunOnce-Werte in HKLM (32/64 Bit) und HKCU,
                      gefiltert ueber Wertname oder Befehl in 'Match'.
                      Zusaetzlich werden Policy-Werte aus der Definition
                      geprueft; fehlt der Run-Wert, aber ein Policy-Wert
                      weicht ab, wird ein Policy-only-Eintrag geliefert.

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
        'Autostart' {
            $runPaths = @(
                'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
                'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run',
                'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
                'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce',
                'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\RunOnce',
                'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce'
            )

            $policy = $null
            if ($Definition.PSObject.Properties['Policy']) {
                $policy = $Definition.Policy
            }

            $seen = @{}
            $matchCount = 0
            foreach ($runPath in $runPaths) {
                $item = Get-ItemProperty -Path $runPath -ErrorAction SilentlyContinue
                if ($null -eq $item) {
                    continue
                }

                foreach ($property in $item.PSObject.Properties) {
                    # PS*-Eigenschaften (PSPath, PSParentPath, ...) sind
                    # Metadaten und keine Autostart-Werte.
                    if ($property.Name -like 'PS*') {
                        continue
                    }

                    $command = [string]$property.Value
                    $matchesDefinition = $false
                    foreach ($pattern in $patterns) {
                        if ($property.Name -match $pattern -or $command -match $pattern) {
                            $matchesDefinition = $true
                            break
                        }
                    }
                    if (-not $matchesDefinition) {
                        continue
                    }

                    $key = "$runPath|$($property.Name)"
                    if ($seen.ContainsKey($key)) {
                        continue
                    }
                    $seen[$key] = $true
                    $matchCount++

                    [pscustomobject]@{
                        DefinitionName = $Definition.Name
                        Type = 'Autostart'
                        DisplayName = $property.Name
                        ValueName = $property.Name
                        KeyPath = $runPath
                        Command = $command
                        Policy = $policy
                        PolicyOnly = $false
                    }
                }
            }

            # Kein Run-Eintrag gefunden, aber ein Policy-Wert (z. B.
            # EnableJavaUpdate) weicht noch vom Zielwert ab: als
            # Policy-only-Eintrag liefern, damit der Wert trotzdem gesetzt
            # wird. Nur vorhandene Policy-Schluessel betrachten, damit auf
            # Systemen ohne Java keine neuen Schluessel entstehen.
            if ($matchCount -eq 0 -and $null -ne $policy) {
                $policyNeedsUpdate = $false
                foreach ($policyEntry in @($policy)) {
                    if (-not (Test-Path -LiteralPath $policyEntry.Path)) {
                        continue
                    }

                    $current = Get-ItemProperty -Path $policyEntry.Path -Name $policyEntry.Name -ErrorAction SilentlyContinue
                    $currentValue = $null
                    if ($null -ne $current -and $current.PSObject.Properties[$policyEntry.Name]) {
                        $currentValue = $current.PSObject.Properties[$policyEntry.Name].Value
                    }
                    if ($null -eq $currentValue -or [int]$currentValue -ne [int]$policyEntry.Value) {
                        $policyNeedsUpdate = $true
                        break
                    }
                }

                if ($policyNeedsUpdate) {
                    [pscustomobject]@{
                        DefinitionName = $Definition.Name
                        Type = 'Autostart'
                        DisplayName = 'Java Update Policy'
                        ValueName = $null
                        KeyPath = $null
                        Command = $null
                        Policy = $policy
                        PolicyOnly = $true
                    }
                }
            }
        }
        default {
            throw "Unbekannter Bloatware-Typ '$($Definition.Type)' fuer '$($Definition.Name)'. Gueltig sind: Registry, Appx, Service, Autostart."
        }
    }
}

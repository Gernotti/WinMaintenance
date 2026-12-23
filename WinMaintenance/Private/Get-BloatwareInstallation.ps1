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
                      Mit 'AllUsers = $true' in der Definition werden die
                      Pakete aller Benutzer geprueft.
            Service   'Get-Service' fuer die Dienstnamen in 'Match'.
            Capability
                      'Get-WindowsCapability' fuer die Capability-Namen in
                      'Match'; nur der Zustand 'Installed' gilt als vorhanden.
                      Vorher prueft Test-BloatwareCbsPackagePresent die
                      CBS-Paketliste; fehlt das Paket, entfaellt der teure
                      DISM-Aufruf.
            OptionalFeature
                      'Get-WindowsOptionalFeature' fuer die Feature-Namen in
                      'Match'; nur der Zustand 'Enabled' gilt als vorhanden.
                      Auch hier greift die schnelle CBS-Vorpruefung. Bei
                      hoechstens zwei Namen wird gezielt per -FeatureName
                      abgefragt, statt das komplette Inventar zu lesen.
            Autostart Run-/RunOnce-Werte in HKLM (32/64 Bit) und HKCU,
                      gefiltert ueber Wertname oder Befehl in 'Match'.
                      Zusaetzlich werden Policy-Werte aus der Definition
                      geprueft; fehlt der Run-Wert, aber ein Policy-Wert
                      weicht ab, wird ein Policy-only-Eintrag geliefert.
                      Optional nennt 'ServiceName' einen Windows-Dienst und
                      'ServiceImageMatch' ein Muster fuer dessen ImagePath.
                      Ein passender Dienst gilt als vorhanden, solange er
                      nicht bereits gestoppt und deaktiviert ist, und wird
                      als Installation vom Typ 'Service' geliefert.

    .PARAMETER Definition
        Ein Eintrag aus 'Get-BloatwareDefinition'.

    .PARAMETER InventoryCache
        Optionaler Zwischenspeicher (PSCustomObject mit den Eigenschaften
        Capabilities, OptionalFeatures und CbsPackages). Ist er gesetzt,
        werden die Capability- und OptionalFeature-Listen einmal gelesen und
        fuer alle Definitionen verwendet. CbsPackages haelt die schnelle
        CBS-Paketliste. Ohne Cache fragt die Funktion wie bisher je Definition
        einzeln ab.

    .EXAMPLE
        Get-BloatwareInstallation -Definition (Get-BloatwareDefinition)[0]

    .EXAMPLE
        $cache = [pscustomobject]@{ Capabilities = $null; OptionalFeatures = $null }
        Get-BloatwareInstallation -Definition (Get-BloatwareDefinition)[0] -InventoryCache $cache

    .OUTPUTS
        PSCustomObject[] mit DefinitionName, Type und typspezifischen Feldern.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Definition,

        # Optionaler Zwischenspeicher fuer Inventarabfragen. 'Remove-Bloatware'
        # legt ihn einmal pro Lauf an; die Capability- und OptionalFeature-
        # Listen werden dann nur einmal gelesen statt je Definition. Ohne
        # Cache bleibt das Verhalten unveraendert (Einzelabfragen).
        [psobject]$InventoryCache = $null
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
            $allUsers = $false
            if ($Definition.PSObject.Properties['AllUsers']) {
                $allUsers = [bool]$Definition.AllUsers
            }
            $inventoryKey = $null
            if ($Definition.PSObject.Properties['InventoryKey']) {
                $inventoryKey = $Definition.InventoryKey
            }

            $seen = @{}
            foreach ($packageName in $patterns) {
                if ($allUsers) {
                    $packages = @(Get-AppxPackage -AllUsers -Name $packageName -ErrorAction SilentlyContinue)
                }
                else {
                    $packages = @(Get-AppxPackage -Name $packageName -ErrorAction SilentlyContinue)
                }
                foreach ($package in $packages) {
                    $packageFullName = [string]$package.PackageFullName
                    if ([string]::IsNullOrWhiteSpace($packageFullName)) {
                        continue
                    }
                    if ($seen.ContainsKey($packageFullName)) {
                        continue
                    }
                    $seen[$packageFullName] = $true

                    [pscustomobject]@{
                        DefinitionName = $Definition.Name
                        Type = 'Appx'
                        DisplayName = $package.Name
                        PackageName = $package.Name
                        PackageFullName = $packageFullName
                        AllUsers = $allUsers
                        InventoryKey = $inventoryKey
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

            # Optionaler Windows-Dienst (z. B. JackettService). Ein Autostart
            # kann auch als Dienst mit eigenem ImagePath vorliegen; er wird
            # dann wie ein Dienst gestoppt und deaktiviert. Ein bereits
            # gestoppter und deaktivierter Dienst gilt als erledigt.
            $serviceNames = @()
            if ($Definition.PSObject.Properties['ServiceName']) {
                $serviceNames = @($Definition.ServiceName |
                        Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } |
                        ForEach-Object { [string]$_ })
            }
            if ($serviceNames.Count -gt 0) {
                $serviceImagePattern = ''
                if ($Definition.PSObject.Properties['ServiceImageMatch']) {
                    $serviceImagePattern = [string]$Definition.ServiceImageMatch
                }
                foreach ($serviceName in $serviceNames) {
                    $escapedServiceName = $serviceName.Replace("'", "''")
                    try {
                        $service = Get-CimInstance -ClassName Win32_Service -Filter "Name = '$escapedServiceName'" -ErrorAction Stop |
                            Select-Object -First 1
                    }
                    catch {
                        Write-Verbose "Dienst '$serviceName' nicht lesbar: $($_.Exception.Message)"
                        continue
                    }
                    if ($null -eq $service) {
                        continue
                    }

                    $servicePath = ''
                    if ($service.PSObject.Properties['PathName']) {
                        $servicePath = [string]$service.PathName
                    }
                    if (-not [string]::IsNullOrWhiteSpace($serviceImagePattern) -and
                        $servicePath -notmatch $serviceImagePattern) {
                        continue
                    }

                    $serviceState = ''
                    if ($service.PSObject.Properties['State']) {
                        $serviceState = [string]$service.State
                    }
                    $serviceStartMode = ''
                    if ($service.PSObject.Properties['StartMode']) {
                        $serviceStartMode = [string]$service.StartMode
                    }
                    if ($serviceState -eq 'Stopped' -and $serviceStartMode -eq 'Disabled') {
                        continue
                    }

                    $serviceKey = "service|$serviceName"
                    if ($seen.ContainsKey($serviceKey)) {
                        continue
                    }
                    $seen[$serviceKey] = $true
                    $matchCount++

                    [pscustomobject]@{
                        DefinitionName = $Definition.Name
                        Type = 'Service'
                        DisplayName = $serviceName
                        ServiceName = $serviceName
                        Status = $serviceState
                        StartMode = $serviceStartMode
                        Source = 'AutostartService'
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
        'Capability' {
            # Schnelle Vorpruefung: Ohne passendes CBS-Paket ist die
            # Capability sicher nicht installiert. Das erspart den teuren
            # DISM-Aufruf, der im Lauf 13.12.2026 fuer das nicht vorhandene
            # WordPad 4:24 Minuten brauchte.
            if (-not (Test-BloatwareCbsPackagePresent -Names $patterns -InventoryCache $InventoryCache)) {
                return
            }

            # Das Sammelinventar liest alle Capabilities in einem CBS-Zugriff.
            # Bisher lief 'Get-WindowsCapability -Online' je Definition; das
            # kostete im Vollauf 10.12.2026 mehrere Minuten.
            $capabilityMap = $null
            if ($null -ne $InventoryCache) {
                if ($null -eq $InventoryCache.Capabilities) {
                    $map = @{}
                    try {
                        foreach ($entry in @(Get-WindowsCapability -Online -ErrorAction Stop)) {
                            $entryName = [string]$entry.Name
                            if (-not [string]::IsNullOrWhiteSpace($entryName)) {
                                $map[$entryName] = $entry
                            }
                        }
                        $InventoryCache.Capabilities = $map
                    }
                    catch {
                        # Einzelabfragen bleiben als Rueckfall, wenn das
                        # Sammelinventar nicht lesbar ist.
                        $InventoryCache.Capabilities = $false
                        Write-Verbose "Capability-Inventar nicht lesbar: $($_.Exception.Message)"
                    }
                }
                if ($InventoryCache.Capabilities -is [System.Collections.IDictionary]) {
                    $capabilityMap = $InventoryCache.Capabilities
                }
            }

            if ($null -ne $capabilityMap) {
                foreach ($capabilityName in $patterns) {
                    if (-not $capabilityMap.Contains($capabilityName)) {
                        continue
                    }
                    $capability = $capabilityMap[$capabilityName]
                    if ($null -eq $capability -or [string]$capability.State -ne 'Installed') {
                        continue
                    }

                    [pscustomobject]@{
                        DefinitionName = $Definition.Name
                        Type = 'Capability'
                        DisplayName = $capability.Name
                        CapabilityName = $capability.Name
                        State = [string]$capability.State
                    }
                }
            }
            else {
                foreach ($capabilityName in $patterns) {
                    try {
                        $capability = Get-WindowsCapability -Online -Name $capabilityName -ErrorAction Stop
                    }
                    catch {
                        # Nicht vorhandene Capabilities (z. B. WordPad ab 24H2)
                        # sind kein Fehler.
                        continue
                    }
                    if ($null -eq $capability) {
                        continue
                    }
                    if ([string]$capability.State -ne 'Installed') {
                        continue
                    }

                    [pscustomobject]@{
                        DefinitionName = $Definition.Name
                        Type = 'Capability'
                        DisplayName = $capability.Name
                        CapabilityName = $capability.Name
                        State = [string]$capability.State
                    }
                }
            }
        }
        'OptionalFeature' {
            # Tatsaechlichen Feature-Zustand bevorzugt ueber CIM lesen
            # (Win32_OptionalFeature). Das ist schnell und unterscheidet
            # ein aktiviertes Feature von einem blossen CBS-Restpaket wie
            # 'Microsoft-Windows-PowerShell-V2-Client-Package'. Ist CIM
            # nicht verfuegbar, greifen die bisherige CBS-Vorpruefung und
            # die DISM-Abfrage.
            $featureStates = Get-BloatwareOptionalFeatureState -Names $patterns -InventoryCache $InventoryCache
            if ($null -ne $featureStates) {
                foreach ($featureName in $patterns) {
                    $state = if ($featureStates.ContainsKey($featureName)) {
                        [string]$featureStates[$featureName]
                    }
                    else {
                        'Absent'
                    }
                    if ($state -ne 'Enabled') {
                        continue
                    }

                    [pscustomobject]@{
                        DefinitionName = $Definition.Name
                        Type = 'OptionalFeature'
                        DisplayName = $featureName
                        FeatureName = $featureName
                        State = $state
                    }
                }
                return
            }

            # Gleiche Vorpruefung wie bei Capability: Fehlt das CBS-Paket,
            # ist das Feature sicher nicht aktiv, und DISM bleibt aussen vor.
            if (-not (Test-BloatwareCbsPackagePresent -Names $patterns -InventoryCache $InventoryCache)) {
                return
            }

            # Bei wenigen Namen ist die gezielte Einzelabfrage deutlich
            # guenstiger als das komplette Feature-Inventar. Das Inventar
            # liest 137 Features und kann unter Servicing-Last mehrere Minuten
            # brauchen; die Einzelabfrage ist im Normalfall unter einer Sekunde.
            if ($patterns.Count -le 2) {
                foreach ($featureName in $patterns) {
                    try {
                        $feature = Get-WindowsOptionalFeature -Online -FeatureName $featureName -ErrorAction Stop
                    }
                    catch {
                        # Nicht vorhandene Features sind kein Fehler.
                        continue
                    }
                    if ($null -eq $feature -or [string]$feature.State -ne 'Enabled') {
                        continue
                    }

                    [pscustomobject]@{
                        DefinitionName = $Definition.Name
                        Type = 'OptionalFeature'
                        DisplayName = $feature.FeatureName
                        FeatureName = $feature.FeatureName
                        State = [string]$feature.State
                    }
                }
                return
            }

            $featureMap = $null
            if ($null -ne $InventoryCache) {
                if ($null -eq $InventoryCache.OptionalFeatures) {
                    $map = @{}
                    try {
                        foreach ($entry in @(Get-WindowsOptionalFeature -Online -ErrorAction Stop)) {
                            $entryName = [string]$entry.FeatureName
                            if (-not [string]::IsNullOrWhiteSpace($entryName)) {
                                $map[$entryName] = $entry
                            }
                        }
                        $InventoryCache.OptionalFeatures = $map
                    }
                    catch {
                        $InventoryCache.OptionalFeatures = $false
                        Write-Verbose "OptionalFeature-Inventar nicht lesbar: $($_.Exception.Message)"
                    }
                }
                if ($InventoryCache.OptionalFeatures -is [System.Collections.IDictionary]) {
                    $featureMap = $InventoryCache.OptionalFeatures
                }
            }

            if ($null -ne $featureMap) {
                foreach ($featureName in $patterns) {
                    if (-not $featureMap.Contains($featureName)) {
                        continue
                    }
                    $feature = $featureMap[$featureName]
                    if ($null -eq $feature -or [string]$feature.State -ne 'Enabled') {
                        continue
                    }

                    [pscustomobject]@{
                        DefinitionName = $Definition.Name
                        Type = 'OptionalFeature'
                        DisplayName = $feature.FeatureName
                        FeatureName = $feature.FeatureName
                        State = [string]$feature.State
                    }
                }
            }
            else {
                foreach ($featureName in $patterns) {
                    try {
                        $feature = Get-WindowsOptionalFeature -Online -FeatureName $featureName -ErrorAction Stop
                    }
                    catch {
                        # Nicht vorhandene Features (z. B. PowerShell 2.0 ab
                        # Windows 11 24H2) sind kein Fehler.
                        continue
                    }
                    if ($null -eq $feature) {
                        continue
                    }
                    if ([string]$feature.State -ne 'Enabled') {
                        continue
                    }

                    [pscustomobject]@{
                        DefinitionName = $Definition.Name
                        Type = 'OptionalFeature'
                        DisplayName = $feature.FeatureName
                        FeatureName = $feature.FeatureName
                        State = [string]$feature.State
                    }
                }
            }
        }
        default {
            throw "Unbekannter Bloatware-Typ '$($Definition.Type)' fuer '$($Definition.Name)'. Gueltig sind: Registry, Appx, Service, Autostart, Capability, OptionalFeature."
        }
    }
}

function Update-PesterModule {
    <#
    .SYNOPSIS
        Stellt die projektweit gepinnte Pester-Version fuer die laufende Engine bereit.

    .DESCRIPTION
        Die verbindliche Version steht im Modulmanifest unter
        'PrivateData.WinMaintenance.PesterVersion'. Die Funktion prueft, ob
        genau diese Version im Benutzerkontext installiert ist. Fehlt sie,
        wird sie aus der PowerShell Gallery installiert und in einem eigenen
        Prozess geprueft. Scheitert die Pruefung, wird die neu installierte
        Version wieder entfernt; die vorherige Version bleibt erhalten.

        Nach erfolgreicher Pruefung werden installierte 6.x-Versionen oberhalb
        der gepinnten Version entfernt. Sonst wuerde ein einfaches
        'Import-Module Pester' die hoechste - und damit eine vom Projekt nicht
        getestete - Version laden. Die gepinnte Version und aeltere 6.x-
        Versionen bleiben als Rueckfallebene erhalten.

        Pester wird nie neu installiert, wenn noch keine 6.x-Version vorhanden
        ist: dann bleibt der Status 'nicht installiert' mit Hinweis auf den
        Installationsbefehl. Ein Sprung auf eine andere Hauptversion bleibt
        bewusst manuell.

    .OUTPUTS
        PSCustomObject mit Engine, Status, Installed, Available, Required und Reason.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    $engine = if ($PSVersionTable.PSEdition -eq 'Desktop') { 'Windows PowerShell 5.1' } else { 'PowerShell 7' }
    $result = [pscustomobject]@{
        Engine = $engine
        Status = ''
        Installed = $null
        Available = $null
        Required = $null
        Reason = $null
    }

    if ($env:WINMAINTENANCE_TEST_NO_PESTER_UPDATE -eq '1') {
        $result.Status = 'uebersprungen'
        $result.Reason = 'Integrationstest: Pester-Aktualisierung abgeschaltet.'
        return $result
    }

    try {
        $requiredVersion = Get-RequiredPesterVersion
    }
    catch {
        $result.Status = 'fehlgeschlagen'
        $result.Reason = $_.Exception.Message
        return $result
    }
    $result.Required = $requiredVersion
    $result.Available = $requiredVersion

    $getCleanupReason = {
        param($Cleanup)
        $parts = @()
        if ($Cleanup.Removed.Count -gt 0) {
            $parts += "Hoehere Pester-Version(en) entfernt: $($Cleanup.Removed -join ', ')."
        }
        if ($Cleanup.Failed.Count -gt 0) {
            $failedText = ($Cleanup.Failed | ForEach-Object { "$($_.Version): $($_.Reason)" }) -join '; '
            $parts += "Entfernen hoeherer Pester-Versionen fehlgeschlagen: $failedText"
        }
        return ($parts -join ' ')
    }

    $installedModules = @(Get-Module -ListAvailable -Name Pester)
    $installedExact = $installedModules |
        Where-Object { $_.Version -eq $requiredVersion } |
        Select-Object -First 1
    if ($null -ne $installedExact) {
        $result.Installed = $installedExact.Version
        $result.Status = 'bereits aktuell'
        if (-not $WhatIfPreference) {
            $cleanup = Remove-HigherPesterVersion -Module $installedModules -RequiredVersion $requiredVersion
            $cleanupReason = & $getCleanupReason $cleanup
            if (-not [string]::IsNullOrWhiteSpace($cleanupReason)) {
                $result.Reason = $cleanupReason
            }
        }
        return $result
    }

    $highestInstalled = $installedModules |
        Where-Object { $_.Version.Major -eq 6 } |
        Sort-Object Version -Descending |
        Select-Object -First 1
    if ($null -eq $highestInstalled) {
        $result.Status = 'nicht installiert'
        $result.Reason = "Pester $requiredVersion fehlt. Installation: Install-Module Pester -RequiredVersion $requiredVersion -Scope CurrentUser"
        return $result
    }
    $result.Installed = $highestInstalled.Version

    try {
        $gallery = Find-Module -Name Pester -RequiredVersion $requiredVersion -Repository PSGallery -ErrorAction Stop
        $result.Available = [version]$gallery.Version
    }
    catch {
        $result.Status = 'fehlgeschlagen'
        $result.Reason = "Abfrage der PowerShell Gallery fehlgeschlagen: $($_.Exception.Message)"
        return $result
    }

    if ($result.Available -ne $requiredVersion) {
        $result.Status = 'fehlgeschlagen'
        $result.Reason = "Die PowerShell Gallery liefert Pester $($result.Available) statt der gepinnten Version $requiredVersion."
        return $result
    }

    if (-not $PSCmdlet.ShouldProcess("Pester $requiredVersion", 'Im Benutzerkontext installieren')) {
        $result.Status = 'uebersprungen'
        $result.Reason = 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        return $result
    }

    try {
        Install-Module -Name Pester -RequiredVersion $requiredVersion -Scope CurrentUser -Force -AllowClobber -ErrorAction Stop
    }
    catch {
        $result.Status = 'fehlgeschlagen'
        $result.Reason = "Installation von Pester $requiredVersion fehlgeschlagen: $($_.Exception.Message)"
        return $result
    }

    if (Test-PesterModuleLoad -Version $requiredVersion) {
        $result.Status = 'aktualisiert'
        if (-not $WhatIfPreference) {
            $cleanup = Remove-HigherPesterVersion -Module $installedModules -RequiredVersion $requiredVersion
            $cleanupReason = & $getCleanupReason $cleanup
            if (-not [string]::IsNullOrWhiteSpace($cleanupReason)) {
                $result.Reason = $cleanupReason
            }
        }
    }
    else {
        Uninstall-Module -Name Pester -RequiredVersion $requiredVersion -Force -ErrorAction SilentlyContinue
        $result.Status = 'zurueckgerollt'
        $result.Reason = "Pruefung von Pester $requiredVersion fehlgeschlagen; Pester $($result.Installed) bleibt aktiv."
    }
    return $result
}

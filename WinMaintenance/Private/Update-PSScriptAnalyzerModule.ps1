function Update-PSScriptAnalyzerModule {
    <#
    .SYNOPSIS
        Aktualisiert PSScriptAnalyzer in der laufenden Engine, wenn er bereits installiert ist.

    .DESCRIPTION
        Prueft, ob PSScriptAnalyzer im Benutzerkontext installiert ist. Fehlt
        das Modul, wird nichts installiert (Status 'nicht installiert' mit
        Installationshinweis). Ist es vorhanden, wird die neueste stabile
        Version der PowerShell Gallery ermittelt und nur bei einer neueren
        Fassung installiert. Nach der Installation wird die neue Version in
        einem eigenen Prozess geprueft. Scheitert die Pruefung, wird die neu
        installierte Version wieder entfernt; die vorherige bleibt erhalten.

    .OUTPUTS
        PSCustomObject mit Engine, Status, Installed, Available und Reason.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    $engine = if ($PSVersionTable.PSEdition -eq 'Desktop') { 'Windows PowerShell 5.1' } else { 'PowerShell 7' }
    $result = [pscustomobject]@{
        Engine = $engine
        Status = ''
        Installed = $null
        Available = $null
        Reason = $null
    }

    if ($env:WINMAINTENANCE_TEST_NO_SCRIPTANALYZER_UPDATE -eq '1') {
        $result.Status = 'uebersprungen'
        $result.Reason = 'Integrationstest: PSScriptAnalyzer-Aktualisierung abgeschaltet.'
        return $result
    }

    $installedModules = @(Get-Module -ListAvailable -Name PSScriptAnalyzer)
    $highestInstalled = $installedModules |
        Sort-Object Version -Descending |
        Select-Object -First 1
    if ($null -eq $highestInstalled) {
        $result.Status = 'nicht installiert'
        $result.Reason = 'PSScriptAnalyzer ist in dieser Engine nicht installiert; Update uebersprungen. Installation: Install-Module PSScriptAnalyzer -Scope CurrentUser'
        return $result
    }
    $result.Installed = $highestInstalled.Version

    try {
        $gallery = Find-Module -Name PSScriptAnalyzer -Repository PSGallery -ErrorAction Stop
        $result.Available = [version]$gallery.Version
    }
    catch {
        $result.Status = 'fehlgeschlagen'
        $result.Reason = "Abfrage der PowerShell Gallery fehlgeschlagen: $($_.Exception.Message)"
        return $result
    }

    $updateNeeded = ($result.Available -gt $result.Installed)
    if (-not $updateNeeded) {
        $result.Status = 'bereits aktuell'
        return $result
    }

    if (-not $PSCmdlet.ShouldProcess("PSScriptAnalyzer $($result.Available)", "Im Benutzerkontext aktualisieren (installiert: $($result.Installed))")) {
        $result.Status = 'uebersprungen'
        $result.Reason = 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        return $result
    }

    try {
        Install-Module -Name PSScriptAnalyzer -RequiredVersion $result.Available -Scope CurrentUser -Force -AllowClobber -ErrorAction Stop
    }
    catch {
        $result.Status = 'fehlgeschlagen'
        $result.Reason = "Installation von PSScriptAnalyzer $($result.Available) fehlgeschlagen: $($_.Exception.Message)"
        return $result
    }

    if (Test-PSScriptAnalyzerModuleLoad -Version $result.Available) {
        $result.Status = 'aktualisiert'
    }
    else {
        Uninstall-Module -Name PSScriptAnalyzer -RequiredVersion $result.Available -Force -ErrorAction SilentlyContinue
        $result.Status = 'zurueckgerollt'
        $result.Reason = "Pruefung von PSScriptAnalyzer $($result.Available) fehlgeschlagen; PSScriptAnalyzer $($result.Installed) bleibt aktiv."
    }
    return $result
}

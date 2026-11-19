function Update-PesterModule {
    <#
    .SYNOPSIS
        Aktualisiert Pester innerhalb der Hauptversion 6 fuer die laufende Engine.

    .DESCRIPTION
        Ermittelt die hoechste installierte Pester-Version 6.x im Benutzerkontext
        und vergleicht sie mit der PowerShell Gallery, ebenfalls nur 6.x. Ist eine
        neuere Version verfuegbar, wird sie im Scope CurrentUser installiert und in
        einem eigenen Prozess geprueft. Scheitert die Pruefung, wird die neue
        Version wieder entfernt; die vorherige Version bleibt erhalten.

        Pester wird nie neu installiert: fehlt eine 6.x-Version, bleibt der Status
        'nicht installiert' mit Hinweis auf den Installationsbefehl. Ein Sprung auf
        Pester 7 oder hoeher bleibt bewusst manuell.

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

    if ($env:WINMAINTENANCE_TEST_NO_PESTER_UPDATE -eq '1') {
        $result.Status = 'uebersprungen'
        $result.Reason = 'Integrationstest: Pester-Aktualisierung abgeschaltet.'
        return $result
    }

    $installed = Get-Module -ListAvailable -Name Pester |
        Where-Object { $_.Version.Major -eq 6 } |
        Sort-Object Version -Descending |
        Select-Object -First 1
    if ($null -eq $installed) {
        $result.Status = 'nicht installiert'
        $result.Reason = 'Pester 6.x fehlt. Installation: Install-Module Pester -MinimumVersion 6.2.0 -Scope CurrentUser'
        return $result
    }
    $result.Installed = $installed.Version

    try {
        $gallery = Find-Module -Name Pester -MinimumVersion 6.0 -MaximumVersion 6.99.99 -Repository PSGallery -ErrorAction Stop
        $result.Available = [version]$gallery.Version
    }
    catch {
        $result.Status = 'fehlgeschlagen'
        $result.Reason = "Abfrage der PowerShell Gallery fehlgeschlagen: $($_.Exception.Message)"
        return $result
    }

    if ($result.Available -le $result.Installed) {
        $result.Status = 'bereits aktuell'
        return $result
    }

    if (-not $PSCmdlet.ShouldProcess("Pester $($result.Available)", 'Im Benutzerkontext installieren')) {
        $result.Status = 'uebersprungen'
        $result.Reason = 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        return $result
    }

    try {
        Install-Module -Name Pester -RequiredVersion $result.Available -Scope CurrentUser -Force -AllowClobber -SkipPublisherCheck -ErrorAction Stop
    }
    catch {
        $result.Status = 'fehlgeschlagen'
        $result.Reason = "Installation von Pester $($result.Available) fehlgeschlagen: $($_.Exception.Message)"
        return $result
    }

    if (Test-PesterModuleLoad -Version $result.Available) {
        $result.Status = 'aktualisiert'
    }
    else {
        Uninstall-Module -Name Pester -RequiredVersion $result.Available -Force -ErrorAction SilentlyContinue
        $result.Status = 'zurueckgerollt'
        $result.Reason = "Pruefung von Pester $($result.Available) fehlgeschlagen; Pester $($result.Installed) bleibt aktiv."
    }
    return $result
}

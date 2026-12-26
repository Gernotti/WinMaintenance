function Update-LibreOffice {
    <#
    .SYNOPSIS
        Aktualisiert LibreOffice innerhalb der vorhandenen Release-Linie
        samt Help Packs der bereits installierten Sprachen.

    .DESCRIPTION
        Ermittelt die installierte Version und die Release-Linie (Major.Minor).
        Die hoechste Patch-Version derselben Linie wird aus der offiziellen
        LibreOffice-Stable-Uebersicht geladen; ein Wechsel zwischen LTS- und
        Fresh-Linie findet nicht statt. Das Hauptpaket und alle bereits
        installierten Help-Pack-Sprachen werden als offizielle MSI-Dateien
        geladen und still installiert. Neue Sprachen werden nicht ergaenzt.

        Fehler werden als Warnung protokolliert und fuehren nicht zum Abbruch
        des aufrufenden Schritts.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei verwendet.

    .EXAMPLE
        Update-LibreOffice

    .EXAMPLE
        Update-LibreOffice -WhatIf
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$LogPath = $script:MaintenanceLogFile
    )

    $stepId = 3
    $noRebootExitCodes = @(3010, 1641)

    if (-not $PSCmdlet.ShouldProcess('LibreOffice', 'innerhalb der vorhandenen Release-Linie aktualisieren')) {
        Write-MaintenanceLogSection -Name 'LibreOffice' -LogPath $LogPath | Out-Null
        'LibreOffice: Aktualisierung abgebrochen (ShouldProcess/WhatIf).' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        return [pscustomobject]@{ Status = 'abgebrochen'; Updated = $false; Reason = 'ShouldProcess/WhatIf' }
    }

    function Write-LibreOfficeWarning {
        param([string]$Message)
        $Message | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceEvent -Message $Message -EventID (Get-MaintenanceStepEventId -StepId $stepId -Kind Warning) -Type Warning
        Write-Warning $Message
    }

    function Write-LibreOfficeLog {
        param([string]$Message)
        $Message | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
    }

    Write-MaintenanceLogSection -Name 'LibreOffice' -LogPath $LogPath | Out-Null
    if ($env:WINMAINTENANCE_TEST_NO_LIBREOFFICE_UPDATE -eq '1') {
        'LibreOffice: Testmodus - Aktualisierung uebersprungen.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        return [pscustomobject]@{ Status = 'aktuell'; Updated = $false; Reason = 'Testmodus' }
    }
    $installation = Get-LibreOfficeInstallation
    if ($null -eq $installation) {
        Write-LibreOfficeLog 'LibreOffice: nicht installiert - uebersprungen.'
        return [pscustomobject]@{ Status = 'uebersprungen'; Updated = $false; Reason = 'nicht installiert' }
    }

    $running = @(Get-Process -Name @('soffice', 'soffice.bin') -ErrorAction SilentlyContinue)
    if ($running.Count -gt 0) {
        Write-LibreOfficeWarning 'LibreOffice: laeuft - Update uebersprungen, bitte Programme schliessen.'
        return [pscustomobject]@{ Status = 'uebersprungen'; Updated = $false; Reason = 'LibreOffice laeuft' }
    }

    $installedVersion = [version]$installation.Version
    $branch = '{0}.{1}' -f $installedVersion.Major, $installedVersion.Minor
    try {
        $targetVersionText = Get-LibreOfficeLatestPatch -Branch $branch
    }
    catch {
        Write-LibreOfficeWarning "LibreOffice: Versionsabfrage fuer Linie $branch fehlgeschlagen - $($_.Exception.Message)"
        return [pscustomobject]@{ Status = 'fehlgeschlagen'; Updated = $false; Reason = 'Versionsabfrage fehlgeschlagen' }
    }
    if ([string]::IsNullOrWhiteSpace($targetVersionText)) {
        Write-LibreOfficeWarning "LibreOffice: keine stabile Patch-Version fuer Linie $branch gefunden - uebersprungen."
        return [pscustomobject]@{ Status = 'uebersprungen'; Updated = $false; Reason = 'keine Zielversion' }
    }

    $targetVersion = [version]$targetVersionText
    if ($targetVersion -le $installedVersion) {
        Write-LibreOfficeLog "LibreOffice: Linie $branch ist aktuell ($installedVersion)."
        return [pscustomobject]@{ Status = 'aktuell'; Updated = $false; Reason = "aktuell ($installedVersion)" }
    }

    Write-LibreOfficeLog "LibreOffice: Update in Linie $branch von $installedVersion auf $targetVersion."
    $tempDirectory = Join-Path ([IO.Path]::GetTempPath()) ('WinMaintenance_LibreOffice_' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
    $updated = $false
    try {
        $baseUri = "https://download.documentfoundation.org/libreoffice/stable/$targetVersionText/win/x86_64"
        $mainName = "LibreOffice_${targetVersionText}_Win_x86-64.msi"
        $mainUri = "$baseUri/$mainName"
        $mainPath = Join-Path $tempDirectory $mainName
        try {
            Invoke-WebRequest -Uri $mainUri -OutFile $mainPath -UseBasicParsing -TimeoutSec 600 -ErrorAction Stop
        }
        catch {
            Write-LibreOfficeWarning "LibreOffice: Download $mainName fehlgeschlagen - $($_.Exception.Message)"
            return [pscustomobject]@{ Status = 'fehlgeschlagen'; Updated = $false; Reason = 'Download fehlgeschlagen' }
        }
        $mainHash = (Get-FileHash -LiteralPath $mainPath -Algorithm SHA256).Hash
        Write-LibreOfficeLog "LibreOffice: $mainName geladen (SHA-256 $mainHash)."

        try {
            $mainExit = Invoke-LibreOfficeMsiInstall -MsiPath $mainPath
        }
        catch {
            Write-LibreOfficeWarning "LibreOffice: Installation des Hauptpakets fehlgeschlagen - $($_.Exception.Message)"
            return [pscustomobject]@{ Status = 'fehlgeschlagen'; Updated = $false; Reason = 'MSI-Fehler' }
        }
        if ($mainExit -ne 0 -and $noRebootExitCodes -notcontains $mainExit) {
            Write-LibreOfficeWarning "LibreOffice: Hauptpaket-Installation meldet Exit-Code $mainExit - bitte pruefen."
            return [pscustomobject]@{ Status = 'fehlgeschlagen'; Updated = $false; Reason = "Exit-Code $mainExit" }
        }
        $updated = $true
        $rebootHint = if ($noRebootExitCodes -contains $mainExit) { " (Neustart erforderlich, Exit-Code $mainExit)" } else { '' }
        Write-LibreOfficeLog "LibreOffice: Hauptpaket auf $targetVersion aktualisiert$rebootHint."

        foreach ($language in @($installation.HelpLanguages)) {
            $helpName = "LibreOffice_${targetVersionText}_Win_x86-64_helppack_$language.msi"
            $helpUri = "$baseUri/$helpName"
            $helpPath = Join-Path $tempDirectory $helpName
            try {
                Invoke-WebRequest -Uri $helpUri -OutFile $helpPath -UseBasicParsing -TimeoutSec 600 -ErrorAction Stop
                $helpExit = Invoke-LibreOfficeMsiInstall -MsiPath $helpPath
            }
            catch {
                Write-LibreOfficeWarning "LibreOffice: Help Pack '$language' konnte nicht aktualisiert werden - $($_.Exception.Message)"
                continue
            }
            if ($helpExit -ne 0 -and $noRebootExitCodes -notcontains $helpExit) {
                Write-LibreOfficeWarning "LibreOffice: Help Pack '$language' meldet Exit-Code $helpExit - bitte pruefen."
                continue
            }
            Write-LibreOfficeLog "LibreOffice: Help Pack '$language' auf $targetVersion aktualisiert."
        }
        return [pscustomobject]@{ Status = 'erledigt'; Updated = $updated; Reason = "aktualisiert auf $targetVersion; Help Packs: $(@($installation.HelpLanguages) -join ', ')" }
    }
    finally {
        Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
    }
}

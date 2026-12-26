function Update-SideQuest {
    <#
    .SYNOPSIS
        Aktualisiert SideQuest ueber das offizielle GitHub-Release.

    .DESCRIPTION
        Liest das neueste Release des Projekts SideQuestVR/SideQuest ueber die
        GitHub-API, prueft die Version gegen die installierte Fassung und
        laedt den offiziellen Setup-Installer samt latest.yml. Die Datei wird
        gegen die in latest.yml genannte SHA-512 geprueft und still mit /S
        installiert. Laeuft SideQuest, wird das Update uebersprungen.

        Fehler werden als Warnung protokolliert und fuehren nicht zum Abbruch
        des Schritts 'Spiele aktualisieren'.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe.

    .EXAMPLE
        Update-SideQuest
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$LogPath = $script:MaintenanceLogFile
    )

    $stepId = 8
    function Write-SideQuestLog {
        param([string]$Message)
        $Message | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
    }
    function Write-SideQuestWarning {
        param([string]$Message)
        $Message | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceEvent -Message $Message -EventID (Get-MaintenanceStepEventId -StepId $stepId -Kind Warning) -Type Warning
        Write-Warning $Message
    }

    if (-not $PSCmdlet.ShouldProcess('SideQuest', 'ueber das offizielle GitHub-Release aktualisieren')) {
        Write-SideQuestLog 'SideQuest: Aktualisierung abgebrochen (ShouldProcess/WhatIf).'
        return [pscustomobject]@{ Status = 'abgebrochen'; Version = ''; Reason = 'ShouldProcess/WhatIf' }
    }

    Write-MaintenanceLogSection -Name 'SideQuest' -LogPath $LogPath | Out-Null
    $installation = Get-SideQuestInstallation
    if ($null -eq $installation) {
        Write-SideQuestLog 'SideQuest: nicht installiert - uebersprungen.'
        return [pscustomobject]@{ Status = 'uebersprungen'; Version = ''; Reason = 'nicht installiert' }
    }
    if (@(Get-Process -Name 'SideQuest' -ErrorAction SilentlyContinue).Count -gt 0) {
        Write-SideQuestWarning 'SideQuest: laeuft - Update uebersprungen, bitte Programm schliessen.'
        return [pscustomobject]@{ Status = 'uebersprungen'; Version = [string]$installation.Version; Reason = 'SideQuest laeuft' }
    }

    try {
        $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/SideQuestVR/SideQuest/releases/latest' -Headers @{ 'User-Agent' = 'WinMaintenance' } -TimeoutSec 30 -ErrorAction Stop
    }
    catch {
        Write-SideQuestWarning "SideQuest: Release-Abfrage fehlgeschlagen - $($_.Exception.Message)"
        return [pscustomobject]@{ Status = 'fehlgeschlagen'; Version = [string]$installation.Version; Reason = 'Release-Abfrage fehlgeschlagen' }
    }
    $tag = [string]$release.tag_name
    if ([string]::IsNullOrWhiteSpace($tag)) {
        Write-SideQuestWarning 'SideQuest: Release-Abfrage lieferte keinen Tag - uebersprungen.'
        return [pscustomobject]@{ Status = 'uebersprungen'; Version = [string]$installation.Version; Reason = 'kein Release-Tag' }
    }
    $targetVersion = $null
    if (-not [version]::TryParse(($tag -replace '^v', ''), [ref]$targetVersion)) {
        Write-SideQuestWarning "SideQuest: Release-Tag '$tag' nicht lesbar - uebersprungen."
        return [pscustomobject]@{ Status = 'uebersprungen'; Version = [string]$installation.Version; Reason = 'Tag ungueltig' }
    }
    if ($targetVersion -le [version]$installation.Version) {
        Write-SideQuestLog "SideQuest: bereits aktuell ($($installation.Version))."
        return [pscustomobject]@{ Status = 'aktuell'; Version = [string]$installation.Version; Reason = 'aktuell' }
    }

    $setupAsset = $null
    $ymlAsset = $null
    foreach ($asset in @($release.assets)) {
        if ($null -eq $asset) { continue }
        $assetName = [string]$asset.name
        if ($assetName -match '^SideQuest-Setup-.*-x64-win\.exe$') { $setupAsset = $asset }
        elseif ($assetName -eq 'latest.yml') { $ymlAsset = $asset }
    }
    if ($null -eq $setupAsset) {
        Write-SideQuestWarning "SideQuest: kein Windows-Setup fuer $tag im Release gefunden - uebersprungen."
        return [pscustomobject]@{ Status = 'uebersprungen'; Version = [string]$installation.Version; Reason = 'kein Setup-Asset' }
    }

    $tempDirectory = Join-Path ([IO.Path]::GetTempPath()) ('WinMaintenance_SideQuest_' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
    try {
        $setupPath = Join-Path $tempDirectory ([string]$setupAsset.name)
        try {
            Invoke-WebRequest -Uri ([string]$setupAsset.browser_download_url) -OutFile $setupPath -UseBasicParsing -TimeoutSec 600 -ErrorAction Stop
        }
        catch {
            Write-SideQuestWarning "SideQuest: Download fehlgeschlagen - $($_.Exception.Message)"
            return [pscustomobject]@{ Status = 'fehlgeschlagen'; Version = [string]$installation.Version; Reason = 'Download fehlgeschlagen' }
        }

        if ($null -ne $ymlAsset) {
            try {
                $ymlResponse = Invoke-WebRequest -Uri ([string]$ymlAsset.browser_download_url) -UseBasicParsing -TimeoutSec 60 -ErrorAction Stop
                $ymlText = [string]$ymlResponse.Content
                $shaMatch = [regex]::Match($ymlText, '(?m)^\s*sha512:\s*([A-Za-z0-9+/=]+)\s*$')
                if ($shaMatch.Success) {
                    $actualBytes = [IO.File]::ReadAllBytes($setupPath)
                    $sha512 = [System.Security.Cryptography.SHA512]::Create()
                    try { $actualHash = [Convert]::ToBase64String($sha512.ComputeHash($actualBytes)) }
                    finally { $sha512.Dispose() }
                    if ($actualHash -ne $shaMatch.Groups[1].Value.Trim()) {
                        Write-SideQuestWarning 'SideQuest: SHA-512 des Setup-Installers stimmt nicht mit latest.yml ueberein - uebersprungen.'
                        return [pscustomobject]@{ Status = 'fehlgeschlagen'; Version = [string]$installation.Version; Reason = 'SHA-512 ungueltig' }
                    }
                    Write-SideQuestLog 'SideQuest: SHA-512 des Setups geprueft.'
                }
                else {
                    Write-SideQuestWarning 'SideQuest: latest.yml enthaelt keine SHA-512 - Installer wird nicht ausgefuehrt.'
                    return [pscustomobject]@{ Status = 'fehlgeschlagen'; Version = [string]$installation.Version; Reason = 'SHA-512 fehlt' }
                }
            }
            catch {
                Write-SideQuestWarning "SideQuest: latest.yml nicht pruefbar - $($_.Exception.Message)"
                return [pscustomobject]@{ Status = 'fehlgeschlagen'; Version = [string]$installation.Version; Reason = 'Pruefung fehlgeschlagen' }
            }
        }
        else {
            Write-SideQuestWarning 'SideQuest: latest.yml fehlt im Release - Installer wird nicht ausgefuehrt.'
            return [pscustomobject]@{ Status = 'fehlgeschlagen'; Version = [string]$installation.Version; Reason = 'latest.yml fehlt' }
        }

        $process = Start-Process -FilePath $setupPath -ArgumentList @('/S') -Wait -PassThru -ErrorAction Stop
        if ([int]$process.ExitCode -ne 0) {
            Write-SideQuestWarning "SideQuest: Setup meldet Exit-Code $($process.ExitCode) - bitte pruefen."
            return [pscustomobject]@{ Status = 'fehlgeschlagen'; Version = [string]$installation.Version; Reason = "Exit-Code $($process.ExitCode)" }
        }
        $after = Get-SideQuestInstallation
        $afterVersion = if ($null -ne $after) { [string]$after.Version } else { '' }
        if ($afterVersion -and ([version]$afterVersion) -ge $targetVersion) {
            Write-SideQuestLog "SideQuest: auf $afterVersion aktualisiert."
            return [pscustomobject]@{ Status = 'aktualisiert'; Version = $afterVersion; Reason = "aktualisiert auf $afterVersion" }
        }
        Write-SideQuestWarning "SideQuest: Setup beendet, aber Zielversion $targetVersion nicht nachgewiesen (gefunden: '$afterVersion')."
        return [pscustomobject]@{ Status = 'erledigt'; Version = $afterVersion; Reason = 'Version nicht nachgewiesen' }
    }
    finally {
        Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
    }
}

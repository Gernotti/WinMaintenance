function Install-VirtualBoxExtensionPack {
    <#
    .SYNOPSIS
        Laedt und installiert das VirtualBox-Extension-Pack.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Laedt das zur Version passende
        Extension Pack von der Oracle-Distribution, prueft die SHA256-
        Pruefsumme gegen die dortige SHA256SUMS und installiert es ueber
        'VBoxManage extpack install --replace'.

        Die Lizenz wird in zwei Schritten akzeptiert: Der erste Aufruf ohne
        --accept-license gibt den SHA256-Digest der Lizenz aus; dieser wird
        aus der Ausgabe gelesen und im zweiten Aufruf uebergeben. Damit ist
        keine Lizenzpruefsumme im Code hinterlegt.

        Liefert der Standard-Dateiname einen Fehler (HTTP 404), wird die
        Verzeichnisliste der Version gelesen und der dort vorhandene Name mit
        Build-Nummer verwendet. Erst wenn auch dieser Download scheitert,
        lautet das Ergebnis 'uebersprungen'.

        Ein fehlgeschlagener Download oder eine fehlende Freigabe fuehrt zu
        Status 'uebersprungen', eine abweichende Pruefsumme oder ein Fehler
        von VBoxManage zu Status 'fehlgeschlagen'. Ist die Pruefsumme nicht
        abrufbar oder nennt sie das Paket nicht, wird nicht installiert
        (Status 'uebersprungen'): VBoxManage fuehrt das Paket als SYSTEM aus.
        Der Aufrufer entscheidet, ob das den Schritt scheitern laesst.

    .PARAMETER VBoxManagePath
        Vollstaendiger Pfad zu VBoxManage.exe.

    .PARAMETER Version
        Zielversion des Extension Packs (entspricht der VirtualBox-Version).

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe.

    .PARAMETER DownloadBaseUrl
        Basisadresse der VirtualBox-Distribution.

    .OUTPUTS
        PSCustomObject mit Status ('installiert', 'uebersprungen',
        'fehlgeschlagen'), Reason, Version und ExitCode.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$VBoxManagePath,

        [Parameter(Mandatory = $true)]
        [string]$Version,

        [string]$LogPath = $script:MaintenanceLogFile,

        [string]$DownloadBaseUrl = 'https://download.virtualbox.org/virtualbox',

        [int]$DownloadTimeoutSeconds = 600
    )

    $result = [pscustomobject]@{
        Status = 'uebersprungen'
        Reason = ''
        Version = $null
        ExitCode = $null
    }

    $fileName = "Oracle_VM_VirtualBox_Extension_Pack-$Version.vbox-extpack"
    $packageUrl = '{0}/{1}/{2}' -f $DownloadBaseUrl, $Version, $fileName
    $sumsUrl = '{0}/{1}/SHA256SUMS' -f $DownloadBaseUrl, $Version
    $listingUrl = '{0}/{1}/' -f $DownloadBaseUrl, $Version

    $tempDirectory = Join-Path (Get-MaintenanceTempRoot) ('WinMaintenance_VBoxExtPack_' + [guid]::NewGuid().ToString('N'))
    try {
        New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
        $packagePath = Join-Path $tempDirectory $fileName

        "Lade Extension Pack: $packageUrl" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        $downloaded = $false
        $downloadError = $null
        try {
            Invoke-WebRequest -Uri $packageUrl -OutFile $packagePath -UseBasicParsing -TimeoutSec $DownloadTimeoutSeconds -ErrorAction Stop
            $downloaded = $true
        }
        catch {
            $downloadError = $_.Exception.Message
            "Download fehlgeschlagen: $downloadError" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        # Manche Spiegel bieten den Dateinamen nur mit angehaengter
        # Build-Nummer an. In dem Fall wird die Verzeichnisliste der Version
        # gelesen und der tatsaechlich vorhandene Name verwendet.
        if (-not $downloaded) {
            try {
                $listingText = [string](Invoke-WebRequest -Uri $listingUrl -UseBasicParsing -TimeoutSec 60 -ErrorAction Stop).Content
                $pattern = 'href="(?<name>Oracle(?:_VM)?_VirtualBox_Extension_Pack-' + [regex]::Escape($Version) + '[^"]*\.vbox-extpack)"'
                $alternatives = @([regex]::Matches($listingText, $pattern) | ForEach-Object { $_.Groups['name'].Value } | Select-Object -Unique)
                foreach ($alternative in $alternatives) {
                    if ($alternative -eq $fileName) { continue }
                    $candidatePath = Join-Path $tempDirectory $alternative
                    $candidateUrl = '{0}/{1}/{2}' -f $DownloadBaseUrl, $Version, $alternative
                    "Versuche alternativen Dateinamen: $alternative" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    try {
                        Invoke-WebRequest -Uri $candidateUrl -OutFile $candidatePath -UseBasicParsing -TimeoutSec $DownloadTimeoutSeconds -ErrorAction Stop
                        $fileName = $alternative
                        $packagePath = $candidatePath
                        $downloaded = $true
                        break
                    }
                    catch {
                        "  fehlgeschlagen: $($_.Exception.Message)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    }
                }
            }
            catch {
                "Verzeichnisliste nicht abrufbar: $($_.Exception.Message)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
        }

        if (-not $downloaded) {
            $result.Reason = "Download fehlgeschlagen: $downloadError"
            return $result
        }

        # Pruefsumme aus SHA256SUMS der gleichen Version.
        $expectedHash = $null
        try {
            $sumsText = [string](Invoke-WebRequest -Uri $sumsUrl -UseBasicParsing -TimeoutSec 60 -ErrorAction Stop).Content
            foreach ($line in ($sumsText -split "`r?`n")) {
                if ($line -match '^\s*([0-9a-fA-F]{64})\s+\*?(.+?)\s*$' -and $Matches[2] -eq $fileName) {
                    $expectedHash = $Matches[1].ToLowerInvariant()
                    break
                }
            }
        }
        catch {
            "SHA256SUMS nicht abrufbar: $($_.Exception.Message)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        if ($null -ne $expectedHash) {
            $actualHash = (Get-FileHash -LiteralPath $packagePath -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($actualHash -ne $expectedHash) {
                $result.Status = 'fehlgeschlagen'
                $result.Reason = "Pruefsumme weicht ab (erwartet $expectedHash, erhalten $actualHash)."
                $result.Reason | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                return $result
            }
            "Pruefsumme stimmt: $actualHash" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            # Ohne Pruefsumme wird nicht installiert: VBoxManage fuehrt das
            # Paket als SYSTEM aus, ein ungeprueftes Paket waere ein
            # unmittelbarer Rechteuebergang.
            $result.Status = 'uebersprungen'
            $result.Reason = 'Pruefsumme nicht verfuegbar - Extension Pack nicht installiert.'
            $result.Reason | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            return $result
        }

        # Erster Aufruf: Lizenz-digest aus der Ausgabe lesen.
        $probeOutput = ((Get-NativeCommandOutput -FilePath $VBoxManagePath -ArgumentList @('extpack', 'install', '--replace', $packagePath)) -join [Environment]::NewLine)
        $probeExitCode = 0
        if (Test-Path -LiteralPath variable:LASTEXITCODE) {
            $probeExitCode = $LASTEXITCODE
        }

        if ($probeExitCode -eq 0) {
            $result.Status = 'installiert'
            $result.Version = $Version
            $result.ExitCode = 0
            'Extension Pack ohne Lizenzabfrage installiert.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            return $result
        }

        $licenseHash = $null
        $licenseMatch = [regex]::Match($probeOutput, '(?i)\b([0-9a-f]{64})\b')
        if ($licenseMatch.Success) {
            $licenseHash = $licenseMatch.Groups[1].Value.ToLowerInvariant()
        }

        if ($null -eq $licenseHash) {
            $result.Reason = 'Lizenz-digest nicht ermittelbar.'
            $probeOutput | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            return $result
        }

        "Lizenz-digest: $licenseHash" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        $installOutput = ((Get-NativeCommandOutput -FilePath $VBoxManagePath -ArgumentList @('extpack', 'install', '--replace', "--accept-license=$licenseHash", $packagePath)) -join [Environment]::NewLine)
        $installExitCode = 0
        if (Test-Path -LiteralPath variable:LASTEXITCODE) {
            $installExitCode = $LASTEXITCODE
        }
        $installOutput | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        $result.ExitCode = $installExitCode
        if ($installExitCode -eq 0) {
            $result.Status = 'installiert'
            $result.Version = $Version
        }
        else {
            $result.Status = 'fehlgeschlagen'
            $result.Reason = "VBoxManage extpack install meldet Exit-Code $installExitCode."
        }

        return $result
    }
    finally {
        Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-LyXUpdate {
    <#
    .SYNOPSIS
        Aktualisiert LyX auf die aktuelle Version.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Vergleicht die installierte
        LyX-Version mit der aktuellen Version auf lyx.org, laedt bei Bedarf
        den offiziellen 64-Bit-Installer in das temporaere Arbeitsverzeichnis
        und installiert ihn still mit '/S /D=<Installationsordner>'
        (NSIS). Laufende LyX-Prozesse werden nicht beendet; der Anbieter
        gilt dann als uebersprungen.

        Liegt die Installation ausserhalb des Benutzerprofils (im
        Referenzsystem 'C:\LaTeX\LyX'), wird das Setup erhoeht gestartet.
        Im eingeschraenkten Modus ('RestrictedMode') unterbleiben Download
        und UAC-Abfrage; die Funktion meldet 'erhoeht-erforderlich'.
        Scheitert die Abfrage oder der Download wegen fehlender
        Netzwerkverbindung, gilt LyX als uebersprungen (Status 'offline'),
        nicht als Fehler des Schritts.

    .PARAMETER RestrictedMode
        Eingeschraenkter Benutzermodus: Benoetigt ein Update ausserhalb des
        Benutzerprofils Administratorrechte, wird es vor dem Download
        uebersprungen.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe.

    .EXAMPLE
        Invoke-LyXUpdate -LogPath "$env:USERPROFILE\WinMaintenance_2026-12-14_16-42.log"

    .OUTPUTS
        PSCustomObject mit Status (nicht installiert, aktuell, aktualisiert,
        uebersprungen, offline), Version und Message.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Interner Helfer; der aufrufende Wartungsschritt prueft ShouldProcess.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [switch]$RestrictedMode,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $makeResult = {
        param($Status, $Version, $Message)
        [pscustomobject]@{
            Status = $Status
            Version = $Version
            Message = $Message
        }
    }

    $installation = Get-LyXInstallation
    if ($null -eq $installation) {
        return (& $makeResult 'nicht installiert' '' 'LyX nicht installiert - uebersprungen.')
    }

    "LyX: $($installation.ExePath)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
    "Installierte Version: $($installation.Version)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

    $running = @(Get-Process -Name 'LyX' -ErrorAction SilentlyContinue)
    if ($running.Count -gt 0) {
        return (& $makeResult 'uebersprungen' $installation.Version 'LyX laeuft bereits - Anbieter uebersprungen, um die Sitzung nicht zu beenden.')
    }

    try {
        $release = Get-LyXRelease
    }
    catch {
        $message = "LyX-Release-Abfrage fehlgeschlagen (offline?) - Anbieter uebersprungen: $($_.Exception.Message)"
        'LyX: Release-Abfrage fehlgeschlagen, Anbieter uebersprungen.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        return (& $makeResult 'offline' $installation.Version $message)
    }

    "Verfuegbar: $($release.Version)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

    $installedVersion = $null
    $latestVersion = $null
    try { $installedVersion = [version]$installation.Version } catch { $installedVersion = $null }
    try { $latestVersion = [version]$release.Version } catch { $latestVersion = $null }
    if ($null -eq $latestVersion) {
        throw "Version '$($release.Version)' der LyX-Downloadseite ist nicht lesbar."
    }
    if ($null -ne $installedVersion -and $installedVersion -ge $latestVersion) {
        return (& $makeResult 'aktuell' $installation.Version "LyX ist bereits aktuell ($($installation.Version)).")
    }

    $needsElevation = $false
    if (-not (Test-IsElevated)) {
        $installRoot = $installation.InstallPath.TrimEnd('\')
        $userRoots = @($env:USERPROFILE, $env:LOCALAPPDATA, $env:APPDATA) |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
            ForEach-Object { ([string]$_).TrimEnd('\') }
        $inUserScope = $false
        foreach ($userRoot in $userRoots) {
            if ($installRoot.StartsWith($userRoot + '\', [StringComparison]::OrdinalIgnoreCase)) {
                $inUserScope = $true
                break
            }
        }
        $needsElevation = -not $inUserScope
    }

    if ($needsElevation -and $RestrictedMode) {
        $message = "LyX-Update $($release.Version) verfuegbar - Installation ausserhalb des Benutzerprofils erfordert Administratorrechte und wird im eingeschraenkten Modus uebersprungen."
        "LyX: Update $($release.Version) verfuegbar, Installation ausserhalb des Benutzerprofils erfordert Administratorrechte - im eingeschraenkten Modus ohne Download uebersprungen." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        return (& $makeResult 'erhoeht-erforderlich' $installation.Version $message)
    }

    $workDirectory = Join-Path (Get-MaintenanceTempRoot) ('WinMaintenance_LyX_' + [guid]::NewGuid().ToString('N'))
    try {
        New-Item -ItemType Directory -Path $workDirectory -Force | Out-Null
        $installerName = [IO.Path]::GetFileName(([Uri]$release.DownloadUrl).AbsolutePath)
        if ([string]::IsNullOrWhiteSpace($installerName)) {
            $installerName = 'LyX-Installer-x64.exe'
        }
        $installerPath = Join-Path $workDirectory $installerName

        "LyX: Update auf $($release.Version) wird geladen..." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        try {
            Invoke-WebRequest -Uri $release.DownloadUrl -OutFile $installerPath -UseBasicParsing -TimeoutSec 600 -ErrorAction Stop
        }
        catch {
            $message = "LyX-Download fehlgeschlagen (offline?) - Anbieter uebersprungen: $($_.Exception.Message)"
            'LyX: Download fehlgeschlagen, Anbieter uebersprungen.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            return (& $makeResult 'offline' $installation.Version $message)
        }

        $installerItem = Get-Item -LiteralPath $installerPath -ErrorAction Stop
        if ($installerItem.Length -le 0) {
            throw 'LyX-Installer wurde leer heruntergeladen.'
        }
        $hash = (Get-FileHash -LiteralPath $installerPath -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()
        "LyX: Installer $($installerItem.Length) Bytes, SHA-256 $hash." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        $signature = Get-AuthenticodeSignature -LiteralPath $installerPath -ErrorAction SilentlyContinue
        $signatureStatus = if ($null -ne $signature) { [string]$signature.Status } else { 'unbekannt' }
        "LyX: Installer-Signatur: $signatureStatus (Hersteller nutzt GPG-Signatur)." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        $arguments = "/S /D=$($installation.InstallPath)"
        try {
            if ($needsElevation) {
                'LyX: Installation ausserhalb des Benutzerprofils, Setup wird erhoeht gestartet (eine UAC-Abfrage).' |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                $process = Start-Process -FilePath $installerPath -ArgumentList $arguments -Verb RunAs `
                    -Wait -PassThru -WindowStyle Hidden
            }
            else {
                'LyX: Setup wird ohne UAC-Abfrage still installiert.' |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                $process = Start-Process -FilePath $installerPath -ArgumentList $arguments `
                    -Wait -PassThru -WindowStyle Hidden
            }
        }
        catch {
            if ($_.Exception.Message -match 'canceled|cancelled|abgebrochen') {
                return (& $makeResult 'uebersprungen' $installation.Version 'LyX-Setup wurde nicht bestaetigt (UAC) - Anbieter uebersprungen.')
            }
            throw
        }

        if ($null -eq $process) {
            throw 'LyX-Setup wurde nicht gestartet.'
        }
        if ($process.ExitCode -notin @(0, 1641, 3010)) {
            throw "LyX-Setup meldete Exit-Code $($process.ExitCode)."
        }

        $afterInstallation = Get-LyXInstallation
        $afterVersion = $release.Version
        if ($null -ne $afterInstallation -and -not [string]::IsNullOrWhiteSpace($afterInstallation.Version)) {
            $afterVersion = $afterInstallation.Version
        }
        "LyX: installierte Version jetzt $afterVersion." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        return (& $makeResult 'aktualisiert' $afterVersion "LyX wurde von $($installation.Version) auf $afterVersion aktualisiert.")
    }
    finally {
        if (Test-Path -LiteralPath $workDirectory) {
            Remove-Item -LiteralPath $workDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

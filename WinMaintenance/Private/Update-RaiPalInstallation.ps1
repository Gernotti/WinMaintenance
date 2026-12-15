function Update-RaiPalInstallation {
    <#
    .SYNOPSIS
        Installiert ein verfuegbares Rai-Pal-Update still.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Vergleicht die installierte Version
        mit der neuesten GitHub-Veroeffentlichung, laedt bei Bedarf
        'updater-windows.zip', entpackt das enthaltene NSIS-Setup und
        installiert es still mit '/S /NS /D=<Installationsordner>'.

        Laeuft der Aufrufer bereits erhoeht, startet das Setup im selben
        Rechtekontext - ohne jede UAC-Abfrage. Im Wartungslauf uebernimmt das
        der erhoehte Elternprozess (siehe Update-GameLauncher), damit der
        Benutzerkontext des Kindprozesses keine Rueckfrage ausloest. Nur wenn
        der Aufrufer nicht erhoeht ist und die Installation unter
        'Program Files' liegt, wird das Setup per UAC erhoeht; mit
        '-SuppressElevationPrompt' unterbleibt auch das und die Funktion meldet
        'erhoeht-erforderlich'. Mit '-RestrictedMode' wird ein Update, das
        Administratorrechte verlangt, vor dem Download uebersprungen und mit
        Status 'erhoeht-erforderlich' samt verfuegbarer Version gemeldet.

        Vor dem Entpacken wird die SHA-256 des heruntergeladenen ZIPs mit der
        Pruefsumme aus dem GitHub-Release verglichen. Fehlt die Pruefsumme oder
        weicht sie ab, bricht die Funktion ab und startet kein Setup.

        Ein fehlendes Netz gilt als 'offline', eine nicht bestaetigte
        UAC-Abfrage als 'abgebrochen'.

    .PARAMETER Installation
        Ergebnis von Get-RaiPalInstallation.

    .PARAMETER SuppressElevationPrompt
        Keine UAC-Abfrage. Ist eine Erhoehung noetig, meldet die Funktion
        'erhoeht-erforderlich' statt das Setup zu starten.

    .PARAMETER RestrictedMode
        Eingeschraenkter Benutzermodus: Ein Update, das unter 'Program Files'
        Administratorrechte verlangt, wird nicht heruntergeladen und nicht
        installiert; die Funktion meldet 'erhoeht-erforderlich' mit der
        verfuegbaren Version.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe.

    .EXAMPLE
        Update-RaiPalInstallation -Installation (Get-RaiPalInstallation)

    .OUTPUTS
        PSCustomObject mit Status (aktuell, aktualisiert, offline,
        abgebrochen, erhoeht-erforderlich), Version und Message.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Interner Helfer; der aufrufende Wartungsschritt prueft ShouldProcess.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Installation,

        [switch]$SuppressElevationPrompt,

        [switch]$RestrictedMode,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $workDirectory = Join-Path (Get-MaintenanceTempRoot) ('WinMaintenance_RaiPal_' + [guid]::NewGuid().ToString('N'))
    $result = {
        param($Status, $Version, $Message, $AvailableVersion)
        [pscustomobject]@{
            Status = $Status
            Version = $Version
            Message = $Message
            AvailableVersion = $AvailableVersion
        }
    }

    try {
        "Rai Pal: $($Installation.ExePath)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        "Installierte Version: $($Installation.Version)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        try {
            $release = Get-RaiPalRelease
        }
        catch {
            $message = "Rai-Pal-Release-Abfrage fehlgeschlagen (offline?) - Anbieter uebersprungen: $($_.Exception.Message)"
            'Rai Pal: Release-Abfrage fehlgeschlagen, Anbieter uebersprungen.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            return (& $result 'offline' $Installation.Version $message)
        }

        "Verfuegbar: $($release.Version)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        $installedVersion = $null
        try { $installedVersion = [version]$Installation.Version } catch { $installedVersion = $null }
        $latestVersion = $null
        try { $latestVersion = [version]$release.Version } catch { $latestVersion = $null }

        if ($null -eq $latestVersion) {
            throw "Version '$($release.Version)' der Rai-Pal-Veroeffentlichung ist nicht lesbar."
        }

        if ($null -ne $installedVersion -and $installedVersion -ge $latestVersion) {
            "Rai Pal: bereits aktuell ($($Installation.Version))." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            return (& $result 'aktuell' $Installation.Version "Rai Pal ist bereits aktuell ($($Installation.Version)).")
        }

        $elevate = $false
        if ((Test-IsUnderProgramFilesRoot -Path $Installation.InstallPath) -and -not (Test-IsElevated)) {
            if ($RestrictedMode) {
                $message = "Rai-Pal-Update $($release.Version) verfuegbar - Programm-Update im eingeschraenkten Modus uebersprungen (erfordert Administratorrechte)."
                "Rai Pal: Update $($release.Version) verfuegbar, Installation unter Program Files erfordert Administratorrechte - im eingeschraenkten Modus ohne Download uebersprungen." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                return (& $result 'erhoeht-erforderlich' $Installation.Version $message $release.Version)
            }
            if ($SuppressElevationPrompt) {
                $message = "Rai-Pal-Update $($release.Version) erfordert Administratorrechte; die erhoehte Installation im Vorlauf war nicht moeglich."
                "Rai Pal: Installation unter Program Files, Update $($release.Version) ohne Erhoehung nicht moeglich." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                return (& $result 'erhoeht-erforderlich' $Installation.Version $message $release.Version)
            }
            $elevate = $true
        }

        New-Item -ItemType Directory -Path $workDirectory -Force | Out-Null
        $zipPath = Join-Path $workDirectory 'updater-windows.zip'
        $sizeMb = [math]::Round($release.SizeBytes / 1MB, 1)
        "Rai Pal: Update auf $($release.Version) ($sizeMb MB) wird geladen..." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Invoke-WebRequest -Uri $release.DownloadUrl -OutFile $zipPath -UseBasicParsing -TimeoutSec 600 -ErrorAction Stop

        # Inhaltsbindung: Ohne passende SHA-256 wird nichts installiert. Die
        # Pruefsumme stammt aus dem GitHub-Release (Feld 'digest'), nicht aus
        # dem Download selbst.
        $expectedHash = ''
        if ($null -ne $release.PSObject.Properties['Sha256']) {
            $expectedHash = ([string]$release.Sha256).ToLowerInvariant()
        }
        if ([string]::IsNullOrWhiteSpace($expectedHash)) {
            throw "Rai-Pal-Release $($release.Version) nennt keine SHA-256; Installation abgebrochen."
        }
        $actualHash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()
        if ($actualHash -ne $expectedHash) {
            throw "Rai-Pal-Update: SHA-256 stimmt nicht (erwartet $expectedHash, erhalten $actualHash). Installation abgebrochen."
        }
        "Rai Pal: SHA-256 geprueft ($actualHash)." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        $extractPath = Join-Path $workDirectory 'setup'
        Expand-Archive -LiteralPath $zipPath -DestinationPath $extractPath -Force -ErrorAction Stop
        $setup = Get-ChildItem -LiteralPath $extractPath -Filter 'RaiPal-Setup.exe' -Recurse -File |
            Select-Object -First 1
        if ($null -eq $setup) {
            throw 'Im Rai-Pal-Updatepaket fehlt RaiPal-Setup.exe.'
        }

        $signature = Get-AuthenticodeSignature -LiteralPath $setup.FullName -ErrorAction SilentlyContinue
        $signatureStatus = if ($null -ne $signature) { [string]$signature.Status } else { 'unbekannt' }
        "Rai Pal: Setup-Signatur: $signatureStatus" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        $arguments = "/S /NS /D=$($Installation.InstallPath)"
        try {
            if ($elevate) {
                'Rai Pal: Installation unter Program Files, Setup wird erhoeht gestartet (eine UAC-Abfrage).' |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                $process = Start-Process -FilePath $setup.FullName -ArgumentList $arguments -Verb RunAs `
                    -Wait -PassThru -WindowStyle Hidden
            }
            else {
                # Bereits erhoeht (oder gar keine Erhoehung noetig): das Setup
                # erbt den Rechtekontext, es gibt keine UAC-Abfrage.
                'Rai Pal: Setup wird ohne UAC-Abfrage still installiert.' |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                $process = Start-Process -FilePath $setup.FullName -ArgumentList $arguments `
                    -Wait -PassThru -WindowStyle Hidden
            }
        }
        catch {
            if ($_.Exception.Message -match 'canceled|cancelled|abgebrochen') {
                $message = 'Rai-Pal-Setup wurde nicht bestaetigt (UAC) - Anbieter uebersprungen.'
                'Rai Pal: UAC-Abfrage abgebrochen, Anbieter uebersprungen.' |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                return (& $result 'abgebrochen' $Installation.Version $message)
            }
            throw
        }

        if ($process.ExitCode -notin @(0, 1641, 3010)) {
            throw "Rai-Pal-Setup meldete Exit-Code $($process.ExitCode)."
        }

        $afterVersion = (Get-Item -LiteralPath $Installation.ExePath).VersionInfo.ProductVersion
        if ([string]::IsNullOrWhiteSpace($afterVersion)) {
            $afterVersion = $release.Version
        }
        "Rai Pal: installierte Version jetzt $afterVersion." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        return (& $result 'aktualisiert' $afterVersion "Rai Pal wurde auf $afterVersion aktualisiert.")
    }
    finally {
        if (Test-Path -LiteralPath $workDirectory) {
            Remove-Item -LiteralPath $workDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function New-MaintenanceDiagnosticPackage {
    <#
    .SYNOPSIS
        Erstellt ein ZIP-Paket fuer die Fehlersuche nach einem Schrittfehler.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Sammelt im Fehler- oder
        Timeout-Fall die Informationen, die zur Fehlersuche noetig sind, und
        legt sie als ZIP-Datei ab:

          zusammenfassung.txt  Schritt, Status, Exit-Codes, Dauer, Meldung
          umgebung.txt         Betriebssystem, PowerShell, Benutzer, Laufwerke
          prozesse.txt         laufende Prozesse (Name, PID, Startzeit)
          ereignisse.txt       die letzten Ereignisse der Wartungsquelle
          aktion.ps1           Quelltext der ausgefuehrten Schrittaktion
          schritt-ausgabe.txt  Standardausgabe und -fehler des Schritts
          tageslog.txt         Kopie der Tageslogdatei
          konfiguration.json   TUI-Konfiguration (falls vorhanden)
          WinMaintenance.psd1  Modulmanifest (Version/ReleaseNotes)

        Ziel ist standardmaessig '%USERPROFILE%\WinMaintenance_Diagnose'; der
        Dateiname beginnt mit Zeitstempel und Schrittname. Die Funktion wirft
        nicht bei fehlenden Einzeldateien, damit das Paket auch bei einem
        fruehen Fehler entsteht.

    .PARAMETER StepName
        Anzeigename des Schritts.

    .PARAMETER Status
        'gescheitert' oder 'abgebrochen'.

    .PARAMETER StepExitCode
        Exit-Code des Gesamtskripts fuer diesen Schritt (Schrittposition).

    .PARAMETER ProcessExitCode
        Exit-Code des Kindprozesses (Teil-Bitmaske), -1 wenn unbekannt.

    .PARAMETER Message
        Fehlermeldung des Schritts.

    .PARAMETER Output
        Aufgefangene Standardausgabe und -fehlerausgabe des Schritts.

    .PARAMETER ActionText
        Quelltext der ausgefuehrten Aktion (Scriptblock).

    .PARAMETER DurationSeconds
        Laufzeit des Schritts in Sekunden.

    .PARAMETER LogPath
        Tageslogdatei, die mitgeliefert wird.

    .PARAMETER DestinationDirectory
        Zielordner; ohne Angabe '%USERPROFILE%\WinMaintenance_Diagnose'.

    .PARAMETER MaxTextCharacters
        Obergrenze fuer die Schrittausgabe (Standard 4 MB Zeichen). Bei
        groesserer Ausgabe bleiben die letzten Zeichen erhalten.

    .EXAMPLE
        New-MaintenanceDiagnosticPackage -StepName 'SFC' -StepExitCode 2 -ProcessExitCode 2 -Message 'Fehler'

    .OUTPUTS
        System.String (Pfad der ZIP-Datei).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Erzeugt nur eine Diagnosedatei; die aufrufende Wartungsfunktion prueft ShouldProcess.')]
    param(
        [Parameter(Mandatory = $true)]
        [string]$StepName,

        [string]$Status = 'gescheitert',

        [int]$StepExitCode = 0,

        [int]$ProcessExitCode = -1,

        [string]$Message = '',

        [string]$Output = '',

        [string]$ActionText = '',

        [double]$DurationSeconds = 0,

        [string]$LogPath = $script:MaintenanceLogFile,

        [string]$DestinationDirectory,

        [int]$MaxTextCharacters = 4194304
    )

    if ([string]::IsNullOrWhiteSpace($DestinationDirectory)) {
        $DestinationDirectory = Join-Path $env:USERPROFILE 'WinMaintenance_Diagnose'
    }
    if (-not (Test-Path -LiteralPath $DestinationDirectory)) {
        New-Item -ItemType Directory -Path $DestinationDirectory -Force | Out-Null
    }

    $safeStepName = [regex]::Replace($StepName, '[^\w\-]+', '_').Trim('_')
    if ([string]::IsNullOrWhiteSpace($safeStepName)) {
        $safeStepName = 'Schritt'
    }
    $zipName = '{0}_{1}.zip' -f (Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'), $safeStepName
    $zipPath = Join-Path $DestinationDirectory $zipName

    $workDirectory = Join-Path ([IO.Path]::GetTempPath()) ('WinMaintenance_Diagnose_' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $workDirectory -Force | Out-Null

    $writeText = {
        param([string]$Name, [string]$Text)
        $target = Join-Path $workDirectory $Name
        $parent = Split-Path -Parent $target
        if (-not (Test-Path -LiteralPath $parent)) {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
        [IO.File]::WriteAllText($target, [string]$Text, (New-Object Text.UTF8Encoding $true))
    }

    try {
        # Schrittausgabe auf die letzten Zeichen begrenzen (Fehler stehen am Ende).
        $limitedOutput = [string]$Output
        if ($limitedOutput.Length -gt $MaxTextCharacters) {
            $truncationNotice = "[... gekuerzt, nur die letzten {0} Zeichen ...]" -f $MaxTextCharacters
            $limitedOutput = $truncationNotice + "`r`n" + $limitedOutput.Substring($limitedOutput.Length - $MaxTextCharacters)
        }

        $moduleVersion = ''
        $moduleRoot = Split-Path -Parent $PSScriptRoot
        $module = Get-Module -Name 'WinMaintenance'
        if ($null -ne $module) {
            $moduleVersion = $module.Version.ToString()
            if (-not [string]::IsNullOrWhiteSpace($module.ModuleBase)) {
                $moduleRoot = $module.ModuleBase
            }
        }

        $gitCommit = ''
        try {
            $repoRoot = Split-Path -Parent $moduleRoot
            if (Test-Path -LiteralPath (Join-Path $repoRoot '.git')) {
                $gitCommit = [string](& git -C $repoRoot rev-parse --short HEAD 2>$null | Select-Object -First 1)
            }
        }
        catch {
            $gitCommit = ''
        }

        $summaryLines = @(
            "Zeitpunkt       : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
            "Schritt         : $StepName"
            "Status          : $Status"
            "Schritt-Code    : $StepExitCode"
            "Kind-Code       : $ProcessExitCode"
            "Dauer (s)       : $DurationSeconds"
            "Rechner         : $env:COMPUTERNAME"
            "Benutzer        : $([Security.Principal.WindowsIdentity]::GetCurrent().Name)"
            "Erhoeht         : $(Test-IsElevated)"
            "PowerShell      : $($PSVersionTable.PSVersion) ($($PSVersionTable.PSEdition))"
            "Modulversion    : $moduleVersion"
            "Git-Commit      : $gitCommit"
            "Logdatei        : $LogPath"
            "Meldung         : $Message"
        )
        & $writeText 'zusammenfassung.txt' ($summaryLines -join "`r`n")

        $environmentLines = @(
            "Betriebssystem  : $([Environment]::OSVersion.VersionString)"
            "Kultur          : $([Globalization.CultureInfo]::CurrentCulture.Name)"
            "Arbeitsverz.    : $((Get-Location).Path)"
            "Modulordner     : $moduleRoot"
            "Laufzeit (min)  : $([math]::Round([Environment]::TickCount / 60000, 1))"
        )
        foreach ($drive in [IO.DriveInfo]::GetDrives()) {
            try {
                if ($drive.IsReady) {
                    $environmentLines += ('Laufwerk {0} {1} GB frei von {2} GB ({3})' -f $drive.Name,
                        [math]::Round($drive.AvailableFreeSpace / 1GB, 1),
                        [math]::Round($drive.TotalSize / 1GB, 1),
                        $drive.DriveFormat)
                }
            }
            catch {
                Write-Verbose "Laufwerk $($drive.Name) nicht bereit: $($_.Exception.Message)"
            }
        }
        & $writeText 'umgebung.txt' ($environmentLines -join "`r`n")

        $processLines = @()
        foreach ($process in @(Get-Process | Sort-Object ProcessName, Id)) {
            $started = ''
            try {
                if ($null -ne $process.StartTime) {
                    $started = $process.StartTime.ToString('yyyy-MM-dd HH:mm:ss')
                }
            }
            catch {
                $started = 'unbekannt'
            }
            $processLines += ('{0} (PID {1}, {2})' -f $process.ProcessName, $process.Id, $started)
        }
        & $writeText 'prozesse.txt' (($processLines -join "`r`n") + "`r`n")

        $eventLines = @()
        try {
            $events = @(Get-WinEvent -FilterHashtable @{
                    LogName = 'Application'
                    ProviderName = $script:MaintenanceEventSource
                    StartTime = (Get-Date).AddHours(-6)
                } -MaxEvents 50 -ErrorAction Stop)
            foreach ($eventEntry in $events) {
                $eventText = ''
                try { $eventText = ($eventEntry.Message -replace "`r?`n", ' ') } catch { $eventText = '' }
                $eventLines += ('{0} | {1} | {2}' -f $eventEntry.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss'), $eventEntry.Id, $eventText)
            }
            if ($eventLines.Count -eq 0) {
                $eventLines += 'Keine Ereignisse in den letzten 6 Stunden.'
            }
        }
        catch {
            $eventLines += "Ereignisse nicht lesbar: $($_.Exception.Message)"
        }
        & $writeText 'ereignisse.txt' ($eventLines -join "`r`n")

        if (-not [string]::IsNullOrWhiteSpace($ActionText)) {
            & $writeText 'aktion.ps1' $ActionText
        }
        & $writeText 'schritt-ausgabe.txt' $limitedOutput

        if (-not [string]::IsNullOrWhiteSpace($LogPath) -and (Test-Path -LiteralPath $LogPath)) {
            Copy-Item -LiteralPath $LogPath -Destination (Join-Path $workDirectory 'tageslog.txt') -Force
        }
        else {
            & $writeText 'tageslog.txt' 'Logdatei nicht vorhanden.'
        }

        $configPath = Join-Path (Split-Path -Parent $moduleRoot) 'Scripts\WinMaintenance.json'
        if (Test-Path -LiteralPath $configPath) {
            Copy-Item -LiteralPath $configPath -Destination (Join-Path $workDirectory 'konfiguration.json') -Force
        }

        $manifestPath = Join-Path $moduleRoot 'WinMaintenance.psd1'
        if (Test-Path -LiteralPath $manifestPath) {
            Copy-Item -LiteralPath $manifestPath -Destination (Join-Path $workDirectory 'WinMaintenance.psd1') -Force
        }

        Add-Type -AssemblyName System.IO.Compression -ErrorAction SilentlyContinue
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $zipPath) {
            Remove-Item -LiteralPath $zipPath -Force
        }
        [IO.Compression.ZipFile]::CreateFromDirectory($workDirectory, $zipPath, [IO.Compression.CompressionLevel]::Optimal, $false)

        "Diagnose-Paket: $zipPath" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceEvent -Message "Diagnose-Paket erstellt: $zipPath" -EventID 2004 -Type Information

        return $zipPath
    }
    finally {
        Remove-Item -LiteralPath $workDirectory -Recurse -Force -ErrorAction SilentlyContinue
    }
}

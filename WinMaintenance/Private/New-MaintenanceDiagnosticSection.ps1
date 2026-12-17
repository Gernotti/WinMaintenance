function New-MaintenanceDiagnosticSection {
    <#
    .SYNOPSIS
        Schreibt einen Diagnose-Abschnitt in den Staging-Ordner des Laufs.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Sammelt im Fehler- oder
        Timeout-Fall die Informationen, die zur Fehlersuche noetig sind, in
        einem eigenen Unterordner des Staging-Verzeichnisses:

          zusammenfassung.txt  Schritt, Status, Exit-Codes, Dauer, Meldung
          umgebung.txt         Betriebssystem, PowerShell, Benutzer, Laufwerke
          prozesse.txt         laufende Prozesse nach dem Abbruch (Name, PID,
                               Eltern-PID, Startzeit, Kommandozeile)
          prozesse-vor-abbruch.txt  Prozessaufnahme vor Karenz und Kill (nur
                               bei Watchdog-, Abbruch- oder Skip-Beendigung)
          ereignisse.txt       die letzten Ereignisse der Wartungsquelle
          aktion.ps1           Quelltext der ausgefuehrten Schrittaktion
          schritt-ausgabe.txt  Standardausgabe und -fehler des Schritts;
                               ohne Ausgabe ein Auszug des Schrittabschnitts
                               aus dem Tageslog
          servicing.txt        Ergebnis der Servicing-Erkennung zum Fehlerzeitpunkt
          dism-log.txt         letzte 200 Zeilen aus DISM\\dism.log
          cbs-log.txt          letzte 200 Zeilen aus CBS\\CBS.log
          setupcln-log.txt     letzte 200 Zeilen aus System32\\LogFiles\\setupcln\\setupact.log
                               (zeigt bei cleanmgr den Fortschritt je Laufwerk)
          konfiguration.json   TUI-Konfiguration (falls vorhanden)
          WinMaintenance.psd1  Modulmanifest (Version/ReleaseNotes)

        Die Abschnitte werden am Laufende von
        Complete-MaintenanceDiagnosticArchive zu einer einzigen ZIP neben dem
        Tageslog zusammengefasst. Diese Funktion erzeugt bewusst keine eigene
        ZIP-Datei; so entstehen pro Lauf keine vielen Einzelpakete.

        Die Funktion wirft nicht bei fehlenden Einzeldateien, damit der
        Abschnitt auch bei einem fruehen Fehler entsteht.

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
        Logdatei, deren Pfad in der Zusammenfassung genannt wird.

    .PARAMETER StagingRoot
        Ordner fuer die Abschnitte; ohne Angabe der Staging-Ordner des Laufs.

    .PARAMETER AdditionalFiles
        Verzeichnis mit zusaetzlichen Protokolldateien, z. B. Staging- und
        Kindprotokolle eines abgebrochenen Schritts. Der Inhalt wird unter
        'aufnahmen' in den Abschnitt kopiert.

    .PARAMETER PreAbortProcessSnapshot
        Datei mit der Prozessaufnahme vor Karenz und Kill; sie wird als
        'prozesse-vor-abbruch.txt' in den Abschnitt uebernommen.

    .PARAMETER SectionName
        Name des Abschnittsordners; ohne Angabe Zeitstempel und Schrittname.

    .PARAMETER MaxTextCharacters
        Obergrenze fuer die Schrittausgabe (Standard 4 MB Zeichen). Bei
        groesserer Ausgabe bleiben die letzten Zeichen erhalten.

    .EXAMPLE
        New-MaintenanceDiagnosticSection -StepName 'SFC' -StepExitCode 1 -ProcessExitCode 2 -Message 'Fehler'

    .OUTPUTS
        System.String (Pfad des Abschnittsordners).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Schreibt nur Diagnosedateien; die aufrufende Wartungsfunktion prueft ShouldProcess.')]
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

        [string]$StagingRoot,

        [string]$SectionName,

        [string]$AdditionalFiles = '',

        [string]$PreAbortProcessSnapshot = '',

        [int]$MaxTextCharacters = 4194304
    )

    if ([string]::IsNullOrWhiteSpace($StagingRoot)) {
        $StagingRoot = Get-MaintenanceDiagnosticStagingRoot
    }

    $safeStepName = [regex]::Replace($StepName, '[^\w\-]+', '_').Trim('_')
    if ([string]::IsNullOrWhiteSpace($safeStepName)) {
        $safeStepName = 'Schritt'
    }

    if ([string]::IsNullOrWhiteSpace($SectionName)) {
        $SectionName = '{0}_{1}' -f (Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'), $safeStepName
    }
    else {
        $SectionName = [regex]::Replace($SectionName, '[^\w\-\.]+', '_').Trim('_')
        if ([string]::IsNullOrWhiteSpace($SectionName)) {
            $SectionName = $safeStepName
        }
    }

    # Eindeutiger Abschnittsordner: gleiche Sekunde und gleicher Schritt
    # (z. B. zwei SFC-Runden) duerfen sich nicht ueberschreiben.
    $sectionPath = Join-Path $StagingRoot $SectionName
    $counter = 2
    while (Test-Path -LiteralPath $sectionPath) {
        $sectionPath = Join-Path $StagingRoot ('{0}_{1}' -f $SectionName, $counter)
        $counter++
    }
    New-Item -ItemType Directory -Path $sectionPath -Force | Out-Null

    $writeText = {
        param([string]$Name, [string]$Text)
        $target = Join-Path $sectionPath $Name
        $parent = Split-Path -Parent $target
        if (-not (Test-Path -LiteralPath $parent)) {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
        [IO.File]::WriteAllText($target, [string]$Text, (New-Object Text.UTF8Encoding $true))
    }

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

    # Aufnahme nach dem Abbruch: mit Eltern-PID und Kommandozeile, damit sie
    # sich mit 'prozesse-vor-abbruch.txt' vergleichen laesst.
    $processText = Get-MaintenanceProcessSnapshot -Phase 'beim Anlegen des Diagnose-Abschnitts (nach dem Abbruch)'
    & $writeText 'prozesse.txt' ($processText + "`r`n")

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

    # Der Kindprozess schreibt seine Ausgabe direkt ins Tageslog; die
    # Standardausgabe ist deshalb oft leer (Lauf 14.12.2026: 3 Bytes). In
    # diesem Fall den Schrittabschnitt aus dem Tageslog uebernehmen, damit
    # das Paket ohne die Logdatei auswertbar bleibt.
    $stepOutputText = $limitedOutput
    if ([string]::IsNullOrWhiteSpace($stepOutputText) -and (Test-Path -LiteralPath $LogPath)) {
        try {
            $logLines = @(Get-Content -LiteralPath $LogPath -ErrorAction Stop)
            $sectionIndex = -1
            for ($lineIndex = $logLines.Count - 1; $lineIndex -ge 0; $lineIndex--) {
                if ($logLines[$lineIndex] -match ('^=== ' + [regex]::Escape($StepName) + '(?: \|| erledigt| uebersprungen| abgebrochen| gescheitert)')) {
                    $sectionIndex = $lineIndex
                    break
                }
            }
            if ($sectionIndex -ge 0) {
                $sectionEnd = [Math]::Min($sectionIndex + 500, $logLines.Count - 1)
                $sectionText = ($logLines[$sectionIndex..$sectionEnd] -join [Environment]::NewLine)
                $stepOutputText = "Keine Standardausgabe; Auszug aus dem Tageslog:" + [Environment]::NewLine + $sectionText
            }
        }
        catch {
            Write-Verbose "Schrittabschnitt nicht aus dem Tageslog lesbar: $($_.Exception.Message)"
        }
    }
    & $writeText 'schritt-ausgabe.txt' $stepOutputText

    # Servicing-Zustand und die beiden Systemprotokolle zum Fehlerzeitpunkt.
    try {
        $servicing = Get-ServicingState
        $servicingLines = @(
            "Aktiv: $($servicing.Active)",
            "Fenster: $($servicing.ActivityWindowMinutes) min",
            "DISM-Protokoll: $(if ($null -ne $servicing.DismLogLastWrite) { $servicing.DismLogLastWrite.ToString('yyyy-MM-dd HH:mm:ss') } else { 'unbekannt' })",
            "CBS-Protokoll: $(if ($null -ne $servicing.CbsLogLastWrite) { $servicing.CbsLogLastWrite.ToString('yyyy-MM-dd HH:mm:ss') } else { 'unbekannt' })"
        )
        foreach ($servicingReason in @($servicing.Reasons)) {
            $servicingLines += "Sperre: $servicingReason"
        }
        foreach ($servicingWarning in @($servicing.Warnings)) {
            $servicingLines += "Hinweis: $servicingWarning"
        }
        foreach ($servicingProcess in @($servicing.Processes)) {
            $servicingLines += ("Prozess: {0}.exe PID {1}, Eltern {2}, Alter {3} min, Sperre {4}" -f $servicingProcess.Name, $servicingProcess.Id, $servicingProcess.ParentId, $servicingProcess.AgeMinutes, $servicingProcess.Blocking)
        }
        & $writeText 'servicing.txt' ($servicingLines -join [Environment]::NewLine)
    }
    catch {
        & $writeText 'servicing.txt' ("Servicing-Status nicht ermittelbar: " + $_.Exception.Message)
    }

    foreach ($logInfo in @(
            @{ Name = 'dism-log.txt'; Path = (Join-Path $env:SystemRoot 'Logs\DISM\dism.log') },
            @{ Name = 'cbs-log.txt'; Path = (Join-Path $env:SystemRoot 'Logs\CBS\CBS.log') },
            @{ Name = 'setupcln-log.txt'; Path = (Join-Path $env:SystemRoot 'System32\LogFiles\setupcln\setupact.log') })) {
        try {
            if (Test-Path -LiteralPath $logInfo.Path) {
                $tailLines = @(Get-Content -LiteralPath $logInfo.Path -Tail 200 -ErrorAction Stop)
                & $writeText $logInfo.Name (($tailLines -join [Environment]::NewLine) + [Environment]::NewLine)
            }
            else {
                & $writeText $logInfo.Name 'Protokoll nicht vorhanden.'
            }
        }
        catch {
            & $writeText $logInfo.Name ("Protokoll nicht lesbar: " + $_.Exception.Message)
        }
    }

    $configPath = Join-Path (Split-Path -Parent $moduleRoot) 'Scripts\WinMaintenance.json'
    if (Test-Path -LiteralPath $configPath) {
        Copy-Item -LiteralPath $configPath -Destination (Join-Path $sectionPath 'konfiguration.json') -Force
    }

    $manifestPath = Join-Path $moduleRoot 'WinMaintenance.psd1'
    if (Test-Path -LiteralPath $manifestPath) {
        Copy-Item -LiteralPath $manifestPath -Destination (Join-Path $sectionPath 'WinMaintenance.psd1') -Force
    }

    # Zusaetzliche Aufnahmen (Staging- und Kindprotokolle eines abgebrochenen
    # Schritts) bleiben als eigene Unterordner erhalten. Die Prozessaufnahme
    # vor dem Abbruch liegt bereits als eigene Datei im Abschnitt.
    if (-not [string]::IsNullOrWhiteSpace($AdditionalFiles) -and (Test-Path -LiteralPath $AdditionalFiles)) {
        $captureTarget = Join-Path $sectionPath 'aufnahmen'
        New-Item -ItemType Directory -Path $captureTarget -Force | Out-Null
        Get-ChildItem -LiteralPath $AdditionalFiles -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -ne 'prozesse-vor-abbruch.txt' } |
            Copy-Item -Destination $captureTarget -Recurse -Force -ErrorAction SilentlyContinue
    }

    # Aufnahme vor Karenz und Kill: zeigt den haengenden Prozessbaum, den die
    # Aufnahme nach dem Abbruch nicht mehr enthalten kann.
    if (-not [string]::IsNullOrWhiteSpace($PreAbortProcessSnapshot) -and (Test-Path -LiteralPath $PreAbortProcessSnapshot)) {
        Copy-Item -LiteralPath $PreAbortProcessSnapshot -Destination (Join-Path $sectionPath 'prozesse-vor-abbruch.txt') -Force
    }

    return $sectionPath
}

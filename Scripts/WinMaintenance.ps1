<#
.SYNOPSIS
    Vollautomatisches Windows-Wartungsframework.

.DESCRIPTION
    Fuehrt die komplette Windows-Wartung in einem einzigen Lauf aus:

    - Systemdateireparatur (SFC -> DISM -> SFC)
    - Chocolatey-Paketupdates (laeuft im erhoehten Kontext)
    - Bloatware deinstallieren
    - Komponentenspeicher bereinigen (DISM WinSxS-Bereinigung)
    - MiKTeX-/LaTeX-Paketupdates (Shared-Setup erhoeht, Benutzer-Setup im Benutzerkontext)
    - Java-Updates (Oracle JRE 8, x64/x86; laeuft im erhoehten Kontext)
    - ArtCraft-Apps aktualisieren (ArtCraft-Suite inklusive ArtCraft selbst und Launcher, headless)
    - Spiele aktualisieren (Steam, Ubisoft Connect, Epic Games Launcher, Knossos.NET, Meta Horizon Link und Rai Pal)
    - Conda-Update (laeuft im Benutzerkontext)
    - CLI-Tools aktualisieren (opencode, pi, llmfit; JDownloader und BleachBit im Benutzerkontext; OCCT erhoeht)
    - Datentraegerbereinigung (inkl. Systemdateien)
    - Temporaere Verzeichnisse leeren (Dienste, UWP,
      Windows-Update-Cache, Absturzabbilder)
    - Entwickler-Caches leeren (pip, NuGet; laeuft im Benutzerkontext)
    - Linux-Systeme aktualisieren (VirtualBox inklusive Extension Pack, Ubuntu-Update (WSL) ueber apt-get/sudo, Remote Linux per SSH mit apt und Linux-Header-Pflege)
    - Defragmentierung (nur HDDs)
    - AV- und Spyware-Definitionen (Definitionsupdates fuer Defender und Spybot; optional Systemscans mit Bereinigung)
    - Microsoft Store Updates (laeuft im Benutzerkontext)
    - Windows Update
    - Benutzereigene Skripte
    - Abschlussmeldung (laeuft im Benutzerkontext)
    - Logdatei 'WinMaintenance_YYYY-MM-DD_HH-mm.log' im Benutzerprofil
    - EventLog-Logging
    - Fehlerbehandlung
    - Zeitmessung
    - Statusausgabe je Schritt mit Dauer und Exit-Code
    - Exit-Codes

    Die einzelnen Wartungsschritte sind als Funktionen im Modul WinMaintenance
    implementiert. Dieses Skript steuert nur die Reihenfolge, die
    Fehlerbehandlung und die Exit-Codes.

    Hilfe: -Help (oder -h) zeigt Syntax, alle gueltigen Startparameter,
    Beispiele und Exit-Codes. -? zeigt die kurze Standardansicht von
    Get-Help; Get-Help .\WinMaintenance.ps1 -Full liefert dieselbe
    vollstaendige Ausgabe wie -Help.

.PARAMETER UseSavedConfig
    Startet die Wartung ohne TUI mit der gespeicherten Konfiguration
    (WinMaintenance.json). Fehlt die Datei, gelten die Standardwerte.

.PARAMETER AllSteps
    Startet ohne TUI alle Schritte. Ohne IncludeAllOptions bleiben die
    optionalen Zusatz-Unteroptionen (z. B. Spybot-Systemscan,
    Bloatware-Autostarts, Update-Cache) aus; die Detaileinstellungen
    behalten ihre Standardwerte.

.PARAMETER IncludeAllOptions
    Schaltet bei AllSteps die optionalen Zusatz-Unteroptionen ein
    (inklusive Spybot-Systemscan und Bloatware-Autostarts; ohne UAC
    bleiben sie aus).

.PARAMETER SkipElevation
    Erzwingt den eingeschraenkten Benutzermodus ohne UAC-Abfrage. Erhoehte
    Schritte bleiben aus, auch wenn der Prozess bereits erhoeht gestartet
    wurde. Das TUI-Verhalten bleibt davon unberuehrt: Countdown, Auswahl und
    die WSL-Passwortabfrage im TUI laufen wie ohne Parameter.

.PARAMETER SkipWslUpdate
    Deaktiviert das Ubuntu-Update dauerhaft fuer diesen Lauf. Es wird kein
    WSL-sudo-Passwort geprueft und keines abgefragt. Frei mit allen anderen
    Parametern kombinierbar.

.PARAMETER SkipRemoteLinuxUpdate
    Deaktiviert die Aktualisierung der Remote-Linux-Geraete dauerhaft fuer
    diesen Lauf. Es wird keine SSH-Verbindung geprueft und kein sudo-Passwort
    abgefragt. Frei mit allen anderen Parametern kombinierbar.

.PARAMETER NoPasswordPrompt
    Fragt nie nach dem WSL-sudo-Passwort oder den Remote-Linux-sudo-Passwoertern.
    Fehlt ein gueltiger Zugang oder ist er ungueltig, wird der jeweilige Schritt
    bzw. das Geraet ohne weitere Nachfrage uebersprungen; automatisierte
    Ablaeufe werden nicht durch eine Eingabe unterbrochen. Mit allen anderen
    Parametern kombinierbar.

.PARAMETER DisableWatchdog
    Deaktiviert den Watchdog fuer diesen Lauf. Kein Wartungsschritt wird
    wegen einer Zeitueberschreitung abgebrochen; die Schritte duerfen
    beliebig lange laufen. Im TUI sind die Timeout-Werte ausgegraut und
    nicht aenderbar. Waehrend des Laufs schaltet die Taste 't' denselben
    Modus ein und wieder aus. Frei mit den anderen Parametern kombinierbar.

.PARAMETER ConfigAction
    Fuehrt eine Konfigurationsaktion aus und beendet das Skript:
    Reset loescht WinMaintenance.json, Backup kopiert sie nach
    WinMaintenance.json-bak, Swap tauscht beide Dateien. Die Aktion laeuft
    ohne UAC, TUI und WSL-Abfrage.

.PARAMETER Help
    Zeigt diese Hilfe mit Syntax, Parameterbeschreibungen, Beispielen und
    Hinweisen an und beendet das Skript mit Exit-Code 0, ohne Wartung, TUI
    oder UAC. Kurzform: -h. Entspricht Get-Help .\WinMaintenance.ps1 -Full.
    PowerShell selbst beantwortet -? mit der kurzen Standardansicht.

.EXAMPLE
    .\WinMaintenance.ps1
    Startet das TUI mit Countdown und gespeicherter Auswahl.

.EXAMPLE
    .\WinMaintenance.ps1 -UseSavedConfig
    Startet die Wartung ohne TUI mit der gespeicherten Konfiguration.

.EXAMPLE
    .\WinMaintenance.ps1 -AllSteps -IncludeAllOptions -SkipWslUpdate
    Fuehrt alle Schritte mit allen Unteroptionen aus und laesst das
    Ubuntu-Update aus.

.EXAMPLE
    .\WinMaintenance.ps1 -ConfigAction Backup
    Sichert die Konfiguration nach WinMaintenance.json-bak und beendet das
    Skript.

.EXAMPLE
    .\WinMaintenance.ps1 -Help
    Zeigt diese Hilfe an.

.LINK
    https://github.com/Gernotti/WinMaintenance#kommandozeilenoptionen

.NOTES
    Author:   Dr. Michael G. Erfurth
    Created:  19.06.2026
    Modified: 22.11.2026
    Version:  siehe ModuleVersion in WinMaintenance.psd1

    Das Skript kann ohne oder mit erhoehten Rechten gestartet werden. Fehlt
    die Erhoehung, startet es sich selbst per UAC neu und uebernimmt den
    Exit-Code des erhoehten Laufs. Wird die UAC-Freigabe verweigert, laeuft
    es im eingeschraenkten Benutzermodus weiter; Schritte mit erhoehten
    Rechten bleiben dann aus.
    Die Exit-Codes 1 bis 89 entsprechen der Position des fehlgeschlagenen
    Schritts (aktuell 1 bis 18; 19 = Zusammenfassung nicht erreicht, harter
    Abbruch des Laufs). Die Codes 90 bis 99 sind skripteigene
    uebergeordnete Codes: 99 = UAC-Erhoehung abgebrochen/fehlgeschlagen
    (reserviert; die Wartung laeuft stattdessen eingeschraenkt),
    98 = Fehler beim Finalisieren der Logdateien/Zusammenfassung,
    97 = Benutzerabbruch, 96 = Parameter-/Konfigurationsfehler,
    95 = paralleler Lauf aktiv (Tabelle in README.md).
#>

#Requires -Version 5.1

[CmdletBinding(DefaultParameterSetName = 'Interactive')]
param(
    [Parameter(ParameterSetName = 'SavedConfig')]
    [switch]$UseSavedConfig,

    [Parameter(ParameterSetName = 'AllSteps')]
    [switch]$AllSteps,

    [Parameter(ParameterSetName = 'AllSteps')]
    [switch]$IncludeAllOptions,

    [Parameter(ParameterSetName = 'Interactive')]
    [Parameter(ParameterSetName = 'SavedConfig')]
    [Parameter(ParameterSetName = 'AllSteps')]
    [switch]$SkipElevation,

    [Parameter(ParameterSetName = 'Interactive')]
    [Parameter(ParameterSetName = 'SavedConfig')]
    [Parameter(ParameterSetName = 'AllSteps')]
    [switch]$SkipWslUpdate,

    [Parameter(ParameterSetName = 'Interactive')]
    [Parameter(ParameterSetName = 'SavedConfig')]
    [Parameter(ParameterSetName = 'AllSteps')]
    [switch]$SkipRemoteLinuxUpdate,

    [Parameter(ParameterSetName = 'Interactive')]
    [Parameter(ParameterSetName = 'SavedConfig')]
    [Parameter(ParameterSetName = 'AllSteps')]
    [switch]$NoPasswordPrompt,

    [Parameter(ParameterSetName = 'Interactive')]
    [Parameter(ParameterSetName = 'SavedConfig')]
    [Parameter(ParameterSetName = 'AllSteps')]
    [switch]$DisableWatchdog,

    [Parameter(ParameterSetName = 'ConfigAction', Mandatory = $true)]
    [ValidateSet('Reset', 'Backup', 'Swap')]
    [string]$ConfigAction,

    # Nur die Servicing-Erkennung ausfuehren und das Ergebnis ausgeben.
    # Keine TUI, kein Tageslog, kein EventLog, keine Dateiaenderung.
    [Parameter(ParameterSetName = 'ServicingCheck', Mandatory = $true)]
    [switch]$TestServicing,

    [Parameter(ParameterSetName = 'ServicingCheck')]
    [switch]$Json,

    [Parameter(ParameterSetName = 'ServicingCheck')]
    [ValidateRange(1, 1440)]
    [int]$ActivityWindowMinutes = 15,

    # Intern: Aufrufkontext beim Selbst-Neustart per UAC. Wird nur vom
    # Skript selbst gesetzt und deshalb nicht in der Hilfe gefuehrt.
    [Parameter(DontShow = $true)]
    [string]$InvocationContext,

    [Parameter(ParameterSetName = 'Interactive')]
    [Parameter(ParameterSetName = 'SavedConfig')]
    [Parameter(ParameterSetName = 'AllSteps')]
    [Parameter(ParameterSetName = 'ConfigAction')]
    [Parameter(ParameterSetName = 'ServicingCheck')]
    [Alias('h')]
    [switch]$Help
)

$ErrorActionPreference = "Stop"
# Referenzzeit fuer die Messung bis zur TUI-Anzeige. Im Deploy-Bundle setzt
# bereits der Bundle-Vorlauf diesen Wert, damit auch das Entpacken enthalten ist.
if (-not (Get-Variable -Name preflightTotalStartTicks -ErrorAction SilentlyContinue)) {
    $preflightTotalStartTicks = [DateTime]::UtcNow.Ticks
}
$ExitCode = 0
$script:failedSteps = New-Object System.Collections.Generic.List[string]
$script:skippedSteps = New-Object System.Collections.Generic.List[string]

# Merkt sich jeden gescheiterten Schritt fuer die Zusammenfassung. Der
# Exit-Code allein nennt nur den zuletzt gesetzten Schritt.
function Add-MaintenanceFailedStep {
    param(
        [string]$Name,
        [int]$Code
    )

    if ($Code -eq 0 -or [string]::IsNullOrWhiteSpace($Name)) { return }
    $entry = "$Name (Code $Code)"
    if (-not $script:failedSteps.Contains($entry)) {
        $script:failedSteps.Add($entry) | Out-Null
    }
}

# ------------------------------------------------------------
# Hilfe: Kommentarbasierte Hilfe ausgeben und beenden, bevor Modul,
# UAC, TUI oder Konfiguration angefasst werden. Get-Help liefert
# Syntax (erlaubte Startparameter), Beschreibungen, Beispiele und
# Hinweise in der Sprache der PowerShell-Installation.
# ------------------------------------------------------------
if ($Help) {
    $helpText = Get-Help -Name $PSCommandPath -Full -ErrorAction SilentlyContinue | Out-String -Width 120
    if ([string]::IsNullOrWhiteSpace($helpText)) {
        $helpText = 'Hilfe nicht verfuegbar. Aufruf: powershell -ExecutionPolicy Bypass -File .\WinMaintenance.ps1 -Help'
    }
    Write-Host $helpText
    exit 0
}

# ------------------------------------------------------------
# Kommandozeilenmodus: Ohne Parameter bleibt der Ablauf interaktiv
# (Informationsausgabe, TUI, Countdown). Mit einem Parameter entfaellt die
# zweite WSL-Passwortabfrage im TUI; das Passwort wird hoechstens einmal
# geprueft bzw. eingegeben. -SkipElevation allein unterbindet nur die
# UAC-Abfrage und laesst das TUI-Verhalten unveraendert.
# ------------------------------------------------------------
$modeParameterNames = @($PSBoundParameters.Keys | Where-Object { $_ -ne 'SkipElevation' -and $_ -ne 'DisableWatchdog' -and $_ -ne 'InvocationContext' })
$parameterMode = $modeParameterNames.Count -gt 0

# ConfigAction laeuft allein (eigener ParameterSet). Andere ParameterSets
# machen Auswahlmodi durch Bindung gegenseitig exklusiv.
$configActionName = [string]$ConfigAction

$configPath = Join-Path $PSScriptRoot 'WinMaintenance.json'
$configBackupPath = $configPath + '-bak'
$moduleManifest = Join-Path $PSScriptRoot '..\WinMaintenance\WinMaintenance.psd1'

function Write-CommandLineError {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Message)

    Write-Host "Parameterfehler: $Message" -ForegroundColor Red
    try {
        if ($null -eq $maintenanceModule) {
            Import-Module $moduleManifest -Force
            $maintenanceModule = Get-Module -Name 'WinMaintenance'
        }
        & $maintenanceModule {
            param($Message)
            Write-MaintenanceEvent -Message $Message -EventID 2012 -Type Warning
        } $Message
    }
    catch {
        Write-Verbose "EventLog-Eintrag nicht moeglich: $($_.Exception.Message)"
    }
}

# Ablage der DPAPI-verschluesselten Geheimnisse parallel zur
# WinMaintenance.json: im Repo 'Scripts\WinMaintenance.secrets', im Bundle
# 'Deploy\WinMaintenance.secrets'.
$env:WINMAINTENANCE_SECRETS_FILE = Join-Path $PSScriptRoot 'WinMaintenance.secrets'

# -IncludeAllOptions ist nur zusammen mit -AllSteps zulaessig. Diese
# Abhaengigkeit kann die Parameterbindung nicht ausdruecken, weil ein
# optionaler Switch den Parametersatz bereits auswaehlt.
if ($IncludeAllOptions -and -not $AllSteps) {
    Write-CommandLineError '-IncludeAllOptions erfordert -AllSteps.'
    exit 96
}

# ------------------------------------------------------------
# Konfigurationsaktionen: nur die Aktion, danach Ende (kein UAC).
# Erfolgreiche Aktionen brauchen das Modul nicht; Write-CommandLineError
# importiert es fuer die EventLog-Protokollierung bei Fehlern nach.
# ------------------------------------------------------------
if (-not [string]::IsNullOrWhiteSpace($configActionName)) {
    switch ($configActionName) {
        'Reset' {
            if (Test-Path -LiteralPath $configPath) {
                Remove-Item -LiteralPath $configPath -Force
                Write-Host 'Konfiguration geloescht; beim naechsten Start gelten die Standardwerte.' -ForegroundColor Green
            }
            else {
                Write-Host 'Keine Konfiguration vorhanden; die Standardwerte gelten bereits.' -ForegroundColor Gray
            }
            exit 0
        }
        'Backup' {
            if (-not (Test-Path -LiteralPath $configPath)) {
                Write-CommandLineError "ConfigAction Backup: '$configPath' ist nicht vorhanden."
                exit 96
            }
            Copy-Item -LiteralPath $configPath -Destination $configBackupPath -Force
            Write-Host "Konfiguration gesichert: $configBackupPath" -ForegroundColor Green
            exit 0
        }
        'Swap' {
            foreach ($requiredPath in @($configPath, $configBackupPath)) {
                if (-not (Test-Path -LiteralPath $requiredPath)) {
                    Write-CommandLineError "ConfigAction Swap: '$requiredPath' ist nicht vorhanden."
                    exit 96
                }
            }
            $swapTempPath = $configPath + '.swap'
            Move-Item -LiteralPath $configPath -Destination $swapTempPath -Force
            Move-Item -LiteralPath $configBackupPath -Destination $configPath -Force
            Move-Item -LiteralPath $swapTempPath -Destination $configBackupPath -Force
            Write-Host 'Konfiguration und Sicherung getauscht.' -ForegroundColor Green
            exit 0
        }
    }
}

# ------------------------------------------------------------
# Zeitmessung der Vorabpruefungen: Jeder Abschnitt zwischen Skriptstart
# und TUI-Anzeige wird einzeln erfasst und im Log unter
# '--- Vorabpruefungszeiten ---' ausgegeben. So laesst sich erkennen,
# welcher Check die Zeit bis zum TUI bestimmt.
# ------------------------------------------------------------
$preflightTimings = New-Object System.Collections.Generic.List[object]

function Add-PreflightTiming {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][double]$Milliseconds
    )

    $value = [math]::Round([math]::Max(0.0, $Milliseconds), 1)
    $preflightTimings.Add([pscustomobject]@{
            Name = $Name
            Milliseconds = $value
        }) | Out-Null
    Write-Verbose ("Vorabpruefung {0}: {1} ms" -f $Name, $value.ToString('0.0', [Globalization.CultureInfo]::InvariantCulture))
}

function Get-PreflightTimingLine {
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($timing in $preflightTimings) {
        $lines.Add(("Vorabpruefung {0}: {1} ms" -f $timing.Name, ([double]$timing.Milliseconds).ToString('0.0', [Globalization.CultureInfo]::InvariantCulture))) | Out-Null
    }
    return $lines.ToArray()
}

if (Get-Variable -Name deployPreludeMilliseconds -ErrorAction SilentlyContinue) {
    Add-PreflightTiming -Name 'Bundle-Vorlauf' -Milliseconds ([double]$deployPreludeMilliseconds)
}

# ------------------------------------------------------------
# Parallele Vorabchecks: WSL- und Remote-Linux-Pruefung starten in eigenen
# Runspaces, damit ihre Wartezeiten (wsl.exe/ssh.exe) gemeinsam mit dem
# Modulimport und den lokalen Checks ablaufen. Interaktive Passwortabfragen
# bleiben im Hauptthread: die Worker laufen mit -NoPasswordPrompt; meldet ein
# Worker fehlendes Passwort, holt der Hauptthread die Abfrage nach.
# ------------------------------------------------------------
$preflightWorkers = @{}

function Invoke-PreflightWorker {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $true)][ValidateSet('Wsl', 'RemoteLinux')][string]$CheckType,
        [hashtable]$Parameters = @{}
    )

    $runspace = [runspacefactory]::CreateRunspace()
    $runspace.Open()
    $powerShell = [powershell]::Create()
    $powerShell.Runspace = $runspace
    $workerScript = {
        param($ModuleRootPath, $Type, $CheckArguments)

        # Nur die fuer den jeweiligen Check noetigen Moduldateien laden: ein
        # voller Modulimport in jedem Runspace wuerde die Parallelisierung
        # teurer machen als die sequenzielle Pruefung.
        $privateFolder = Join-Path $ModuleRootPath 'Private'
        $publicFolder = Join-Path $ModuleRootPath 'Public'
        $script:MaintenanceSecretsFile = if (-not [string]::IsNullOrWhiteSpace($env:WINMAINTENANCE_SECRETS_FILE)) {
            $env:WINMAINTENANCE_SECRETS_FILE
        }
        else {
            Join-Path (Split-Path -Parent $ModuleRootPath) 'WinMaintenance.secrets'
        }
        $script:MaintenanceWatchdogDisabled = $false
        $script:WslSudoPasswordCache = $null
        $script:WslAptDistributionCache = @{}
        $script:RemoteLinuxSudoPasswordCache = @{}
        $script:RemoteLinuxPasswordlessDevices = @{}

        try {
            foreach ($name in @('ConvertFrom-MaintenanceSecretsText', 'Get-MaintenanceSecret', 'ConvertTo-MaintenanceLogText',
                    'ConvertFrom-EscapedUnicodeText', 'Get-NativeCommandOutput')) {
                . (Join-Path $privateFolder ($name + '.ps1'))
            }
            if ($Type -eq 'Wsl') {
                foreach ($name in @('Get-WslDistribution', 'Test-WslAptDistribution', 'Test-WslSudoPassword',
                        'Test-WslAptAndSudoPassword')) {
                    . (Join-Path $privateFolder ($name + '.ps1'))
                }
                . (Join-Path $publicFolder 'Confirm-WslSudoCredential.ps1')
            }
            elseif ($Type -eq 'RemoteLinux') {
                foreach ($name in @('Get-RemoteLinuxDeviceDefinition', 'ConvertTo-ProcessArgumentString',
                        'Test-MaintenanceWatchdogDisabled', 'Invoke-RemoteLinuxSshProcess', 'Invoke-RemoteLinuxSshScript',
                        'Test-RemoteLinuxSudoAccess')) {
                    . (Join-Path $privateFolder ($name + '.ps1'))
                }
                . (Join-Path $publicFolder 'Confirm-RemoteLinuxSudoCredential.ps1')
            }

            $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
            $result = $null
            if ($Type -eq 'Wsl') {
                $result = Confirm-WslSudoCredential @CheckArguments
            }
            elseif ($Type -eq 'RemoteLinux') {
                $result = Confirm-RemoteLinuxSudoCredential @CheckArguments
            }
            $stopwatch.Stop()
            [pscustomobject]@{ Result = $result; Milliseconds = $stopwatch.Elapsed.TotalMilliseconds; Error = '' }
        }
        catch {
            [pscustomobject]@{ Result = $null; Milliseconds = 0.0; Error = $_.Exception.Message }
        }
    }
    $workerModuleRoot = Split-Path -Parent $moduleManifest
    $null = $powerShell.AddScript($workerScript)
    $null = $powerShell.AddArgument($workerModuleRoot)
    $null = $powerShell.AddArgument($CheckType)
    $null = $powerShell.AddArgument($Parameters)
    $asyncResult = $powerShell.BeginInvoke()
    return [pscustomobject]@{
        Key = $Key
        PowerShell = $powerShell
        AsyncResult = $asyncResult
        Runspace = $runspace
    }
}

function Complete-PreflightWorker {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Worker
    )

    $output = @()
    $workerError = ''
    try {
        $output = @($Worker.PowerShell.EndInvoke($Worker.AsyncResult))
    }
    catch {
        $workerError = $_.Exception.Message
    }
    finally {
        try { $Worker.PowerShell.Dispose() } catch { Write-Verbose "Preflight-Worker nicht freigebbar: $($_.Exception.Message)" }
        try { $Worker.Runspace.Close() } catch { Write-Verbose "Preflight-Runspace nicht schliessbar: $($_.Exception.Message)" }
        try { $Worker.Runspace.Dispose() } catch { Write-Verbose "Preflight-Runspace nicht freigebbar: $($_.Exception.Message)" }
    }

    $item = $null
    for ($index = $output.Count - 1; $index -ge 0; $index--) {
        $candidate = $output[$index]
        if ($null -ne $candidate -and $null -ne $candidate.PSObject.Properties['Result'] -and
            $null -ne $candidate.PSObject.Properties['Milliseconds']) {
            $item = $candidate
            break
        }
    }
    if ($null -eq $item) {
        if ([string]::IsNullOrWhiteSpace($workerError)) {
            $workerError = 'Vorabpruefung lieferte kein Ergebnis.'
        }
        return [pscustomobject]@{ Result = $null; Milliseconds = 0.0; Error = $workerError }
    }
    return [pscustomobject]@{
        Result = $item.Result
        Milliseconds = [double]$item.Milliseconds
        Error = [string]$item.Error
    }
}

function Initialize-PreflightWorker {
    [CmdletBinding()]
    param()

    if (-not $SkipWslUpdate -and $env:WINMAINTENANCE_TEST_NO_WSL -ne '1' -and
        -not $preflightWorkers.ContainsKey('Wsl')) {
        $preflightWorkers['Wsl'] = Invoke-PreflightWorker -Key 'Wsl' -CheckType 'Wsl' -Parameters @{ NoPasswordPrompt = $true }
    }
    if (-not $SkipRemoteLinuxUpdate -and $env:WINMAINTENANCE_TEST_NO_REMOTE -ne '1' -and
        $null -ne (Get-Command -Name 'ssh.exe' -CommandType Application -ErrorAction SilentlyContinue)) {
        foreach ($preflightDeviceId in @('RPi3', 'RPi5')) {
            $key = 'Remote:' + $preflightDeviceId
            if (-not $preflightWorkers.ContainsKey($key)) {
                $preflightWorkers[$key] = Invoke-PreflightWorker -Key $key -CheckType 'RemoteLinux' -Parameters @{
                    DeviceId = $preflightDeviceId
                    NoPasswordPrompt = $true
                }
            }
        }
    }
}

$preflightHostEligible = $false
if ($PSCmdlet.ParameterSetName -ne 'ServicingCheck' -and $env:WINMAINTENANCE_TEST_BUNDLE_SMOKE -ne '1') {
    try {
        $earlyElevated = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        $preflightHostEligible = $earlyElevated -or $SkipElevation.IsPresent
        if (-not $preflightHostEligible) {
            $preflightHostEligible = $env:WINMAINTENANCE_TEST_NO_ELEVATION -eq '1'
        }
        if (-not $preflightHostEligible) {
            $preflightHostEligible = $env:WINMAINTENANCE_TEST_CONTEXT -eq 'Current'
        }
        if (-not $preflightHostEligible) {
            $preflightHostEligible = $env:WINMAINTENANCE_TEST_MODE -eq '1'
        }
    }
    catch {
        $preflightHostEligible = $false
    }
}
if ($preflightHostEligible) {
    Initialize-PreflightWorker
}

# ------------------------------------------------------------
# Modul laden (vor der Rechtepruefung, damit die Engine-Erkennung
# und die Modul-Hilfsfunktionen verfuegbar sind)
# ------------------------------------------------------------
$moduleImportStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
Import-Module $moduleManifest -Force
$maintenanceModule = Get-Module -Name 'WinMaintenance'

# Modulpfad auf den Standard der laufenden Engine zuruecksetzen. Wird das
# Skript aus einer fremden Engine gestartet (etwa 5.1 aus einer 7er-Shell),
# erbt es deren PSModulePath; Microsoft.PowerShell.Security laesst sich dann
# mit doppelten Typdaten nicht laden (Lauf 14.12.2026).
try {
    $currentEngineModulePath = & $maintenanceModule { Get-MaintenanceEngineModulePath }
    if (-not [string]::IsNullOrWhiteSpace($currentEngineModulePath)) {
        $env:PSModulePath = $currentEngineModulePath
    }
}
catch {
    Write-Verbose "PSModulePath nicht normalisierbar: $($_.Exception.Message)"
}
$moduleImportStopwatch.Stop()
Add-PreflightTiming -Name 'Modulimport' -Milliseconds $moduleImportStopwatch.Elapsed.TotalMilliseconds

# -TestServicing: ausschliesslich die Servicing-Erkennung, ohne TUI, Logdatei,
# EventLog, Diagnose oder Dateisystemaenderung. Exit 0 = frei, 91 = Sperre,
# 90 = Pruefung nicht moeglich.
if ($PSCmdlet.ParameterSetName -eq 'ServicingCheck') {
    $servicingCheckState = $null
    try {
        $servicingCheckState = & $maintenanceModule {
            param($WindowMinutes)
            Get-ServicingState -ActivityWindowMinutes $WindowMinutes
        } $ActivityWindowMinutes

        # Testhaken wie im regulaeren Lauf: erzwingt den aktiven oder inaktiven
        # Fall, ohne Prozesse oder Registrierung zu lesen.
        if ($env:WINMAINTENANCE_TEST_SERVICING_ACTIVE -eq '1') {
            $servicingCheckState = [pscustomobject]@{
                Active = $true
                Reasons = @('Testkontext: Servicing aktiv')
                Details = @('WINMAINTENANCE_TEST_SERVICING_ACTIVE=1')
                Warnings = @()
                Processes = @()
                ActivityWindowMinutes = $ActivityWindowMinutes
                DismLogLastWrite = $null
                CbsLogLastWrite = $null
            }
        }
        elseif ($env:WINMAINTENANCE_TEST_SERVICING_IDLE -eq '1') {
            $servicingCheckState = [pscustomobject]@{
                Active = $false
                Reasons = @()
                Details = @()
                Warnings = @()
                Processes = @()
                ActivityWindowMinutes = $ActivityWindowMinutes
                DismLogLastWrite = $null
                CbsLogLastWrite = $null
            }
        }
    }
    catch {
        if ($Json) {
            [pscustomobject]@{ Active = $false; Error = $_.Exception.Message } | ConvertTo-Json -Depth 4
        }
        else {
            Write-Output "Servicing-Pruefung nicht moeglich: $($_.Exception.Message)"
        }
        exit 90
    }

    if ($Json) {
        $servicingCheckState | ConvertTo-Json -Depth 6
    }
    else {
        $statusText = if ($servicingCheckState.Active) { 'aktiv' } else { 'inaktiv' }
        Write-Output "Servicing-Pruefung (Fenster $ActivityWindowMinutes min): $statusText"
        foreach ($reasonText in @($servicingCheckState.Reasons)) {
            Write-Output "Sperre: $reasonText"
        }
        foreach ($warningText in @($servicingCheckState.Warnings)) {
            Write-Output "Hinweis: $warningText"
        }
        if (-not $servicingCheckState.Active -and @($servicingCheckState.Warnings).Count -eq 0) {
            Write-Output 'Keine Servicing-Aktivitaet erkannt.'
        }
    }

    if ($servicingCheckState.Active) { exit 91 }
    exit 0
}

# Testhaken: Bundle-Smoke-Test nach Extraktion und Modulimport beenden.
if ($env:WINMAINTENANCE_TEST_BUNDLE_SMOKE -eq '1') {
    $bundleTui = Join-Path $PSScriptRoot '.module\TUI\TUI.ps1'
    if (-not (Test-Path -LiteralPath $bundleTui)) { exit 1 }
    exit 0
}

# Parameter fuer einen UAC-Neustart unveraendert weitergeben.
$forwardedParameterNames = @(
    'UseSavedConfig', 'AllSteps', 'IncludeAllOptions', 'SkipElevation',
    'SkipWslUpdate', 'SkipRemoteLinuxUpdate', 'NoPasswordPrompt', 'DisableWatchdog', 'ConfigAction'
)
$relaunchArgumentList = @()
foreach ($parameterName in $forwardedParameterNames) {
    if (-not $PSBoundParameters.ContainsKey($parameterName)) { continue }
    $parameterValue = $PSBoundParameters[$parameterName]
    if ($parameterValue -is [System.Management.Automation.SwitchParameter]) {
        if ($parameterValue.IsPresent) { $relaunchArgumentList += "-$parameterName" }
        continue
    }
    $parameterText = [string]$parameterValue
    if ($parameterText -match '[\s"]') {
        $parameterText = '"' + ($parameterText -replace '"', '\"') + '"'
    }
    $relaunchArgumentList += "-$parameterName $parameterText"
}
$relaunchArguments = if ($relaunchArgumentList.Count -gt 0) { ' ' + ($relaunchArgumentList -join ' ') } else { '' }

# Ergebnisse der Vorabpruefungen sammeln. Sie entstehen vor dem TUI und werden
# zu Beginn des eigentlichen Laufs in die Logdatei nachgetragen; so steht dort
# auch, was vor dem Start bereits geprueft wurde.
$preflightMessages = New-Object System.Collections.Generic.List[string]

# Gestufte Abbruchlogik (Taste c / Strg+C) fuer den laufenden Durchlauf.
. (Join-Path $PSScriptRoot '..\TUI\TUI.Abort.ps1')

# Rechtekontext frueh bestimmen: Der Hinweis zum letzten Lauf erscheint nur
# im Prozess, der die Wartung wirklich ausfuehrt (nicht vor dem UAC-Neustart).
$isElevated = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
# -SkipElevation erzwingt den eingeschraenkten Modus ohne UAC-Abfrage, auch
# wenn der Prozess bereits erhoeht laeuft.
$restrictedMode = $SkipElevation.IsPresent
if ($restrictedMode) {
    Write-Host 'Eingeschraenkter Benutzermodus erzwungen (-SkipElevation); erhoehte Schritte bleiben aus.' -ForegroundColor Yellow
}

# Urspruenglicher Aufrufkontext. Beim Selbst-Neustart per UAC wird der Wert
# als interner Parameter weitergereicht.
# Ohne Uebergabe leitet er sich aus dem effektiven Rechtekontext ab.
$invocationContext = if (-not [string]::IsNullOrWhiteSpace($InvocationContext)) {
    $InvocationContext.Trim().ToLowerInvariant()
}
elseif ($restrictedMode) {
    'restricted'
}
elseif ($isElevated) {
    'elevated'
}
else {
    'unelevated'
}

# ------------------------------------------------------------
# Laufende PowerShell-Engine verwenden: kein Wechsel zwischen den
# Versionen, weder fuer den UAC-Neustart noch fuer Kindprozesse.
# ------------------------------------------------------------
$currentPowerShell = & $maintenanceModule { Get-CurrentPowerShellExecutable }
$powerShellPath = $currentPowerShell.Path

if ($PSVersionTable.PSEdition -eq 'Core') {
    $currentEngineLabel = "PowerShell $($PSVersionTable.PSVersion)"
}
else {
    $currentEngineLabel = "Windows PowerShell $($PSVersionTable.PSVersion)"
}
$preflightMessages.Add("PowerShell-Engine: $currentEngineLabel.") | Out-Null

# ------------------------------------------------------------
# Paralleler Lauf: Vor UAC, WSL-Abfrage und Temp-Verzeichnis pruefen, ob
# bereits eine Vollwartung aktiv ist. Dann erscheint die Warnung sofort,
# das TUI bietet nur Konfigurationsaenderungen (F2) an und ein neuer Lauf
# wird mit Exit-Code 95 abgelehnt.
# ------------------------------------------------------------
$activeTuiScript = Join-Path $PSScriptRoot '..\TUI\TUI.ps1'
$consoleInteractive = $false
if ($PSCmdlet.ParameterSetName -eq 'Interactive' -and
    $env:WINMAINTENANCE_TEST_CONTEXT -ne 'Current' -and
    $Host.Name -eq 'ConsoleHost' -and
    (Test-Path -LiteralPath $activeTuiScript)) {
    try { $consoleInteractive = -not [Console]::IsOutputRedirected } catch { $consoleInteractive = $false }
}
$activeRun = & $maintenanceModule { Get-MaintenanceActiveRun }
if ($null -ne $activeRun) {
    Write-Host $activeRun.Message -ForegroundColor Yellow
    if ($consoleInteractive) {
        $activeTuiArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $activeTuiScript, '-ConfigPath', $configPath,
            '-ActiveRun', '-ActiveRunMessage', $activeRun.Message)
        & $powerShellPath @activeTuiArgs
        exit 0
    }
    Write-Host 'Ein neuer Wartungslauf ist nicht moeglich, solange die Vollwartung aktiv ist.' -ForegroundColor Yellow
    exit 95
}

# ------------------------------------------------------------
# Rechtepruefung: bei Bedarf selbst erhoeht neu starten. Wird die
# UAC-Freigabe verweigert, laeuft die Wartung im eingeschraenkten
# Benutzermodus weiter; die erhoehten Schritte werden deaktiviert.
# ------------------------------------------------------------
if (-not $isElevated -and -not $restrictedMode -and $env:WINMAINTENANCE_TEST_NO_ELEVATION -ne '1') {
    Write-Host "Administratorrechte erforderlich - starte das Skript erhoeht neu (UAC)..." -ForegroundColor Yellow
    try {
        # Der Kontext beschreibt den urspruenglichen Aufruf, nicht den
        # effektiven Rechtekontext des erhoehten Kindprozesses.
        $invocationContext = 'unelevated-uac'
        $elevatedArguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"$relaunchArguments -InvocationContext $invocationContext"
        $elevatedProcess = Start-Process -FilePath $powerShellPath -ArgumentList $elevatedArguments -WorkingDirectory $PSScriptRoot -Verb RunAs -Wait -PassThru -ErrorAction Stop
        if ($null -eq $elevatedProcess) {
            throw 'Der erhoehte Prozess wurde nicht gestartet.'
        }
        exit $elevatedProcess.ExitCode
    }
    catch {
        # UAC-Abbruch (ERROR_CANCELLED 1223) oder Startfehler: kein Abbruch,
        # sondern eingeschraenkter Benutzermodus. Die erhoehten Schritte
        # werden nach dem Laden der Konfiguration deaktiviert.
        # Start-Process verpackt den Abbruch je nach Engine in eine innere
        # Ausnahme; die Modulfunktion prueft die ganze Kette.
        $userCancelled = & $maintenanceModule {
            param($Exception)
            Test-IsUserCancellationException -Exception $Exception
        } $_.Exception

        if ($userCancelled) {
            $reason = 'Die UAC-Abfrage wurde abgebrochen - die Wartung laeuft im eingeschraenkten Benutzermodus ohne UAC-Freigabe.'
            $invocationContext = 'uac-cancelled'
        }
        else {
            $reason = "Die Erhoehung ist fehlgeschlagen: $($_.Exception.Message) - die Wartung laeuft im eingeschraenkten Benutzermodus ohne UAC-Freigabe."
            $invocationContext = 'uac-failed'
        }

        Write-Host $reason -ForegroundColor Yellow
        $restrictedMode = $true
    }
}

# Wurde die Erhoehung abgebrochen oder ist der Prozess eingeschraenkt, laufen
# die Vorabchecks hier statt im fruehen Startpunkt; die Worker werden dann
# spaetestens jetzt gestartet.
if (-not $preflightHostEligible) {
    Initialize-PreflightWorker
}

# Die Lauf-Sperre wird relativ frueh nach der UAC-Erhoehung und vor den
# Vorabpruefungen sowie dem TUI erworben. So erkennt eine zweite Instanz den
# aktiven Lauf bereits vor dem Oeffnen des TUI; das temporaere Arbeits-
# verzeichnis und die Signale entstehen erst unmittelbar vor dem eigentlichen
# Lauf. Eine zweite Instanz im Konfigurationsmodus fasst weder Temp-Dateien
# noch Signale des aktiven Laufs an.
$scriptRunLock = $null
$maintenanceTempRoot = $null

function Invoke-MaintenanceTempRootCleanup {
    [CmdletBinding()]
    param()

    if ($null -ne $scriptRunLock) {
        try {
            & $maintenanceModule {
                param($Lock)
                Exit-MaintenanceRunLock -Lock $Lock
            } $scriptRunLock
        }
        catch {
            Write-Verbose "Lauf-Sperre nicht freigebbar: $($_.Exception.Message)"
        }
        $scriptRunLock = $null
    }

    try {
        $tempRootRemoved = & $maintenanceModule { Remove-MaintenanceTempRoot }
        if (-not $tempRootRemoved -and -not [string]::IsNullOrWhiteSpace($maintenanceTempRoot)) {
            Write-Verbose "Temporaeres Arbeitsverzeichnis konnte nicht vollstaendig entfernt werden: $maintenanceTempRoot"
        }
    }
    catch {
        Write-Verbose "Temporaeres Arbeitsverzeichnis nicht aufraeumbar: $($_.Exception.Message)"
    }
    Remove-Item Env:\WINMAINTENANCE_TEMP_ROOT -ErrorAction SilentlyContinue
}

# Auch bei einem unerwarteten Abbruch mit Fehler das Arbeitsverzeichnis
# aufraeumen; normale und TUI-Abbrueche rufen die Bereinigung ausdruecklich auf.
trap {
    Invoke-MaintenanceTempRootCleanup
    throw
}

# In einem erhoehten Lauf werden Test-Hooks aus der geerbten Umgebung
# entfernt. Nur die Testsuite darf sie mit WINMAINTENANCE_TEST_MODE=1
# behalten (z. B. fuer erhoehte Integrationstests).
if ($isElevated -and $env:WINMAINTENANCE_TEST_MODE -ne '1') {
    $testVariables = @(Get-ChildItem -Path Env: |
            Where-Object { $_.Name -like 'WINMAINTENANCE_TEST_*' } |
            Select-Object -ExpandProperty Name)
    foreach ($testVariable in $testVariables) {
        Remove-Item -LiteralPath ('Env:\' + $testVariable) -ErrorAction SilentlyContinue
    }
    & $maintenanceModule { $script:MaintenanceForceCurrentContext = $false }
}

# Lauf-Sperre atomar erwerben, bevor Vorabpruefungen oder das TUI starten.
# Verliert diese Instanz das Rennen gegen einen parallel gestarteten Lauf,
# erscheint die Warnung; interaktiv bleibt das TUI im Konfigurationsmodus
# offen, sonst endet der Aufruf mit Exit-Code 95.
$runLock = & $maintenanceModule {
    param($Mode)
    Enter-MaintenanceRunLock -Mode $Mode
} 'Vollwartung'
if (-not $runLock.Acquired) {
    $raceActiveRun = $runLock.ActiveRun
    Write-Host $raceActiveRun.Message -ForegroundColor Yellow
    if ($consoleInteractive) {
        $raceTuiArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $activeTuiScript, '-ConfigPath', $configPath,
            '-ActiveRun', '-ActiveRunMessage', $raceActiveRun.Message)
        & $powerShellPath @raceTuiArgs
        exit 0
    }
    Write-Host 'Ein neuer Wartungslauf ist nicht moeglich, solange die Vollwartung aktiv ist.' -ForegroundColor Yellow
    exit 95
}
$scriptRunLock = $runLock

# Rechtekontext fuer die Vorabpruefung festhalten. Die ausfuehrliche Meldung
# mit den nicht verfuegbaren Schritten folgt weiter unten (EventID 2010).
$invocationText = & $maintenanceModule {
    param($Context, $Elevated, $Restricted)
    Format-MaintenanceInvocationContext -Context $Context -Elevated $Elevated -Restricted $Restricted
} $invocationContext $isElevated $restrictedMode
$elevationBase = if ($isElevated) {
    'Rechtekontext: erhoeht.'
}
elseif ($restrictedMode) {
    'Rechtekontext: eingeschraenkt (ohne UAC).'
}
else {
    'Rechtekontext: nicht erhoeht.'
}
$elevationSummary = "$elevationBase Aufruf: $invocationText."
$preflightMessages.Add($elevationSummary) | Out-Null

# Hinweis zum letzten Lauf: erscheint im ausfuehrenden Prozess (erhoeht,
# eingeschraenkt oder im Testkontext), nicht vor einem UAC-Neustart.
if ($isElevated -or $restrictedMode -or $env:WINMAINTENANCE_TEST_NO_ELEVATION -eq '1') {
    $lastRunStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $lastRun = & $maintenanceModule {
        param($Directory)
        Get-LastMaintenanceLogSummary -Directory $Directory
    } $env:USERPROFILE
    $lastRunStopwatch.Stop()
    Add-PreflightTiming -Name 'Letzter Lauf' -Milliseconds $lastRunStopwatch.Elapsed.TotalMilliseconds

    if ($null -ne $lastRun) {
        if ($lastRun.Incomplete -and $lastRun.Damaged) {
            Write-Host "Der letzte Wartungslauf von vor $($lastRun.ElapsedText) war anscheinend nicht erfolgreich, die Logdatei ist stark beschaedigt und unvollstaendig." -ForegroundColor Yellow
            $preflightMessages.Add("Letzter Lauf: vor $($lastRun.ElapsedText), unvollstaendig und stark beschaedigt (vermutlich abgebrochen).") | Out-Null
        }
        elseif ($lastRun.Incomplete) {
            Write-Host "Der letzte Wartungslauf von vor $($lastRun.ElapsedText) wurde mit dem Error-Code 19 beendet (Logdatei unvollstaendig, Lauf vermutlich abgebrochen)." -ForegroundColor Yellow
            $preflightMessages.Add("Letzter Lauf: vor $($lastRun.ElapsedText), Error-Code 19 (Logdatei unvollstaendig, vermutlich abgebrochen).") | Out-Null
        }
        elseif ($lastRun.ExitCode -eq 0) {
            Write-Host "Der letzte Wartungslauf von vor $($lastRun.ElapsedText) wurde mit dem Error-Code 0 erfolgreich abgeschlossen." -ForegroundColor Green
            $preflightMessages.Add("Letzter Lauf: vor $($lastRun.ElapsedText), Error-Code 0 (erfolgreich).") | Out-Null
        }
        else {
            Write-Host "Der letzte Wartungslauf von vor $($lastRun.ElapsedText) wurde mit dem Error-Code $($lastRun.ExitCode) abgeschlossen." -ForegroundColor Yellow
            $preflightMessages.Add("Letzter Lauf: vor $($lastRun.ElapsedText), Error-Code $($lastRun.ExitCode).") | Out-Null
        }
    }
}

Write-Host "PowerShell-Engine: $currentEngineLabel" -ForegroundColor Gray

# Kein Engine-Wechsel: Die beim Aufruf verwendete PowerShell-Version bleibt
# fuer den gesamten Lauf erhalten, auch im eingeschraenkten Modus. Der
# UAC-Neustart oben nutzt denselben Pfad.

# ------------------------------------------------------------
# Neustart-Status einmal vor TUI und Lauf ermitteln. Exit-Code 1618 bedeutet
# "ein anderer Installationsvorgang laeuft" und ist kein Neustart-Signal;
# echte Neustart-Codes sind 3010/1641 und die Registry-Marker. Das Ergebnis
# geht an das TUI (Hinweiszeile) und in Log und EventLog des Laufs.
# ------------------------------------------------------------
$pendingRebootState = [pscustomobject]@{ Pending = $false; Reasons = @(); Details = @() }
$pendingRebootStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
try {
    $pendingRebootState = & $maintenanceModule { Test-PendingReboot }
}
catch {
    Write-Verbose "Neustart-Status nicht ermittelbar: $($_.Exception.Message)"
}
$pendingRebootStopwatch.Stop()
Add-PreflightTiming -Name 'Neustart-Status' -Milliseconds $pendingRebootStopwatch.Elapsed.TotalMilliseconds

# ------------------------------------------------------------
# Servicing-Status einmal vor TUI und Lauf ermitteln. Ein reiner
# Neustart-Marker blockiert SFC/DISM nicht; laeuft aber eine CBS-Transaktion,
# warten beide auf dieselbe Sperre und enden im Watchdog. In diesem Fall
# werden SFC, DISM und der zweite SFC-Durchlauf fuer diesen Lauf deaktiviert.
# Die gespeicherte TUI-Auswahl bleibt unveraendert und gilt beim naechsten
# Lauf wieder.
# ------------------------------------------------------------
$servicingState = [pscustomobject]@{ Active = $false; Reasons = @(); Details = @(); Warnings = @(); Processes = @() }
$servicingStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
try {
    $servicingState = & $maintenanceModule { Get-ServicingState }
}
catch {
    Write-Verbose "Servicing-Status nicht ermittelbar: $($_.Exception.Message)"
}
$servicingStopwatch.Stop()
Add-PreflightTiming -Name 'Servicing-Status' -Milliseconds $servicingStopwatch.Elapsed.TotalMilliseconds

# Testhaken: Im Integrationstest (Current-Kontext) wird der echte Rechner
# nicht bewertet, damit ein zufaellig laufender TiWorker die Schrittfolge
# nicht veraendert. Mit WINMAINTENANCE_TEST_SERVICING_ACTIVE=1 laesst sich
# der aktive Servicing-Fall erzwingen.
if ($env:WINMAINTENANCE_TEST_SERVICING_ACTIVE -eq '1') {
    $servicingState = [pscustomobject]@{
        Active = $true
        Reasons = @('Testkontext: Servicing aktiv')
        Details = @('WINMAINTENANCE_TEST_SERVICING_ACTIVE=1')
        Warnings = @()
        Processes = @()
    }
}
elseif ($env:WINMAINTENANCE_TEST_SERVICING_IDLE -eq '1' -or
    ($env:WINMAINTENANCE_TEST_CONTEXT -eq 'Current' -and $env:WINMAINTENANCE_TEST_SERVICING_ACTIVE -ne '1')) {
    $servicingState = [pscustomobject]@{ Active = $false; Reasons = @(); Details = @(); Warnings = @(); Processes = @() }
}

if ($pendingRebootState.Pending) {
    $preflightMessages.Add("Neustart: ausstehend ($($pendingRebootState.Reasons -join ', ')).") | Out-Null
    foreach ($pendingDetail in @($pendingRebootState.Details)) {
        $preflightMessages.Add("  - $pendingDetail") | Out-Null
    }
}
else {
    $preflightMessages.Add('Neustart: nicht ausstehend.') | Out-Null
}

if ($servicingState.Active) {
    $preflightMessages.Add("Windows-Servicing: aktiv ($($servicingState.Reasons -join '; ')) SFC ScanNow, DISM RestoreHealth, der zweite SFC-Durchlauf und die DISM WinSxS-Bereinigung sind fuer diesen Lauf deaktiviert.") | Out-Null
    foreach ($servicingDetail in @($servicingState.Details)) {
        $preflightMessages.Add("  - $servicingDetail") | Out-Null
    }
}
else {
    $preflightMessages.Add('Windows-Servicing: inaktiv.') | Out-Null
    if (@($servicingState.Warnings).Count -gt 0) {
        $preflightMessages.Add("Windows-Servicing-Hinweis: $($servicingState.Warnings -join '; ')") | Out-Null
    }
}

# ------------------------------------------------------------
# MiKTeX-Setup einmal vor TUI und Rechtepruefung ermitteln. Ein
# Benutzer-Setup laeuft ohne Administratorrechte, ein Shared-Setup nicht.
# Das Ergebnis steuert die TUI-Verfuegbarkeit und die Deaktivierung im
# eingeschraenkten Modus.
# ------------------------------------------------------------
$mikTexSetup = 'Unknown'
$mikTexStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
try {
    $mikTexSetup = & $maintenanceModule {
        $command = Get-MikTexCommand
        if ($null -eq $command) {
            return 'NotInstalled'
        }
        if (Test-MikTexSharedSetup -MikTexCommand $command) {
            return 'Shared'
        }
        return 'User'
    }
}
catch {
    Write-Verbose "MiKTeX-Setup nicht ermittelbar: $($_.Exception.Message)"
    $mikTexSetup = 'Unknown'
}
$mikTexStopwatch.Stop()
Add-PreflightTiming -Name 'MiKTeX-Setup' -Milliseconds $mikTexStopwatch.Elapsed.TotalMilliseconds

switch ($mikTexSetup) {
    'User' { $mikTexPreflightText = 'MiKTeX: Benutzer-Setup erkannt - Update ohne UAC moeglich.' }
    'Shared' { $mikTexPreflightText = 'MiKTeX: Shared-Setup erkannt - Update benoetigt UAC.' }
    'NotInstalled' { $mikTexPreflightText = 'MiKTeX: nicht installiert.' }
    default { $mikTexPreflightText = 'MiKTeX: Setup nicht ermittelbar - konservativ Shared/UAC.' }
}
$preflightMessages.Add($mikTexPreflightText) | Out-Null

# ------------------------------------------------------------
# Hilfsfunktionen: private Modulfunktionen aus dem Skript aufrufen
# (private Funktionen sind nicht exportiert und nur ueber das Modul
# erreichbar)
# ------------------------------------------------------------
function Write-MaintenanceStepEvent {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [int]$EventID = 1000,
        [System.Diagnostics.EventLogEntryType]$Type = [System.Diagnostics.EventLogEntryType]::Information
    )
    & $maintenanceModule {
        param($Message, $EventId, $EventType)
        Write-MaintenanceEvent -Message $Message -EventID $EventId -Type $EventType
    } $Message $EventID $Type
}

# EventID eines Schritts berechnen (die Berechnung liegt im Modul).
function Get-StepEventId {
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)][int]$StepId,
        [Parameter(Mandatory = $true)][string]$Kind
    )
    & $maintenanceModule {
        param($StepId, $EventKind)
        Get-MaintenanceStepEventId -StepId $StepId -Kind $EventKind
    } $StepId $Kind
}

function Write-MaintenanceStepLog {
    [CmdletBinding()]
    param(
        [Parameter(ValueFromPipeline = $true)]$InputObject,
        [string]$LogPath,
        [switch]$CollapseConsecutiveDuplicates
    )
    process {
        & $maintenanceModule {
            param($InputObject, $LogPath, $CollapseDuplicates)
            $InputObject | Write-MaintenanceLogOutput -LogPath $LogPath -CollapseConsecutiveDuplicates:$CollapseDuplicates | Out-Null
        } $InputObject $LogPath $CollapseConsecutiveDuplicates.IsPresent
    }
}

function Write-MaintenanceStepResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][ValidateSet('erledigt', 'uebersprungen', 'abgebrochen', 'gescheitert')][string]$Status,
        [string]$Reason,
        [double]$ElapsedSeconds = -1
    )
    & $maintenanceModule {
        param($Name, $Status, $Reason, $ElapsedSeconds)
        if ($ElapsedSeconds -ge 0) {
            Write-MaintenanceStepOutcome -Name $Name -Status $Status -Reason $Reason -ElapsedSeconds $ElapsedSeconds
        }
        else {
            Write-MaintenanceStepOutcome -Name $Name -Status $Status -Reason $Reason
        }
    } $Name $Status $Reason $ElapsedSeconds
}

# ------------------------------------------------------------
# WSL-sudo-Passwort frueh pruefen (UAC ist bereits bestaetigt).
# -SkipWslUpdate prueft und fragt nichts ab. Mit einem beliebigen Parameter
# ausser -SkipElevation gibt es hoechstens eine Abfrage; scheitert sie, wird der
# Schritt gesperrt, statt im TUI ein zweites Mal zu fragen.
# ------------------------------------------------------------
$wslPasswordRequired = $false
$wslUnavailable = $false
$wslBlockedReason = ''
$wslCredential = $null
$wslCredentialError = ''
$wslElapsedMs = 0.0
if ($SkipWslUpdate) {
    $wslBlockedReason = 'Ubuntu-Update per -SkipWslUpdate deaktiviert.'
    Write-Host $wslBlockedReason -ForegroundColor Yellow
}
else {
    $wslOutcome = $null
    if ($preflightWorkers.ContainsKey('Wsl')) {
        $wslOutcome = Complete-PreflightWorker -Worker $preflightWorkers['Wsl']
        $preflightWorkers.Remove('Wsl')
    }
    else {
        $directWslStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $wslCredential = Confirm-WslSudoCredential -NoPasswordPrompt:$NoPasswordPrompt
            $directWslStopwatch.Stop()
            $wslOutcome = [pscustomobject]@{ Result = $wslCredential; Milliseconds = $directWslStopwatch.Elapsed.TotalMilliseconds; Error = '' }
        }
        catch {
            $directWslStopwatch.Stop()
            $wslOutcome = [pscustomobject]@{ Result = $null; Milliseconds = $directWslStopwatch.Elapsed.TotalMilliseconds; Error = $_.Exception.Message }
        }
    }
    $wslElapsedMs = [double]$wslOutcome.Milliseconds

    # Der Worker prueft ohne Abfrage. Im interaktiven Modus holt der
    # Hauptthread die Passwortabfrage nach, wenn sie noetig ist.
    if ([string]::IsNullOrWhiteSpace($wslOutcome.Error) -and $null -ne $wslOutcome.Result -and
        $wslOutcome.Result.Source -eq 'NoPasswordPrompt' -and -not $NoPasswordPrompt) {
        $wslPromptStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $wslOutcome.Result = Confirm-WslSudoCredential
        }
        catch {
            $wslOutcome.Error = $_.Exception.Message
        }
        finally {
            $wslPromptStopwatch.Stop()
            $wslElapsedMs += $wslPromptStopwatch.Elapsed.TotalMilliseconds
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($wslOutcome.Error)) {
        $wslCredentialError = $wslOutcome.Error
        if ($wslCredentialError -match 'Microsoft\.PowerShell\.Security|konnte aber nicht geladen werden') {
            # Modul ladbar erst nach der PSModulePath-Normalisierung; ein
            # TUI-Versuch wuerde denselben Fehler erneut ausloesen.
            $wslBlockedReason = "Ubuntu-Update deaktiviert: PowerShell-Modul nicht ladbar ($wslCredentialError)."
            $wslPasswordRequired = $false
        }
        elseif ($parameterMode) {
            $wslBlockedReason = "Ubuntu-Update deaktiviert: Passwortpruefung nicht moeglich ($wslCredentialError)."
        }
        else {
            $wslPasswordRequired = $true
        }
        Write-Host "WSL-sudo-Passwort konnte nicht geprueft werden: $wslCredentialError" -ForegroundColor Yellow
    }
    else {
        $wslCredential = $wslOutcome.Result
        if ($null -ne $wslCredential -and $wslCredential.Success -and $wslCredential.Source -eq 'Stored') {
            # Der Worker hat das gespeicherte Passwort in seinem eigenen
            # Modulzustand geprueft; fuer den spaeteren Schritt im Hauptprozess
            # denselben Cache ohne erneuten WSL-Aufruf fuellen.
            & $maintenanceModule {
                param($Distribution)
                $script:WslAptDistributionCache[$Distribution] = $true
                $stored = Get-MaintenanceSecret -SecretsFile $script:MaintenanceSecretsFile -Name 'wsl'
                if ($null -ne $stored) {
                    $script:WslSudoPasswordCache = $stored
                    $script:WslSudoCredentialDistribution = $Distribution
                }
            } $wslCredential.Distribution
        }
        if ($wslCredential.Success) {
            Write-Host "WSL-sudo-Passwort: $($wslCredential.Message)" -ForegroundColor Green
        }
        elseif ($wslCredential.Source -in @('Unavailable', 'NoApt')) {
            $wslUnavailable = $true
            $wslBlockedReason = 'WSL mit einem apt-gesteuerten Unix ist nicht verfuegbar.'
            Write-Host $wslBlockedReason -ForegroundColor Yellow
        }
        elseif ($parameterMode) {
            $wslBlockedReason = "Ubuntu-Update deaktiviert: $($wslCredential.Message)"
            Write-Host $wslBlockedReason -ForegroundColor Yellow
        }
        else {
            $wslPasswordRequired = $true
            Write-Host "WSL-sudo-Passwort: $($wslCredential.Message) WSL wird in Linux-Systeme deaktiviert." -ForegroundColor Yellow
        }
    }
}
Add-PreflightTiming -Name 'WSL-sudo-Pruefung' -Milliseconds $wslElapsedMs

if ($SkipWslUpdate) {
    $wslPreflightText = 'WSL-sudo-Pruefung: per -SkipWslUpdate uebersprungen.'
}
elseif ($null -ne $wslCredential -and $wslCredential.Success) {
    $wslPreflightText = "WSL-sudo-Pruefung: $($wslCredential.Message)"
}
elseif ($wslUnavailable) {
    $wslPreflightText = "WSL-sudo-Pruefung: nicht verfuegbar ($wslBlockedReason)."
}
elseif ($wslPasswordRequired) {
    if ([string]::IsNullOrWhiteSpace($wslCredentialError)) {
        $wslPreflightText = 'WSL-sudo-Pruefung: Passwort erforderlich; Abfrage erfolgt im TUI.'
    }
    else {
        $wslPreflightText = "WSL-sudo-Pruefung fehlgeschlagen: $wslCredentialError; Abfrage erfolgt im TUI."
    }
}
elseif ($null -ne $wslCredential) {
    $wslPreflightText = "WSL-sudo-Pruefung: $($wslCredential.Message)"
}
else {
    $wslPreflightText = 'WSL-sudo-Pruefung: nicht moeglich.'
}
if (-not [string]::IsNullOrWhiteSpace($wslBlockedReason) -and -not $wslUnavailable -and -not $wslPasswordRequired) {
    $wslPreflightText += " Schritt deaktiviert: $wslBlockedReason"
}
$preflightMessages.Add($wslPreflightText) | Out-Null

# ------------------------------------------------------------
# Remote-Linux-Geraete frueh pruefen (SSH-Key und sudo-Zugang).
# Erreichbare Geraete werden ohne Passwort (NOPASSWD), mit gespeichertem
# DPAPI-Passwort oder einmalig interaktiv geprueft. Nicht erreichbare
# Geraete erzeugen keine Abfrage und werden im Schritt uebersprungen.
# ------------------------------------------------------------
$remoteLinuxSkipRequested = [bool]$SkipRemoteLinuxUpdate
$remoteLinuxUnavailable = $false
$remoteLinuxBlockedReason = ''
$remoteLinuxPreflightParts = @()
$remoteLinuxStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
if ($remoteLinuxSkipRequested) {
    $remoteLinuxBlockedReason = 'Remote-Linux-Aktualisierung per -SkipRemoteLinuxUpdate deaktiviert.'
} elseif ($env:WINMAINTENANCE_TEST_NO_REMOTE -eq '1') {
    $remoteLinuxUnavailable = $true
    $remoteLinuxBlockedReason = 'Remote-Linux-Pruefung im Testkontext deaktiviert.'
} else {
    $sshClientCommand = Get-Command -Name 'ssh.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $sshClientCommand) {
        $remoteLinuxUnavailable = $true
        $remoteLinuxBlockedReason = 'SSH-Client ssh.exe wurde nicht gefunden.'
    } else {
        foreach ($remoteDeviceId in @('RPi3', 'RPi5')) {
            $remoteKey = 'Remote:' + $remoteDeviceId
            $remoteOutcome = $null
            if ($preflightWorkers.ContainsKey($remoteKey)) {
                $remoteOutcome = Complete-PreflightWorker -Worker $preflightWorkers[$remoteKey]
                $preflightWorkers.Remove($remoteKey)
            }
            else {
                $directRemoteStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
                try {
                    $directRemoteResult = Confirm-RemoteLinuxSudoCredential -DeviceId $remoteDeviceId -NoPasswordPrompt:([bool]$NoPasswordPrompt)
                    $directRemoteStopwatch.Stop()
                    $remoteOutcome = [pscustomobject]@{ Result = $directRemoteResult; Milliseconds = $directRemoteStopwatch.Elapsed.TotalMilliseconds; Error = '' }
                }
                catch {
                    $directRemoteStopwatch.Stop()
                    $remoteOutcome = [pscustomobject]@{ Result = $null; Milliseconds = $directRemoteStopwatch.Elapsed.TotalMilliseconds; Error = $_.Exception.Message }
                }
            }
            $remoteElapsedMs = [double]$remoteOutcome.Milliseconds

            if ([string]::IsNullOrWhiteSpace($remoteOutcome.Error) -and $null -ne $remoteOutcome.Result -and
                $remoteOutcome.Result.Source -eq 'NoPasswordPrompt' -and -not $NoPasswordPrompt) {
                $remotePromptStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
                try {
                    $remoteOutcome.Result = Confirm-RemoteLinuxSudoCredential -DeviceId $remoteDeviceId
                }
                catch {
                    $remoteOutcome.Error = $_.Exception.Message
                }
                finally {
                    $remotePromptStopwatch.Stop()
                    $remoteElapsedMs += $remotePromptStopwatch.Elapsed.TotalMilliseconds
                }
            }

            if (-not [string]::IsNullOrWhiteSpace($remoteOutcome.Error)) {
                $remoteLinuxPreflightParts += "$remoteDeviceId`: Pruefung fehlgeschlagen ($($remoteOutcome.Error))"
                Write-Host "Remote-Linux-Geraet $remoteDeviceId konnte nicht geprueft werden: $($remoteOutcome.Error)" -ForegroundColor Yellow
            }
            else {
                $remoteCredential = $remoteOutcome.Result
                if ($null -ne $remoteCredential) {
                    if ($remoteCredential.Source -in @('Stored', 'Passwordless')) {
                        & $maintenanceModule {
                            param($DeviceId, $Source)
                            $device = Get-RemoteLinuxDeviceDefinition | Where-Object { $_.Id -eq $DeviceId } | Select-Object -First 1
                            if ($null -eq $device) { return }
                            if ($Source -eq 'Passwordless') {
                                $script:RemoteLinuxPasswordlessDevices[$device.Id] = $true
                            }
                            elseif ($Source -eq 'Stored') {
                                $stored = Get-MaintenanceSecret -SecretsFile $script:MaintenanceSecretsFile -Name $device.SecretName
                                if ($null -ne $stored) {
                                    $script:RemoteLinuxSudoPasswordCache[$device.Id] = $stored
                                }
                            }
                        } $remoteDeviceId $remoteCredential.Source
                    }
                    $remoteLinuxPreflightParts += "$($remoteCredential.Device): $($remoteCredential.Message)"
                    if ($remoteCredential.Success) {
                        Write-Host "Remote-Linux $($remoteCredential.Device): $($remoteCredential.Message)" -ForegroundColor Green
                    }
                    else {
                        Write-Host "Remote-Linux $($remoteCredential.Device): $($remoteCredential.Message)" -ForegroundColor Yellow
                    }
                }
            }
            Add-PreflightTiming -Name "Remote-Linux-Pruefung $remoteDeviceId" -Milliseconds $remoteElapsedMs
        }
    }
}
$remoteLinuxStopwatch.Stop()
Add-PreflightTiming -Name 'Remote-Linux-Pruefung' -Milliseconds $remoteLinuxStopwatch.Elapsed.TotalMilliseconds
if ($remoteLinuxPreflightParts.Count -gt 0) {
    $remoteLinuxPreflightText = 'Remote-Linux-Pruefung: ' + ($remoteLinuxPreflightParts -join ' | ')
} elseif ($remoteLinuxSkipRequested) {
    $remoteLinuxPreflightText = 'Remote-Linux-Pruefung: per -SkipRemoteLinuxUpdate uebersprungen.'
} elseif ($remoteLinuxUnavailable) {
    $remoteLinuxPreflightText = "Remote-Linux-Pruefung: nicht verfuegbar ($remoteLinuxBlockedReason)."
} else {
    $remoteLinuxPreflightText = 'Remote-Linux-Pruefung: nicht moeglich.'
}
if (-not [string]::IsNullOrWhiteSpace($remoteLinuxBlockedReason) -and -not $remoteLinuxSkipRequested) {
    $remoteLinuxPreflightText += " Schritt deaktiviert: $remoteLinuxBlockedReason"
}
$preflightMessages.Add($remoteLinuxPreflightText) | Out-Null

# ------------------------------------------------------------
# TUI zur Schrittauswahl (optional, nur interaktiv)
# ------------------------------------------------------------

# Kanonische Schrittfolge und Nummerierung: exakt die TUI-Hauptpunkte in
# ihrer Anzeigereihenfolge (1 bis 18). Exit-Codes, EventID-Bloecke und
# Zaehlungen folgen dieser Reihenfolge.
$script:mainStepOrder = @(
    'Sfc1', 'Choco', 'AdditionalPrograms', 'Bloatware', 'Java', 'MikTex',
    'ArtCraft', 'Games', 'Conda', 'CliTools', 'DiskCleanup',
    'ComponentCleanup', 'LinuxSystems', 'Defrag', 'AvDefinitions',
    'Store', 'WinUpdate', 'UserScripts'
)

# Standardkonfiguration (alle Schritte aktiv, Default-Timeouts)
$script:stepEnabled = @{
    'DiskCleanup' = $true; 'Sfc1' = $true; 'Dism' = $false; 'Sfc2' = $false;
    'Defrag' = $true; 'UserScripts' = $false; 'Choco' = $true; 'AdditionalPrograms' = $true; 'Bloatware' = $true;
    'ComponentCleanup' = $false;
    'MikTex' = $true; 'Java' = $true; 'CliTools' = $true; 'Conda' = $true; 'DevCache' = $true; 'CustomCleanup' = $true;
    'LinuxSystems' = $true; 'AvDefinitions' = $true; 'WinUpdate' = $true; 'Store' = $true;
    'ArtCraft' = $true; 'Games' = $true;
    'VirtualBox' = $true; 'Wsl' = $true; 'RemoteLinux' = $true
}
$script:stepTimeout = @{
    'DiskCleanup' = 11; 'Sfc1' = 6; 'Dism' = 25; 'Sfc2' = 6;
    'Defrag' = 15; 'UserScripts' = 0; 'Choco' = 11; 'AdditionalPrograms' = 30; 'Bloatware' = 0;
    'ComponentCleanup' = 41;
    'MikTex' = 15; 'Java' = 7; 'CliTools' = 8; 'Conda' = 7; 'DevCache' = 2; 'CustomCleanup' = 5;
    'LinuxSystems' = 33; 'AvDefinitions' = 11; 'WinUpdate' = 12; 'Store' = 4;
    'ArtCraft' = 25; 'Games' = 29
}
$script:javaStopProcesses = $false
$script:dismRestoreHealth = $false
$script:storeExternalUpdates = $false
$script:windowsUpdateCacheClear = $false
$script:avSystemScan = $false
$script:spybotScan = $false
$script:spybotUpdate = $true
$script:virtualBoxUpdate = $true
$script:condaAllEnvironments = $true
$script:cleanupTempDirectories = $true
$script:cleanupRecycleBin = $true
$script:cleanupCleanMgr = $true
$script:cleanupOldLogs = $false
$script:cleanupCustomDirectoriesEnabled = $true
$script:cleanupCustomDirectories = @(
    [pscustomobject]@{
        path = '%USERPROFILE%\Documents\temp\'
        emptyOnly = $false
    }
)
$script:additionalProgramsDisabled = @()
$script:userScripts = @(
    [pscustomobject]@{
        name = 'StartMenüCleaner'
        path = '%USERPROFILE%\Documents\QuellCode\OpenCode_default\StartMenüCleaner\Skripte\startmenu.ps1'
        admin = $true
        enabled = $true
        parameters = '-Repair -Backup'
    }
)
$script:sfcSecondPass = 'auto'
$script:devCache = 'auto'
$script:miktexPackageDatabase = $true
$script:miktexPackages = $true
$script:miktexFndb = $true
$script:lyxUpdate = $true
$script:gameSteam = $true
$script:gameUbisoft = $true
$script:gameEpic = $true
$script:gameKnossos = $true
$script:gameMetaHorizon = $true
$script:gameSideQuest = $true
$script:gameRaiPal = $true
$script:cliOpencode = $true
$script:cliOpencodePlugins = $true
$script:cliOpenspec = $true
$script:cliLlmfit = $true
$script:cliPi = $true
$script:cliPiExtensions = $true
$script:cliPester = $true
$script:cliPSScriptAnalyzer = $true
$script:cliJDownloader = $true
$script:cliBleachBit = $true
$script:cliOcct = $true
$script:cliReaAgents = $true
$script:defenderSignatures = $true
$script:defenderQuickScan = $true
$script:remoteLinuxRPi3 = $true
$script:remoteLinuxRPi5 = $true
$script:remoteLinuxReboot = $false
$script:remoteLinuxRebootForce = $false
$script:bloatwareOptionMap = [ordered]@{
    bloatwareNvidiaApp = 'NVIDIA App'
    bloatwareNvidiaHdAudio = 'NVIDIA HD-Audiotreiber'
    bloatwareGameBar = 'Game Bar'
    bloatwareXbox = 'Xbox'
    bloatwareXboxService = 'Xbox-Service'
    bloatwareEdgeGameBar = 'Microsoft Edge fuer Game Bar'
    bloatwareJavaAutoUpdater = 'Java Auto Updater (jusched)'
    bloatwareJackettService = 'JackettService'
    bloatwareM365Companions = 'Microsoft 365 Companions'
    bloatwareCortana = 'Cortana'
    bloatwareTeamsClassic = 'Teams (classic)'
    bloatwareTeamsMachineWide = 'Teams Machine-Wide Installer'
    bloatwareWsa = 'Windows Subsystem for Android'
    bloatwareAmazonAppstore = 'Amazon Appstore'
    bloatwareSkype = 'Skype'
    bloatwareXboxConsoleCompanion = 'Xbox Console Companion'
    bloatwareWordPad = 'WordPad'
    bloatwarePowerShell2 = 'Windows PowerShell 2.0'
}
foreach ($bloatFlag in $script:bloatwareOptionMap.Keys) {
    Set-Variable -Scope Script -Name $bloatFlag -Value $true
}
$script:booleanOptionMap = [ordered]@{
    javaStopProcesses = 'javaStopProcesses'
    dismRestoreHealth = 'dismRestoreHealth'
    storeExternalUpdates = 'storeExternalUpdates'
    windowsUpdateCacheClear = 'windowsUpdateCacheClear'
    avSystemScan = 'avSystemScan'
    spybotScan = 'spybotScan'
    spybotUpdate = 'spybotUpdate'
    condaAllEnvironments = 'condaAllEnvironments'
    cleanupTempDirectories = 'cleanupTempDirectories'
    cleanupRecycleBin = 'cleanupRecycleBin'
    cleanupCleanMgr = 'cleanupCleanMgr'
    cleanupOldLogs = 'cleanupOldLogs'
    cleanupCustomDirectoriesEnabled = 'cleanupCustomDirectoriesEnabled'
    miktexPackageDatabase = 'miktexPackageDatabase'
    miktexPackages = 'miktexPackages'
    miktexFndb = 'miktexFndb'
    lyxUpdate = 'lyxUpdate'
    gameSteam = 'gameSteam'
    gameUbisoft = 'gameUbisoft'
    gameEpic = 'gameEpic'
    gameKnossos = 'gameKnossos'
    gameMetaHorizon = 'gameMetaHorizon'
    gameSideQuest = 'gameSideQuest'
    gameRaiPal = 'gameRaiPal'
    cliOpencode = 'cliOpencode'
    cliOpencodePlugins = 'cliOpencodePlugins'
    cliOpenspec = 'cliOpenspec'
    cliLlmfit = 'cliLlmfit'
    cliPi = 'cliPi'
    cliPiExtensions = 'cliPiExtensions'
    cliPester = 'cliPester'
    cliPSScriptAnalyzer = 'cliPSScriptAnalyzer'
    cliJDownloader = 'cliJDownloader'
    cliBleachBit = 'cliBleachBit'
    cliOcct = 'cliOcct'
    cliReaAgents = 'cliReaAgents'
    defenderSignatures = 'defenderSignatures'
    defenderQuickScan = 'defenderQuickScan'
    remoteLinuxRPi3 = 'remoteLinuxRPi3'
    remoteLinuxRPi5 = 'remoteLinuxRPi5'
    remoteLinuxReboot = 'remoteLinuxReboot'
    remoteLinuxRebootForce = 'remoteLinuxRebootForce'
    virtualBoxUpdate = 'virtualBoxUpdate'
}
foreach ($bloatFlag in $script:bloatwareOptionMap.Keys) {
    $script:booleanOptionMap[$bloatFlag] = $bloatFlag
}
# Optionen, die -AllSteps ohne -IncludeAllOptions ausschaltet (bisherige
# Zusatz-Unteroptionen). Die Detaileinstellungen behalten ihre Standardwerte,
# damit -AllSteps weiterhin alle Wartungsschritte vollstaendig ausfuehrt.
$script:allStepsOptionVariables = @(
    'javaStopProcesses', 'storeExternalUpdates',
    'windowsUpdateCacheClear', 'spybotScan', 'condaAllEnvironments', 'cleanupOldLogs',
    'cleanupCustomDirectoriesEnabled'
)
$script:bloatwareExcludedNames = ''
$script:winUpdateRunUpdates = $false
$script:powerActionState = [pscustomobject]@{ Value = 'None' }
$script:abortState = New-TuiAbortState
$script:skipState = New-TuiSkipState
# Schritte, die in diesem Lauf wegen fehlender UAC-Freigabe ausbleiben.
$script:uacRestrictedSteps = @{}
# Schritte, die in diesem Lauf wegen aktiven Windows-Servicing ausbleiben.
$script:servicingRestrictedSteps = @{}

$tuiLaunched = $false
$preflightTotalRecorded = $false
$tuiTimingFile = $null
$tuiScript = Join-Path $PSScriptRoot '..\TUI\TUI.ps1'
if ($consoleInteractive) {
    $tuiArgList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $tuiScript, '-ConfigPath', $configPath)
    if ($wslPasswordRequired) { $tuiArgList += '-WslPasswordRequired' }
    if ($wslBlockedReason) {
        $tuiArgList += @('-WslBlockedReason', $wslBlockedReason)
    }
    elseif ($wslUnavailable) {
        $tuiArgList += '-WslUnavailable'
    }
    if ($restrictedMode) { $tuiArgList += '-SkipElevation' }
    if ($mikTexSetup -in @('User', 'NotInstalled')) { $tuiArgList += '-MikTexNoElevation' }
    if ($DisableWatchdog) { $tuiArgList += '-DisableWatchdog' }
    if ($pendingRebootState.Pending) {
        $tuiArgList += @('-PendingRebootReason', ($pendingRebootState.Reasons -join ', '))
    }
    if ($servicingState.Active) {
        $tuiArgList += '-ServicingActive'
        $tuiArgList += @('-ServicingActiveReason', ($servicingState.Reasons -join '; '))
    }
    $tuiTimingFile = Join-Path ([IO.Path]::GetTempPath()) ('WinMaintenance_TUI_' + [guid]::NewGuid().ToString('N') + '.txt')
    $env:WINMAINTENANCE_TUI_TIMING_FILE = $tuiTimingFile
    $tuiLaunchTicks = [DateTime]::UtcNow.Ticks
    $tuiLaunched = $true
    & $powerShellPath @tuiArgList
    $tuiExitCode = $LASTEXITCODE
    Remove-Item Env:\WINMAINTENANCE_TUI_TIMING_FILE -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $tuiTimingFile) {
        try {
            $tuiFirstFrameText = ([IO.File]::ReadAllText($tuiTimingFile)).Trim()
            $tuiFirstFrameTicks = [long]::Parse($tuiFirstFrameText, [Globalization.CultureInfo]::InvariantCulture)
            Add-PreflightTiming -Name 'TUI bis erstes Bild' -Milliseconds ([TimeSpan]::FromTicks($tuiFirstFrameTicks - $tuiLaunchTicks)).TotalMilliseconds
            Add-PreflightTiming -Name 'Gesamt bis TUI-Anzeige' -Milliseconds ([TimeSpan]::FromTicks($tuiFirstFrameTicks - $preflightTotalStartTicks)).TotalMilliseconds
            $preflightTotalRecorded = $true
        }
        catch {
            Write-Verbose "TUI-Zeitmessung nicht lesbar: $($_.Exception.Message)"
        }
        finally {
            Remove-Item -LiteralPath $tuiTimingFile -Force -ErrorAction SilentlyContinue
        }
    }
    if ($tuiExitCode -ne 0) {
        Write-Host "Wartung abgebrochen (TUI)." -ForegroundColor Yellow
        Invoke-MaintenanceTempRootCleanup
        exit 0
    }
}

# Eigenes temporaeres Arbeitsverzeichnis des Laufs neben dem Hauptskript
# (parallel zu WinMaintenance.json und WinMaintenance.secrets) anlegen. Schlaegt das fehl,
# wird 'temp_WinMaintenance' im systemeigenen Temp-Verzeichnis verwendet.
$maintenanceTempRoot = & $maintenanceModule {
    param($ScriptDirectory)
    Initialize-MaintenanceTempRoot -ScriptDirectory $ScriptDirectory
} $PSScriptRoot

# Abbruchsignal fuer die Kindprozesse: Der Elternprozess schreibt die Stufe
# in eine Datei; die Modulfunktionen lesen sie an den Teilabschnitt-Grenzen.
Get-ChildItem -LiteralPath $maintenanceTempRoot -Filter 'WinMaintenance_Abort_*.txt' -File -ErrorAction SilentlyContinue |
    Remove-Item -Force -ErrorAction SilentlyContinue
$script:abortSignalPath = Join-Path $maintenanceTempRoot ('WinMaintenance_Abort_' + [guid]::NewGuid().ToString('N') + '.txt')
Set-Content -LiteralPath $script:abortSignalPath -Value '0' -Encoding Ascii
$env:WINMAINTENANCE_ABORT_SIGNAL = $script:abortSignalPath

# Lauf-Kennung: begrenzt die Kontext-Aufgaben-Bereinigung auf die Aufgaben
# dieses Laufs. Ohne Kennung wuerde ein paralleler oder fremder Lauf mit dem
# Praefix WinMaintenance_Context_* mit entfernt.
$script:maintenanceRunId = [guid]::NewGuid().ToString('N')
$env:WINMAINTENANCE_RUN_ID = $script:maintenanceRunId
# Hauptprozess-Kennung: Der Wrapper im Benutzerkontext beendet seinen
# Prozessbaum, sobald dieser Prozess nicht mehr existiert (geschlossenes
# PowerShell-Fenster). Der Schrittprozess allein koennte den Fensterschluss
# ueberleben.
$env:WINMAINTENANCE_MAIN_PID = [string]$PID

# Ueberspringen (Taste 'n'): Der Zustand liegt in einer Signaldatei, damit
# auch Kindprozesse die restlichen Unterpunkte des laufenden Schritts
# auslassen. Die Datei wird nach jedem uebersprungenen Schritt zurueckgesetzt.
Get-ChildItem -LiteralPath $maintenanceTempRoot -Filter 'WinMaintenance_Skip_*.txt' -File -ErrorAction SilentlyContinue |
    Remove-Item -Force -ErrorAction SilentlyContinue
$script:skipSignalPath = Join-Path $maintenanceTempRoot ('WinMaintenance_Skip_' + [guid]::NewGuid().ToString('N') + '.txt')
Set-Content -LiteralPath $script:skipSignalPath -Value '0' -Encoding Ascii
$env:WINMAINTENANCE_SKIP_SIGNAL = $script:skipSignalPath

# Watchdog-Modus: Der Zustand liegt in einer Signaldatei, damit ihn auch
# Kindprozesse und bereits laufende Schritte ueber 't' umschalten koennen.
# Die Zeitmessung laeuft im deaktivierten Modus weiter; nur die
# Watchdog-Aktionen entfallen.
Get-ChildItem -LiteralPath $maintenanceTempRoot -Filter 'WinMaintenance_Watchdog_*.txt' -File -ErrorAction SilentlyContinue |
    Remove-Item -Force -ErrorAction SilentlyContinue
$script:watchdogDisabled = [bool]$DisableWatchdog
$script:watchdogSignalPath = Join-Path $maintenanceTempRoot ('WinMaintenance_Watchdog_' + [guid]::NewGuid().ToString('N') + '.txt')
Set-Content -LiteralPath $script:watchdogSignalPath -Value $(if ($script:watchdogDisabled) { '1' } else { '0' }) -Encoding Ascii
$env:WINMAINTENANCE_WATCHDOG_SIGNAL = $script:watchdogSignalPath
if ($script:watchdogDisabled) {
    Write-Host 'Watchdog fuer diesen Lauf deaktiviert (-DisableWatchdog); mit t wird er wieder aktiviert.' -ForegroundColor Yellow
}

# Strg+C waehrend des Laufs als Tasteneingabe empfangen, damit es den
# gestuften Abbruch ausloest statt den Prozess unkontrolliert zu beenden.
try { [Console]::TreatControlCAsInput = $true } catch { Write-Verbose "Strg+C-Verhalten nicht umstellbar: $($_.Exception.Message)" }

function Test-MaintenanceConfigObject {
    <#
    .SYNOPSIS
        Prueft die geladene WinMaintenance.json auf das aktuelle Schema.
    .DESCRIPTION
        Akzeptiert nur die vollstaendige aktuelle Struktur mit allen Schritten
        und Detailoptionen. Alte, unvollstaendige oder unbekannte Schemata
        gelten als ungueltig und werden verworfen.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        $Config
    )

    if ($null -eq $Config -or $Config -isnot [pscustomobject]) { return $false }

    $expectedKeys = @('steps', 'sfcSecondPass', 'devCache', 'cleanupCustomDirectories', 'additionalProgramsDisabled', 'userScripts') + @($script:booleanOptionMap.Keys)
    $actualPropertyNames = @($Config.PSObject.Properties | ForEach-Object { $_.Name })
    if ($actualPropertyNames.Count -ne $expectedKeys.Count) { return $false }
    foreach ($key in $expectedKeys) {
        if ($actualPropertyNames -notcontains $key) { return $false }
    }

    if ($null -eq $Config.steps -or $Config.steps -isnot [System.Array]) { return $false }
    $entries = @($Config.steps)
    $expectedStepIds = @($script:mainStepOrder)
    if ($entries.Count -ne $expectedStepIds.Count) { return $false }
    $seenIds = @{}
    foreach ($entry in $entries) {
        if ($null -eq $entry -or $entry -isnot [pscustomobject]) { return $false }
        $entryPropertyNames = @($entry.PSObject.Properties | ForEach-Object { $_.Name })
        if ($entryPropertyNames.Count -ne 5) { return $false }
        foreach ($propertyName in @('id', 'name', 'group', 'enabled', 'timeout')) {
            if ($entryPropertyNames -notcontains $propertyName) { return $false }
        }
        $stepId = [string]$entry.id
        if ([string]::IsNullOrWhiteSpace($stepId)) { return $false }
        if ($expectedStepIds -notcontains $stepId) { return $false }
        if ($seenIds.ContainsKey($stepId)) { return $false }
        if ($entry.name -isnot [string] -or $entry.group -isnot [string]) { return $false }
        if ($entry.enabled -isnot [bool]) { return $false }
        if (-not ($entry.timeout -is [int] -or $entry.timeout -is [long])) { return $false }
        if ([int64]$entry.timeout -lt 0 -or [int64]$entry.timeout -gt 1440) { return $false }
        $seenIds[$stepId] = $true
    }

    foreach ($optionEntry in $script:booleanOptionMap.GetEnumerator()) {
        $value = $Config.PSObject.Properties[[string]$optionEntry.Key].Value
        if ($value -isnot [bool]) { return $false }
    }
    foreach ($modeKey in @('sfcSecondPass', 'devCache')) {
        $modeValue = [string]$Config.PSObject.Properties[$modeKey].Value
        if ($modeValue -notin @('auto', 'on', 'off')) { return $false }
    }
    $customDirectories = $Config.PSObject.Properties['cleanupCustomDirectories'].Value
    if ($null -eq $customDirectories -or $customDirectories -isnot [System.Array]) { return $false }
    foreach ($directoryEntry in @($customDirectories)) {
        if ($null -eq $directoryEntry -or $directoryEntry -isnot [pscustomobject]) { return $false }
        $directoryKeys = @($directoryEntry.PSObject.Properties | ForEach-Object { $_.Name })
        if ($directoryKeys.Count -ne 2) { return $false }
        foreach ($directoryKey in @('path', 'emptyOnly')) {
            if ($directoryKeys -notcontains $directoryKey) { return $false }
        }
        if ($directoryEntry.path -isnot [string] -or [string]::IsNullOrWhiteSpace($directoryEntry.path)) { return $false }
        if ($directoryEntry.emptyOnly -isnot [bool]) { return $false }
    }
    $additionalPrograms = $Config.PSObject.Properties['additionalProgramsDisabled'].Value
    if ($null -eq $additionalPrograms -or $additionalPrograms -isnot [System.Array]) { return $false }
    foreach ($programId in @($additionalPrograms)) {
        if ($programId -isnot [string] -or [string]::IsNullOrWhiteSpace($programId)) { return $false }
    }
    $userScriptEntries = $Config.PSObject.Properties['userScripts'].Value
    if ($null -eq $userScriptEntries -or $userScriptEntries -isnot [System.Array]) { return $false }
    foreach ($scriptEntry in @($userScriptEntries)) {
        if ($null -eq $scriptEntry -or $scriptEntry -isnot [pscustomobject]) { return $false }
        $scriptKeys = @($scriptEntry.PSObject.Properties | ForEach-Object { $_.Name })
        if ($scriptKeys.Count -ne 5) { return $false }
        foreach ($scriptKey in @('name', 'path', 'admin', 'enabled', 'parameters')) {
            if ($scriptKeys -notcontains $scriptKey) { return $false }
        }
        if ($scriptEntry.name -isnot [string] -or [string]::IsNullOrWhiteSpace($scriptEntry.name)) { return $false }
        if ($scriptEntry.path -isnot [string] -or [string]::IsNullOrWhiteSpace($scriptEntry.path)) { return $false }
        if ($scriptEntry.admin -isnot [bool] -or $scriptEntry.enabled -isnot [bool]) { return $false }
        if ($scriptEntry.parameters -isnot [string]) { return $false }
    }
    return $true
}

# Konfiguration laden (falls vorhanden)
$configLoadStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
if (Test-Path -LiteralPath $configPath) {
    $cfg = $null
    try {
        $configRawText = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 -ErrorAction Stop
        $cfg = $configRawText | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        $cfg = $null
    }
    if ($null -eq $cfg -or -not (Test-MaintenanceConfigObject -Config $cfg)) {
        $configInvalidMessage = 'WinMaintenance.json ungueltig - Standardwerte werden verwendet.'
        Write-Host $configInvalidMessage -ForegroundColor Yellow
        $preflightMessages.Add($configInvalidMessage) | Out-Null
        $cfg = $null
    }
    if ($null -ne $cfg) {
        foreach ($s in $cfg.steps) {
            $stepId = [string]$s.id
            $script:stepEnabled[$stepId] = [bool]$s.enabled
            $script:stepTimeout[$stepId] = [int]$s.timeout
        }
        foreach ($optionEntry in $script:booleanOptionMap.GetEnumerator()) {
            $optionProperty = $cfg.PSObject.Properties[[string]$optionEntry.Key]
            Set-Variable -Scope Script -Name ([string]$optionEntry.Value) -Value ([bool]$optionProperty.Value)
        }
        $script:sfcSecondPass = [string]$cfg.sfcSecondPass
        $script:devCache = [string]$cfg.devCache
        $script:cleanupCustomDirectories = @(
            foreach ($directoryEntry in @($cfg.cleanupCustomDirectories)) {
                [pscustomobject]@{
                    path = [string]$directoryEntry.path
                    emptyOnly = [bool]$directoryEntry.emptyOnly
                }
            }
        )
        if (@($script:cleanupCustomDirectories).Count -eq 0) {
            $script:cleanupCustomDirectoriesEnabled = $false
        }
        $script:additionalProgramsDisabled = @($cfg.additionalProgramsDisabled | ForEach-Object { [string]$_ })
        $script:userScripts = @(
            foreach ($scriptEntry in @($cfg.userScripts)) {
                [pscustomobject]@{
                    name = [string]$scriptEntry.name
                    path = [string]$scriptEntry.path
                    admin = [bool]$scriptEntry.admin
                    enabled = [bool]$scriptEntry.enabled
                    parameters = [string]$scriptEntry.parameters
                }
            }
        )
    }
}
$configLoadStopwatch.Stop()
Add-PreflightTiming -Name 'Konfiguration laden' -Milliseconds $configLoadStopwatch.Elapsed.TotalMilliseconds
if (-not $preflightTotalRecorded) {
    $preflightTotalMilliseconds = ([TimeSpan]::FromTicks([DateTime]::UtcNow.Ticks - $preflightTotalStartTicks)).TotalMilliseconds
    Add-PreflightTiming -Name 'Gesamt bis Vorabpruefungsende' -Milliseconds $preflightTotalMilliseconds
    $preflightTotalRecorded = $true
}
$script:stepEnabled['Dism'] = [bool]$script:dismRestoreHealth

# Auswahlmodi ohne TUI: Die Schrittauswahl ueberschreibt die gespeicherte
# Konfiguration. Timeouts bleiben erhalten.
if ($PSCmdlet.ParameterSetName -eq 'AllSteps') {
    foreach ($stepId in @($script:mainStepOrder)) {
        $script:stepEnabled[$stepId] = $true
    }
    $script:dismRestoreHealth = $true
    $script:stepEnabled['Dism'] = $true
    # Die DISM WinSxS-Bereinigung ist irreversibel und bleibt deshalb
    # auch bei -AllSteps aus; nur -IncludeAllOptions aktiviert sie mit.
    if (-not $IncludeAllOptions) {
        $script:stepEnabled['ComponentCleanup'] = $false
        $script:stepEnabled['UserScripts'] = $false
    }
    $enableAllOptions = $IncludeAllOptions.IsPresent
    foreach ($optionVariable in $script:allStepsOptionVariables) {
        Set-Variable -Scope Script -Name ([string]$optionVariable) -Value $enableAllOptions
    }
    $script:additionalProgramsDisabled = @()
    $script:cleanupTempDirectories = $true
    $script:cleanupRecycleBin = $true
    $script:cleanupCleanMgr = $true
}

# Verborgene Teilaufgaben der zusammengefuehrten Hauptpunkte folgen ihren
# Detailoptionen; WSL und Remote Linux werden spaeter anhand der
# Vorabpruefung ein- oder ausgeschaltet.
$script:stepEnabled['VirtualBox'] = [bool]$script:virtualBoxUpdate
$script:stepEnabled['Wsl'] = $true
$script:stepEnabled['RemoteLinux'] = $true

# DISM kann allein oder zusammen mit SFC laufen. Die TUI schaltet SFC beim
# Aktivieren von DISM automatisch mit ein; ein spaeteres manuelles Abwaehlen
# von SFC bleibt moeglich. Der zweite SFC-Durchlauf folgt standardmaessig
# automatisch DISM+SFC ('auto') und kann in den Detaileinstellungen manuell
# ein- oder ausgeschaltet werden. Ob er tatsaechlich laeuft, entscheidet
# spaeter das Reparaturergebnis. Sein Timeout folgt immer dem ersten Lauf.
if ($script:sfcSecondPass -eq 'on') {
    $script:stepEnabled['Sfc2'] = $true
}
elseif ($script:sfcSecondPass -eq 'off') {
    $script:stepEnabled['Sfc2'] = $false
}
else {
    $script:stepEnabled['Sfc2'] = [bool]($script:stepEnabled['Sfc1'] -and $script:stepEnabled['Dism'])
}
$script:stepTimeout['Sfc2'] = $script:stepTimeout['Sfc1']

# Aktives Windows-Servicing: SFC und DISM wuerden auf die CBS-Sperre warten
# und im Watchdog enden. Die Reparaturschritte bleiben fuer diesen Lauf hart
# aus; die gespeicherte Auswahl in der JSON wird nicht veraendert.
if ($servicingState.Active) {
    foreach ($stepId in @('Sfc1', 'Dism', 'Sfc2', 'ComponentCleanup')) {
        $script:stepEnabled[$stepId] = $false
        $script:servicingRestrictedSteps[$stepId] = $true
    }
}

# Ohne UAC-Freigabe bleiben alle Schritte aus, die erhoehte Rechte
# benoetigen - unabhaengig davon, was die Konfiguration sagt.
if ($restrictedMode) {
    $stepElevation = & $maintenanceModule {
        param($MikTexSetup)
        Get-MaintenanceStepElevation -MikTexSetup $MikTexSetup
    } $mikTexSetup
    foreach ($stepId in $stepElevation.Keys) {
        if ($stepElevation[$stepId]) {
            $script:stepEnabled[$stepId] = $false
            $script:uacRestrictedSteps[$stepId] = $true
        }
    }
    # Unteroptionen mit erhoehten Rechten: der Systemscan (Defender-
    # Schnellscan und Spybot-Systemscan) reinigt Registry und Dateien
    # systemweit und bleibt ohne UAC aus.
    $script:avSystemScan = $false
    # Autostart-Eintraege liegen auch unter HKLM; die Autostart-Unterpunkte
    # bleiben ohne UAC aus.
    $script:bloatwareJavaAutoUpdater = $false
    $script:bloatwareJackettService = $false
    # Der Windows-Update-Cache erfordert Administratorrechte.
    $script:windowsUpdateCacheClear = $false
}

# Die Scan-Detailoptionen sind an die Unteroption 'Systemscan durchführen'
# gekoppelt: ohne diese laufen weder Defender-Schnellscan noch Spybot-Systemscan.
if (-not $script:avSystemScan) {
    $script:defenderQuickScan = $false
    $script:spybotScan = $false
}

# Die drei Kernaufgaben bilden die Datentraegerbereinigung. Sind alle
# abgewaehlt, gilt der Hauptpunkt als aus; unabhaengige Details wie alte Logs
# oder benutzerdefinierte Verzeichnisse laufen davon getrennt weiter.
$script:stepEnabled['DiskCleanup'] = [bool]$script:stepEnabled['DiskCleanup'] -and (
    [bool]$script:cleanupTempDirectories -or [bool]$script:cleanupRecycleBin -or [bool]$script:cleanupCleanMgr
)

# Entwickler-Caches leeren ist eine Unteroption der Datentraegerbereinigung
# ohne eigenen TUI-Eintrag: im Modus 'auto' laeuft sie genau dann, wenn die
# Datentraegerbereinigung aktiv ist; in den Detaileinstellungen kann sie
# einzeln ein- oder ausgeschaltet werden.
if ($script:devCache -eq 'on') {
    $script:stepEnabled['DevCache'] = $true
}
elseif ($script:devCache -eq 'off') {
    $script:stepEnabled['DevCache'] = $false
}
else {
    $script:stepEnabled['DevCache'] = [bool]$script:stepEnabled['DiskCleanup']
}
if ($script:uacRestrictedSteps.ContainsKey('DiskCleanup') -and $script:devCache -ne 'on') {
    $script:uacRestrictedSteps['DevCache'] = $true
}

# Benutzerdefinierte Verzeichnisse sind von der Datentraegerbereinigung
# entkoppelt: Sie laufen mit aktiver Unteroption und mindestens einem
# eingetragenen Eintrag auch bei abgewaehltem Hauptpunkt (die TUI zeigt den
# Hauptpunkt dann als [·]). Ohne UAC-Freigabe bleiben sie aus.
$script:stepEnabled['CustomCleanup'] = [bool]$script:cleanupCustomDirectoriesEnabled -and (@($script:cleanupCustomDirectories).Count -gt 0) -and -not [bool]$restrictedMode

# Einzelne Bloatware-Programme aus den Detaileinstellungen: abgewaehlte
# Eintraege werden an Remove-Bloatware als ExcludeName-Liste uebergeben.
$excludedBloatware = @()
foreach ($bloatFlag in $script:bloatwareOptionMap.Keys) {
    $bloatValue = (Get-Variable -Name $bloatFlag -Scope Script).Value
    if (-not [bool]$bloatValue) { $excludedBloatware += [string]$script:bloatwareOptionMap[$bloatFlag] }
}
$script:bloatwareExcludedNames = $excludedBloatware -join ';'
$bloatAutostartSelected = $false
foreach ($autostartFlag in @('bloatwareJavaAutoUpdater', 'bloatwareJackettService')) {
    if ([bool](Get-Variable -Name $autostartFlag -Scope Script).Value) {
        $bloatAutostartSelected = $true
    }
}
$script:bloatAutostartSelected = $bloatAutostartSelected

# WSL: per -SkipWslUpdate oder ohne apt-Distribution in jedem Fall aus. Hat
# das TUI ein sudo-Passwort erfolgreich geprueft und gespeichert, gilt der
# Schritt weiter; ohne gueltiges Passwort bleibt er aus, auch wenn die
# Auswahl im TUI frei aenderbar ist.
if ($wslPasswordRequired -and $tuiLaunched -and $script:stepEnabled['LinuxSystems']) {
    try {
        $postTuiWslCredential = Confirm-WslSudoCredential -NoPasswordPrompt
        if ($postTuiWslCredential.Success) {
            $wslPasswordRequired = $false
        }
    }
    catch {
        Write-Verbose "WSL-Passwort nach TUI nicht pruefbar: $($_.Exception.Message)"
    }
}
if ($wslBlockedReason -or $wslUnavailable) {
    $script:stepEnabled['Wsl'] = $false
}
elseif ($wslPasswordRequired) {
    $script:stepEnabled['Wsl'] = $false
    Write-Host 'Ubuntu-Update (WSL) wird in Linux-Systeme uebersprungen: kein gueltiges WSL-sudo-Passwort vorhanden.' -ForegroundColor Yellow
}

# Remote Linux: per -SkipRemoteLinuxUpdate oder ohne SSH-Client in jedem Fall
# aus. Fehlende Geraete oder Passwoerter werden im Schritt selbst mit Warnung
# uebersprungen, damit erreichbare Geraete weiter aktualisiert werden.
if ($remoteLinuxSkipRequested -or $remoteLinuxUnavailable -or -not [string]::IsNullOrWhiteSpace($remoteLinuxBlockedReason)) {
    $script:stepEnabled['RemoteLinux'] = $false
    if ($remoteLinuxSkipRequested) {
        Write-Host 'Remote-Linux-Aktualisierung ist per -SkipRemoteLinuxUpdate deaktiviert.' -ForegroundColor Yellow
    }
    elseif ($remoteLinuxUnavailable) {
        Write-Host "Remote-Linux-Aktualisierung wird uebersprungen: $remoteLinuxBlockedReason" -ForegroundColor Yellow
    }
}

# ------------------------------------------------------------
# Hilfsfunktion: Skript im Benutzerkontext ausfuehren
# ------------------------------------------------------------
function Invoke-UserContextScript {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ScriptPath,

        [Parameter(Mandatory = $true)]
        [string]$LogFile,

        # 0 = kein Watchdog. Sonst maximale erlaubte Laufzeit in Minuten.
        [int]$TimeoutMinutes = 0,

        # Optionale Datei, in die der Kindprozess genau einmal die Anzahl
        # gefundenen Store-Updates schreibt. Nur fuer diesen Schritt verwendet.
        [string]$WatchdogStatusPath = ''
    )

    # Die im Skriptkopf ermittelte Engine ($powerShellPath) wird verwendet.

    # Testmodus: im aktuellen Prozess ausfuehren, damit die Mocks greifen.
    if ($env:WINMAINTENANCE_TEST_CONTEXT -eq 'Current') {
        try {
            & $ScriptPath
            return 0
        }
        catch {
            $errorText = if ($null -ne $_.Exception -and -not [string]::IsNullOrWhiteSpace($_.Exception.Message)) { $_.Exception.Message } else { $_.ToString() }
            ($errorText + [Environment]::NewLine + $_.ScriptStackTrace).TrimEnd() |
                Add-Content -LiteralPath $LogFile -Encoding UTF8
            return 1
        }
    }

    # Nicht erhoeht: direkt im Benutzerkontext starten.
    if (-not $isElevated) {
        if ($TimeoutMinutes -le 0 -and [string]::IsNullOrWhiteSpace($WatchdogStatusPath)) {
            & $powerShellPath -NoProfile -ExecutionPolicy Bypass -File $ScriptPath *> $LogFile
            return $LASTEXITCODE
        }

        $effectiveTimeoutMinutes = if ($TimeoutMinutes -gt 0) { $TimeoutMinutes } else { 4 }
        $startInfo = New-Object System.Diagnostics.ProcessStartInfo
        $startInfo.FileName = $powerShellPath
        $startInfo.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$ScriptPath`""
        $startInfo.UseShellExecute = $false
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.RedirectStandardInput = $true
        $startInfo.CreateNoWindow = $true
        $startInfo.WorkingDirectory = $env:USERPROFILE

        $process = New-Object System.Diagnostics.Process
        $process.StartInfo = $startInfo
        $null = $process.Start()
        try { $process.StandardInput.Close() } catch { Write-Verbose "Standardeingabe nicht schliessbar: $($_.Exception.Message)" }

        $outTask = $process.StandardOutput.ReadToEndAsync()
        $errTask = $process.StandardError.ReadToEndAsync()

        $startedAt = Get-Date
        $deadline = $startedAt.AddMinutes($effectiveTimeoutMinutes)
        $watchdogExtended = $false

        try {
            while (-not $process.HasExited) {
                if ($process.WaitForExit(1000)) { break }

                Read-MaintenanceAbortKey
                if (Test-TuiAbortHardStop -State $script:abortState) {
                    try { & taskkill.exe /PID $process.Id /T /F *> $null } catch { Write-Verbose "taskkill fehlgeschlagen: $($_.Exception.Message)" }
                    if (-not $process.HasExited) {
                        try { $process.Kill() } catch { Write-Verbose "Kill nicht moeglich: $($_.Exception.Message)" }
                    }
                    $null = $process.WaitForExit(10000)
                    throw (Get-TuiAbortMessage -Stage $script:abortState.stage)
                }
                if (Test-TuiAbortSoftStop -State $script:abortState) {
                    $graceDeadline = (Get-Date).AddSeconds(30)
                    while (-not $process.HasExited -and (Get-Date) -lt $graceDeadline) {
                        Start-Sleep -Milliseconds 500
                        Read-MaintenanceAbortKey
                        if (Test-TuiAbortHardStop -State $script:abortState) { break }
                    }
                    if (-not $process.HasExited) {
                        try { & taskkill.exe /PID $process.Id /T /F *> $null } catch { Write-Verbose "taskkill fehlgeschlagen: $($_.Exception.Message)" }
                        if (-not $process.HasExited) {
                            try { $process.Kill() } catch { Write-Verbose "Kill nicht moeglich: $($_.Exception.Message)" }
                        }
                        $null = $process.WaitForExit(10000)
                    }
                    throw (Get-TuiAbortMessage -Stage 3)
                }

                if (Test-TuiSkipHardStop -State $script:skipState) {
                    try { & taskkill.exe /PID $process.Id /T /F *> $null } catch { Write-Verbose "taskkill fehlgeschlagen: $($_.Exception.Message)" }
                    if (-not $process.HasExited) {
                        try { $process.Kill() } catch { Write-Verbose "Kill nicht moeglich: $($_.Exception.Message)" }
                    }
                    $null = $process.WaitForExit(10000)
                    throw (New-Object System.OperationCanceledException((Get-TuiSkipMessage -Stage 2)))
                }
                if (Test-TuiSkipSoftStop -State $script:skipState) {
                    $skipDeadline = (Get-Date).AddSeconds(30)
                    while (-not $process.HasExited -and (Get-Date) -lt $skipDeadline) {
                        Start-Sleep -Milliseconds 500
                        Read-MaintenanceAbortKey
                        if (Test-TuiSkipHardStop -State $script:skipState) { break }
                        if ([int]$script:skipState.stage -eq 0) { break }
                    }
                    if (-not $process.HasExited) {
                        try { & taskkill.exe /PID $process.Id /T /F *> $null } catch { Write-Verbose "taskkill fehlgeschlagen: $($_.Exception.Message)" }
                        if (-not $process.HasExited) {
                            try { $process.Kill() } catch { Write-Verbose "Kill nicht moeglich: $($_.Exception.Message)" }
                        }
                        $null = $process.WaitForExit(10000)
                    }
                    if ([int]$script:skipState.stage -eq 0) {
                        # Escape hat das Ueberspringen zurueckgenommen.
                        continue
                    }
                    $skipStage = [Math]::Max(1, [int]$script:skipState.stage)
                    throw (New-Object System.OperationCanceledException((Get-TuiSkipMessage -Stage $skipStage)))
                }

                # Die Update-Anzahl wird genau einmal gelesen und verlaengert das
                # Budget um drei Minuten je gefundenem Update (plus Grundbudget).
                if (-not $watchdogExtended -and -not [string]::IsNullOrWhiteSpace($WatchdogStatusPath) -and (Test-Path -LiteralPath $WatchdogStatusPath)) {
                    $dynamicSeconds = & $maintenanceModule {
                        param($WatchdogStatePath, $BaseTimeoutSeconds)
                        Get-StoreWatchdogTimeoutSeconds -WatchdogStatePath $WatchdogStatePath -BaseTimeoutSeconds $BaseTimeoutSeconds
                    } $WatchdogStatusPath ($effectiveTimeoutMinutes * 60)
                    $deadline = $startedAt.AddSeconds($dynamicSeconds)
                    $watchdogExtended = $true
                    Write-Verbose "Store-Watchdog auf $dynamicSeconds Sekunden erhoeht."
                }

                if ((Get-Date) -gt $deadline -and -not $script:watchdogDisabled) {
                    # Der Kindprozess laeuft ohne Fenster (CreateNoWindow,
                    # umgeleitete Ausgabe); CloseMainWindow kann hier nichts
                    # bewirken. Nachfrist von 30 Sekunden, danach harter Abbruch.
                    $graceDeadline = (Get-Date).AddSeconds(30)
                    while (-not $process.HasExited -and (Get-Date) -lt $graceDeadline) {
                        Start-Sleep -Milliseconds 500
                    }
                    if (-not $process.HasExited) {
                        try { & taskkill.exe /PID $process.Id /T /F *> $null } catch { Write-Verbose "taskkill fehlgeschlagen: $($_.Exception.Message)" }
                        if (-not $process.HasExited) {
                            try { $process.Kill() } catch { Write-Verbose "Kill nicht moeglich: $($_.Exception.Message)" }
                        }
                        $null = $process.WaitForExit(10000)
                        throw "Zeitueberschreitung beim Warten auf den Benutzerkontext ($effectiveTimeoutMinutes Minuten)."
                    }
                }
            }

            $exitCode = $process.ExitCode

            $outContent = ''
            $errContent = ''
            $outContent = Wait-MaintenanceOutputTask -Task $outTask -StepName 'Benutzerkontext-Aufruf' -StreamName 'Standardausgabe'
            $errContent = Wait-MaintenanceOutputTask -Task $errTask -StepName 'Benutzerkontext-Aufruf' -StreamName 'Standardfehlerausgabe'

            if (-not [string]::IsNullOrWhiteSpace($outContent)) {
                [IO.File]::AppendAllText($LogFile, $outContent, (New-Object Text.UTF8Encoding($true)))
            }
            if (-not [string]::IsNullOrWhiteSpace($errContent)) {
                [IO.File]::AppendAllText($LogFile, $errContent, (New-Object Text.UTF8Encoding($true)))
            }
            return $exitCode
        }
        finally {
            if ($null -ne $process) { $process.Dispose() }
        }
    }

    # Erhoeht: ueber eine temporaere Aufgabe de-elevieren.
    $module = Get-Module -Name 'WinMaintenance'
    $effectiveTimeout = if ($TimeoutMinutes -gt 0) { $TimeoutMinutes } else { 4 }
    return & $module {
        param($PowerShellPath, $Path, $Log, $Timeout, $WatchdogStatusPath)
        Invoke-UnelevatedCommand -FilePath $PowerShellPath -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $Path) -LogFile $Log -WorkingDirectory $env:USERPROFILE -TimeoutMinutes $Timeout -WatchdogStatusPath $WatchdogStatusPath
    } $powerShellPath $ScriptPath $LogFile $effectiveTimeout $WatchdogStatusPath
}

# ------------------------------------------------------------
# Sitzung starten (EventLog-Quelle, Logverzeichnis, Gesamtstoppuhr)
# ------------------------------------------------------------
$session = Start-WindowsMaintenance
# Ausfuehrungszeile direkt nach dem Logkopf: laufende Engine mit Edition und
# urspruenglicher Aufrufkontext (auch nach einem UAC-Neustart).
"Ausfuehrung: $currentEngineLabel ($($PSVersionTable.PSEdition)); Aufruf: $invocationText." |
    Write-MaintenanceStepLog -LogPath $session.LogPath
Write-Host "=== Windows Vollwartung gestartet ===" -ForegroundColor Cyan
Write-Host "Logdatei: $($session.LogPath)" -ForegroundColor Gray

# Ergebnisse der Vorabpruefungen (vor TUI und Lauf) zu Beginn des
# eigentlichen Laufs in die Logdatei nachtragen. Dazu gehoeren Engine,
# Rechtekontext, letzter Lauf, WSL-Passwortpruefung, Neustart- und
# Servicing-Status. Die beiden Warnungen erhalten zusaetzlich ihre EventIDs.
'--- Vorabpruefungen ---' | Write-MaintenanceStepLog -LogPath $session.LogPath
$preflightMessages | Write-MaintenanceStepLog -LogPath $session.LogPath
'--- Vorabpruefungszeiten ---' | Write-MaintenanceStepLog -LogPath $session.LogPath
Get-PreflightTimingLine | Write-MaintenanceStepLog -LogPath $session.LogPath

if ($pendingRebootState.Pending) {
    $pendingRebootMessage = "Neustart ausstehend ($($pendingRebootState.Reasons -join ', ')). Installer-Updates koennen mit Exit-Code 1618 oder 3010 enden; ein Neustart vor dem naechsten Lauf wird empfohlen."
    if (-not $tuiLaunched) {
        Write-Host $pendingRebootMessage -ForegroundColor Yellow
    }
    Write-MaintenanceStepEvent -Message $pendingRebootMessage -EventID 2017 -Type Warning
}

if ($servicingState.Active) {
    $servicingMessage = "Windows-Servicing ist aktiv ($($servicingState.Reasons -join '; ')). SFC ScanNow, DISM RestoreHealth, der zweite SFC-Durchlauf und die DISM WinSxS-Bereinigung sind fuer diesen Lauf deaktiviert; nach einem Neustart stehen sie wieder zur Verfuegung."
    if (-not $tuiLaunched) {
        Write-Host $servicingMessage -ForegroundColor Yellow
    }
    Write-MaintenanceStepEvent -Message $servicingMessage -EventID 2018 -Type Warning
}
elseif (@($servicingState.Warnings).Count -gt 0) {
    $servicingWarningMessage = "Windows-Servicing-Hinweis: $($servicingState.Warnings -join '; ')"
    if (-not $tuiLaunched) {
        Write-Host $servicingWarningMessage -ForegroundColor DarkYellow
    }
    Write-MaintenanceStepEvent -Message $servicingWarningMessage -EventID 2019 -Type Warning
}

# ------------------------------------------------------------
# Fortschrittsanzeige: zwei Balken (Gesamt und aktueller Schritt)
# ------------------------------------------------------------
# Erwartete Dauer je Schritt in Minuten (Durchschnittswerte aus den
# Tageslogs, ohne Ausreisser). Sie gewichten den Gesamtbalken und dienen als
# Schaetzung fuer den Zeitfortschritt des aktuellen Schritts.
$stepExpectedMinutes = @{
    'Datentraegerbereinigung' = 6.52
    'SFC ScanNow' = 4.99
    'DISM RestoreHealth' = 14.34
    'SFC (zweiter Durchlauf)' = 1.01
    'Benutzereigene Skripte' = 0.5
    'Defragmentierung' = 0.86
    'Chocolatey Upgrade' = 1.74
    'Zusatzprogramme aktualisieren' = 8.0
    'Bloatware deinstallieren' = 1.0
    'DISM WinSxS-Bereinigung' = 15.0
    'MiKTeX/LaTeX Update' = 2.0
    'Java-Updates' = 3.0
    'ArtCraft-Apps aktualisieren' = 10.0
    'Spiele aktualisieren' = 5.0
    'CLI-Tools aktualisieren' = 2.5
    'Conda Update (Python)' = 0.51
    'Entwickler-Caches leeren' = 0.04
    'Linux-Systeme aktualisieren' = 6.18
    'Windows Update' = 1.45
    'AV- und Spyware-Definitionen' = 3.25
    'Microsoft Store Updates' = 0.22
}

# Zuordnung Schritt-Id -> Anzeigename des Fortschritts. Die erwarteten
# Laufzeiten sind nach Anzeigenamen geschluesselt; ueber diese Zuordnung
# zaehlen Gesamtbalken und Statuszeile nur die im TUI aktiven Schritte.
$stepDisplayNames = @{
    'DiskCleanup' = 'Datentraegerbereinigung'
    'Sfc1' = 'SFC ScanNow'
    'UserScripts' = 'Benutzereigene Skripte'
    'Defrag' = 'Defragmentierung'
    'Choco' = 'Chocolatey Upgrade'
    'AdditionalPrograms' = 'Zusatzprogramme aktualisieren'
    'Bloatware' = 'Bloatware deinstallieren'
    'ComponentCleanup' = 'DISM WinSxS-Bereinigung'
    'MikTex' = 'MiKTeX/LaTeX Update'
    'Java' = 'Java-Updates'
    'ArtCraft' = 'ArtCraft-Apps aktualisieren'
    'Games' = 'Spiele aktualisieren'
    'CliTools' = 'CLI-Tools aktualisieren'
    'Conda' = 'Conda Update (Python)'
    'LinuxSystems' = 'Linux-Systeme aktualisieren'
    'AvDefinitions' = 'AV- und Spyware-Definitionen'
    'WinUpdate' = 'Windows Update'
    'Store' = 'Microsoft Store Updates'
}

# Anzeigename -> Schritt-Id fuer die Abbruch- und UAC-Meldungen.
$script:stepIdByDisplayName = @{}
foreach ($stepId in $stepDisplayNames.Keys) {
    $script:stepIdByDisplayName[$stepDisplayNames[$stepId]] = $stepId
}
# Verborgene Unterpunkte teilen den Ereignisblock ihres Hauptpunkts, werden
# aber fuer Skip-/Abbruchmeldungen ueber ihren Anzeigenamen zugeordnet.
$script:stepIdByDisplayName['DISM RestoreHealth'] = 'Dism'
$script:stepIdByDisplayName['SFC (zweiter Durchlauf)'] = 'Sfc2'

# Numerische Schrittposition fuer Get-MaintenanceStepEventId. Die Ids sind
# interne Kurznamen; nur die Position bestimmt den EventID-Block.
$script:stepNumberByStepId = @{}
for ($stepNumberIndex = 0; $stepNumberIndex -lt $script:mainStepOrder.Count; $stepNumberIndex++) {
    $script:stepNumberByStepId[[string]$script:mainStepOrder[$stepNumberIndex]] = $stepNumberIndex + 1
}

function Write-MaintenanceStepSkip {
    <#
    .SYNOPSIS
        Meldet einen uebersprungenen Schritt mit dem passenden Grund.

    .DESCRIPTION
        Grund ist entweder die Auswahl im TUI, eine fehlende UAC-Freigabe
        oder ein externer Vorgang (z. B. ein laufender Windows Installer).
        Die Meldung geht auf die Konsole und in das Tageslog, damit die
        Schrittauswahl im Log nachvollziehbar bleibt.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$DisplayName,

        [string]$Reason,

        # Für verborgene Unterpunkte eines Hauptpunkts (DISM, SFC 2,
        # Entwickler-Caches): zaehlt nicht als eigener Schritt in der Bilanz.
        [int]$StepNumber = 0,

        [switch]$SubStep
    )

    $stepId = $script:stepIdByDisplayName[$DisplayName]
    $stepNumber = if ($StepNumber -gt 0) {
        [int]$StepNumber
    }
    elseif ($null -ne $stepId -and $script:stepNumberByStepId.ContainsKey($stepId)) {
        [int]$script:stepNumberByStepId[$stepId]
    }
    else {
        0
    }
    if ($null -ne $stepId -and $script:servicingRestrictedSteps.ContainsKey($stepId)) {
        $message = "$DisplayName uebersprungen: Windows-Servicing ist aktiv; SFC/DISM bleiben fuer diesen Lauf deaktiviert."
    }
    elseif ($null -ne $stepId -and $script:uacRestrictedSteps.ContainsKey($stepId)) {
        $message = "$DisplayName uebersprungen (ohne UAC nicht verfuegbar)."
    }
    elseif (-not [string]::IsNullOrWhiteSpace($Reason)) {
        $message = "$DisplayName uebersprungen: $Reason"
    }
    else {
        $message = "$DisplayName uebersprungen (TUI)."
    }

    Write-Host $message -ForegroundColor Gray
    $message | Write-MaintenanceStepLog -LogPath $session.LogPath

    if (-not $SubStep -and -not $script:skippedSteps.Contains($DisplayName)) {
        $script:skippedSteps.Add($DisplayName) | Out-Null
    }
    if ($stepNumber -ge 1) {
        # Auch uebersprungene Schritte erhalten ein Ereignis, damit Tageslog
        # und EventLog dieselbe Abdeckung haben. Get-MaintenanceStepEventId
        # ist privat und daher ueber den Modulkontext aufzurufen.
        $skipEventId = & $maintenanceModule {
            param($Id)
            Get-MaintenanceStepEventId -StepId $Id -Kind Skipped
        } $stepNumber
        Write-MaintenanceStepEvent -Message $message -EventID $skipEventId -Type Warning
    }
}

if ($restrictedMode) {
    $restrictedMessage = 'Das Wartungsskript laeuft im eingeschraenkten Benutzermodus ohne UAC-Freigabe.'
    Write-Host $restrictedMessage -ForegroundColor Yellow
    $restrictedMessage | Write-MaintenanceStepLog -LogPath $session.LogPath
    Write-MaintenanceStepEvent -Message $restrictedMessage -EventID 2010 -Type Warning

    $unavailableNames = @($script:uacRestrictedSteps.Keys |
            ForEach-Object { $stepDisplayNames[$_] } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
            Sort-Object)
    $unavailableNames = @($unavailableNames + 'Systemscan durchführen (Unteroption)')
    if ($unavailableNames.Count -gt 0) {
        $unavailableMessage = "Ohne UAC nicht verfuegbar: $($unavailableNames -join ', ')."
        Write-Host $unavailableMessage -ForegroundColor DarkYellow
        $unavailableMessage | Write-MaintenanceStepLog -LogPath $session.LogPath
    }
}

# Unteroption "Alte WinMaintenance-Logs loeschen": unabhaengig von der
# Datentraegerbereinigung; betrifft nur Dateien im Benutzerprofil.
if ($script:cleanupOldLogs) {
    $logCleanup = & $maintenanceModule {
        param($Directory, $LogPath)
        Remove-MaintenanceLogArchive -Directory $Directory -KeepPath $LogPath
    } (Split-Path -Parent $session.LogPath) $session.LogPath

    $cleanupText = "Alte WinMaintenance-Dateien: $($logCleanup.RemovedLog) LOG-, $($logCleanup.RemovedZip) ZIP- und $($logCleanup.RemovedRecording) Aufzeichnungsdatei(en) geloescht, $($logCleanup.FreedMegabytes) MB freigegeben."
    Write-Host $cleanupText -ForegroundColor Gray
    $cleanupText | Write-MaintenanceStepLog -LogPath $session.LogPath

    if ($logCleanup.Skipped -gt 0) {
        $cleanupSkipped = "Alte WinMaintenance-Dateien: $($logCleanup.Skipped) Aufzeichnung(en) werden noch geschrieben oder sind in Benutzung und bleiben erhalten."
        Write-Host $cleanupSkipped -ForegroundColor Gray
        $cleanupSkipped | Write-MaintenanceStepLog -LogPath $session.LogPath
    }

    if ($logCleanup.Failed -gt 0) {
        $cleanupWarning = "Alte WinMaintenance-Logs: $($logCleanup.Failed) Datei(en) konnten nicht geloescht werden."
        Write-Host $cleanupWarning -ForegroundColor DarkYellow
        $cleanupWarning | Write-MaintenanceStepLog -LogPath $session.LogPath
        Write-MaintenanceStepEvent -Message $cleanupWarning -EventID 2011 -Type Warning
    }
}

$activeStepNames = @()
foreach ($stepId in $stepDisplayNames.Keys) {
    if ($script:stepEnabled[$stepId]) {
        $activeStepNames += $stepDisplayNames[$stepId]
    }
}

# Erwartete Dauern aus den juengsten Tageslogs (rollierender Median).
# Die Tabelle oben ist der Rueckfall, solange weniger als zwei Laeufe
# vorliegen oder die Logs nicht lesbar sind. Unterabschnitte (z. B. Steam
# innerhalb von "Spiele aktualisieren") liefern die Zeitanteile fuer
# Zwischenkorrekturen im laufenden Schritt.
$script:progressTiming = @{}
try {
    $progressLogDirectory = Split-Path -Parent $session.LogPath
    $progressTiming = & $maintenanceModule {
        param($Directory, $Names)
        Get-MaintenanceProgressTiming -LogDirectory $Directory -StepNames $Names
    } $progressLogDirectory @($stepDisplayNames.Values)
    if ($null -ne $progressTiming) {
        $script:progressTiming = $progressTiming
        foreach ($name in @($progressTiming.Keys)) {
            $timingEntry = $progressTiming[$name]
            if ($null -ne $timingEntry -and [int]$timingEntry.SampleCount -ge 2 -and [double]$timingEntry.MedianSeconds -ge 1) {
                $stepExpectedMinutes[$name] = [double]$timingEntry.MedianSeconds / 60
            }
        }
    }
}
catch {
    Write-Verbose "Fortschrittsdauern nicht ermittelbar: $($_.Exception.Message)"
}

$stepExpectedSecondsMap = @{}
$totalExpectedSeconds = 0
foreach ($activeStepName in $activeStepNames) {
    $expectedSeconds = [double]$stepExpectedMinutes[$activeStepName] * 60
    $stepExpectedSecondsMap[$activeStepName] = $expectedSeconds
    $totalExpectedSeconds += $expectedSeconds
}

# Zaehler fuer die Statuszeile des Gesamtbalkens (Fortschritt) und fuer
# die Bilanz der Zusammenfassung (nur tatsaechlich ausgefuehrte Schritte).
$script:stepCounter = 0
$script:executedSteps = 0

# Fortschrittsanzeige nur in einer interaktiven Konsole sinnvoll; bei
# Umleitung (Task Scheduler, CI) bleibt sie aus.
$progressEnabled = $false
if ($env:WINMAINTENANCE_TEST_NO_PROGRESS -ne '1' -and $Host.Name -eq 'ConsoleHost') {
    try {
        $progressEnabled = -not [Console]::IsOutputRedirected
    }
    catch {
        $progressEnabled = $false
    }
}

& (Get-Module -Name 'WinMaintenance') {
    param($Enabled, $TotalSeconds, $StepCount, $ExpectedMap, $ActiveNames, $PowerActionState, $SkipState, $AbortState)
    $script:ProgressState = [pscustomobject]@{
        Enabled = $Enabled
        TotalExpectedSeconds = $TotalSeconds
        CompletedSeconds = 0
        CurrentExpectedSeconds = 0
        StepStart = $null
        StepPercent = -1
        StepName = ''
        StepIndex = 0
        StepCount = $StepCount
        StepSubSteps = $null
        StepCompletedShare = 0.0
        StepLogOffset = 0L
        StepPartialLine = ''
        CompletedSubSteps = @{}
        CompletedStepNames = @()
        StepExpectedSeconds = $ExpectedMap
        ActiveStepNames = @($ActiveNames)
        OverallPercent = 0
        PowerActionState = $PowerActionState
        SkipState = $SkipState
        AbortState = $AbortState
        ClassicHostColorsSaved = $false
        OriginalProgressForegroundColor = $null
        OriginalProgressBackgroundColor = $null
    }
} $progressEnabled $totalExpectedSeconds $activeStepNames.Count $stepExpectedSecondsMap $activeStepNames $script:powerActionState $script:skipState $script:abortState

# ------------------------------------------------------------
# Hilfsfunktion: Diagnose-Abschnitt nach einem Schrittfehler sammeln
# ------------------------------------------------------------
function Write-StepDiagnostic {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$StepName,

        [Parameter(Mandatory = $true)]
        [string]$Status,

        [Parameter(Mandatory = $true)]
        [int]$StepExitCode,

        [int]$ProcessExitCode = -1,

        [string]$Message = '',

        [string]$Output = '',

        [string]$ActionText = '',

        [double]$Seconds = 0,

        # Auch fuer einen uebersprungenen Schritt einen Abschnitt anlegen
        # (nur bei zwangsweise beendetem Prozess oder bereits gemeldetem
        # Abschluss; siehe Aufrufer).
        [switch]$CollectSkipped,

        # Verzeichnis mit gesicherten Staging- und Kindprotokollen.
        [string]$AdditionalFiles = '',

        # Prozessaufnahme vor Karenz und Kill (Datei im Aufnahmeordner).
        [string]$PreAbortProcessSnapshot = ''
    )

    # Integrationstests: keine Pakete im Benutzerprofil ablegen.
    if ($env:WINMAINTENANCE_TEST_NO_DIAGNOSTICS -eq '1') {
        return
    }

    # Ein vom Benutzer bewusst uebersprungener Schritt hat keine
    # Fehlerdiagnose. Das Paket enthaelt sonst fast leere Abschnitte und
    # erzeugt bei jedem 'n' zusaetzliche Ausgaben. Ausnahme: Wurde der
    # Schritt-Prozess nach der Karenz zwangsweise beendet oder hatte er sich
    # bereits selbst als erledigt gemeldet, sammelt -CollectSkipped die
    # Aufnahmen (Lauf 26.11.2026, 'Spiele aktualisieren').
    if ($Status -eq 'uebersprungen' -and -not $CollectSkipped) {
        return
    }

    try {
        $zipPath = [IO.Path]::ChangeExtension($session.LogPath, '.zip')
        $sectionPath = & $maintenanceModule {
            param($Name, $State, $StepCode, $ProcessCode, $Text, $OutputText, $ActionText, $Duration, $LogPath, $ExtraFiles, $PreSnapshot)
            New-MaintenanceDiagnosticSection -StepName $Name -Status $State -StepExitCode $StepCode `
                -ProcessExitCode $ProcessCode -Message $Text -Output $OutputText -ActionText $ActionText `
                -DurationSeconds $Duration -LogPath $LogPath -StagingRoot (Get-MaintenanceDiagnosticStagingRoot) `
                -AdditionalFiles $ExtraFiles -PreAbortProcessSnapshot $PreSnapshot
        } $StepName $Status $StepExitCode $ProcessExitCode $Message $Output $ActionText $Seconds $session.LogPath $AdditionalFiles $PreAbortProcessSnapshot

        if (-not [string]::IsNullOrWhiteSpace($sectionPath)) {
            # Pro Abschnitt genau eine Logzeile; das gemeinsame Paket und
            # EventID 2004 entstehen erst am Laufende.
            & $maintenanceModule {
                param($LogPath, $Line)
                $Line | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            } $session.LogPath "Diagnose: $StepName ($Status) gesammelt in $zipPath"
            Write-Host "  Diagnose: $StepName wird im Paket gesammelt ($zipPath)" -ForegroundColor Yellow
        }
    }
    catch {
        $failureMessage = "Diagnose-Paket fuer '$StepName' nicht erstellbar: $($_.Exception.Message)"
        Write-Host "  $failureMessage" -ForegroundColor DarkYellow
        Write-MaintenanceStepEvent -Message $failureMessage -EventID 2005 -Type Warning
    }
}

function Sync-MaintenanceWatchdogState {
    <#
    .SYNOPSIS
        Uebernimmt den Watchdog-Zustand aus der Signaldatei.

    .DESCRIPTION
        Ein de-elevierter Kindprozess kann die Taste 't' selbst verarbeiten
        und die Signaldatei aendern. Vor jeder Tastenauswertung im
        Elternprozess wird der Zustand deshalb nachgezogen.
    #>
    [CmdletBinding()]
    param()

    if ([string]::IsNullOrWhiteSpace($script:watchdogSignalPath)) { return }
    try {
        if (-not (Test-Path -LiteralPath $script:watchdogSignalPath)) { return }
        $script:watchdogDisabled = ((Get-Content -LiteralPath $script:watchdogSignalPath -Raw).Trim() -eq '1')
    }
    catch {
        Write-Verbose "Watchdog-Zustand nicht lesbar: $($_.Exception.Message)"
    }
}

function Sync-MaintenanceSkipState {
    <#
    .SYNOPSIS
        Uebernimmt die Ueberspringstufe aus der Signaldatei.

    .DESCRIPTION
        Ein de-elevierter Kindprozess kann die Taste 'n' selbst verarbeiten
        und die Signaldatei aendern. Vor jeder Tastenauswertung im
        Elternprozess wird der Zustand deshalb nachgezogen.
    #>
    [CmdletBinding()]
    param()

    if ([string]::IsNullOrWhiteSpace($script:skipSignalPath)) { return }
    try {
        if (-not (Test-Path -LiteralPath $script:skipSignalPath)) { return }
        $stage = 0
        $text = (Get-Content -LiteralPath $script:skipSignalPath -Raw).Trim()
        if (-not [int]::TryParse($text, [ref]$stage)) { return }
        $stage = [Math]::Max(0, [Math]::Min(2, $stage))
        if ($stage -gt [int]$script:skipState.stage) {
            # Der Kindprozess hat gedrueckt: als frischen Tastendruck werten,
            # damit ein folgendes 'n' die naechste Stufe erreicht.
            $script:skipState.stage = $stage
            $script:skipState.lastKey = Get-Date
        }
        elseif ($stage -lt [int]$script:skipState.stage) {
            $script:skipState.stage = $stage
            if ($stage -eq 0) { $script:skipState.lastKey = [DateTime]::MinValue }
        }
    }
    catch {
        Write-Verbose "Ueberspring-Zustand nicht lesbar: $($_.Exception.Message)"
    }
}

function Sync-MaintenanceAbortState {
    <#
    .SYNOPSIS
        Uebernimmt die Abbruchstufe aus der Signaldatei.

    .DESCRIPTION
        Ein de-elevierter Kindprozess kann die Taste 'c' selbst verarbeiten
        und die Signaldatei erhoehen. Vor jeder Tastenauswertung im
        Elternprozess wird die Stufe deshalb nachgezogen. Uebernommen wird
        nur eine hoehere Stufe; ein zuvor per Escape zurueckgenommener
        Abbruch bleibt damit zurueckgenommen.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param()

    if ([string]::IsNullOrWhiteSpace($script:abortSignalPath)) { return 0 }
    try {
        if (-not (Test-Path -LiteralPath $script:abortSignalPath)) { return 0 }
        $stage = 0
        $text = (Get-Content -LiteralPath $script:abortSignalPath -Raw).Trim()
        if (-not [int]::TryParse($text, [ref]$stage)) { return 0 }
        $stage = [Math]::Max(0, [Math]::Min(4, $stage))
        if ($stage -gt 0) {
            # Abbruch hat Vorrang, falls durch eine Ueberschneidung beide
            # Signale gesetzt sind.
            if ([int]$script:skipState.stage -gt 0) {
                Clear-MaintenanceSkipState
            }
            return (Sync-TuiAbortState -State $script:abortState -Stage $stage)
        }
        # Ein Kindprozess hat von Abbruch auf Ueberspringen gewechselt: Die
        # Abbruchdatei steht auf 0, waehrend das Skip-Signal gesetzt ist.
        # Abbruch Stufe 4 ist nicht zuruecknehmbar und bleibt bestehen.
        if ([int]$script:abortState.stage -gt 0 -and [int]$script:abortState.stage -le 3 -and [int]$script:skipState.stage -gt 0) {
            $script:abortState.stage = 0
            $script:abortState.lastKey = [DateTime]::MinValue
        }
        return 0
    }
    catch {
        Write-Verbose "Abbruch-Zustand nicht lesbar: $($_.Exception.Message)"
        return 0
    }
}

function Clear-MaintenanceSkipState {
    <#
    .SYNOPSIS
        Setzt den Ueberspringzustand nach einem Schritt zurueck.
    #>
    [CmdletBinding()]
    param()

    $script:skipState.stage = 0
    $script:skipState.lastKey = [DateTime]::MinValue
    if ([string]::IsNullOrWhiteSpace($script:skipSignalPath)) { return }
    try {
        Set-Content -LiteralPath $script:skipSignalPath -Value '0' -Encoding Ascii
    }
    catch {
        Write-Verbose "Ueberspring-Signal nicht zuruecksetzbar: $($_.Exception.Message)"
    }
}

function Read-MaintenanceAbortKey {
    <#
    .SYNOPSIS
        Liest eine anstehende Taste und aktualisiert den Abbruchzustand.

    .DESCRIPTION
        Wird aus den Watchdog-Schleifen aufgerufen. Ohne Konsole oder bei
        umgeleiteter Eingabe passiert nichts. Die Meldung jeder neuen Stufe
        erscheint auf der Konsole und im Log. Die Taste 't' schaltet den
        Watchdog ein oder aus, 'n' ueberspringt den aktuellen Schritt.
    #>
    [CmdletBinding()]
    param()

    # Interaktive Ereignisse mit Uhrzeit protokollieren, damit sich der
    # Ablauf im Tageslog auch zeitlich nachvollziehen laesst.
    function Write-MaintenanceInteractionLog {
        param([string]$Message)

        if ([string]::IsNullOrWhiteSpace($Message)) { return }
        $line = '[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $Message
        $line | Write-MaintenanceStepLog -LogPath $session.LogPath
    }

    Sync-MaintenanceWatchdogState
    Sync-MaintenanceSkipState

    # Ein de-elevierter Kindprozess kann das 'c' selbst gelesen und die
    # Signaldatei erhoeht haben. Die Stufe vor der eigenen Tastenauswertung
    # uebernehmen, damit der Abbruch nicht verloren geht.
    $abortStageBeforeSync = [int]$script:abortState.stage
    $syncedAbortStage = Sync-MaintenanceAbortState
    if ($syncedAbortStage -gt 0) {
        $syncedMessage = Get-TuiAbortMessage -Stage $syncedAbortStage
        if (-not [string]::IsNullOrWhiteSpace($syncedMessage)) {
            Write-Host $syncedMessage -ForegroundColor Yellow
            Write-MaintenanceInteractionLog -Message $syncedMessage
            Write-MaintenanceStepEvent -Message $syncedMessage -EventID 2006 -Type Warning
        }
    }
    elseif ($abortStageBeforeSync -gt 0 -and [int]$script:abortState.stage -eq 0 -and [int]$script:skipState.stage -gt 0) {
        $switchedMessage = 'Abbruch durch Ueberspringen ersetzt: ' + (Get-TuiSkipMessage -Stage $script:skipState.stage)
        if (-not [string]::IsNullOrWhiteSpace($switchedMessage)) {
            Write-Host $switchedMessage -ForegroundColor Yellow
            Write-MaintenanceInteractionLog -Message $switchedMessage
            Write-MaintenanceStepEvent -Message $switchedMessage -EventID 2014 -Type Warning
        }
    }

    # Testhaken: Abbruchstufe ohne echte Tastatur setzen (Integrationstest).
    $testStage = $env:WINMAINTENANCE_TEST_ABORT_STAGE
    if (-not [string]::IsNullOrWhiteSpace($testStage)) {
        $stage = [int]$testStage
        if ($stage -gt [int]$script:abortState.stage) {
            $script:abortState.stage = $stage
            try { Set-Content -LiteralPath $script:abortSignalPath -Value $stage -Encoding Ascii } catch { Write-Verbose "Abbruchsignal nicht schreibbar: $($_.Exception.Message)" }
            $message = Get-TuiAbortMessage -Stage $stage
            Write-Host $message -ForegroundColor Yellow
            Write-MaintenanceStepEvent -Message $message -EventID 2006 -Type Warning
        }
        return
    }

    try {
        if ([Console]::IsInputRedirected) { return }
        if (-not [Console]::KeyAvailable) { return }
        $key = [Console]::ReadKey($true)
    }
    catch {
        return
    }

    # Taste 't' schaltet den Watchdog fuer den restlichen Lauf um. Die
    # Zeitmessung laeuft weiter; nur die automatischen Abbruchaktionen
    # entfallen im deaktivierten Modus.
    if ($key.Key -eq 'T') {
        $script:watchdogDisabled = Update-TuiWatchdogState -Disabled $script:watchdogDisabled -Key $key
        try {
            Set-Content -LiteralPath $script:watchdogSignalPath -Value $(if ($script:watchdogDisabled) { '1' } else { '0' }) -Encoding Ascii
        }
        catch {
            Write-Verbose "Watchdog-Signal nicht schreibbar: $($_.Exception.Message)"
        }
        $watchdogMessage = if ($script:watchdogDisabled) {
            'Watchdog deaktiviert: Wartungsschritte duerfen beliebig lange laufen (nochmal t aktiviert ihn wieder).'
        }
        else {
            'Watchdog aktiviert: Die Zeitlimits der Wartungsschritte gelten wieder.'
        }
        Write-Host $watchdogMessage -ForegroundColor Yellow
        Write-MaintenanceInteractionLog -Message $watchdogMessage
        Write-MaintenanceStepEvent -Message $watchdogMessage -EventID 2013 -Type Information
        return
    }

    # Aktion nach Wartungsende mit s (Shutdown) oder r (Neustart) umschalten.
    # Die Aktionen schliessen sich aus; der Wechsel protokolliert deshalb
    # auch die deaktivierte Gegenaktion.
    if ($key.Key -eq 'S' -or $key.Key -eq 'R') {
        $previousPowerAction = $script:powerActionState.Value
        $script:powerActionState.Value = Update-TuiPowerActionState -Action $script:powerActionState.Value -Key $key
        $powerMessage = switch ($script:powerActionState.Value) {
            'Shutdown' {
                if ($previousPowerAction -eq 'Reboot') {
                    'Neustart nach Wartungsende deaktiviert; Shutdown aktiviert (nochmal s nimmt das zurueck).'
                }
                else {
                    'Shutdown nach Wartungsende aktiviert (nochmal s nimmt das zurueck).'
                }
            }
            'Reboot' {
                if ($previousPowerAction -eq 'Shutdown') {
                    'Shutdown nach Wartungsende deaktiviert; Neustart aktiviert (nochmal r nimmt das zurueck).'
                }
                else {
                    'Neustart nach Wartungsende aktiviert (nochmal r nimmt das zurueck).'
                }
            }
            default {
                if ($key.Key -eq 'S') { 'Shutdown nach Wartungsende deaktiviert.' }
                else { 'Neustart nach Wartungsende deaktiviert.' }
            }
        }
        Write-Host $powerMessage -ForegroundColor Yellow
        Write-MaintenanceInteractionLog -Message $powerMessage
        Write-MaintenanceStepEvent -Message $powerMessage -EventID 2007 -Type Information
        return
    }

    # Taste 'n' ueberspringt den aktuellen Schritt. Anders als 'c' beendet
    # sie den Lauf nicht: Nach dem Schritt folgt der naechste. Ein 'n' im
    # Abbruchmodus (Stufen 1 bis 3) wechselt zu 'n'; bei Abbruch Stufe 4 ist
    # der Prozessbaum bereits unterwegs und der Wechsel nicht mehr moeglich.
    if ($key.Key -eq 'N') {
        $transition = Update-TuiControlState -AbortState $script:abortState -SkipState $script:skipState -Key $key
        if ($transition.Blocked -eq 'AbortStage4') {
            $blockedMessage = 'Ueberspringen nicht mehr moeglich: Abbruch Stufe 4 beendet den Prozessbaum bereits.'
            Write-Host $blockedMessage -ForegroundColor Yellow
            Write-MaintenanceInteractionLog -Message $blockedMessage
            Write-MaintenanceStepEvent -Message $blockedMessage -EventID 2015 -Type Information
            return
        }
        if (-not $transition.Changed) { return }

        # Zuerst die alte Signaldatei loeschen, dann die neue schreiben.
        if ($transition.Switched) {
            try { Set-Content -LiteralPath $script:abortSignalPath -Value '0' -Encoding Ascii } catch { Write-Verbose "Abbruchsignal nicht zuruecksetzbar: $($_.Exception.Message)" }
        }
        try { Set-Content -LiteralPath $script:skipSignalPath -Value $transition.SkipStage -Encoding Ascii } catch { Write-Verbose "Ueberspring-Signal nicht schreibbar: $($_.Exception.Message)" }

        $skipMessage = if ($transition.Switched) {
            'Abbruch durch Ueberspringen ersetzt: ' + (Get-TuiSkipMessage -Stage $transition.SkipStage)
        }
        else {
            Get-TuiSkipMessage -Stage $transition.SkipStage
        }
        if ([string]::IsNullOrWhiteSpace($skipMessage)) { return }
        Write-Host $skipMessage -ForegroundColor Yellow
        Write-MaintenanceInteractionLog -Message $skipMessage
        Write-MaintenanceStepEvent -Message $skipMessage -EventID 2014 -Type Warning
        return
    }

    # Escape nimmt Ueberspringen bzw. einen Abbruch der Stufen 1 bis 3
    # zurueck; Abbruch Stufe 4 bleibt bestehen.
    if ($key.Key -eq 'Escape') {
        $previousSkipStage = [int]$script:skipState.stage
        $previousAbortStage = [int]$script:abortState.stage
        $transition = Update-TuiControlState -AbortState $script:abortState -SkipState $script:skipState -Key $key
        if (-not $transition.Changed) { return }

        if ($transition.SkipStage -eq 0 -and $previousSkipStage -gt 0) {
            try { Set-Content -LiteralPath $script:skipSignalPath -Value '0' -Encoding Ascii } catch { Write-Verbose "Ueberspring-Signal nicht zuruecksetzbar: $($_.Exception.Message)" }
            $skipMessage = "Ueberspringen zurueckgenommen (vorherige Stufe $previousSkipStage): der aktuelle Schritt laeuft weiter."
            Write-Host $skipMessage -ForegroundColor Green
            Write-MaintenanceInteractionLog -Message $skipMessage
            Write-MaintenanceStepEvent -Message $skipMessage -EventID 2015 -Type Information
        }
        if ($transition.AbortStage -eq 0 -and $previousAbortStage -gt 0) {
            try { Set-Content -LiteralPath $script:abortSignalPath -Value '0' -Encoding Ascii } catch { Write-Verbose "Abbruchsignal nicht zuruecksetzbar: $($_.Exception.Message)" }
            $message = "Abbruch zurueckgenommen (vorherige Stufe $previousAbortStage): der Lauf wird fortgesetzt."
            Write-Host $message -ForegroundColor Green
            Write-MaintenanceInteractionLog -Message $message
            Write-MaintenanceStepEvent -Message $message -EventID 2009 -Type Information
        }
        return
    }

    # Nur 'c' und Strg+C aendern den Abbruchzustand. Ein 'c' im
    # Ueberspringmodus (Stufe 1) wechselt zum Abbruch und beginnt bei Stufe 1;
    # bei Ueberspringen Stufe 2 wird der Schritt bereits beendet.
    if ($key.Key -ne 'C') { return }
    $transition = Update-TuiControlState -AbortState $script:abortState -SkipState $script:skipState -Key $key
    if ($transition.Blocked -eq 'SkipStage2') {
        $blockedMessage = 'Abbruch nicht mehr moeglich: Ueberspringen Stufe 2 beendet den Schritt bereits.'
        Write-Host $blockedMessage -ForegroundColor Yellow
        Write-MaintenanceInteractionLog -Message $blockedMessage
        Write-MaintenanceStepEvent -Message $blockedMessage -EventID 2015 -Type Information
        return
    }
    if (-not $transition.Changed) { return }

    # Zuerst die alte Signaldatei loeschen, dann die neue schreiben.
    if ($transition.Switched) {
        try { Set-Content -LiteralPath $script:skipSignalPath -Value '0' -Encoding Ascii } catch { Write-Verbose "Ueberspring-Signal nicht zuruecksetzbar: $($_.Exception.Message)" }
    }
    try { Set-Content -LiteralPath $script:abortSignalPath -Value $transition.AbortStage -Encoding Ascii } catch { Write-Verbose "Abbruchsignal nicht schreibbar: $($_.Exception.Message)" }

    $message = Get-TuiAbortMessage -Stage $transition.AbortStage
    if ($transition.Switched) {
        $message = 'Ueberspringen durch Abbruch ersetzt: ' + $message
    }
    if ([string]::IsNullOrWhiteSpace($message)) { return }
    Write-Host $message -ForegroundColor Yellow
    Write-MaintenanceInteractionLog -Message $message
    Write-MaintenanceStepEvent -Message $message -EventID 2006 -Type Warning
}

function Wait-MaintenanceOutputTask {
    <#
    .SYNOPSIS
        Liest die Ausgabe eines Schrittprozesses mit Zeitlimit ein.

    .DESCRIPTION
        'ReadToEndAsync' wird erst fertig, wenn alle Schreibenden die Pipe
        geschlossen haben. Ein Enkelprozess, der die Handles erbt, kann sie
        nach dem Ende des Schrittprozesses offen halten; ohne Limit blockiert
        der Elternprozess dann beliebig lange und liest in dieser Zeit keine
        Abbruchtasten (Lauf 02.12.2026: rund 21 Minuten).

        Die Funktion wartet hoechstens TimeoutSeconds, verarbeitet in dieser
        Zeit weiter Tasten und meldet eine nicht vollstaendig gelesene
        Ausgabe als Warnung. Der Lauf faehrt anschliessend fort.

    .PARAMETER Task
        Laufende Aufgabe aus 'StandardOutput.ReadToEndAsync()' oder
        'StandardError.ReadToEndAsync()'.

    .PARAMETER StepName
        Anzeigename des Schritts fuer die Meldung.

    .PARAMETER StreamName
        Bezeichnung des Stroms (Standardausgabe/Standardfehlerausgabe).

    .PARAMETER TimeoutSeconds
        Maximale Wartezeit; Standard 10 Sekunden.

    .OUTPUTS
        System.String - gelesene Ausgabe oder leer bei Zeitueberschreitung.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        $Task,

        [Parameter(Mandatory = $true)]
        [string]$StepName,

        [string]$StreamName = 'Ausgabe',

        [int]$TimeoutSeconds = 10
    )

    if ($null -eq $Task) { return '' }

    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    while (-not $Task.IsCompleted -and $watch.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        Read-MaintenanceAbortKey
        Start-Sleep -Milliseconds 100
    }

    if ($Task.IsCompleted) {
        try { return [string]$Task.GetAwaiter().GetResult() }
        catch {
            Write-Verbose "Schrittausgabe nicht lesbar: $($_.Exception.Message)"
            return ''
        }
    }

    $elapsed = [int][Math]::Ceiling($watch.Elapsed.TotalSeconds)
    $message = "Schrittausgabe ($StreamName) von '$StepName' nach $elapsed s nicht vollstaendig gelesen; ein Enkelprozess haelt die Pipe offen. Der Lauf faehrt fort."
    Write-Host "  $message" -ForegroundColor Yellow
    $message | Write-MaintenanceStepLog -LogPath $session.LogPath
    Write-MaintenanceStepEvent -Message $message -EventID 2016 -Type Warning
    return ''
}

function Remove-MaintenanceContextTask {
    <#
    .SYNOPSIS
        Beendet und entfernt liegen gebliebene Kontext-Aufgaben des Laufs.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Low')]
    param()

    if (-not $PSCmdlet.ShouldProcess('WinMaintenance_Context_*', 'Kontext-Aufgaben beenden und entfernen')) { return }

    # Nur Aufgaben dieses Laufs entfernen. Die Lauf-Kennung steckt im
    # Tasknamen; ohne sie bleibt das bisherige weite Muster als Rueckfall.
    $taskPattern = 'WinMaintenance_Context_*'
    if (-not [string]::IsNullOrWhiteSpace($script:maintenanceRunId)) {
        $taskPattern = 'WinMaintenance_Context_' + $script:maintenanceRunId + '_*'
    }

    try {
        $contextTasks = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -like $taskPattern })
        foreach ($contextTask in $contextTasks) {
            try { Stop-ScheduledTask -TaskName $contextTask.TaskName -ErrorAction SilentlyContinue } catch { Write-Verbose "Scheduled Task nicht stoppbar: $($_.Exception.Message)" }
            try { Unregister-ScheduledTask -TaskName $contextTask.TaskName -Confirm:$false -ErrorAction SilentlyContinue } catch { Write-Verbose "Scheduled Task nicht entfernbar: $($_.Exception.Message)" }
        }
    }
    catch {
        Write-Verbose "Scheduled-Task-Bereinigung nicht moeglich: $($_.Exception.Message)"
    }

    # Stop-ScheduledTask beendet nur die Aufgabeninstanz. Den von ihr
    # gestarteten Prozessbaum (Wrapper -> cmd -> PowerShell -> Launcher)
    # beendet die PID-Datei des Wrappers. Ohne diesen Schritt liefen die
    # Spiele-Launcher nach einem Abbruch weiter (Lauf 10.12.2026).
    if ($null -ne $maintenanceModule) {
        try {
            & $maintenanceModule {
                param($RunId)
                Stop-MaintenanceContextProcess -RunId $RunId | Out-Null
            } $script:maintenanceRunId
        }
        catch {
            Write-Verbose "Prozessbaum-Bereinigung nicht moeglich: $($_.Exception.Message)"
        }
    }
}

# ------------------------------------------------------------
# Hilfsfunktion: fuehrt einen Schritt aus und liefert den Schritt-Exit-Code
# ------------------------------------------------------------
function Invoke-MaintenanceStep {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$DisplayName,

        [Parameter(Mandatory = $true)]
        [scriptblock]$Action,

        [Parameter(Mandatory = $true)]
        [int]$StepExitCode,

        # 0 = Watchdog deaktiviert. Sonst maximale erlaubte Laufzeit in Minuten.
        [int]$WatchdogMinutes = 0,

        # Bekannte Unterpunkte in der Reihenfolge des Laufs. Sie ergaenzen
        # bzw. ersetzen die historischen Anteile aus den Tageslogs; der
        # Fortschrittsbalken zeigt damit auch beim ersten Lauf 'Unterpunkt i/n'.
        [string[]]$SubStepNames = @(),

        # Kein sanfter Abbruch und keine Karenzzeit: Ueberschreitet der Schritt
        # sein Zeitlimit, wird der Prozessbaum sofort beendet. Fuer Schritte
        # ohne eigenes Fenster ist ein sanfter Abbruch wirkungslos; siehe
        # Kommentar im Timeout-Zweig.
        [switch]$ImmediateKillOnTimeout,

        # Verborgener Unterpunkt eines Hauptpunkts: eigenes Zeitlimit und
        # eigene Ausfuehrung, aber kein eigener Schrittzaehler und keine
        # Aufnahme in die Schrittbilanz.
        [switch]$SubStep
    )

    # Im Integrationstest keine separaten Prozesse starten, damit die global
    # definierten Mocks im Kindprozess greifen. Im echten Lauf laeuft jeder
    # Schritt im Kindprozess, auch ohne Watchdog, damit c/Strg+C dort ankommen.
    $useSynchronous = ($env:WINMAINTENANCE_TEST_CONTEXT -eq 'Current')
    if ($useSynchronous) {
        $WatchdogMinutes = 0
    }

    # Tasten, die waehrend eines Schritts ohne Watchdog gedrueckt wurden,
    # vor der Entscheidung ueber den naechsten Schritt auswerten.
    Read-MaintenanceAbortKey

    # Nach einem Benutzerabbruch laufen keine weiteren Schritte.
    if (Test-TuiAbortStopAfterStep -State $script:abortState) {
        $abortReason = Get-TuiAbortMessage -Stage $script:abortState.stage
        Write-Host "Schritt '$DisplayName' wegen Benutzerabbruch uebersprungen." -ForegroundColor Yellow
        Write-MaintenanceStepResult -Name $DisplayName -Status 'uebersprungen' -Reason $abortReason
        Write-MaintenanceStepEvent -Message "Schritt '$DisplayName' uebersprungen: $abortReason" -EventID (Get-StepEventId -StepId $StepExitCode -Kind Skipped) -Type Warning
        if (-not $SubStep -and -not [string]::IsNullOrWhiteSpace($DisplayName) -and -not $script:skippedSteps.Contains($DisplayName)) {
            $script:skippedSteps.Add($DisplayName) | Out-Null
        }
        return 0
    }

    # Ein zwischen zwei Schritten gedruecktes 'n' ueberspringt den jetzt
    # anstehenden Schritt; danach laeuft die Wartung normal weiter.
    if (Test-TuiSkipRequested -State $script:skipState) {
        $skipReason = Get-TuiSkipMessage -Stage $script:skipState.stage
        Write-Host "Schritt '$DisplayName' wegen Ueberspringen ausgelassen; der Lauf setzt mit dem naechsten Schritt fort." -ForegroundColor Yellow
        Write-MaintenanceStepResult -Name $DisplayName -Status 'uebersprungen' -Reason $skipReason
        Write-MaintenanceStepEvent -Message "Schritt '$DisplayName' uebersprungen: $skipReason" -EventID (Get-StepEventId -StepId $StepExitCode -Kind Skipped) -Type Warning
        if (-not $SubStep -and -not [string]::IsNullOrWhiteSpace($DisplayName) -and -not $script:skippedSteps.Contains($DisplayName)) {
            $script:skippedSteps.Add($DisplayName) | Out-Null
        }
        Clear-MaintenanceSkipState
        return 0
    }

    Write-Host "`n>>> Starte: $DisplayName" -ForegroundColor Yellow
    $stepStopwatch = [System.Diagnostics.Stopwatch]::StartNew()

    if (-not $SubStep) {
        $script:stepCounter = $script:stepCounter + 1
        $script:executedSteps = $script:executedSteps + 1
    }
    $expectedMinutes = 2
    if ($stepExpectedMinutes.ContainsKey($DisplayName)) {
        $expectedMinutes = $stepExpectedMinutes[$DisplayName]
    }
    $module = Get-Module -Name 'WinMaintenance'
    $subSteps = @{}
    if ($null -ne $script:progressTiming -and $script:progressTiming.ContainsKey($DisplayName)) {
        $timingEntry = $script:progressTiming[$DisplayName]
        if ($null -ne $timingEntry -and $null -ne $timingEntry.SubSteps) {
            $subSteps = $timingEntry.SubSteps
        }
    }
    if ($SubStepNames.Count -gt 0) {
        # Reihenfolge des Laufs ist massgeblich. Historische Zeitanteile
        # bleiben erhalten, neue Eintraege bekommen den Rest gleichmaessig.
        $orderedSubSteps = [ordered]@{}
        $fallbackShare = 1.0 / [Math]::Max(1, $SubStepNames.Count)
        $shareSum = 0.0
        foreach ($subStepName in $SubStepNames) {
            if ([string]::IsNullOrWhiteSpace($subStepName)) {
                continue
            }
            $share = $fallbackShare
            if ($subSteps -is [System.Collections.IDictionary] -and $subSteps.Contains($subStepName)) {
                $share = [double]$subSteps[$subStepName]
            }
            $orderedSubSteps[$subStepName] = $share
            $shareSum += $share
        }
        if ($shareSum -gt 0) {
            foreach ($subStepKey in @($orderedSubSteps.Keys)) {
                $orderedSubSteps[$subStepKey] = [double]$orderedSubSteps[$subStepKey] / $shareSum
            }
        }
        $subSteps = $orderedSubSteps
    }
    if (-not $SubStep) {
        & $module {
            param($Name, $Seconds, $Index, $SubSteps)
            Write-MaintenanceProgress -StepName $Name -ExpectedSeconds $Seconds -StepIndex $Index -SubSteps $SubSteps
        } $DisplayName ($expectedMinutes * 60) $script:stepCounter $subSteps
    }

    if ($useSynchronous) {
        # Testkontext: synchron ausfuehren, damit die Mocks greifen. Die
        # Markerdatei wird wie im Kindprozess bereitgestellt, damit eine
        # Teilueberspringung (z. B. Windows-Updates ohne PSWindowsUpdate) in
        # der Abschlussmeldung erscheint.
        $syncMarkerDirectory = Join-Path ([IO.Path]::GetTempPath()) ('WinMaintenance_SyncMarker_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $syncMarkerDirectory -Force | Out-Null
        $syncMarkerPath = Join-Path $syncMarkerDirectory 'abgeschlossen.txt'
        $previousSyncMarkerPath = $env:WINMAINTENANCE_STEP_DONE_MARKER
        $env:WINMAINTENANCE_STEP_DONE_MARKER = $syncMarkerPath
        try {
            try {
                & $Action | Out-Null
                $stepStopwatch.Stop()
                $seconds = [math]::Round($stepStopwatch.Elapsed.TotalSeconds, 1)
                if (-not $SubStep) { & $module { Write-MaintenanceProgress -CompleteStep } }
                $partialMessage = & $module {
                    param($Path, $Name)
                    Get-MaintenanceStepPartialSkip -Path $Path -Name $Name
                } $syncMarkerPath $DisplayName
                if ([string]::IsNullOrWhiteSpace($partialMessage)) {
                    Write-Host "$DisplayName in $seconds Sekunden abgeschlossen, Exit-Code = 0" -ForegroundColor Green
                }
                else {
                    Write-Host "$DisplayName in $seconds Sekunden abgeschlossen, Exit-Code = 0 ($partialMessage)" -ForegroundColor Yellow
                }
                return 0
            }
            catch {
                $stepStopwatch.Stop()
                $seconds = [math]::Round($stepStopwatch.Elapsed.TotalSeconds, 1)
                if (-not $SubStep) { & $module { Write-MaintenanceProgress -CompleteStep } }
                Write-Host "$DisplayName fehlgeschlagen: $($_.Exception.Message)" -ForegroundColor Red
                Write-StepDiagnostic -StepName $DisplayName -Status 'gescheitert' -StepExitCode $StepExitCode `
                    -ProcessExitCode $StepExitCode -Message $_.Exception.Message -ActionText $Action.ToString() -Seconds $seconds
                Write-Host "$DisplayName in $seconds Sekunden abgeschlossen, Exit-Code = $StepExitCode" -ForegroundColor Red
                return $StepExitCode
            }
        }
        finally {
            if ($null -eq $previousSyncMarkerPath) {
                Remove-Item Env:\WINMAINTENANCE_STEP_DONE_MARKER -ErrorAction SilentlyContinue
            }
            else {
                $env:WINMAINTENANCE_STEP_DONE_MARKER = $previousSyncMarkerPath
            }
            Remove-Item -LiteralPath $syncMarkerDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # Watchdog aktiv: Aktion in separatem Prozess ausfuehren, damit sie bei
    # Ueberschreitung des Zeitlimits beendet werden kann. Der Kindprozess
    # schreibt wie bisher in dieselbe Logdatei; Standardausgabe und
    # -fehlerausgabe werden zusaetzlich aufgefangen. Die Ausfuehrung nutzt
    # bewusst System.Diagnostics.Process, weil Start-Process bei Umleitung
    # keinen zuverlaessigen ExitCode liefert.
    $watchdogTimeoutMs = if ($WatchdogMinutes -gt 0) {
        [int]([TimeSpan]::FromMinutes($WatchdogMinutes).TotalMilliseconds)
    }
    else {
        [int]::MaxValue
    }
    $gracePeriodSeconds = 30

    # Laufzeitdateien des Schritts liegen im temporaeren Arbeitsverzeichnis
    # des Laufs (temp_WinMaintenance) und damit ausserhalb des Benutzer-Temps.
    # Der Schritt 'Datentraegerbereinigung' leert das Benutzer-Temp als ersten
    # Unterpunkt; lagen Aufnahmeordner und Steuerdateien dort, wurden sie vor
    # dem eigentlichen Schritt geloescht. Im Lauf 13.12.2026 fehlte dadurch die
    # Prozessaufnahme vor dem Watchdog-Kill von 'cleanmgr'.
    $stagingRoot = & $maintenanceModule { Get-MaintenanceStagingRoot }
    $tempScriptPath = Join-Path $stagingRoot "WinMaintenanceStep_$([guid]::NewGuid().ToString('N')).ps1"
    $modulePath = Join-Path $PSScriptRoot '..\WinMaintenance\WinMaintenance.psd1'
    $escapedModulePath = $modulePath.Replace("'", "''")
    $logPath = $session.LogPath
    $escapedLogPath = $logPath.Replace("'", "''")

    # Der Kindprozess kennt nur den Quelltext der Aktion. Skriptvariablen, die
    # die Aktion referenziert (z. B. die TUI-Unteroptionen), werden deshalb als
    # Zuweisungen vorangestellt; sonst waeren sie dort leer und die Optionen
    # wirkungslos.
    $scriptValues = @{}
    foreach ($variable in (Get-Variable -Scope Script)) {
        $scriptValues[$variable.Name] = $variable.Value
    }
    $preludeEntries = & $maintenanceModule {
        param($Block, $Values)
        Get-MaintenanceActionPrelude -ScriptBlock $Block -Values $Values
    } $Action $scriptValues
    $preludeLines = @()
    foreach ($entry in $preludeEntries) {
        if ([string]::IsNullOrEmpty([string]$entry.Literal)) {
            Write-Warning "Skriptvariable '$($entry.Name)' (Typ $($entry.TypeName)) kann nicht in den Kindprozess uebernommen werden und fehlt dort."
            continue
        }
        $preludeLines += "`$script:$($entry.Name) = $($entry.Literal)"
    }
    $preludeText = $preludeLines -join "`r`n"

    $failureMarker = & $maintenanceModule { Get-MaintenanceFailureMarker }

    # Marker, den der Kindprozess unmittelbar nach der Rueckkehr seiner
    # Aktion setzt. Bleibt der Prozess danach beim Beenden haengen, kann der
    # Elternprozess die Arbeit als erledigt werten und den Rest beenden
    # (Lauf 26.11.2026: Abschluss gemeldet, Prozess lief weiter).
    $actionDoneMarkerPath = Join-Path $stagingRoot ('WinMaintenance_ActionDone_' + [guid]::NewGuid().ToString('N') + '.txt')
    $escapedActionDoneMarkerPath = $actionDoneMarkerPath.Replace("'", "''")

    $childScript = @"
`$ErrorActionPreference = 'Stop'
try {
    Import-Module '$escapedModulePath' -Force
    `$maintenanceModule = Get-Module -Name 'WinMaintenance'
    & `$maintenanceModule { param(`$LogPath) `$script:MaintenanceLogFile = `$LogPath } '$escapedLogPath'
$preludeText
    & {
$($Action.ToString())
    } | Out-Null
    [IO.File]::WriteAllText('$escapedActionDoneMarkerPath', 'ok')
    exit 0
}
catch {
    # Teil-Exit-Code aus der Ausnahme uebernehmen (Datenschluessel
    # 'MaintenanceExitCode', z. B. die Anbieter-Bitmaske von
    # 'Spiele aktualisieren'); ohne Schluessel bleibt es bei 1.
    `$childExitCode = 1
    if (`$null -ne `$_.Exception.Data -and `$_.Exception.Data.Contains('MaintenanceExitCode')) {
        `$childExitCode = [int]`$_.Exception.Data['MaintenanceExitCode']
    }
    # Nur fuer die Markerzeile auf UTF-8 umstellen. Eine globale Umstellung
    # bereits beim Start wuerde verschachtelte Kindprozesse (z. B.
    # benutzereigene Skripte) zu einer anderen Codepage als ihrer
    # Konsolenausgabe zwingen und Umlaute in deren Logausgabe zerstoeren.
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding(`$false)
    [Console]::Error.WriteLine('$failureMarker' + `$_.Exception.Message)
    if (-not [string]::IsNullOrWhiteSpace(`$_.ScriptStackTrace)) {
        [Console]::Error.WriteLine(`$_.ScriptStackTrace.Trim())
    }
    exit `$childExitCode
}
"@

    [IO.File]::WriteAllText($tempScriptPath, $childScript, (New-Object Text.UTF8Encoding $true))

    # Aufnahmeordner fuer Staging- und Kindprotokolle. Wird ein Schritt
    # abgebrochen oder nach der Karenz beendet, sichern die Kindprozesse ihre
    # Zwischenprotokolle hierher; Write-StepDiagnostic uebernimmt sie in den
    # Diagnose-Abschnitt. Der Marker dokumentiert die eigene
    # Abschlussmeldung des Schritts (Lauf 26.11.2026, 'Spiele aktualisieren').
    $captureDirectory = Join-Path $stagingRoot ('WinMaintenance_Capture_' + [guid]::NewGuid().ToString('N'))
    try {
        New-Item -ItemType Directory -Path $captureDirectory -Force | Out-Null
    }
    catch {
        Write-Verbose "Aufnahmeordner nicht erstellbar: $($_.Exception.Message)"
        $captureDirectory = ''
    }
    $completionMarkerPath = if ([string]::IsNullOrWhiteSpace($captureDirectory)) { '' } else { Join-Path $captureDirectory 'abgeschlossen.txt' }
    $previousCaptureDirectory = $env:WINMAINTENANCE_DIAGNOSTIC_CAPTURE
    $previousMarkerPath = $env:WINMAINTENANCE_STEP_DONE_MARKER
    $env:WINMAINTENANCE_DIAGNOSTIC_CAPTURE = $captureDirectory
    $env:WINMAINTENANCE_STEP_DONE_MARKER = $completionMarkerPath

    # Aufnahme des Prozessbaums VOR Karenz und Kill. Sie zeigt, woran der
    # Schritt haengt; die Aufnahme im Diagnose-Abschnitt entsteht erst nach dem
    # Beenden und kann den haengenden Prozess nicht mehr enthalten.
    $preAbortSnapshotPath = if ([string]::IsNullOrWhiteSpace($captureDirectory)) { '' } else { Join-Path $captureDirectory 'prozesse-vor-abbruch.txt' }
    $preAbortSnapshotState = @{ Written = $false }
    $writePreAbortSnapshot = {
        param([string]$Phase)

        if ($preAbortSnapshotState.Written -or [string]::IsNullOrWhiteSpace($preAbortSnapshotPath)) { return }
        $processId = 0
        try {
            if ($null -ne $process) { $processId = $process.Id }

            # Der Aufnahmeordner kann durch einen vorherigen Unterpunkt
            # (z. B. Temp-Bereinigung) entfernt worden sein. Vor dem Schreiben
            # erneut anlegen; erst nach erfolgreichem Schreiben als erledigt
            # markieren, damit ein spaeterer Versuch moeglich bleibt.
            $snapshotParent = Split-Path -Parent $preAbortSnapshotPath
            if (-not [string]::IsNullOrWhiteSpace($snapshotParent) -and -not (Test-Path -LiteralPath $snapshotParent)) {
                New-Item -ItemType Directory -Path $snapshotParent -Force | Out-Null
            }

            $snapshotText = & $maintenanceModule {
                param($PhaseText, $RootProcessId)
                Get-MaintenanceProcessSnapshot -Phase $PhaseText -RootProcessId $RootProcessId
            } $Phase $processId
            [IO.File]::WriteAllText($preAbortSnapshotPath, [string]$snapshotText, (New-Object Text.UTF8Encoding($true)))
            $preAbortSnapshotState.Written = $true
        }
        catch {
            Write-Verbose "Prozessaufnahme vor dem Abbruch nicht erstellbar: $($_.Exception.Message)"
        }
    }

    $process = $null
    $outTask = $null
    $errTask = $null
    $stepOutput = ''
    try {
        $startInfo = New-Object System.Diagnostics.ProcessStartInfo
        $startInfo.FileName = $powerShellPath
        $startInfo.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$tempScriptPath`""
        $startInfo.UseShellExecute = $false
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.RedirectStandardInput = $true
        $startInfo.StandardOutputEncoding = New-Object System.Text.UTF8Encoding($false)
        $startInfo.StandardErrorEncoding = New-Object System.Text.UTF8Encoding($false)
        $startInfo.CreateNoWindow = $true
        $startInfo.WorkingDirectory = $PWD.Path

        $process = New-Object System.Diagnostics.Process
        $process.StartInfo = $startInfo
        $null = $process.Start()

        # Standardeingabe sofort schliessen, damit im Kindprozess keine
        # (unsichtbare) Eingabeaufforderung haengen bleibt.
        try { $process.StandardInput.Close() } catch { Write-Verbose "Standardeingabe nicht schliessbar: $($_.Exception.Message)" }

        $outTask = $process.StandardOutput.ReadToEndAsync()
        $errTask = $process.StandardError.ReadToEndAsync()

        $watchdogStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $completed = $false
        $timedOut = $false
        $killed = $false
        $abortMessage = $null
        $skipMessage = $null
        $skipStage = 0
        $actionDoneSeenAt = $null
        $actionCompletedSilently = $false

        do {
            $abortWithdrawn = $false
            $skipWithdrawn = $false

            while (-not $completed) {
                if ($process.WaitForExit(1000)) {
                    $completed = $true
                    break
                }

                Read-MaintenanceAbortKey
                # Fortschritt sofort nach der Tastaturpruefung zeichnen, damit
                # Marker und Farbe von {S}/{R}/{n}/{c} auch dann erscheinen,
                # wenn der folgende Abbruch-/Skip-Zweig die Schleife verlaesst.
                try { & $module { Write-MaintenanceProgress } } catch { Write-Verbose "Fortschritt nicht aktualisierbar: $($_.Exception.Message)" }
                if (Test-TuiAbortHardStop -State $script:abortState) { break }
                if (Test-TuiAbortSoftStop -State $script:abortState) { break }
                if (Test-TuiSkipHardStop -State $script:skipState) { $skipStage = 2; break }
                if (Test-TuiSkipSoftStop -State $script:skipState) { $skipStage = 1; break }

                # Die Aktion hat sich beendet, der Prozess laeuft aber weiter
                # (z. B. ein Enkelprozess haelt ihn fest). Innerhalb der
                # Nachfrist darf er regulaer aufraeumen; erst wenn er danach
                # noch laeuft, wird der Prozessbaum beendet und EventID 2002
                # als Warnung protokolliert.
                if (Test-Path -LiteralPath $actionDoneMarkerPath) {
                    if ($null -eq $actionDoneSeenAt) {
                        $actionDoneSeenAt = Get-Date
                        $actionDoneNotice = "Aktion von '$DisplayName' ist abgeschlossen; der Schrittprozess raeumt noch auf. Nachfrist $gracePeriodSeconds Sekunden."
                        $actionDoneNotice | Write-MaintenanceStepLog -LogPath $session.LogPath
                    }
                    elseif (((Get-Date) - $actionDoneSeenAt).TotalSeconds -ge $gracePeriodSeconds) {
                        $actionCompletedSilently = $true
                        $killed = $true
                        $actionDoneStopMessage = "Aktion von '$DisplayName' ist abgeschlossen, der Schrittprozess reagiert nicht; der Prozessbaum wird beendet."
                        Write-Host $actionDoneStopMessage -ForegroundColor Yellow
                        Write-MaintenanceStepEvent -Message $actionDoneStopMessage -EventID 2002 -Type Warning
                        $actionDoneStopMessage | Write-MaintenanceStepLog -LogPath $session.LogPath
                        break
                    }
                }

                if (-not $script:watchdogDisabled -and $watchdogStopwatch.Elapsed.TotalMilliseconds -ge $watchdogTimeoutMs) {
                    $timedOut = $true
                    & $writePreAbortSnapshot 'Watchdog-Zeitlimit erreicht'
                    break
                }
            }

            if ($completed) {
                # Ein 'n' kurz vor dem Ende des Schritts wird noch als
                # Ueberspringen dieses Schritts gewertet. Der Zustand kann
                # zuletzt von einem Kindprozess geschrieben worden sein.
                Sync-MaintenanceSkipState
                if (Test-TuiSkipRequested -State $script:skipState) {
                    $stepCompleted = & $module {
                        param($Path, $Name)
                        Test-MaintenanceStepCompletionMarker -Path $Path -Name $Name
                    } $completionMarkerPath $DisplayName
                    if ($stepCompleted) {
                        # Der Schritt hat sich selbst als erledigt gemeldet;
                        # ein spaetes 'n' hat nichts mehr zu ueberspringen.
                        $lateSkipNotice = "Ueberspringen verworfen: '$DisplayName' war bereits abgeschlossen."
                        Write-Host $lateSkipNotice -ForegroundColor Yellow
                        Write-MaintenanceStepEvent -Message $lateSkipNotice -EventID 2015 -Type Information
                        Clear-MaintenanceSkipState
                    }
                    else {
                        $skipMessage = Get-TuiSkipMessage -Stage $script:skipState.stage
                    }
                }
                break
            }

            # Benutzerabbruch waehrend des Schritts: Stufe 3 mit Karenz, Stufe 4
            # sofort. Stufe 1/2 wirkt erst beim naechsten Schritt. Nimmt Escape
            # den Abbruch zurueck, wartet die Schleife normal weiter.
            $abortStage = [int]$script:abortState.stage
            if ($abortStage -eq 3) {
                & $writePreAbortSnapshot 'Benutzerabbruch Stufe 3 (vor der Karenz)'
                $abortMessage = Get-TuiAbortMessage -Stage 3
                $abortStepMessage = "Schritt '$DisplayName' wird wegen Abbruch Stufe 3 nach $gracePeriodSeconds Sekunden Karenz beendet."
                Write-Host $abortStepMessage -ForegroundColor Yellow
                Write-MaintenanceStepEvent -Message $abortStepMessage -EventID 2002 -Type Warning

                $abortGraceStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
                while (-not $process.HasExited -and $abortGraceStopwatch.Elapsed.TotalSeconds -lt $gracePeriodSeconds) {
                    Start-Sleep -Milliseconds 500
                    Read-MaintenanceAbortKey
                    try { & $module { Write-MaintenanceProgress } } catch { Write-Verbose "Fortschritt nicht aktualisierbar: $($_.Exception.Message)" }
                    if (Test-TuiAbortHardStop -State $script:abortState) { break }
                    if ([int]$script:abortState.stage -eq 0) { $abortWithdrawn = $true; break }
                }
                $abortGraceStopwatch.Stop()
                if ($abortWithdrawn) {
                    # Der Abbruch wurde waehrend der Karenz zurueckgenommen.
                    $abortMessage = $null
                }
                elseif (-not $process.HasExited) {
                    $killed = $true
                }
            }
            elseif ($abortStage -ge 4) {
                & $writePreAbortSnapshot 'Benutzerabbruch Stufe 4 (vor dem Beenden)'
                $abortMessage = Get-TuiAbortMessage -Stage 4
                $abortStepMessage = "Schritt '$DisplayName' wird wegen Abbruch Stufe 4 sofort beendet."
                Write-Host $abortStepMessage -ForegroundColor Red
                Write-MaintenanceStepEvent -Message $abortStepMessage -EventID 2003 -Type Error
                $killed = $true
            }
            elseif ($skipStage -eq 1) {
                & $writePreAbortSnapshot 'Ueberspringen Stufe 1 (vor der Karenz)'
                $skipMessage = Get-TuiSkipMessage -Stage 1
                $skipStepMessage = "Schritt '$DisplayName' wird wegen Ueberspringen Stufe 1 nach $gracePeriodSeconds Sekunden Karenz beendet; danach folgt der naechste Schritt."
                Write-Host $skipStepMessage -ForegroundColor Yellow
                Write-MaintenanceStepEvent -Message $skipStepMessage -EventID 2014 -Type Warning

                $skipGraceStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
                while (-not $process.HasExited -and $skipGraceStopwatch.Elapsed.TotalSeconds -lt $gracePeriodSeconds) {
                    Start-Sleep -Milliseconds 500
                    Read-MaintenanceAbortKey
                    try { & $module { Write-MaintenanceProgress } } catch { Write-Verbose "Fortschritt nicht aktualisierbar: $($_.Exception.Message)" }
                    if (Test-TuiAbortHardStop -State $script:abortState) { break }
                    if (Test-TuiSkipHardStop -State $script:skipState) {
                        # Zweites 'n' waehrend der Karenz: sofort beenden.
                        $skipStage = 2
                        $skipMessage = Get-TuiSkipMessage -Stage 2
                        $killed = $true
                        break
                    }
                    if ([int]$script:skipState.stage -eq 0) {
                        $skipWithdrawn = $true
                        $skipMessage = $null
                        $skipStage = 0
                        break
                    }
                }
                $skipGraceStopwatch.Stop()
                if (-not $skipWithdrawn -and -not $killed -and -not $process.HasExited) {
                    $killed = $true
                }
            }
            elseif ($skipStage -ge 2) {
                & $writePreAbortSnapshot 'Ueberspringen Stufe 2 (vor dem Beenden)'
                $skipMessage = Get-TuiSkipMessage -Stage 2
                $skipStepMessage = "Schritt '$DisplayName' wird wegen Ueberspringen Stufe 2 sofort beendet; danach folgt der naechste Schritt."
                Write-Host $skipStepMessage -ForegroundColor Yellow
                Write-MaintenanceStepEvent -Message $skipStepMessage -EventID 2014 -Type Warning
                $killed = $true
            }
        } while (($abortWithdrawn -or $skipWithdrawn) -and -not $process.HasExited -and -not $timedOut)

        $watchdogStopwatch.Stop()

        if ($killed) {
            try {
                & taskkill.exe /PID $process.Id /T /F *> $null
            }
            catch {
                Write-Verbose "taskkill fehlgeschlagen: $($_.Exception.Message)"
            }
            if (-not $process.HasExited) {
                try { $process.Kill() } catch { Write-Verbose "Kill nicht moeglich: $($_.Exception.Message)" }
            }
            $null = $process.WaitForExit(10000)
            Remove-MaintenanceContextTask -Confirm:$false
        }

        if ($timedOut) {
            if ($process.HasExited) {
                # Grenzfall: Prozess endete genau zum Zeitlimit.
                Write-MaintenanceStepEvent -Message "Watchdog: Schritt '$DisplayName' hat das Zeitlimit von $WatchdogMinutes Minuten erreicht und sich gerade noch selbst beendet." -EventID 2002 -Type Warning
            }
            else {
                if (-not $ImmediateKillOnTimeout) {
                    # Der Watchdog ueberwacht den versteckten Wrapper-Prozess
                    # des Schritts (CreateNoWindow, umgeleitete Ausgabe). Er
                    # besitzt kein Fenster, das auf CloseMainWindow reagieren
                    # koennte - ein sanfter Abbruch ist in dieser Bauform
                    # grundsaetzlich nicht moeglich. Die Nachfrist gibt einem
                    # knapp zu spaeten Schritt nur die Chance, sich noch selbst
                    # zu beenden; danach wird der Prozessbaum beendet.
                    $watchdogEventMessage = "Watchdog: Schritt '$DisplayName' ueberschreitet das Zeitlimit von $WatchdogMinutes Minuten. Nachfrist $gracePeriodSeconds Sekunden, danach wird der Prozessbaum beendet."
                    Write-Host $watchdogEventMessage -ForegroundColor Yellow
                    Write-MaintenanceStepEvent -Message $watchdogEventMessage -EventID 2002 -Type Warning

                    $graceStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
                    while (-not $process.HasExited -and $graceStopwatch.Elapsed.TotalSeconds -lt $gracePeriodSeconds) {
                        Start-Sleep -Milliseconds 500
                        try { & $module { Write-MaintenanceProgress } } catch { Write-Verbose "Fortschritt nicht aktualisierbar: $($_.Exception.Message)" }
                    }
                    $graceStopwatch.Stop()

                    if ($process.HasExited) {
                        Write-Host "Watchdog: '$DisplayName' hat sich innerhalb der Nachfrist selbst beendet." -ForegroundColor Yellow
                        Write-MaintenanceStepEvent -Message "Watchdog: '$DisplayName' hat sich innerhalb der Nachfrist selbst beendet." -EventID 2002 -Type Warning
                    }
                }

                if (-not $process.HasExited) {
                    if ($ImmediateKillOnTimeout) {
                        $forceMessage = "Watchdog: Schritt '$DisplayName' ueberschreitet das Zeitlimit von $WatchdogMinutes Minuten. Der Schritt hat kein Fenster fuer einen sanften Abbruch; der Prozessbaum wird sofort beendet."
                    }
                    else {
                        $forceMessage = "Watchdog: '$DisplayName' hat sich innerhalb der Nachfrist von $gracePeriodSeconds Sekunden nicht beendet. Beende Prozessbaum gewaltsam."
                    }
                    Write-Host $forceMessage -ForegroundColor Red
                    Write-MaintenanceStepEvent -Message $forceMessage -EventID 2003 -Type Error
                    $killed = $true
                    try {
                        # Prozessbaum beenden, damit gestartete Werkzeuge
                        # (z. B. DISM oder SFC) nicht weiterlaufen.
                        & taskkill.exe /PID $process.Id /T /F *> $null
                    }
                    catch {
                        Write-Verbose "taskkill fehlgeschlagen: $($_.Exception.Message)"
                    }
                    if (-not $process.HasExited) {
                        try { $process.Kill() } catch { Write-Verbose "Kill nicht moeglich: $($_.Exception.Message)" }
                    }
                    $null = $process.WaitForExit(10000)

                    # Arbeit, die der Kindprozess ueber eine temporaere Aufgabe
                    # im Benutzerkontext gestartet hat (Conda, CLI-Tools,
                    # Entwickler-Caches), laeuft nicht als Kindprozess von
                    # taskkill. Diese Aufgaben daher ebenfalls beenden und
                    # entfernen, damit der Abbruch wirklich greift.
                    try {
                        $taskPattern = 'WinMaintenance_Context_*'
                        if (-not [string]::IsNullOrWhiteSpace($script:maintenanceRunId)) {
                            $taskPattern = 'WinMaintenance_Context_' + $script:maintenanceRunId + '_*'
                        }
                        $contextTasks = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -like $taskPattern })
                        foreach ($contextTask in $contextTasks) {
                            try { Stop-ScheduledTask -TaskName $contextTask.TaskName -ErrorAction SilentlyContinue } catch { Write-Verbose "Scheduled Task nicht stoppbar: $($_.Exception.Message)" }
                            try { Unregister-ScheduledTask -TaskName $contextTask.TaskName -Confirm:$false -ErrorAction SilentlyContinue } catch { Write-Verbose "Scheduled Task nicht entfernbar: $($_.Exception.Message)" }
                        }
                    }
                    catch {
                        Write-Verbose "Scheduled-Task-Bereinigung nicht moeglich: $($_.Exception.Message)"
                    }
                }
            }
        }

        # Standardausgabe und -fehlerausgabe einsammeln (falls nicht leer).
        $capturedOut = ''
        $capturedErr = ''
        $capturedOut = Wait-MaintenanceOutputTask -Task $outTask -StepName $DisplayName -StreamName 'Standardausgabe'
        $capturedErr = Wait-MaintenanceOutputTask -Task $errTask -StepName $DisplayName -StreamName 'Standardfehlerausgabe'

        # Die Markerzeile des Kindprozesses nennt den gescheiterten Teil in der
        # Konsole; im Log steht sie ohne Marker.
        $failureSummary = $null
        if (-not [string]::IsNullOrWhiteSpace($capturedErr)) {
            $failureSummary = & $maintenanceModule {
                param($Text)
                Get-MaintenanceFailureSummary -Text $Text
            } $capturedErr

            $capturedErr = (@($capturedErr -split "`r?`n" |
                        ForEach-Object { $_ -replace [regex]::Escape($failureMarker), '' }) -join [Environment]::NewLine).TrimEnd("`r", "`n")
        }

        # Standardausgabe und -fehlerausgabe gemeinsam protokollieren.
        # Aufeinanderfolgende inhaltsgleiche Zeilen (z. B. die zweimal
        # gemeldete BITS-Warnung von PSWindowsUpdate) erscheinen nur einmal;
        # gleichlautende Zeilen mit anderem Inhalt dazwischen bleiben erhalten.
        $capturedParts = @()
        if (-not [string]::IsNullOrWhiteSpace($capturedOut)) {
            $capturedParts += $capturedOut.TrimEnd("`r", "`n")
        }
        if (-not [string]::IsNullOrWhiteSpace($capturedErr)) {
            $capturedParts += $capturedErr.TrimEnd("`r", "`n")
        }

        # Vollstaendige Ausgabe fuer das Diagnose-Paket; im Tageslog entfallen
        # die PowerShell-Aufrufspuren (interne Pfade und Zeilennummern).
        $stepOutput = ($capturedParts -join [Environment]::NewLine)
        if ($capturedParts.Count -gt 0) {
            & $maintenanceModule {
                param($Text)
                Remove-MaintenanceStackTrace -Text $Text
            } $stepOutput |
                Write-MaintenanceStepLog -LogPath $logPath -CollapseConsecutiveDuplicates
        }

        $processExitCode = $null
        if ($process.HasExited) {
            try { $processExitCode = $process.ExitCode } catch { Write-Verbose "ExitCode nicht lesbar: $($_.Exception.Message)" }
        }

        $stepStopwatch.Stop()
        $seconds = [math]::Round($stepStopwatch.Elapsed.TotalSeconds, 1)
        if (-not $SubStep) { & $module { Write-MaintenanceProgress -CompleteStep } }

        # Ueberspringen hat Vorrang vor einem normalen Ergebnis, aber nicht vor
        # einem bereits ausgeloesten Abbruch des Prozessbaums.
        if ([string]::IsNullOrWhiteSpace($abortMessage) -and -not [string]::IsNullOrWhiteSpace($skipMessage)) {
            # Auch bei einem sanften Ueberspringen koennen im Benutzerkontext
            # gestartete Aufgaben weiterlaufen; sie gehoeren zu diesem Schritt.
            Remove-MaintenanceContextTask -Confirm:$false

            $stepCompleted = & $module {
                param($Path, $Name)
                Test-MaintenanceStepCompletionMarker -Path $Path -Name $Name
            } $completionMarkerPath $DisplayName
            if ($stepCompleted) {
                # Der Schritt hatte seine Arbeit bereits gemeldet (Lauf
                # 26.11.2026: Abschluss 17:50:32, Prozess lief weiter). Ein
                # zweiter Status waere widerspruechlich; die Abschlusszeile
                # des Kindprozesses bleibt stehen.
                $completedNotice = "Schritt '$DisplayName' hatte sich bereits als erledigt gemeldet; der verbliebene Prozess wurde nach der Karenz beendet."
                Write-Host $completedNotice -ForegroundColor Yellow
                Write-MaintenanceStepEvent -Message $completedNotice -EventID 2002 -Type Warning
                Write-StepDiagnostic -StepName $DisplayName -Status 'uebersprungen' -StepExitCode $StepExitCode `
                    -ProcessExitCode -1 -Message $completedNotice -Output $stepOutput -ActionText $Action.ToString() -Seconds $seconds `
                    -AdditionalFiles $captureDirectory -CollectSkipped `
                    -PreAbortProcessSnapshot $preAbortSnapshotPath
                Clear-MaintenanceSkipState
                return 0
            }

            Write-MaintenanceStepResult -Name $DisplayName -Status 'uebersprungen' -Reason $skipMessage
            Write-MaintenanceStepEvent -Message "$DisplayName uebersprungen: $skipMessage" -EventID (Get-StepEventId -StepId $StepExitCode -Kind Skipped) -Type Warning
            Write-Host "$DisplayName uebersprungen nach $seconds Sekunden; der naechste Schritt folgt." -ForegroundColor Yellow
            # Auch ein waehrend der Ausfuehrung manuell uebersprungener
            # Hauptschritt zaehlt in der Bilanz als uebersprungen, nicht als
            # ausgefuehrt (einheitlich zu Protokoll und Ergebniszeile).
            if (-not $SubStep -and -not [string]::IsNullOrWhiteSpace($DisplayName)) {
                if (-not $script:skippedSteps.Contains($DisplayName)) {
                    $script:skippedSteps.Add($DisplayName) | Out-Null
                }
                $script:executedSteps = [Math]::Max(0, $script:executedSteps - 1)
            }
            # Nur ein zwangsweise beendeter Schritt erzeugt einen
            # Diagnose-Abschnitt; ein sanftes Ueberspringen bleibt schlank.
            Write-StepDiagnostic -StepName $DisplayName -Status 'uebersprungen' -StepExitCode $StepExitCode `
                -ProcessExitCode -1 -Message $skipMessage -Output $stepOutput -ActionText $Action.ToString() -Seconds $seconds `
                -AdditionalFiles $captureDirectory -CollectSkipped:($killed) `
                -PreAbortProcessSnapshot $preAbortSnapshotPath
            Clear-MaintenanceSkipState
            return 0
        }

        if ($killed) {
            if ($actionCompletedSilently -and [string]::IsNullOrWhiteSpace($abortMessage)) {
                # Die Aktion war bereits vollstaendig zurueckgekehrt; nur der
                # Prozess blieb haengen. Das ist kein Fehlschlag des Schritts.
                $silentFinishMessage = "Aktion von '$DisplayName' war abgeschlossen; verbliebene Prozesse wurden nach der Nachfrist beendet."
                Write-Host "$DisplayName in $seconds Sekunden abgeschlossen (Aktion beendet, Prozess nach Nachfrist beendet), Exit-Code = 0" -ForegroundColor Green
                Write-MaintenanceStepEvent -Message $silentFinishMessage -EventID 2002 -Type Warning
                $silentFinishMessage | Write-MaintenanceStepLog -LogPath $session.LogPath
                return 0
            }

            if (-not [string]::IsNullOrWhiteSpace($abortMessage)) {
                $reason = $abortMessage
            }
            else {
                $reason = "Watchdog: Zeitlimit von $WatchdogMinutes Minuten ueberschritten. Abbruch durch Watchdog."
            }
            Write-MaintenanceStepResult -Name $DisplayName -Status 'abgebrochen' -Reason $reason
            Write-MaintenanceStepEvent -Message "$DisplayName abgebrochen: $reason" -EventID (Get-StepEventId -StepId $StepExitCode -Kind Skipped) -Type Warning
            if (-not [string]::IsNullOrWhiteSpace($abortMessage)) {
                Write-Host "$DisplayName durch Benutzerabbruch beendet nach $seconds Sekunden, Exit-Code = $StepExitCode" -ForegroundColor Red
            }
            else {
                Write-Host "$DisplayName durch Watchdog abgebrochen nach $seconds Sekunden, Exit-Code = $StepExitCode" -ForegroundColor Red
            }
            Write-StepDiagnostic -StepName $DisplayName -Status 'abgebrochen' -StepExitCode $StepExitCode `
                -ProcessExitCode -1 -Message $reason -Output $stepOutput -ActionText $Action.ToString() -Seconds $seconds `
                -AdditionalFiles $captureDirectory -PreAbortProcessSnapshot $preAbortSnapshotPath
            # Ein Watchdog-Abbruch ist ein Fehlschlag des Schritts und gehoert
            # in die Zusammenfassung. Bei einem Benutzerabbruch steht dort der
            # Exit-Code 97; der Schritt selbst wird nicht als Fehler gelistet.
            if ([string]::IsNullOrWhiteSpace($abortMessage)) {
                Add-MaintenanceFailedStep -Name $DisplayName -Code $StepExitCode
            }
            return $StepExitCode
        }

        if ($null -eq $processExitCode) {
            Write-Host "$DisplayName fehlgeschlagen: Exit-Code nicht ermittelbar" -ForegroundColor Red
            if (-not [string]::IsNullOrWhiteSpace($failureSummary)) {
                Write-Host "  $failureSummary" -ForegroundColor Red
            }
            Write-StepDiagnostic -StepName $DisplayName -Status 'gescheitert' -StepExitCode $StepExitCode `
                -ProcessExitCode -1 -Message 'Exit-Code nicht ermittelbar' -Output $stepOutput -ActionText $Action.ToString() -Seconds $seconds `
                -AdditionalFiles $captureDirectory -PreAbortProcessSnapshot $preAbortSnapshotPath
            Write-Host "$DisplayName in $seconds Sekunden abgeschlossen, Exit-Code = $StepExitCode" -ForegroundColor Red
            Add-MaintenanceFailedStep -Name $DisplayName -Code $StepExitCode
            return $StepExitCode
        }

        if ($processExitCode -ne 0) {
            $failureEventMessage = "$DisplayName fehlgeschlagen: Exit-Code $processExitCode"
            if (-not [string]::IsNullOrWhiteSpace($failureSummary)) {
                $failureEventMessage = "$failureEventMessage - $failureSummary"
            }
            Write-MaintenanceStepEvent -Message $failureEventMessage -EventID (Get-StepEventId -StepId $StepExitCode -Kind Failed) -Type Error
            Write-Host "$DisplayName fehlgeschlagen: Exit-Code $processExitCode" -ForegroundColor Red
            if (-not [string]::IsNullOrWhiteSpace($failureSummary)) {
                Write-Host "  $failureSummary" -ForegroundColor Red
            }
            Write-StepDiagnostic -StepName $DisplayName -Status 'gescheitert' -StepExitCode $StepExitCode `
                -ProcessExitCode $processExitCode -Message $failureSummary -Output $stepOutput -ActionText $Action.ToString() -Seconds $seconds `
                -AdditionalFiles $captureDirectory -PreAbortProcessSnapshot $preAbortSnapshotPath
            Write-Host "$DisplayName in $seconds Sekunden abgeschlossen, Exit-Code = $StepExitCode" -ForegroundColor Red
            Add-MaintenanceFailedStep -Name $DisplayName -Code $StepExitCode
            return $StepExitCode
        }

        $partialMessage = ''
        if (-not [string]::IsNullOrWhiteSpace($completionMarkerPath)) {
            $partialMessage = & $module {
                param($Path, $Name)
                Get-MaintenanceStepPartialSkip -Path $Path -Name $Name
            } $completionMarkerPath $DisplayName
        }
        if ([string]::IsNullOrWhiteSpace($partialMessage)) {
            Write-Host "$DisplayName in $seconds Sekunden abgeschlossen, Exit-Code = 0" -ForegroundColor Green
        }
        else {
            Write-Host "$DisplayName in $seconds Sekunden abgeschlossen, Exit-Code = 0 ($partialMessage)" -ForegroundColor Yellow
        }
        return 0
    }
    catch {
        $stepStopwatch.Stop()
        $seconds = [math]::Round($stepStopwatch.Elapsed.TotalSeconds, 1)
        if (-not $SubStep) { & $module { Write-MaintenanceProgress -CompleteStep } }
        $failureMessage = "Watchdog-Ausfuehrung fuer '$DisplayName' fehlgeschlagen: $($_.Exception.Message)"
        Write-Host $failureMessage -ForegroundColor Red
        Write-MaintenanceStepEvent -Message $failureMessage -EventID (Get-StepEventId -StepId $StepExitCode -Kind Failed) -Type Error
        # Nur dann einen Abschluss schreiben, wenn der Kindprozess nicht bereits
        # selbst ein Ergebnis protokolliert hat (sonst doppelte Zeile im Log).
        if (-not $completed -and -not $killed) {
            Write-MaintenanceStepResult -Name $DisplayName -Status 'gescheitert' -Reason $failureMessage
        }
        Write-StepDiagnostic -StepName $DisplayName -Status 'gescheitert' -StepExitCode $StepExitCode `
            -ProcessExitCode -1 -Message $failureMessage -Output $stepOutput -ActionText $Action.ToString() -Seconds $seconds `
            -AdditionalFiles $captureDirectory -PreAbortProcessSnapshot $preAbortSnapshotPath
        Write-Host "$DisplayName in $seconds Sekunden abgeschlossen, Exit-Code = $StepExitCode" -ForegroundColor Red
        Add-MaintenanceFailedStep -Name $DisplayName -Code $StepExitCode
        return $StepExitCode
    }
    finally {
        if ($null -ne $process) {
            $process.Dispose()
        }
        Remove-Item -LiteralPath $tempScriptPath -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $actionDoneMarkerPath -Force -ErrorAction SilentlyContinue
        # Aufnahmeordner und Marker nur fuer diesen Schritt; die
        # Umgebungsvariablen werden auf ihren vorherigen Stand zurueckgesetzt.
        if ($null -eq $previousCaptureDirectory) {
            Remove-Item Env:\WINMAINTENANCE_DIAGNOSTIC_CAPTURE -ErrorAction SilentlyContinue
        }
        else {
            $env:WINMAINTENANCE_DIAGNOSTIC_CAPTURE = $previousCaptureDirectory
        }
        if ($null -eq $previousMarkerPath) {
            Remove-Item Env:\WINMAINTENANCE_STEP_DONE_MARKER -ErrorAction SilentlyContinue
        }
        else {
            $env:WINMAINTENANCE_STEP_DONE_MARKER = $previousMarkerPath
        }
        if (-not [string]::IsNullOrWhiteSpace($captureDirectory)) {
            Remove-Item -LiteralPath $captureDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

# ============================================================
# Reparaturergebnisse von SFC/DISM fuer die Entscheidung ueber den
# zweiten SFC-Durchlauf. Die Funktionen schreiben ihren Status als JSON;
# der Elternprozess liest ihn nach dem Schritt. Die Dateien liegen im
# stabilen Staging-Ordner des Laufs und werden vor dem Start entfernt.
# ============================================================
$repairStagingRoot = & $maintenanceModule { Get-MaintenanceStagingRoot }
$script:sfcResultPath = Join-Path $repairStagingRoot ('WinMaintenance_SfcResult_' + [guid]::NewGuid().ToString('N') + '.json')
$script:dismResultPath = Join-Path $repairStagingRoot ('WinMaintenance_DismResult_' + [guid]::NewGuid().ToString('N') + '.json')
Remove-Item -LiteralPath $script:sfcResultPath, $script:dismResultPath -Force -ErrorAction SilentlyContinue

function Read-MaintenanceRepairResult {
    [CmdletBinding()]
    param(
        [string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path)) { return $null }
    try {
        return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json)
    }
    catch {
        Write-Verbose "Reparaturergebnis nicht lesbar ($Path): $($_.Exception.Message)"
        return $null
    }
}

function Format-MaintenanceRepairResult {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$Tool,
        $Result
    )

    if ($null -eq $Result) { return "$Tool-Ergebnis: unbekannt (kein Ergebnis)." }
    $repairedText = if ([bool]$Result.Repaired) { 'ja' } else { 'nein' }
    return "$Tool-Ergebnis: $($Result.Status) (Repariert: $repairedText, Exit-Code $($Result.ExitCode))."
}

# ============================================================
# 1. SFC ScanNow (Exit-Code 1) - Hauptschritt mit den Unterpunkten
#    DISM RestoreHealth und SFC (zweiter Durchlauf). Sie teilen sich
#    Schrittnummer, Exit-Code und EventID-Block 101xx; nur der
#    Hauptpunkt zaehlt in der Schrittbilanz.
# ============================================================
$sfcResult = $null
$dismResult = $null
$sfcStepStarted = $false
if ($script:stepEnabled['Sfc1']) {
    $stepExit = Invoke-MaintenanceStep -DisplayName 'SFC ScanNow' -StepExitCode 1 -WatchdogMinutes $script:stepTimeout['Sfc1'] -SubStepNames @('Systemsuche') -Action {
        Invoke-SfcScan -StepName 'SFC ScanNow' -StepId 1 -ResultPath $script:sfcResultPath
    }
    if ($stepExit -ne 0) { $ExitCode = $stepExit }
    $sfcStepStarted = $true
    $sfcResult = Read-MaintenanceRepairResult -Path $script:sfcResultPath
    (Format-MaintenanceRepairResult -Tool 'SFC' -Result $sfcResult) | Write-MaintenanceStepLog -LogPath $session.LogPath
}

# DISM RestoreHealth ist eine Unteroption von SFC ScanNow. Laeuft SFC nicht,
# uebernimmt DISM die Zaehlung des Hauptpunkts 1; sonst bleibt es Unterpunkt.
if ($script:stepEnabled['Dism']) {
    $stepExit = Invoke-MaintenanceStep -DisplayName 'DISM RestoreHealth' -StepExitCode 1 -WatchdogMinutes $script:stepTimeout['Dism'] -SubStepNames @('ScanHealth', 'RestoreHealth') -SubStep:$sfcStepStarted -Action {
        Repair-ComponentStore -ResultPath $script:dismResultPath
    }
    if ($stepExit -ne 0) { $ExitCode = $stepExit }
    $sfcStepStarted = $true
    $dismResult = Read-MaintenanceRepairResult -Path $script:dismResultPath
    (Format-MaintenanceRepairResult -Tool 'DISM' -Result $dismResult) | Write-MaintenanceStepLog -LogPath $session.LogPath
} else {
    Write-MaintenanceStepSkip -DisplayName 'DISM RestoreHealth' -Reason 'DISM RestoreHealth in den Detaileinstellungen abgewaehlt.' -StepNumber 1 -SubStep
}

$sfcRepaired = ($null -ne $sfcResult -and [bool]$sfcResult.Repaired)
$dismRepaired = ($null -ne $dismResult -and [bool]$dismResult.Repaired)
$sfc2Reason = ''
if (-not $script:stepEnabled['Sfc2']) {
    $sfc2Reason = 'SFC 2 setzt SFC ScanNow und DISM RestoreHealth voraus.'
}
elseif (-not ($sfcRepaired -or $dismRepaired)) {
    $sfc2Reason = 'SFC und DISM haben keine Reparatur gemeldet.'
}

if ([string]::IsNullOrWhiteSpace($sfc2Reason)) {
    $stepExit = Invoke-MaintenanceStep -DisplayName 'SFC (zweiter Durchlauf)' -StepExitCode 1 -WatchdogMinutes $script:stepTimeout['Sfc2'] -SubStepNames @('Systemsuche') -SubStep -Action {
        Invoke-SfcScan -StepName 'SFC (zweiter Durchlauf)' -StepId 1
    }
    if ($stepExit -ne 0) { $ExitCode = $stepExit }
} else {
    Write-MaintenanceStepSkip -DisplayName 'SFC (zweiter Durchlauf)' -Reason $sfc2Reason -StepNumber 1 -SubStep
}

if (-not $sfcStepStarted) {
    Write-MaintenanceStepSkip -DisplayName 'SFC ScanNow'
}

# ============================================================
# 2. Chocolatey - aktualisiert alle Pakete
# ============================================================
if ($script:stepEnabled['Choco']) {
    $stepExit = Invoke-MaintenanceStep -DisplayName 'Chocolatey Upgrade' -StepExitCode 2 -WatchdogMinutes $script:stepTimeout['Choco'] -SubStepNames @('Paket-Update', 'Nachbereinigung') -Action {
        Update-ChocolateyPackage
    }
    if ($stepExit -ne 0) { $ExitCode = $stepExit }
} else {
    Write-MaintenanceStepSkip -DisplayName 'Chocolatey Upgrade'
}

# ============================================================
# 3. Zusatzprogramme aktualisieren - Auswahl aus dem Programm-Inventar
#    (Entscheidung WAHR) ueber die jeweiligen Hersteller- oder
#    Paketwege. Laeuft im erhoehten Hauptprozess; Fehler je Programm
#    werden als Warnung protokolliert.
# ============================================================
if ($script:stepEnabled['AdditionalPrograms']) {
    $stepExit = Invoke-MaintenanceStep -DisplayName 'Zusatzprogramme aktualisieren' -StepExitCode 3 -WatchdogMinutes $script:stepTimeout['AdditionalPrograms'] -Action {
        Update-AdditionalProgram -ExcludeId @($script:additionalProgramsDisabled)
    }
    if ($stepExit -ne 0) { $ExitCode = $stepExit }
} else {
    Write-MaintenanceStepSkip -DisplayName 'Zusatzprogramme aktualisieren'
}

# ============================================================
# 4. Bloatware entfernen - nach Chocolatey, damit neu mitinstallierte
#    unerwuenschte Programme direkt wieder verschwinden. Der Watchdog ist
#    standardmaessig deaktiviert (Timeout 0): Deinstallationen duerfen nicht
#    gewaltsam abgebrochen werden. Wird im TUI ein Timeout gesetzt,
#    greift er wie bei jedem anderen Schritt. Die abgewaehlten Eintraege
#    (Bloatware-Programme und Autostart-Unterpunkte) gehen als -ExcludeName
#    an Remove-Bloatware.
# ============================================================
if ($script:stepEnabled['Bloatware']) {
    # Unterpunkte fuer den Fortschrittsbalken: die konfigurierten
    # Bloatware-Eintraege in der Reihenfolge, in der Remove-Bloatware sie
    # abarbeitet. So erscheint schon beim ersten Lauf 'Unterpunkt i/n'.
    $bloatwareExcluded = @($script:bloatwareExcludedNames -split ';' | Where-Object { $_ })
    $bloatwareSubSteps = @(
        & $maintenanceModule {
            param($ExcludedNames)
            $allDefinitions = @(Get-BloatwareDefinition)
            $selectedDefinitions = @($allDefinitions | Where-Object { $ExcludedNames -notcontains $_.Name })
            @($selectedDefinitions | ForEach-Object { [string]$_.Name })
        } $bloatwareExcluded
    )
    if ($bloatwareSubSteps.Count -eq 0) {
        Write-MaintenanceStepSkip -DisplayName 'Bloatware deinstallieren' -Reason 'Alle Bloatware-Eintraege in den Detaileinstellungen abgewaehlt.'
    }
    else {
        $stepExit = Invoke-MaintenanceStep -DisplayName 'Bloatware deinstallieren' -StepExitCode 4 -WatchdogMinutes $script:stepTimeout['Bloatware'] -SubStepNames $bloatwareSubSteps -Action {
            Remove-Bloatware -ExcludeName @($script:bloatwareExcludedNames -split ';' | Where-Object { $_ })
        }
        if ($stepExit -ne 0) { $ExitCode = $stepExit }
    }
} else {
    Write-MaintenanceStepSkip -DisplayName 'Bloatware deinstallieren'
}

# Autostart-Unterpunkte sind entkoppelt: ausgewaehlte Autostarts auch
# deaktivieren, wenn der Deinstallationsschritt abgewaehlt ist (erfordert
# Administratorrechte).
if (-not $script:stepEnabled['Bloatware'] -and $script:bloatAutostartSelected -and -not $restrictedMode) {
    Write-Host "`n>>> Starte: Bloatware-Autostarts deaktivieren" -ForegroundColor Yellow
    try {
        & $maintenanceModule {
            param($LogPath, $ExcludedNames)
            Disable-BloatwareAutostart -LogPath $LogPath -ExcludeName $ExcludedNames
        } $session.LogPath (($script:bloatwareExcludedNames -split ';') | Where-Object { $_ })
        Write-Host 'Bloatware-Autostarts deaktiviert.' -ForegroundColor Green
    }
    catch {
        Write-Host "Bloatware-Autostarts fehlgeschlagen: $($_.Exception.Message)" -ForegroundColor Red
        Write-MaintenanceStepEvent -Message "Bloatware-Autostarts fehlgeschlagen: $($_.Exception.Message)" -EventID (Get-StepEventId -StepId 4 -Kind Error) -Type Error
        $ExitCode = 4
    }
}

# ============================================================
# 5. Java-Updates - Oracle JRE 8 x64/x86 (Exit-Code 5).
#    Benoetigt Administratorrechte; Watchdog 7 Minuten fuer Download
#    und MSI-Installation je Architektur. Laufen Java-Prozesse der
#    JRE-8-Installationen, wird mit Warnung uebersprungen.
# ============================================================
if ($script:stepEnabled['Java']) {
    $stepExit = Invoke-MaintenanceStep -DisplayName 'Java-Updates' -StepExitCode 5 -WatchdogMinutes $script:stepTimeout['Java'] -SubStepNames @('Java: Pruefung', 'Java: Aktualisierung') -Action {
        if ($script:javaStopProcesses) { Update-JavaRuntime -StopJavaProcesses } else { Update-JavaRuntime }
    }
    if ($stepExit -ne 0) { $ExitCode = $stepExit }
} else {
    Write-MaintenanceStepSkip -DisplayName 'Java-Updates'
}

# ============================================================
# 6. MiKTeX/LaTeX - Paketdatenbank und Pakete aktualisieren
#    (Exit-Code 6). Shared-Setup: erhoeht mit 'miktex --admin'.
#    Benutzer-Setup: im Benutzerkontext ohne --admin und ohne UAC.
#    Watchdog 5 Minuten, damit haengende Update-Prozesse abgebrochen werden.
# ============================================================
if ($script:stepEnabled['MikTex']) {
    $mikTexSubSteps = @()
    if ($script:miktexPackageDatabase) { $mikTexSubSteps += 'Paketdatenbank' }
    if ($script:miktexPackages) { $mikTexSubSteps += 'Paket-Update' }
    if ($script:miktexFndb) { $mikTexSubSteps += 'FNDB' }
    if ($script:lyxUpdate) { $mikTexSubSteps += 'LyX' }
    if ($mikTexSubSteps.Count -eq 0) {
        Write-MaintenanceStepSkip -DisplayName 'MiKTeX/LaTeX Update' -Reason 'Alle MiKTeX-/LyX-Unterpunkte in den Detaileinstellungen abgewaehlt.'
    }
    else {
        $stepExit = Invoke-MaintenanceStep -DisplayName 'MiKTeX/LaTeX Update' -StepExitCode 6 -WatchdogMinutes $script:stepTimeout['MikTex'] -SubStepNames $mikTexSubSteps -Action {
            Update-MikTexPackage -RestrictedMode:$script:restrictedMode -SkipPackageDatabase:(-not $script:miktexPackageDatabase) -SkipPackages:(-not $script:miktexPackages) -SkipFndb:(-not $script:miktexFndb) -SkipLyX:(-not $script:lyxUpdate)
        }
        if ($stepExit -ne 0) { $ExitCode = $stepExit }
    }
} else {
    Write-MaintenanceStepSkip -DisplayName 'MiKTeX/LaTeX Update'
}

# ============================================================
# 7. ArtCraft-Apps aktualisieren - ArtCraft-Suite inklusive ArtCraft
#    selbst und Launcher, headless ueber MSI/NSIS (Exit-Code 7)
# ============================================================
if ($script:stepEnabled['ArtCraft']) {
    $stepExit = Invoke-MaintenanceStep -DisplayName 'ArtCraft-Apps aktualisieren' -StepExitCode 7 -WatchdogMinutes $script:stepTimeout['ArtCraft'] -SubStepNames @('ArtCraft: Pruefung', 'ArtCraft: Installation') -Action {
        Update-ArtCraftApplication
    }
    if ($stepExit -ne 0) { $ExitCode = $stepExit }
} else {
    Write-MaintenanceStepSkip -DisplayName 'ArtCraft-Apps aktualisieren'
}

# ============================================================
# 8. Spiele aktualisieren - Steam, Ubisoft Connect, Epic, Knossos.NET,
#     Meta Horizon Link, SideQuest und Rai Pal in dieser Reihenfolge (Exit-Code 8)
# ============================================================
$gamesBaseTimeout = [Math]::Max(0, [int]$script:stepTimeout['Games'])
$script:gamesTimeoutMinutes = $gamesBaseTimeout
if ($script:stepEnabled['Games'] -and $script:gameSteam) {
    $gamesBudget = & $maintenanceModule {
        param($BaseTimeoutMinutes)
        Get-GameLauncherAdaptiveTimeout -TimeoutMinutes $BaseTimeoutMinutes
    } $gamesBaseTimeout
    $script:gamesTimeoutMinutes = [int]$gamesBudget.EffectiveTimeoutMinutes
    if ($gamesBudget.ExtraMinutes -gt 0) {
        $remainingGbText = ([double]$gamesBudget.RemainingGigabytes).ToString('0.00', [Globalization.CultureInfo]::InvariantCulture)
        $gamesBudgetMessage = "Spiele: Steam-Restdownload $remainingGbText GB; Steam-Budget $($gamesBudget.BaseSteamMinutes) -> $($gamesBudget.SteamMinutes) min, Schrittbudget $($gamesBudget.BaseTimeoutMinutes) -> $($gamesBudget.EffectiveTimeoutMinutes) min."
        Write-Host $gamesBudgetMessage -ForegroundColor Gray
        $gamesBudgetMessage | Write-MaintenanceStepLog -LogPath $session.LogPath
    }
}
if ($script:stepEnabled['Games']) {
    $gameSubSteps = @()
    if ($script:gameSteam) { $gameSubSteps += 'Steam' }
    if ($script:gameUbisoft) { $gameSubSteps += 'Ubisoft Connect' }
    if ($script:gameEpic) { $gameSubSteps += 'Epic Games Launcher' }
    if ($script:gameKnossos) { $gameSubSteps += 'Knossos.NET' }
    if ($script:gameMetaHorizon) { $gameSubSteps += 'Meta Horizon Link' }
    if ($script:gameSideQuest) { $gameSubSteps += 'SideQuest' }
    if ($script:gameRaiPal) { $gameSubSteps += 'Rai Pal' }
    if ($gameSubSteps.Count -eq 0) {
        Write-MaintenanceStepSkip -DisplayName 'Spiele aktualisieren' -Reason 'Alle Spiele-Anbieter in den Detaileinstellungen abgewaehlt.'
    }
    else {
        $stepExit = Invoke-MaintenanceStep -DisplayName 'Spiele aktualisieren' -StepExitCode 8 -WatchdogMinutes $script:gamesTimeoutMinutes -SubStepNames $gameSubSteps -Action {
            Update-GameLauncher -TimeoutMinutes $script:gamesTimeoutMinutes -RestrictedMode:$script:restrictedMode -SkipSteam:(-not $script:gameSteam) -SkipUbisoft:(-not $script:gameUbisoft) -SkipEpic:(-not $script:gameEpic) -SkipKnossos:(-not $script:gameKnossos) -SkipMetaHorizon:(-not $script:gameMetaHorizon) -SkipSideQuest:(-not $script:gameSideQuest) -SkipRaiPal:(-not $script:gameRaiPal)
        }
        if ($stepExit -ne 0) { $ExitCode = $stepExit }
    }
} else {
    Write-Host "Spiele aktualisieren uebersprungen (TUI)." -ForegroundColor Gray
}

# ============================================================
# 9. Conda - aktualisiert Conda selbst, optional alle Environments
#    (laeuft im Benutzerkontext, Exit-Code 9)
# ============================================================
if ($script:stepEnabled['Conda']) {
    # Conda selbst plus alle Environments ausser base, sofern die Unteroption
    # aktiv ist. Die Namen werden vor dem Schritt ohne Update-Aufruf gelesen.
    $condaSubSteps = @('conda update conda')
    if ($script:condaAllEnvironments) {
        $condaSubSteps += @(
            & $maintenanceModule {
                $condaPath = Resolve-CondaExecutable
                if ($condaPath) {
                    @(Get-CondaEnvironmentPath -CondaPath $condaPath | ForEach-Object { "Conda: $(Split-Path -Path $_ -Leaf)" })
                }
            }
        )
    }
    $stepExit = Invoke-MaintenanceStep -DisplayName 'Conda Update (Python)' -StepExitCode 9 -WatchdogMinutes $script:stepTimeout['Conda'] -SubStepNames $condaSubSteps -Action {
        Update-CondaPackage -SkipEnvironments:(-not $script:condaAllEnvironments)
    }
    if ($stepExit -ne 0) { $ExitCode = $stepExit }
} else {
    Write-Host "Conda Update (Python) uebersprungen (TUI)." -ForegroundColor Gray
}

# ============================================================
# 10. CLI-Tools, JDownloader, BleachBit, OCCT und rea-agents (Exit-Code 10)
#    JDownloader, BleachBit und OCCT haben keinen eigenen TUI-Eintrag; sie
#    laufen mit dem Schalter "CLI-Tools aktualisieren" mit, nach Conda.
# ============================================================
if ($script:stepEnabled['CliTools']) {
    # Statische Werkzeugliste plus Pester, PSScriptAnalyzer und die drei Zusatzwerkzeuge.
    # Die Reihenfolge entspricht dem Lauf; JDownloader, BleachBit und OCCT
    # laufen innerhalb von Update-CliTool, damit der Schritt erst danach
    # abgeschlossen wird. OCCT wird im erhoehten Kontext ersetzt.
    $cliDefinitionFlagMap = [ordered]@{
        opencode = 'cliOpencode'
        'opencode-plugins' = 'cliOpencodePlugins'
        openspec = 'cliOpenspec'
        llmfit = 'cliLlmfit'
        pi = 'cliPi'
        'pi-extensions' = 'cliPiExtensions'
    }
    $cliToolSubSteps = @()
    $definedCliNames = @(& $maintenanceModule { @(Get-CliToolDefinition | ForEach-Object { [string]$_.Name }) })
    foreach ($definedCliName in $definedCliNames) {
        if ($cliDefinitionFlagMap.Contains($definedCliName)) {
            $cliFlagName = $cliDefinitionFlagMap[$definedCliName]
            if ([bool](Get-Variable -Name $cliFlagName -Scope Script).Value) { $cliToolSubSteps += $definedCliName }
        }
        else {
            $cliToolSubSteps += $definedCliName
        }
    }
    if ($script:cliPester) { $cliToolSubSteps += 'Pester' }
    if ($script:cliPSScriptAnalyzer) { $cliToolSubSteps += 'PSScriptAnalyzer' }
    if ($script:cliJDownloader) { $cliToolSubSteps += 'JDownloader' }
    if ($script:cliBleachBit) { $cliToolSubSteps += 'BleachBit winapp2.ini' }
    if ($script:cliOcct) { $cliToolSubSteps += 'OCCT' }
    if ($script:cliReaAgents) { $cliToolSubSteps += 'rea-agents' }
    if ($cliToolSubSteps.Count -eq 0) {
        Write-MaintenanceStepSkip -DisplayName 'CLI-Tools aktualisieren' -Reason 'Alle CLI-Werkzeuge in den Detaileinstellungen abgewaehlt.'
    }
    else {
        $stepExit = Invoke-MaintenanceStep -DisplayName 'CLI-Tools aktualisieren' -StepExitCode 10 -WatchdogMinutes $script:stepTimeout['CliTools'] -SubStepNames $cliToolSubSteps -Action {
            Update-CliTool -IncludeCompanionTools -RestrictedMode:$script:restrictedMode -SkipOpencode:(-not $script:cliOpencode) -SkipOpencodePlugins:(-not $script:cliOpencodePlugins) -SkipOpenspec:(-not $script:cliOpenspec) -SkipLlmfit:(-not $script:cliLlmfit) -SkipPi:(-not $script:cliPi) -SkipPiExtensions:(-not $script:cliPiExtensions) -SkipPester:(-not $script:cliPester) -SkipPSScriptAnalyzer:(-not $script:cliPSScriptAnalyzer) -SkipJDownloader:(-not $script:cliJDownloader) -SkipBleachBit:(-not $script:cliBleachBit) -SkipOcct:(-not $script:cliOcct) -SkipReaAgents:(-not $script:cliReaAgents)
        }
        if ($stepExit -ne 0) { $ExitCode = $stepExit }
    }
} else {
    Write-Host "CLI-Tools aktualisieren uebersprungen (TUI)." -ForegroundColor Gray
}

# ============================================================
# 11. Datentraegerbereinigung (Exit-Code 11) - inkl. Systemdateien,
#     temporaerer Verzeichnisse und Entwickler-Caches als Unterpunkt.
#     Der Watchdog beendet bei Zeitueberschreitung sofort
#     (-ImmediateKillOnTimeout): cleanmgr laeuft im versteckten Wrapper
#     ohne Fenster, ein sanfter Abbruch kann dort nicht greifen.
# ============================================================
$diskStepStarted = $false
if ($script:stepEnabled['DiskCleanup']) {
    $diskCleanupSubSteps = @()
    if ($script:cleanupTempDirectories) { $diskCleanupSubSteps += 'Temporaere Verzeichnisse leeren' }
    if ($script:cleanupRecycleBin) { $diskCleanupSubSteps += 'Papierkorb' }
    if ($script:cleanupCleanMgr) { $diskCleanupSubSteps += 'cleanmgr' }
    $stepExit = Invoke-MaintenanceStep -DisplayName 'Datentraegerbereinigung' -StepExitCode 11 -WatchdogMinutes $script:stepTimeout['DiskCleanup'] -ImmediateKillOnTimeout -SubStepNames $diskCleanupSubSteps -Action {
        if ($script:cleanupTempDirectories) { Clear-TempDirectory -SkipStepLog }
        if ($script:cleanupRecycleBin -or $script:cleanupCleanMgr) {
            # Splat-Hashtable erst im Kindprozess bilden: Lokale Variablen des
            # Hauptskripts werden nicht in den Watchdog-Prozess uebernommen.
            $diskCleanupArguments = @{}
            if (-not $script:cleanupRecycleBin) { $diskCleanupArguments.SkipRecycleBin = $true }
            if (-not $script:cleanupCleanMgr) { $diskCleanupArguments.SkipCleanMgr = $true }
            Invoke-DiskCleanup @diskCleanupArguments
        }
    }
    if ($stepExit -ne 0) { $ExitCode = $stepExit }
    $diskStepStarted = $true
}

if ($script:stepEnabled['CustomCleanup']) {
    $stepExit = Invoke-MaintenanceStep -DisplayName 'Benutzerdefinierte Verzeichnisse' -StepExitCode 11 -WatchdogMinutes $script:stepTimeout['CustomCleanup'] -SubStepNames @('Benutzerdefinierte Verzeichnisse') -SubStep:$diskStepStarted -Action {
        Clear-CustomCleanupDirectory -Path @($script:cleanupCustomDirectories | Where-Object { -not [bool]$_.emptyOnly } | ForEach-Object { [string]$_.path }) -EmptyOnlyPath @($script:cleanupCustomDirectories | Where-Object { [bool]$_.emptyOnly } | ForEach-Object { [string]$_.path })
    }
    if ($stepExit -ne 0) { $ExitCode = $stepExit }
    $diskStepStarted = $true
} else {
    Write-MaintenanceStepSkip -DisplayName 'Benutzerdefinierte Verzeichnisse' -Reason 'Benutzerdefinierte Verzeichnisse in den Detaileinstellungen abgewaehlt, Liste leer oder ohne Admin-Rechte.' -StepNumber 11 -SubStep
}

if ($script:stepEnabled['DevCache']) {
    $devCacheSubSteps = @(
        & $maintenanceModule {
            @(Get-DevCacheDefinition | ForEach-Object { [string]$_.Name })
        }
    )
    $stepExit = Invoke-MaintenanceStep -DisplayName 'Entwickler-Caches leeren' -StepExitCode 11 -WatchdogMinutes $script:stepTimeout['DevCache'] -SubStepNames $devCacheSubSteps -SubStep:$diskStepStarted -Action {
        Clear-DevCache
    }
    if ($stepExit -ne 0) { $ExitCode = $stepExit }
    $diskStepStarted = $true
} else {
    Write-MaintenanceStepSkip -DisplayName 'Entwickler-Caches leeren' -Reason 'Entwickler-Caches in den Detaileinstellungen abgewaehlt.' -StepNumber 11 -SubStep
}

if (-not $diskStepStarted) {
    Write-MaintenanceStepSkip -DisplayName 'Datentraegerbereinigung'
}

# ============================================================
# 12. DISM WinSxS-Bereinigung - entfernt abgeloeste
#     Komponenten aus WinSxS (Exit-Code 12). Standardmaessig aus; nur auf
#    ausdrueckliche Auswahl. Der Watchdog ist grosszuegig, weil der Lauf
#    auch nach Patchtagen lange dauern kann.
# ============================================================
if ($script:stepEnabled['ComponentCleanup']) {
    $stepExit = Invoke-MaintenanceStep -DisplayName 'DISM WinSxS-Bereinigung' -StepExitCode 12 -WatchdogMinutes $script:stepTimeout['ComponentCleanup'] -SubStepNames @('Komponentenspeicher') -Action {
        Invoke-ComponentStoreCleanup
    }
    if ($stepExit -ne 0) { $ExitCode = $stepExit }
} else {
    Write-MaintenanceStepSkip -DisplayName 'DISM WinSxS-Bereinigung'
}

# ============================================================
# 13. Linux-Systeme aktualisieren - VirtualBox, WSL und Remote Linux (Exit-Code 13)
# ============================================================
$linuxVirtualBoxEnabled = [bool]$script:stepEnabled['VirtualBox']
$linuxWslEnabled = [bool]$script:stepEnabled['Wsl']
$remoteLinuxEnabledDevices = @()
if ($script:remoteLinuxRPi3) { $remoteLinuxEnabledDevices += 'RPi3' }
if ($script:remoteLinuxRPi5) { $remoteLinuxEnabledDevices += 'RPi5' }
$linuxRemoteEnabled = [bool]$script:stepEnabled['RemoteLinux'] -and $remoteLinuxEnabledDevices.Count -gt 0
$script:linuxRunVirtualBox = [bool]$script:stepEnabled['LinuxSystems'] -and $linuxVirtualBoxEnabled
$script:linuxRunWsl = [bool]$script:stepEnabled['LinuxSystems'] -and $linuxWslEnabled
$script:linuxRunRemoteLinux = [bool]$script:stepEnabled['LinuxSystems'] -and $linuxRemoteEnabled
$script:linuxRemoteDeviceIds = @()
if ($script:linuxRunRemoteLinux) {
    if ($script:remoteLinuxRPi3) { $script:linuxRemoteDeviceIds += 'RPi3' }
    if ($script:remoteLinuxRPi5) { $script:linuxRemoteDeviceIds += 'RPi5' }
}
# Inneres Zeitlimit je Remote-Geraet; das Gesamtbudget ueberwacht der
# Watchdog des zusammengefuehrten Schritts.
$script:remoteLinuxTimeoutMinutes = 20
$linuxStepStarted = $false
if ($script:stepEnabled['LinuxSystems'] -and ($script:linuxRunVirtualBox -or $script:linuxRunWsl -or $script:linuxRunRemoteLinux)) {
    $linuxStepStarted = $true
    $linuxSubSteps = @()
    if ($script:linuxRunVirtualBox) {
        $linuxSubSteps += 'VirtualBox: Basisinstallation'
        $linuxSubSteps += 'VirtualBox: Extension Pack'
    }
    if ($script:linuxRunWsl) { $linuxSubSteps += 'apt-get' }
    if ($script:linuxRunRemoteLinux) {
        if ($script:remoteLinuxRPi3) { $linuxSubSteps += 'pi3' }
        if ($script:remoteLinuxRPi5) { $linuxSubSteps += 'docker' }
    }
    $stepExit = Invoke-MaintenanceStep -DisplayName 'Linux-Systeme aktualisieren' -StepExitCode 13 -WatchdogMinutes $script:stepTimeout['LinuxSystems'] -SubStepNames $linuxSubSteps -Action {
        $linuxMainWatch = & $maintenanceModule {
            param($Name, $StepId)
            Write-MaintenanceLogSection -Name $Name | Out-Null
            Start-MaintenanceStep -Name $Name -StepId $StepId
        } 'Linux-Systeme aktualisieren' 13
        $linuxFailedParts = @()
        $linuxFailureMessages = @()
        if ($script:linuxRunVirtualBox) {
            try {
                Update-VirtualBox
            }
            catch {
                $linuxFailedParts += 'VirtualBox-Update'
                $linuxFailureMessages += $_.Exception.Message
            }
        }
        if ($script:linuxRunWsl) {
            try {
                Update-WslDistribution -NoPasswordPrompt
            }
            catch {
                $linuxFailedParts += 'Ubuntu-Update (WSL)'
                $linuxFailureMessages += $_.Exception.Message
            }
        }
        if ($script:linuxRunRemoteLinux) {
            try {
                Update-RemoteLinuxSystem -DeviceId @($script:linuxRemoteDeviceIds) -TimeoutMinutes $script:remoteLinuxTimeoutMinutes -RebootIfRequired:$script:remoteLinuxReboot -ForceReboot:$script:remoteLinuxRebootForce -NoPasswordPrompt
            }
            catch {
                $linuxFailedParts += 'Remote Linux aktualisieren'
                $linuxFailureMessages += $_.Exception.Message
            }
        }
        if ($linuxFailedParts.Count -gt 0) {
            $linuxFailureMessage = 'Linux-Systeme aktualisieren fehlgeschlagen: ' + ($linuxFailureMessages -join '; ')
            $linuxFailureException = [System.InvalidOperationException]::new($linuxFailureMessage)
            $linuxFailureCode = 0
            if ($linuxFailedParts -contains 'VirtualBox-Update') { $linuxFailureCode = $linuxFailureCode -bor 1 }
            if ($linuxFailedParts -contains 'Ubuntu-Update (WSL)') { $linuxFailureCode = $linuxFailureCode -bor 2 }
            if ($linuxFailedParts -contains 'Remote Linux aktualisieren') { $linuxFailureCode = $linuxFailureCode -bor 4 }
            $linuxFailureException.Data['MaintenanceExitCode'] = $linuxFailureCode
            $linuxFailureException.Data['MaintenanceFailureParts'] = @($linuxFailedParts)
            throw $linuxFailureException
        }
        & $maintenanceModule {
            param($Name, $StepId, $Watch)
            Complete-MaintenanceStep -Name $Name -StepId $StepId -Stopwatch $Watch
        } 'Linux-Systeme aktualisieren' 13 $linuxMainWatch
    }
    if ($stepExit -ne 0) { $ExitCode = $stepExit }
} else {
    if ($script:stepEnabled['LinuxSystems']) {
        Write-MaintenanceStepSkip -DisplayName 'Linux-Systeme aktualisieren' -Reason 'Keine Teilaufgabe aktiv (VirtualBox, WSL und Remote Linux abgewaehlt oder nicht verfuegbar).'
    }
    else {
        Write-MaintenanceStepSkip -DisplayName 'Linux-Systeme aktualisieren'
    }
}
if ($linuxStepStarted) {
    if (-not $linuxVirtualBoxEnabled) {
        Write-MaintenanceStepSkip -DisplayName 'VirtualBox-Update' -Reason 'In den Detaileinstellungen abgewaehlt oder ohne UAC nicht verfuegbar.' -SubStep -StepNumber 13
    }
    if (-not $linuxWslEnabled) {
        $linuxWslSkipReason = if (-not [string]::IsNullOrWhiteSpace($wslBlockedReason)) { $wslBlockedReason } elseif ($wslPasswordRequired) { 'kein gueltiges WSL-sudo-Passwort vorhanden' } else { 'nicht verfuegbar' }
        Write-MaintenanceStepSkip -DisplayName 'Ubuntu-Update (WSL)' -Reason $linuxWslSkipReason -SubStep -StepNumber 13
    }
    if (-not $linuxRemoteEnabled) {
        Write-MaintenanceStepSkip -DisplayName 'Remote Linux aktualisieren' -Reason 'Geraete abgewaehlt, nicht verfuegbar oder kein SSH-Client.' -SubStep -StepNumber 13
    }
}

# ============================================================
# 14. Defragmentierung - nur HDDs, SSDs werden uebersprungen
#    Der Watchdog greift je Laufwerk in Optimize-Drive (HDD 15, SSD 4 Min.);
#    der Schritt-Watchdog bleibt daher deaktiviert.
# ============================================================
if ($script:stepEnabled['Defrag']) {
    # Laufwerksliste fuer den zweiten Balken. Die Namen sind bewusst
    # medienunabhaengig ('Laufwerk C:'), damit sie vor dem Schritt ohne
    # zusaetzliche Get-DiskMediaType-Abfragen feststehen. Detailangaben
    # (HDD/SSD, Retrim) stehen weiterhin im Tageslog.
    $defragSubSteps = @(
        & $maintenanceModule {
            @(Get-Volume | Where-Object { $_.DriveType -eq 'Fixed' -and $null -ne $_.DriveLetter -and $null -ne $_.FileSystem } | ForEach-Object { "Laufwerk $($_.DriveLetter):" })
        }
    )
    $stepExit = Invoke-MaintenanceStep -DisplayName 'Defragmentierung' -StepExitCode 14 -WatchdogMinutes $script:stepTimeout['Defrag'] -SubStepNames $defragSubSteps -Action {
        Optimize-Drive
    }
    if ($stepExit -ne 0) { $ExitCode = $stepExit }
} else {
    Write-MaintenanceStepSkip -DisplayName 'Defragmentierung'
}

# ============================================================
# 15. AV- und Spyware-Definitionen - Defender und Spybot (Exit-Code 15)
# ============================================================
$avDefenderEnabled = [bool]$script:defenderSignatures -or [bool]$script:defenderQuickScan
$avSpybotEnabled = [bool]$script:spybotUpdate -or [bool]$script:spybotScan
if ($script:stepEnabled['AvDefinitions'] -and ($avDefenderEnabled -or $avSpybotEnabled)) {
    $avSubSteps = @()
    if ($script:defenderSignatures) { $avSubSteps += 'Defender Update: Signaturupdate' }
    if ($script:defenderQuickScan) { $avSubSteps += 'Defender Update: Schnellscan' }
    if ($script:spybotUpdate) { $avSubSteps += 'Spybot: Signaturupdate' }
    if ($script:spybotScan) { $avSubSteps += 'Spybot: Scan' }
    $stepExit = Invoke-MaintenanceStep -DisplayName 'AV- und Spyware-Definitionen' -StepExitCode 15 -WatchdogMinutes $script:stepTimeout['AvDefinitions'] -SubStepNames $avSubSteps -Action {
        $avMainWatch = & $maintenanceModule {
            param($Name, $StepId)
            Write-MaintenanceLogSection -Name $Name | Out-Null
            Start-MaintenanceStep -Name $Name -StepId $StepId
        } 'AV- und Spyware-Definitionen' 15
        $avFailedParts = @()
        $avFailureMessages = @()
        if ($script:defenderSignatures -or $script:defenderQuickScan) {
            try {
                Invoke-DefenderMaintenance -SkipSignatureUpdate:(-not $script:defenderSignatures) -SkipQuickScan:(-not $script:defenderQuickScan)
            }
            catch {
                $avFailedParts += 'Defender'
                $avFailureMessages += $_.Exception.Message
            }
        }
        if ($script:spybotUpdate -or $script:spybotScan) {
            try {
                if ($script:spybotScan -and $script:spybotUpdate) { Update-Spybot -Scan }
                elseif ($script:spybotScan) { Update-Spybot -Scan -SkipSignatureUpdate }
                else { Update-Spybot }
            }
            catch {
                $avFailedParts += 'Spybot'
                $avFailureMessages += $_.Exception.Message
            }
        }
        if ($avFailedParts.Count -gt 0) {
            $avFailureMessage = 'AV- und Spyware-Definitionen fehlgeschlagen: ' + ($avFailureMessages -join '; ')
            $avFailureException = [System.InvalidOperationException]::new($avFailureMessage)
            $avFailureCode = 0
            if ($avFailedParts -contains 'Defender') { $avFailureCode = $avFailureCode -bor 1 }
            if ($avFailedParts -contains 'Spybot') { $avFailureCode = $avFailureCode -bor 2 }
            $avFailureException.Data['MaintenanceExitCode'] = $avFailureCode
            $avFailureException.Data['MaintenanceFailureParts'] = @($avFailedParts)
            throw $avFailureException
        }
        & $maintenanceModule {
            param($Name, $StepId, $Watch)
            Complete-MaintenanceStep -Name $Name -StepId $StepId -Stopwatch $Watch
        } 'AV- und Spyware-Definitionen' 15 $avMainWatch
    }
    if ($stepExit -ne 0) { $ExitCode = $stepExit }
} else {
    if ($script:stepEnabled['AvDefinitions']) {
        Write-MaintenanceStepSkip -DisplayName 'AV- und Spyware-Definitionen' -Reason 'Alle Definitions- und Scanoptionen in den Detaileinstellungen abgewaehlt.'
    }
    else {
        Write-MaintenanceStepSkip -DisplayName 'AV- und Spyware-Definitionen'
    }
}

# ============================================================
# 17. Windows Update - OS-Updates installieren (Exit-Code 17)
# ============================================================
$script:winUpdateRunUpdates = [bool]$script:stepEnabled['WinUpdate']
if ($script:stepEnabled['WinUpdate'] -or $script:windowsUpdateCacheClear) {
    $winUpdateSubSteps = @()
    if ($script:windowsUpdateCacheClear) { $winUpdateSubSteps += 'Update-Cache' }
    if ($script:stepEnabled['WinUpdate']) { $winUpdateSubSteps += 'Windows-Updates' }
    $stepExit = Invoke-MaintenanceStep -DisplayName 'Windows Update' -StepExitCode 17 -WatchdogMinutes $script:stepTimeout['WinUpdate'] -SubStepNames $winUpdateSubSteps -Action {
        # Teil-Codes: 1 = Update-Cache, 2 = Windows-Updates.
        $windowsUpdatePart = 'Update-Cache'
        try {
            if ($script:windowsUpdateCacheClear) {
                Clear-WindowsUpdateCache
            }
            if ($script:winUpdateRunUpdates) {
                $windowsUpdatePart = 'Windows-Updates'
                Install-PendingWindowsUpdate
            }
        }
        catch {
            $code = if ($windowsUpdatePart -eq 'Update-Cache') { 1 } else { 2 }
            $exception = [System.InvalidOperationException]::new("$($windowsUpdatePart): $($_.Exception.Message)")
            $exception.Data['MaintenanceExitCode'] = $code
            throw $exception
        }
    }
    if ($stepExit -ne 0) { $ExitCode = $stepExit }
} else {
    Write-MaintenanceStepSkip -DisplayName 'Windows Update'
}

# ============================================================
# 16. Microsoft Store Updates (Benutzerkontext, Exit-Code 16)
# 18. Benutzereigene Skripte (Exit-Code 18) laeuft im Anschluss im Hauptkontext
# 19. Zusammenfassung (Benutzerkontext, meldet den Gesamt-Exit-Code)
# ============================================================
# Die Gesamtzeit laeuft bis zum Ende von Schritt 16 (Store-Updates) und
# Schritt 18 (Benutzereigene Skripte) und wird erst unmittelbar vor der
# Zusammenfassung angehalten, damit beide Schritte in der Gesamtzeit enthalten
# sind.
$elapsedTicks = [long]0
$elapsed = [TimeSpan]::Zero

$userContextDirectory = Join-Path $maintenanceTempRoot ('WinMaintenance_User_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $userContextDirectory -Force | Out-Null
$userSummaryFile = Join-Path $userContextDirectory 'summary.txt'
$userSummaryTimeFile = Join-Path $userContextDirectory 'summarytime.txt'
$userExitCodeFile = Join-Path $userContextDirectory 'exitcode.txt'
$userStoreExitFile = Join-Path $userContextDirectory 'storeexit.txt'
$userFailedStepsFile = Join-Path $userContextDirectory 'failed-steps.txt'
$userSkippedStepsFile = Join-Path $userContextDirectory 'skipped-steps.txt'
$userStoreWatchdogFile = Join-Path $userContextDirectory 'store-watchdog.count'
$userChildLog = Join-Path $userContextDirectory 'child.log'
$userChildScript = Join-Path $userContextDirectory 'final.ps1'

$userContextManifest = (Resolve-Path (Join-Path $PSScriptRoot '..\WinMaintenance\WinMaintenance.psd1')).Path

# Einfache Anfuehrungszeichen fuer die Uebergabe in das Kindskript escapen.
$escapedManifest = $userContextManifest.Replace("'", "''")
$escapedDailyLog = $session.LogPath.Replace("'", "''")
$escapedSummaryFile = $userSummaryFile.Replace("'", "''")
$escapedSummaryTimeFile = $userSummaryTimeFile.Replace("'", "''")
$escapedExitCodeFile = $userExitCodeFile.Replace("'", "''")
$escapedFailedStepsFile = $userFailedStepsFile.Replace("'", "''")
$escapedSkippedStepsFile = $userSkippedStepsFile.Replace("'", "''")
$escapedStoreExitFile = $userStoreExitFile.Replace("'", "''")
$escapedStoreWatchdogFile = $userStoreWatchdogFile.Replace("'", "''")

# Unteroption: Store-fremde Anwendungen (z. B. KeePassXC). Die Store-CLI-Suche
# laeuft im Benutzerkontext und schreibt einen Plan; das Update selbst laeuft
# danach im erhoehten Hauptprozess, ohne zusaetzliche UAC-Abfrage.
$userExternalPlanFile = Join-Path $userContextDirectory 'store-external-plan.txt'
$escapedExternalPlanFile = $userExternalPlanFile.Replace("'", "''")

# Der Store-Schritt laeuft nur, wenn er im TUI aktiviert ist. Sonst wuerde
# der Fortschritt einen Schritt mitzaehlen, den der Nutzer abgewaehlt hat.
$storeEnabled = [bool]$script:stepEnabled['Store']
$storeUserSkip = $false
$storeSkipReason = ''
$storeOutcomeWritten = $false
$storeConsoleReported = $false

# Benutzerabbruch: uebergeordneter Exit-Code 97 (Bereich 97 abwaerts), und
# der letzte Schritt (Store) entfaellt ebenfalls.
if (Test-TuiAbortStopAfterStep -State $script:abortState) {
    # Der Benutzerabbruch hat Vorrang vor einem Schritt-Exit-Code; die
    # Details stehen im Log. 98 (Finalisierung) bleibt unberuehrt.
    if ($ExitCode -ne 98) {
        $ExitCode = 97
        Write-Host 'Benutzerabbruch: Exit-Code 97.' -ForegroundColor Yellow
    }
    if ($storeEnabled) {
        $storeEnabled = $false
        $abortReasonText = Get-TuiAbortMessage -Stage $script:abortState.stage
        if ([string]::IsNullOrWhiteSpace($abortReasonText)) {
            $abortReasonText = 'Benutzerabbruch.'
        }
        $storeSkipReason = $abortReasonText
    }
}

# Ein noch offenes 'n' ueberspringt auch den Store-Schritt; danach wird die
# Wartung normal abgeschlossen.
Sync-MaintenanceSkipState
if ($storeEnabled -and (Test-TuiSkipRequested -State $script:skipState)) {
    $storeUserSkip = $true
    $storeSkipReason = Get-TuiSkipMessage -Stage $script:skipState.stage
    $storeEnabled = $false
    Clear-MaintenanceSkipState
}

$storeExternalChildLine = ''
$storeWatchdogMinutes = 4
if ($script:storeExternalUpdates -and $storeEnabled) {
    $storeExternalChildLine = "Get-StoreExternalApplicationPlan -OutputPath '$escapedExternalPlanFile' -LogPath '$escapedDailyLog'"
    $storeWatchdogMinutes = 4 + 2
}

$storeChildText = @"
`$storeExit = 0
try {
    Update-StoreApplication -LogPath '$escapedDailyLog' -WatchdogStatusPath '$escapedStoreWatchdogFile'
}
catch {
    `$storeExit = 16
    `$storeErrorText = if (`$null -ne `$_.Exception -and -not [string]::IsNullOrWhiteSpace(`$_.Exception.Message)) { `$_.Exception.Message } else { `$_.ToString() }
    `$storeErrorLine = (`$storeErrorText + [Environment]::NewLine + `$_.ScriptStackTrace).TrimEnd()
    [IO.File]::AppendAllText('$escapedDailyLog', (`$storeErrorLine + [Environment]::NewLine), (New-Object Text.UTF8Encoding `$true))
}
"@
if (-not $storeEnabled) {
    $storeChildText = '$storeExit = 0'
}

$childText = @"
`$ErrorActionPreference = 'Stop'
Import-Module '$escapedManifest' -Force

$storeChildText
$storeExternalChildLine

`$finalExit = if (`$storeExit -ne 0) { `$storeExit } else { $ExitCode }
Set-Content -LiteralPath '$escapedExitCodeFile' -Value `$finalExit -Encoding Ascii
Set-Content -LiteralPath '$escapedStoreExitFile' -Value `$storeExit -Encoding Ascii
"@

# Der Text des Zusammenfassungs-Laufs entsteht erst nach dem Store-Schritt,
# weil er die dann aktuelle Gesamtzeit ($elapsedTicks) enthaelt.

[IO.File]::WriteAllText($userChildScript, $childText, (New-Object Text.UTF8Encoding $true))
$userSummaryScript = Join-Path $userContextDirectory 'summary.ps1'

# Schritt 16: Microsoft Store Updates im Benutzerkontext.
$storeStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
$module = Get-Module -Name 'WinMaintenance'
if ($storeEnabled) {
    Write-Host "`n>>> Starte: Microsoft Store Updates" -ForegroundColor Yellow
    # Aeusserer Schrittabschnitt; der Kindprozess schreibt die innere
    # 'Store-Aktualisierung'. Ohne diese Zeile fehlte im Tageslog ein
    # Startmarker fuer den Hauptschritt (Lauf 14.12.2026). Die Funktion ist
    # privat und laeuft deshalb im Modulkontext.
    & $maintenanceModule {
        param($SectionName)
        Write-MaintenanceLogSection -Name $SectionName | Out-Null
    } 'Microsoft Store Updates'

    $script:stepCounter = $script:stepCounter + 1
    $script:executedSteps = $script:executedSteps + 1
    # Die Store-CLI-Phasen sind Suche, Installation und Nachkontrolle. Die
    # Namen stehen schon beim ersten Lauf fest; historische Zeitanteile aus
    # den Tageslogs ersetzen die Gleichverteilung, sobald sie vorliegen.
    $storeSubStepNames = @('Store-Suche', 'Store-Installation', 'Store-Nachkontrolle')
    $storeTimingSubSteps = @{}
    if ($null -ne $script:progressTiming -and $script:progressTiming.ContainsKey('Microsoft Store Updates')) {
        $storeTiming = $script:progressTiming['Microsoft Store Updates']
        if ($null -ne $storeTiming -and $null -ne $storeTiming.SubSteps) {
            $storeTimingSubSteps = $storeTiming.SubSteps
        }
    }
    $storeSubSteps = [ordered]@{}
    $storeFallbackShare = 1.0 / [Math]::Max(1, $storeSubStepNames.Count)
    $storeShareSum = 0.0
    foreach ($storeSubStepName in $storeSubStepNames) {
        $storeShare = $storeFallbackShare
        if ($storeTimingSubSteps -is [System.Collections.IDictionary] -and $storeTimingSubSteps.Contains($storeSubStepName)) {
            $storeShare = [double]$storeTimingSubSteps[$storeSubStepName]
        }
        $storeSubSteps[$storeSubStepName] = $storeShare
        $storeShareSum += $storeShare
    }
    if ($storeShareSum -gt 0) {
        foreach ($storeSubStepKey in @($storeSubSteps.Keys)) {
            $storeSubSteps[$storeSubStepKey] = [double]$storeSubSteps[$storeSubStepKey] / $storeShareSum
        }
    }
    & $module {
        param($Index, $Seconds, $SubSteps)
        Write-MaintenanceProgress -StepName 'Microsoft Store Updates' -ExpectedSeconds $Seconds -StepIndex $Index -SubSteps $SubSteps
    } $script:stepCounter ($stepExpectedMinutes['Microsoft Store Updates'] * 60) $storeSubSteps
}
else {
    $storeSkipMessage = if (Test-TuiAbortStopAfterStep -State $script:abortState) {
        if (-not [string]::IsNullOrWhiteSpace($storeSkipReason)) {
            "Microsoft Store Updates wegen Benutzerabbruch uebersprungen: $storeSkipReason"
        }
        else {
            'Microsoft Store Updates wegen Benutzerabbruch uebersprungen.'
        }
    }
    elseif ($storeUserSkip) {
        if (-not [string]::IsNullOrWhiteSpace($storeSkipReason)) {
            "Microsoft Store Updates wegen Ueberspringen ausgelassen: $storeSkipReason"
        }
        else {
            'Microsoft Store Updates wegen Ueberspringen ausgelassen; die Wartung wird abgeschlossen.'
        }
    }
    else {
        'Microsoft Store Updates uebersprungen (TUI).'
    }
    Write-Host "`n$storeSkipMessage" -ForegroundColor Gray
    $storeSkipMessage | Write-MaintenanceStepLog -LogPath $session.LogPath
    Write-MaintenanceStepResult -Name 'Microsoft Store Updates' -Status 'uebersprungen' -Reason $storeSkipMessage
    $storeEventReason = if (-not [string]::IsNullOrWhiteSpace($storeSkipReason)) { $storeSkipReason } else { $storeSkipMessage }
    Write-MaintenanceStepEvent -Message "Microsoft Store Updates uebersprungen: $storeEventReason" -EventID (Get-StepEventId -StepId 16 -Kind Skipped) -Type Warning
    if (-not $script:skippedSteps.Contains('Microsoft Store Updates')) {
        $script:skippedSteps.Add('Microsoft Store Updates') | Out-Null
    }
    $storeUserSkip = $true
    $storeOutcomeWritten = $true
}

$summary = $null
$storeExitCode = 16
$summarySeconds = $null

# Konsolenabschluss des Store-Schritts. Im normalen Ablauf erscheint er vor
# 'Benutzereigene Skripte' und der Zusammenfassung, damit Konsole, Tageslog
# und EventLog dieselbe Reihenfolge zeigen. Fehlerpfade holen ihn nach.
$storeCompletionWriter = {
    $storeSeconds = [math]::Round($storeStopwatch.Elapsed.TotalSeconds, 1)
    if ($storeUserSkip) {
        Write-Host "Microsoft Store Updates uebersprungen nach $storeSeconds Sekunden; die Wartung wird abgeschlossen." -ForegroundColor Yellow
    }
    else {
        $storeColor = if ($storeExitCode -eq 0) { 'Green' } else { 'Red' }
        Write-Host "Microsoft Store Updates in $storeSeconds Sekunden abgeschlossen, Exit-Code = $storeExitCode" -ForegroundColor $storeColor
    }
}

try {
    # Watchdog fuer den Store-Schritt: maximal 4 Minuten (Vorgabe aus IDEAS.md),
    # mit Unteroption 10 Minuten.
    $childExit = Invoke-UserContextScript -ScriptPath $userChildScript -LogFile $userChildLog -TimeoutMinutes $storeWatchdogMinutes -WatchdogStatusPath $userStoreWatchdogFile

    # Sanftes Ueberspringen: Der Kindprozess kann innerhalb der Karenz von
    # selbst fertig geworden sein. Dann wird der Store-Schritt als
    # uebersprungen verbucht, die Wartung aber normal abgeschlossen.
    Sync-MaintenanceSkipState
    if (-not $storeUserSkip -and (Test-TuiSkipRequested -State $script:skipState)) {
        $storeUserSkip = $true
        $storeSkipReason = Get-TuiSkipMessage -Stage $script:skipState.stage
        $storeExitCode = 0
        Write-MaintenanceStepResult -Name 'Microsoft Store Updates' -Status 'uebersprungen' -Reason $storeSkipReason
        Write-MaintenanceStepEvent -Message "Microsoft Store Updates uebersprungen: $storeSkipReason" -EventID (Get-StepEventId -StepId 16 -Kind Skipped) -Type Warning
        Write-Host 'Microsoft Store Updates uebersprungen; die Wartung wird abgeschlossen.' -ForegroundColor Yellow
        if (-not $script:skippedSteps.Contains('Microsoft Store Updates')) {
            $script:skippedSteps.Add('Microsoft Store Updates') | Out-Null
            if ($storeEnabled) {
                $script:executedSteps = [Math]::Max(0, $script:executedSteps - 1)
            }
        }
        $storeOutcomeWritten = $true
        Clear-MaintenanceSkipState
    }

    if (-not $storeUserSkip) {
        if (Test-Path -LiteralPath $userStoreExitFile) {
            $storeExitCode = [int]((Get-Content -LiteralPath $userStoreExitFile -Raw).Trim())
        }

        if ($storeExitCode -ne 0) {
            $storeOutput = ''
            if (Test-Path -LiteralPath $userChildLog) {
                $storeOutput = Get-Content -LiteralPath $userChildLog -Raw -ErrorAction SilentlyContinue
            }
            Write-StepDiagnostic -StepName 'Microsoft Store Updates' -Status 'gescheitert' -StepExitCode 16 `
                -ProcessExitCode $storeExitCode -Message "Microsoft Store Updates im Benutzerkontext fehlgeschlagen (Exit-Code $storeExitCode)." `
                -Output $storeOutput -ActionText 'Update-StoreApplication' -Seconds ([math]::Round($storeStopwatch.Elapsed.TotalSeconds, 1))
        }

        if (Test-Path -LiteralPath $userExitCodeFile) {
            $ExitCode = [int]((Get-Content -LiteralPath $userExitCodeFile -Raw).Trim())
        }
        elseif ($childExit -ne 0) {
            $ExitCode = 16
            Add-MaintenanceFailedStep -Name 'Microsoft Store Updates' -Code 16
        }

        # Der Store-Schritt schreibt seinen Fehler ueber exitcode.txt in den
        # Elternprozess. Der Exit-Code allein nennt den Schritt nicht; die
        # Zusammenfassung muss ihn deshalb ausdruecklich aufnehmen.
        if ($storeExitCode -ne 0 -and -not $storeUserSkip -and -not (Test-TuiAbortStopAfterStep -State $script:abortState)) {
            Add-MaintenanceFailedStep -Name 'Microsoft Store Updates' -Code 16
        }

        # Store-fremde Anwendungen: Plan aus dem Benutzerkontext im erhoehten
        # Hauptprozess ausfuehren (keine zusaetzliche UAC-Abfrage).
        if ($script:storeExternalUpdates -and (Test-Path -LiteralPath $userExternalPlanFile)) {
            Update-StoreExternalApplication -PlanPath $userExternalPlanFile -LogPath $session.LogPath
        }
    }

    # Auch die Uhr des Store-Schritts endet hier. Frueher lief sie bis nach
    # der Zusammenfassung weiter und rechnete den Kindprozess der
    # Abschlussmeldung der Store-Laufzeit zu.
    $storeStopwatch.Stop()

    # Store-Fortschritt abschliessen, bevor der naechste Schritt
    # ('Benutzereigene Skripte') den Fortschrittszustand uebernimmt. Der
    # spaetere Aufruf nach der Zusammenfassung ist dann ein No-op.
    if ($storeEnabled) {
        & $module { Write-MaintenanceProgress -CompleteStep }
    }

    # Aeusserer Abschlussmarker des Store-Schritts (die innere
    # 'Store-Aktualisierung' endet bereits im Kindprozess). Wurde der Schritt
    # vorab uebersprungen (TUI, 'n' oder Benutzerabbruch), ist das Ergebnis
    # bereits oben geschrieben; ein zweiter Marker 'erledigt' waere
    # widerspruechlich.
    if (-not $storeOutcomeWritten) {
        $storeOuterStatus = if ($storeUserSkip) {
            'uebersprungen'
        }
        elseif ($storeExitCode -eq 0) {
            'erledigt'
        }
        elseif ($ExitCode -eq 97) {
            'abgebrochen'
        }
        else {
            'gescheitert'
        }
        if ($storeOuterStatus -eq 'erledigt') {
            Write-MaintenanceStepResult -Name 'Microsoft Store Updates' -Status 'erledigt' -ElapsedSeconds $storeStopwatch.Elapsed.TotalSeconds
        }
        else {
            $storeOuterReason = if ($storeOuterStatus -eq 'uebersprungen') {
                if ([string]::IsNullOrWhiteSpace($storeSkipReason)) { 'Microsoft Store Updates uebersprungen.' } else { $storeSkipReason }
            }
            else {
                "Microsoft Store Updates beendet mit Exit-Code $storeExitCode."
            }
            Write-MaintenanceStepResult -Name 'Microsoft Store Updates' -Status $storeOuterStatus -Reason $storeOuterReason
        }
        $storeOutcomeWritten = $true
    }

    if ($storeEnabled -and -not $storeConsoleReported) {
        & $storeCompletionWriter
        $storeConsoleReported = $true
    }

    # ============================================================
    # 18. Benutzereigene Skripte (Exit-Code 18) - konfigurierte Skripte
    #     nacheinander, jedes mit eigenem Prozess und Zeitlimit. Der Schritt
    #     ist der letzte Wartungsschritt vor der Zusammenfassung.
    # ============================================================
    if ($script:stepEnabled['UserScripts']) {
        $userScriptSubSteps = @(
            foreach ($userScriptEntry in @($script:userScripts)) {
                if ($null -ne $userScriptEntry -and [bool]$userScriptEntry.enabled) {
                    [string]$userScriptEntry.name
                }
            }
        )
        if ($userScriptSubSteps.Count -eq 0) {
            Write-MaintenanceStepSkip -DisplayName 'Benutzereigene Skripte' -Reason 'Keine benutzereigenen Skripte aktiviert.'
        }
        else {
            $stepExit = Invoke-MaintenanceStep -DisplayName 'Benutzereigene Skripte' -StepExitCode 18 -WatchdogMinutes $script:stepTimeout['UserScripts'] -SubStepNames $userScriptSubSteps -Action {
                Invoke-UserScript -Scripts @($script:userScripts)
            }
            if ($stepExit -ne 0) { $ExitCode = $stepExit }
        }
    }
    else {
        Write-MaintenanceStepSkip -DisplayName 'Benutzereigene Skripte'
    }

    # Der Abschluss-Kindprozess liest den Exit-Code aus der Datei; deshalb den
    # nach dem letzten Schritt gueltigen Code zurueckschreiben.
    Set-Content -LiteralPath $userExitCodeFile -Value $ExitCode -Encoding Ascii

    # Gesamtzeit hier anhalten: Store und Benutzereigene Skripte gehoeren zur
    # Vollwartung, die Zusammenfassung selbst nicht mehr.
    $session.Stopwatch.Stop()
    $elapsedTicks = $session.Stopwatch.Elapsed.Ticks
    $elapsed = $session.Stopwatch.Elapsed

    # Zusammenfassung in eigenem Benutzerkontext-Lauf, damit die Store-fremden
    # Anwendungen im erhoehten Hauptprozess vorher im Log erscheinen.
    if ($script:failedSteps.Count -gt 0) {
        [IO.File]::WriteAllLines($userFailedStepsFile, [string[]]$script:failedSteps.ToArray(), (New-Object Text.UTF8Encoding($false)))
    }
    elseif (Test-Path -LiteralPath $userFailedStepsFile) {
        Remove-Item -LiteralPath $userFailedStepsFile -Force -ErrorAction SilentlyContinue
    }

    if ($script:skippedSteps.Count -gt 0) {
        [IO.File]::WriteAllLines($userSkippedStepsFile, [string[]]$script:skippedSteps.ToArray(), (New-Object Text.UTF8Encoding($false)))
    }
    elseif (Test-Path -LiteralPath $userSkippedStepsFile) {
        Remove-Item -LiteralPath $userSkippedStepsFile -Force -ErrorAction SilentlyContinue
    }

    $summaryChildText = @"
`$ErrorActionPreference = 'Stop'
Import-Module '$escapedManifest' -Force

`$finalExit = [int]((Get-Content -LiteralPath '$escapedExitCodeFile' -Raw).Trim())
`$failedSteps = @()
if (Test-Path -LiteralPath '$escapedFailedStepsFile') {
    `$failedSteps = @(Get-Content -LiteralPath '$escapedFailedStepsFile' -Encoding UTF8 | Where-Object { -not [string]::IsNullOrWhiteSpace(`$_) })
}
`$skippedSteps = @()
if (Test-Path -LiteralPath '$escapedSkippedStepsFile') {
    `$skippedSteps = @(Get-Content -LiteralPath '$escapedSkippedStepsFile' -Encoding UTF8 | Where-Object { -not [string]::IsNullOrWhiteSpace(`$_) })
}
`$summaryStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
`$summary = Stop-WindowsMaintenance -Elapsed ([TimeSpan]::FromTicks($elapsedTicks)) -ExitCode `$finalExit -FailedStep `$failedSteps -ExecutedStep $script:executedSteps -SkippedStep `$skippedSteps -LogPath '$escapedDailyLog'
`$summaryStopwatch.Stop()
Set-Content -LiteralPath '$escapedSummaryTimeFile' -Value (`$summaryStopwatch.Elapsed.TotalSeconds.ToString([Globalization.CultureInfo]::InvariantCulture)) -Encoding Ascii
Set-Content -LiteralPath '$escapedSummaryFile' -Value `$summary -Encoding UTF8
"@
    [IO.File]::WriteAllText($userSummaryScript, $summaryChildText, (New-Object Text.UTF8Encoding $true))

    Invoke-UserContextScript -ScriptPath $userSummaryScript -LogFile $userChildLog -TimeoutMinutes 2 | Out-Null

    if (Test-Path -LiteralPath $userSummaryFile) {
        $summary = (Get-Content -LiteralPath $userSummaryFile -Raw).Trim()
    }

    if (Test-Path -LiteralPath $userSummaryTimeFile) {
        $summarySeconds = [double]::Parse(
            (Get-Content -LiteralPath $userSummaryTimeFile -Raw).Trim(),
            [Globalization.CultureInfo]::InvariantCulture)
    }
}
catch {
    $errorMessage = $_.Exception.Message
    Sync-MaintenanceSkipState

    $isSkip = ($_.Exception -is [System.OperationCanceledException]) -or (Test-TuiSkipRequested -State $script:skipState)

    if (-not $storeOutcomeWritten -and -not $storeUserSkip -and -not $isSkip) {
        $storeStopwatch.Stop()
        $catchStatus = if (Test-TuiAbortStopAfterStep -State $script:abortState) { 'abgebrochen' } else { 'gescheitert' }
        Write-MaintenanceStepResult -Name 'Microsoft Store Updates' -Status $catchStatus -Reason $errorMessage
        $storeOutcomeWritten = $true
    }

    if ($storeUserSkip) {
        # Bereits als uebersprungen verbucht; der Fehler betrifft nur die
        # Zusammenfassung und aendert den Exit-Code nicht.
        Write-Verbose "Store-Zusammenfassung nach Ueberspringen: $errorMessage"
    }
    elseif ($isSkip) {
        $storeUserSkip = $true
        $skipStage = [Math]::Max(1, [int]$script:skipState.stage)
        $storeSkipReason = Get-TuiSkipMessage -Stage $skipStage
        $storeExitCode = 0
        if (-not $storeOutcomeWritten) {
            Write-MaintenanceStepResult -Name 'Microsoft Store Updates' -Status 'uebersprungen' -Reason $storeSkipReason
            $storeOutcomeWritten = $true
        }
        Write-MaintenanceStepEvent -Message "Microsoft Store Updates uebersprungen: $storeSkipReason" -EventID (Get-StepEventId -StepId 16 -Kind Skipped) -Type Warning
        Write-Host 'Microsoft Store Updates uebersprungen; die Wartung wird abgeschlossen.' -ForegroundColor Yellow
        if (-not $script:skippedSteps.Contains('Microsoft Store Updates')) {
            $script:skippedSteps.Add('Microsoft Store Updates') | Out-Null
            if ($storeEnabled) {
                $script:executedSteps = [Math]::Max(0, $script:executedSteps - 1)
            }
        }
        Clear-MaintenanceSkipState
    }
    else {
        $isWatchdog = $errorMessage -like '*Zeitueberschreitung*' -or $errorMessage -like '*timeout*' -or $errorMessage -like '*timed out*'

        if ($isWatchdog) {
            $watchdogReason = "Watchdog: Microsoft Store Updates abgebrochen. $errorMessage"
            Write-Warning $watchdogReason
            Write-MaintenanceStepEvent -Message $watchdogReason -EventID 2002 -Type Warning
            Write-MaintenanceStepResult -Name 'Microsoft Store Updates' -Status 'abgebrochen' -Reason $watchdogReason
        }
        else {
            Write-Warning "Microsoft Store Update im Benutzerkontext fehlgeschlagen: $errorMessage"
        }

        $isAbort = Test-TuiAbortStopAfterStep -State $script:abortState
        $storeStatus = if ($isWatchdog -or $isAbort) { 'abgebrochen' } else { 'gescheitert' }
        $storeOutput = ''
        if (Test-Path -LiteralPath $userChildLog) {
            $storeOutput = Get-Content -LiteralPath $userChildLog -Raw -ErrorAction SilentlyContinue
        }
        Write-StepDiagnostic -StepName 'Microsoft Store Updates' -Status $storeStatus -StepExitCode 16 `
            -ProcessExitCode -1 -Message $errorMessage -Output $storeOutput -ActionText 'Update-StoreApplication' `
            -Seconds ([math]::Round($storeStopwatch.Elapsed.TotalSeconds, 1))

        $ExitCode = if ($isAbort) { 97 } else { 16 }
        if (-not $isAbort) {
            Add-MaintenanceFailedStep -Name 'Microsoft Store Updates' -Code 16
        }
    }
}
finally {
    # Bei einem Fehler vor dem Anhalten der Uhr hier nachziehen, damit die
    # Fallback-Zusammenfassung eine vollstaendige Dauer bekommt.
    if ($session.Stopwatch.IsRunning) {
        $session.Stopwatch.Stop()
    }
    if ($storeStopwatch.IsRunning) {
        $storeStopwatch.Stop()
    }
    $elapsedTicks = $session.Stopwatch.Elapsed.Ticks
    $elapsed = $session.Stopwatch.Elapsed
    Remove-Item -LiteralPath $userContextDirectory -Recurse -Force -ErrorAction SilentlyContinue
}

if ($storeEnabled) {
    & $module { Write-MaintenanceProgress -CompleteStep }
    if (-not $storeConsoleReported) {
        & $storeCompletionWriter
        $storeConsoleReported = $true
    }
}

# Schritt 19: Zusammenfassung (normalerweise bereits im Benutzerkontext geschrieben).
if (-not $summary) {
    # Fallback: Zusammenfassung/EventID 1999 im aktuellen Kontext schreiben.
    Write-Warning 'Abschlussmeldung wird im erhoehten Kontext geschrieben.'
    $fallbackStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        $summary = Stop-WindowsMaintenance -Elapsed $elapsed -ExitCode $ExitCode -FailedStep @($script:failedSteps) -ExecutedStep $script:executedSteps -SkippedStep @($script:skippedSteps) -LogPath $session.LogPath
    }
    catch {
        # Uebergeordneter Exit-Code 98: Die Logdateien/Zusammenfassung konnten
        # nicht finalisiert werden (weder im Benutzerkontext noch hier).
        $previousExitCode = $ExitCode
        $ExitCode = 98
        $summary = "Vollwartung mit Fehlercode 98 (Finalisierung der Logdateien fehlgeschlagen) in $($elapsed.ToString())."
        if ($previousExitCode -ne 0) {
            $summary = "$summary Vorheriger Schritt-Fehlercode: $previousExitCode."
        }
        Write-Warning "Zusammenfassung konnte nicht ins EventLog geschrieben werden: $($_.Exception.Message)"
    }
    finally {
        $fallbackStopwatch.Stop()
        $summarySeconds = $fallbackStopwatch.Elapsed.TotalSeconds
    }
}
elseif ($null -eq $summarySeconds) {
    $summarySeconds = 0
}

$summaryRoundedSeconds = [math]::Round([double]$summarySeconds, 1)
if ($ExitCode -eq 0) {
    $summaryColor = 'Green'
}
else {
    $summaryColor = 'Red'
}
Write-Host "Zusammenfassung in $summaryRoundedSeconds Sekunden abgeschlossen, Exit-Code = $ExitCode" -ForegroundColor $summaryColor

Write-Host "`n=== $summary ===" -ForegroundColor Cyan

# ------------------------------------------------------------
# Debug: Remote-Linux-Erreichbarkeit am Laufende pruefen.
# Kein Wartungsschritt: Nicht-Erreichbarkeit ist kein Fehler und
# aendert den Exit-Code nicht. Uebersprungen bei deaktiviertem
# Remote-Linux-Schritt, Testkontext oder fehlendem ssh.exe.
# ------------------------------------------------------------
if (-not $remoteLinuxSkipRequested -and $env:WINMAINTENANCE_TEST_NO_REMOTE -ne '1') {
    $debugSshCommand = Get-Command -Name 'ssh.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $debugSshCommand) {
        $debugLine = 'Debug Remote Linux: uebersprungen (ssh.exe wurde nicht gefunden).'
        $debugLine | Write-MaintenanceStepLog -LogPath $session.LogPath
    }
    else {
        try {
            $debugResults = @(Test-RemoteLinuxReachability -TimeoutSeconds 20)
            $debugLines = @()
            foreach ($debugResult in $debugResults) {
                if ([bool]$debugResult.Reachable) {
                    $detailParts = @()
                    if (-not [string]::IsNullOrWhiteSpace([string]$debugResult.BootId)) { $detailParts += "Boot-ID $($debugResult.BootId)" }
                    if ($null -ne $debugResult.UptimeSeconds) { $detailParts += "Uptime $($debugResult.UptimeSeconds) s" }
                    if (-not [string]::IsNullOrWhiteSpace([string]$debugResult.Kernel)) { $detailParts += "Kernel $($debugResult.Kernel)" }
                    if (-not [string]::IsNullOrWhiteSpace([string]$debugResult.SystemState)) { $detailParts += "Systemzustand $($debugResult.SystemState)" }
                    if (-not [string]::IsNullOrWhiteSpace([string]$debugResult.Temperature)) { $detailParts += "Temperatur $($debugResult.Temperature)" }
                    if (-not [string]::IsNullOrWhiteSpace([string]$debugResult.Throttled)) { $detailParts += "Throttling $($debugResult.Throttled)" }
                    if (-not [string]::IsNullOrWhiteSpace([string]$debugResult.FailedUnits)) { $detailParts += "Fehlgeschlagene Einheiten: $($debugResult.FailedUnits)" }
                    if (-not [string]::IsNullOrWhiteSpace([string]$debugResult.JournalErrors)) { $detailParts += "Journal-Fehler: $($debugResult.JournalErrors)" }
                    $debugLine = "Debug Remote Linux: $($debugResult.DisplayName) erreichbar ($($detailParts -join '; ')); $($debugResult.Message)"
                    Write-Host $debugLine -ForegroundColor Green
                }
                else {
                    $debugLine = "Debug Remote Linux: $($debugResult.DisplayName) nicht erreichbar ($($debugResult.Message)). Kein Fehler - Geraet ggf. ausgeschaltet."
                    Write-Host $debugLine -ForegroundColor Yellow
                }
                $debugLine | Write-MaintenanceStepLog -LogPath $session.LogPath
                $debugLines += $debugLine
            }
            if ($debugLines.Count -gt 0) {
                Write-MaintenanceStepEvent -Message ($debugLines -join ' | ') -EventID 2020 -Type Information
            }
        }
        catch {
            $debugErrorLine = "Debug Remote Linux: Pruefung fehlgeschlagen: $($_.Exception.Message)"
            $debugErrorLine | Write-MaintenanceStepLog -LogPath $session.LogPath
            Write-Verbose $debugErrorLine
        }
    }
}

if ($pendingRebootState.Pending) {
    $pendingRebootSummary = "Neustart ausstehend: $($pendingRebootState.Reasons -join ', '). Ein Neustart vor dem naechsten Lauf wird empfohlen."
    Write-Host $pendingRebootSummary -ForegroundColor Yellow
    $pendingRebootSummary | Write-MaintenanceStepLog -LogPath $session.LogPath
    foreach ($pendingDetail in @($pendingRebootState.Details)) {
        if (-not [string]::IsNullOrWhiteSpace($pendingDetail)) {
            ("Neustart-Grund: $pendingDetail") | Write-MaintenanceStepLog -LogPath $session.LogPath
        }
    }
}

# Shutdown oder Neustart nach der Vollwartung, wenn im Lauf mit s bzw. r gewaehlt.
# Bewusst auch bei Fehlern: Der Lauf ist oft ein Langlaeufer zum Feierabend;
# die Logdatei wird am naechsten Tag geprueft. Die Aktion steht vor dem
# Diagnose-Paket, damit sie im Tageslog und im Paket erscheint.
if ($script:powerActionState.Value -ne 'None') {
    $actionLabel = if ($script:powerActionState.Value -eq 'Shutdown') { 'Shutdown' } else { 'Neustart' }
    $actionVerb = if ($script:powerActionState.Value -eq 'Shutdown') { 'heruntergefahren' } else { 'neu gestartet' }
    $powerMessage = if ($ExitCode -eq 0) {
        "$actionLabel nach erfolgreicher Vollwartung angefordert (60 Sekunden Verzoegerung)."
    }
    else {
        "$actionLabel nach Vollwartung mit Exit-Code $ExitCode angefordert (60 Sekunden Verzoegerung)."
    }

    $powerExitCode = $null
    try {
        # Die Option (/s oder /r) geht als einzelnes Argument in die
        # Modulfunktion; sie darf nicht gesplattet werden, sonst uebergibt
        # PowerShell '/s' zeichenweise und shutdown.exe zeigt nur die Hilfe.
        $powerExitCode = & $maintenanceModule {
            param($Action)
            Invoke-MaintenancePowerAction -Action $Action -DelaySeconds 60
        } $script:powerActionState.Value
    }
    catch {
        Write-Warning "$actionLabel konnte nicht gestartet werden: $($_.Exception.Message)"
    }

    if ($null -ne $powerExitCode -and [int]$powerExitCode -eq 0) {
        # Zweitletzte Logzeile vor dem Diagnose-Paket: Wunsch und Befehl im
        # Klartext, damit der Lauf am naechsten Tag ohne Konsolenausgabe
        # nachvollziehbar bleibt.
        $powerLine = & $maintenanceModule {
            param($Action)
            Format-MaintenancePowerActionLogLine -Action $Action -DelaySeconds 60
        } $script:powerActionState.Value
        Write-Host "System wird in 60 Sekunden $actionVerb. Abbrechen mit: shutdown /a" -ForegroundColor Yellow
        & $maintenanceModule {
            param($Message, $EventId, $LogLine)
            Write-MaintenanceEvent -Message $Message -EventID $EventId
            $LogLine | Write-MaintenanceLogOutput | Out-Null
        } $powerMessage 2007 $powerLine
    }
    else {
        if ($null -eq $powerExitCode) {
            $failureMessage = "$actionLabel nicht angefordert: Der Aufruf ist fehlgeschlagen."
        }
        else {
            $failureMessage = "$actionLabel nicht angefordert: shutdown.exe meldet Exit-Code $powerExitCode."
        }
        Write-Warning $failureMessage
        & $maintenanceModule {
            param($Message, $EventId)
            Write-MaintenanceEvent -Message $Message -EventID $EventId -Type Warning
            $Message | Write-MaintenanceLogOutput | Out-Null
        } $failureMessage 2008
    }
}

# Diagnose-Abschnitte des Laufs zu einer einzigen ZIP neben dem Tageslog
# zusammenfassen; ohne Fehler entsteht keine ZIP.
$diagnosticZip = $null
try {
    $diagnosticZip = & $maintenanceModule {
        param($LogPath)
        Complete-MaintenanceDiagnosticArchive -LogPath $LogPath
    } $session.LogPath
}
catch {
    Write-Warning "Diagnose-Paket nicht erstellbar: $($_.Exception.Message)"
}
if (-not [string]::IsNullOrWhiteSpace($diagnosticZip)) {
    Write-Host "Diagnose-Paket: $diagnosticZip" -ForegroundColor Yellow
}

# Strg+C-Verhalten fuer nachfolgende Prozesse zuruecksetzen.
try { [Console]::TreatControlCAsInput = $false } catch { Write-Verbose "Strg+C-Verhalten nicht zuruecksetzbar: $($_.Exception.Message)" }

# Abbruchsignal aufraeumen.
Remove-Item -LiteralPath $script:abortSignalPath -Force -ErrorAction SilentlyContinue
Remove-Item Env:\WINMAINTENANCE_ABORT_SIGNAL -ErrorAction SilentlyContinue
Remove-Item Env:\WINMAINTENANCE_RUN_ID -ErrorAction SilentlyContinue
Remove-Item Env:\WINMAINTENANCE_MAIN_PID -ErrorAction SilentlyContinue

# Ueberspring-Signal aufraeumen.
Remove-Item -LiteralPath $script:skipSignalPath -Force -ErrorAction SilentlyContinue
Remove-Item Env:\WINMAINTENANCE_SKIP_SIGNAL -ErrorAction SilentlyContinue

# Watchdog-Signal aufraeumen.
Remove-Item -LiteralPath $script:watchdogSignalPath -Force -ErrorAction SilentlyContinue
Remove-Item Env:\WINMAINTENANCE_WATCHDOG_SIGNAL -ErrorAction SilentlyContinue

# Reparaturergebnisse von SFC/DISM aufraeumen.
Remove-Item -LiteralPath $script:sfcResultPath, $script:dismResultPath -Force -ErrorAction SilentlyContinue

# Das temporaere Arbeitsverzeichnis des Laufs vollstaendig entfernen.
Invoke-MaintenanceTempRootCleanup

# Farben der klassischen Fortschrittsanzeige wiederherstellen.
if ($null -ne $maintenanceModule) {
    try {
        & $maintenanceModule { Set-MaintenanceProgressHostColor -State $script:ProgressState -Color 'None' }
    }
    catch {
        Write-Verbose "Fortschrittsfarben nicht zuruecksetzbar: $($_.Exception.Message)"
    }
}

exit $ExitCode

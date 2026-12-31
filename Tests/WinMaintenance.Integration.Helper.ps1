# Integrationstest fuer das Gesamtskript Scripts\WinMaintenance.ps1.
# Geschrieben fuer Pester 6.
#
# Das Skript darf in der Pester-Session nicht direkt laufen: Es ruft echte
# Systemtools (sfc, DISM, cleanmgr, defrag, choco, winget) auf und schreibt in
# EventLog und Registry. Stattdessen wird es in einem Windows-PowerShell-
# Kindprozess (powershell.exe -File) ausgefuehrt. Ein zur Testlaufzeit
# generierter Wrapper (reines ASCII) shadowt alle systemveraendernden Kommandos
# und setzt $env:SystemDrive auf einen Temp-Ordner, sodass der komplette
# Wartungslauf gefahrlos durchlaeuft. Die Rechtepruefung des Skripts wird ueber
# WINMAINTENANCE_TEST_NO_ELEVATION uebersprungen, damit der Test unabhaengig
# vom UAC-Level der Pester-Session laeuft.
# Jeder Write-EventLog-Aufruf wird als Zeile "EventId|EntryType|Base64Message"
# protokolliert. Der vom Skript am Ende gesetzte Exit-Code wird aus der
# Abschlussmeldung (EventID 1999) ausgelesen.
#
# WICHTIG: Seit das Skript seine Logik aus dem Modul WinMaintenance bezieht,
# laufen die Wartungsfunktionen im Modul-SessionState. Modul-Funktionen sehen
# nur globale Funktionen, deshalb werden alle Mocks als global: definiert. Der
# Modulordner wird in den Temp-Run kopiert, damit der relative Import
# (..\WinMaintenance\WinMaintenance.psd1) des Skripts aufgeloest werden kann.
#
# Gemeinsamer Helfer fuer die Szenariodateien
# WinMaintenance.Integration.*.Tests.ps1; wird dort dot-sourced.

$repoRoot = Split-Path -Parent $PSScriptRoot
$scriptPath = Join-Path $repoRoot 'Scripts\WinMaintenance.ps1'
$moduleSource = Join-Path $repoRoot 'WinMaintenance'

# EventIDs aller Schritte fuer eine Ereignisart (0 = Start, 1 = Abschluss).
function Get-StepEventIdSet {
    param([int]$Offset)
    return @(1..89 | ForEach-Object { [string](10000 + ($_ * 100) + $Offset) })
}

function Write-IntegrationConfig {
    <#
    .SYNOPSIS
        Schreibt eine Konfiguration mit allen Schritten fuer den Sandkasten.
    .DESCRIPTION
        Die Integrationstests sollen alle Schritte ausfuehren. Die neuen
        Standardwerte lassen DISM und die WinSxS-Bereinigung aus;
        deshalb wird hier eine JSON mit allen Schritten erzeugt. Unteroptionen
        bleiben auf ihren Standardwerten.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    . (Join-Path $repoRoot 'TUI\TUI.State.ps1')
    $state = New-TuiState
    $state.dismRestoreHealth = $true
    foreach ($step in $state.steps) { $step.enabled = $true }
    # Benutzereigene Skripte bleiben im Sandkasten aus; der Standardpfad zeigt
    # sonst auf ein echtes Skript ausserhalb des Sandkastens.
    $state.steps[(Find-TuiStepIndex -State $state -Id 'UserScripts')].enabled = $false
    ConvertTo-TuiConfigObject -State $state | ConvertTo-Json -Depth 5 |
        Set-Content -LiteralPath $Path -Encoding UTF8
}

function Export-MaintenanceTestWrapper {
    param(
        [string]$WrapperPath,
        [string]$SandboxPath,
        [string]$EventLogFile,
        [string[]]$ScriptArguments = @()
    )

    $runDir = Split-Path -Parent $WrapperPath
    $scriptsDir = Join-Path $runDir 'Scripts'

    # Verzeichnislayout reproduzieren: <RunDir>\Scripts und <RunDir>\WinMaintenance
    New-Item -ItemType Directory -Force -Path $scriptsDir | Out-Null
    Copy-Item -LiteralPath $moduleSource -Destination $runDir -Recurse -Force

    # Das Skript laedt die Abbruchlogik relativ aus ..\TUI\TUI.Abort.ps1.
    $tuiTarget = Join-Path $runDir 'TUI'
    New-Item -ItemType Directory -Force -Path $tuiTarget | Out-Null
    Copy-Item -LiteralPath (Join-Path $repoRoot 'TUI\TUI.Abort.ps1') -Destination $tuiTarget -Force

    # Conda-Mock: Die Modulfunktion ermittelt conda ueber CONDA_EXE. Damit im
    # Test nicht die echte Conda-Installation aktualisiert wird, zeigt
    # CONDA_EXE auf ein harmloses Cmdlet-Skript. Es beantwortet info/env list
    # mit JSON und protokolliert die Update-Aufrufe.
    $condaMockPath = Join-Path $runDir 'conda_mock.cmd'
    $condaBasePath = Join-Path $runDir 'conda_base'
    $condaBaseJson = $condaBasePath.Replace('\', '\\')
    $condaEnvJson = (Join-Path $condaBasePath 'envs\TestEnv').Replace('\', '\\')
    $condaMockContent = @"
@echo off
echo %* | findstr /C:"env list" >nul
if not errorlevel 1 (
echo {"envs":["$condaBaseJson","$condaEnvJson"]}
exit /b 0
)
echo %* | findstr /C:"info --json" >nul
if not errorlevel 1 (
echo {"root_prefix":"$condaBaseJson"}
exit /b 0
)
echo Mock conda: %*
exit /b 0
"@
    Set-Content -LiteralPath $condaMockPath -Value $condaMockContent -Encoding Ascii

    $wrapperText = @'
param([switch]$FailSfc, [switch]$Hdd, [switch]$SeedExistingLog, [switch]$FailStore, [switch]$Diagnostics, [string]$AbortStage = '', [switch]$ServicingActive, [switch]$MockSfcRepair, [switch]$MockDismRepair)
$global:SimulateSfcRepair = $MockSfcRepair.IsPresent
$global:SimulateDismRepair = $MockDismRepair.IsPresent
$ErrorActionPreference = 'Stop'
$env:SystemDrive = '__SANDBOX__'
$env:USERPROFILE = '__SANDBOX__'
New-Item -ItemType Directory -Path $env:USERPROFILE -Force | Out-Null
# Eigenes TEMP je Lauf. Sonst raeumt der Start eines parallelen Laufs die
# Diagnose-Stagingordner aller anderen Laeufe unter %TEMP% weg.
$env:TEMP = Join-Path $env:USERPROFILE 'temp'
$env:TMP = $env:TEMP
New-Item -ItemType Directory -Path $env:TEMP -Force | Out-Null

if ($SeedExistingLog) {
    # Altbestand: ein abgeschlossener Lauf mit Log und Begleit-ZIP. Beide
    # muessen unveraendert bleiben; der neue Lauf bekommt einen eigenen Namen.
    $oldLog = Join-Path $env:USERPROFILE 'WinMaintenance_2000-01-01_00-00.log'
    [IO.File]::WriteAllText($oldLog, 'ALT-LOG', (New-Object Text.UTF8Encoding($true)))

    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    $seedDir = Join-Path $env:USERPROFILE 'zip-seed'
    New-Item -ItemType Directory -Path (Join-Path $seedDir 'Altbestand_Frueher') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $seedDir 'Altbestand_Frueher\alt.txt'), 'ALT-ZIP', (New-Object Text.UTF8Encoding($false)))
    $oldZip = Join-Path $env:USERPROFILE 'WinMaintenance_2000-01-01_00-00.zip'
    [IO.Compression.ZipFile]::CreateFromDirectory($seedDir, $oldZip, [IO.Compression.CompressionLevel]::Optimal, $false)

    # Altverzeichnis aus einer frueheren Version, das uebernommen werden muss.
    $legacyDir = Join-Path $env:USERPROFILE 'WinMaintenance_Diagnose'
    New-Item -ItemType Directory -Path $legacyDir -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $legacyDir '2026-11-16_12-00-00_Test.zip'), 'LEGACY-ZIP', (New-Object Text.UTF8Encoding($false)))
}

$env:WINMAINTENANCE_TEST_MODE = '1'
$env:WINMAINTENANCE_TEST_CONTEXT = 'Current'
$env:WINMAINTENANCE_TEST_NO_ELEVATION = '1'
# Vorab-Test Windows-Servicing: im Sandkasten standardmaessig inaktiv. Der
# Szenarioparameter -ServicingActive erzwingt den aktiven Fall.
if ($ServicingActive) {
    $env:WINMAINTENANCE_TEST_SERVICING_ACTIVE = '1'
}
else {
    $env:WINMAINTENANCE_TEST_SERVICING_IDLE = '1'
}
$env:WINMAINTENANCE_TEST_NO_WSL = '1'
# Remote-Linux-Schritt im Sandkasten nicht per SSH/Passwortabfrage ausfuehren.
$env:WINMAINTENANCE_TEST_NO_REMOTE = '1'
# Abbruchstufe nur in diesem Kindprozess setzen, damit parallele Tests sie
# nicht erben.
if (-not [string]::IsNullOrWhiteSpace($AbortStage)) {
    $env:WINMAINTENANCE_TEST_ABORT_STAGE = $AbortStage
}
# Pester-Aktualisierung im Schritt 13 nicht gegen die PowerShell Gallery ausfuehren.
$env:WINMAINTENANCE_TEST_NO_PESTER_UPDATE = '1'
# PSScriptAnalyzer-Aktualisierung im Schritt 13 nicht gegen die PowerShell Gallery ausfuehren.
$env:WINMAINTENANCE_TEST_NO_SCRIPTANALYZER_UPDATE = '1'
# Store-Schritt laeuft in einem eigenen Kindprozess: dort weder den echten
# Scan-Task starten noch 15 Sekunden auf die Cache-Aktualisierung warten.
$env:WINMAINTENANCE_TEST_NO_STORE_SCAN_WAIT = '1'
# Store-Nachkontrolle und MSI-Guard im Test ohne echte Wartezeiten.
$env:WINMAINTENANCE_TEST_NO_STORE_WAIT = '1'
$env:WINMAINTENANCE_TEST_NO_MSI_WAIT = '1'
# Defender-Ereignisprotokoll im Test nicht lesen (kein Warten auf echte Scans).
$env:WINMAINTENANCE_TEST_NO_DEFENDER_EVENTLOG = '1'
# Bloatware-Liste durch harmlose, nirgends installierte Testeintraege ersetzen.
$env:WINMAINTENANCE_TEST_BLOATWARE = '1'
# Java-Erkennung durch feste Testinstallationen ersetzen.
$env:WINMAINTENANCE_TEST_JAVA = '1'
# VirtualBox und Spybot: feste Testdaten statt echter Registry-Abfrage.
$env:WINMAINTENANCE_TEST_VIRTUALBOX = '1'
$env:WINMAINTENANCE_TEST_SPYBOT = '1'
$env:WINMAINTENANCE_TEST_ARTCRAFT = '1'
$env:WINMAINTENANCE_TEST_STEAM = '1'
$env:WINMAINTENANCE_TEST_GAME_LAUNCHERS = '1'
$env:WINMAINTENANCE_TEST_LYX = '1'
$env:WINMAINTENANCE_TEST_JDOWNLOADER = '1'
$env:WINMAINTENANCE_TEST_BLEACHBIT = '1'
$env:WINMAINTENANCE_TEST_OCCT = '1'
$env:WINMAINTENANCE_TEST_WINGET_APPS = '1'
$env:WINMAINTENANCE_TEST_NO_LIBREOFFICE_UPDATE = '1'
$env:WINMAINTENANCE_TEST_NO_REA_UPDATE = '1'
$env:WINMAINTENANCE_TEST_RECYCLE_BIN = '1'
# Diagnose-Pakete im Test standardmaessig aus; nur mit -Diagnostics an.
$env:WINMAINTENANCE_TEST_NO_DIAGNOSTICS = if ($Diagnostics) { '0' } else { '1' }
$env:CONDA_EXE = '__CONDA_MOCK__'
$global:EventLogFile = '__EVENTS__'
$global:SimulateHdd = [bool]$Hdd
$global:SimulateStoreFailure = [bool]$FailStore

# Sandkasten fuer Clear-TempDirectory: keine echten Temp-Ordner leeren.
$tempRoot = Join-Path $env:USERPROFILE 'temp-root'
New-Item -ItemType Directory -Path (Join-Path $tempRoot 'user-temp') -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $tempRoot 'windows-temp') -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $tempRoot 'system-temp') -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $tempRoot 'service-temp') -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $tempRoot 'update-download') -Force | Out-Null
Set-Content -LiteralPath (Join-Path $tempRoot 'user-temp\user.tmp') -Value 'user' -Encoding Ascii
Set-Content -LiteralPath (Join-Path $tempRoot 'windows-temp\win.tmp') -Value 'win' -Encoding Ascii
Set-Content -LiteralPath (Join-Path $tempRoot 'system-temp\sys.tmp') -Value 'sys' -Encoding Ascii
Set-Content -LiteralPath (Join-Path $tempRoot 'service-temp\service.tmp') -Value 'service' -Encoding Ascii
Set-Content -LiteralPath (Join-Path $tempRoot 'update-download\update.tmp') -Value 'update' -Encoding Ascii
$env:WINMAINTENANCE_TEST_TEMP_ROOT = $tempRoot

# Fortschrittsbalken im Kindprozess unterdruecken (keine Konsole, kein Nutzen).
$env:WINMAINTENANCE_TEST_NO_PROGRESS = '1'

function global:New-EventLog { }

function global:Write-EventLog {
    param($LogName, $Source, $EntryType, $EventId, $Message)
    $text = if ($null -eq $Message) { '' } else { [string]$Message }
    $b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($text))
    Add-Content -LiteralPath $global:EventLogFile -Encoding Ascii -Value ("{0}|{1}|{2}" -f $EventId, $EntryType, $b64)
}

# Ersetzt nur die VolumeCaches-Auflistung; alle anderen Aufrufe (z. B. beim
# Laden des Moduls) werden an das echte Cmdlet delegiert.
function global:Get-ChildItem {
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [string[]]$Path,
        [string[]]$LiteralPath,
        [string]$Filter,
        [switch]$Force,
        [switch]$Recurse,
        [switch]$File,
        [switch]$Directory
    )
    if ($Path -and (($Path -join ';') -like '*VolumeCaches*')) {
        return @(
            [pscustomobject]@{ PSChildName = 'Temporary Files'; PsPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Temporary Files' },
            [pscustomobject]@{ PSChildName = 'DownloadsFolder'; PsPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\DownloadsFolder' }
        )
    }
    Microsoft.PowerShell.Management\Get-ChildItem @PSBoundParameters
}

function global:New-ItemProperty { }

function global:Get-Volume {
    return @([pscustomobject]@{
        DriveType = 'Fixed'
        FileSystem = 'NTFS'
        DriveLetter = 'C'
        ObjectId = [pscustomobject]@{ DeviceId = '0' }
    })
}

function global:Get-Partition {
    param($DriveLetter)
    return @([pscustomobject]@{ DiskNumber = 0; DriveLetter = 'C' })
}

function global:Get-PhysicalDisk {
    $mediaType = if ($global:SimulateHdd) { 'HDD' } else { 'SSD' }
    return @([pscustomobject]@{ DeviceId = '0'; MediaType = $mediaType })
}

function global:Update-MpSignature { return 'Mock: Update-MpSignature' }
function global:Start-MpScan { return 'Mock: Start-MpScan' }
function global:Get-MpComputerStatus {
    return [pscustomobject]@{
        AntivirusSignatureVersion = 'Test-Signatur'
        AntivirusSignatureLastUpdated = (Get-Date)
        QuickScanStartTime = (Get-Date)
        QuickScanEndTime = (Get-Date)
        QuickScanResult = 'Abgeschlossen'
    }
}
function global:Get-WindowsUpdate { return $null }
function global:Install-WindowsUpdate { return 'Mock: Install-WindowsUpdate' }

function global:sfc {
    if ($FailSfc) { throw 'Mock-Fehler in sfc' }
    if ($global:SimulateSfcRepair) { return 'Der Windows-Ressourcenschutz hat beschaedigte Dateien gefunden und erfolgreich repariert.' }
    return 'Mock: sfc /scannow'
}
function global:DISM {
    $global:LASTEXITCODE = 0
    $joined = $args -join ' '
    if ($joined -match 'ScanHealth') {
        if ($global:SimulateDismRepair) { return 'Der Komponentenspeicher ist reparierbar.' }
        return 'Keine Komponentenspeicherbeschaedigung erkannt.'
    }
    if ($joined -match 'RestoreHealth') { return 'Der Wiederherstellungsvorgang wurde erfolgreich abgeschlossen.' }
    return 'The operation completed successfully.'
}
function global:defrag { return 'Mock: defrag' }
function global:choco { $global:LASTEXITCODE = 0; return 'Mock: choco upgrade' }
function global:miktex { $global:LASTEXITCODE = 0; return 'Mock: miktex --admin update' }
function global:Invoke-RestMethod { return "1.8.0_511`n1.7.0_521" }
function global:winget { $global:LASTEXITCODE = 0; return 'Mock: winget upgrade' }
function global:store.exe {
    if ($global:SimulateStoreFailure) { $global:LASTEXITCODE = 5; return 'Mock: Store-Suche fehlgeschlagen' }
    $global:LASTEXITCODE = 0
    return 'No updates found.'
}
function global:Get-AppxPackage { return @() }
function global:python { $global:LASTEXITCODE = 0; return 'Mock: python -m pip cache purge' }
function global:dotnet { $global:LASTEXITCODE = 0; return 'Mock: dotnet nuget locals all --clear' }
function global:pi { $global:LASTEXITCODE = 0; return 'Mock: pi update' }
function global:opencode { $global:LASTEXITCODE = 0; return 'Mock: opencode update' }
function global:openspec {
    param([Parameter(ValueFromRemainingArguments = $true)]$Args)
    $joined = @($Args) -join ' '
    $global:LASTEXITCODE = 0
    if ($joined -match 'version --check') { return '{"schemaVersion":1,"version":"2.5.0","update":{"status":"current","latest":"2.5.0"}}' }
    if ($joined -match 'version') { return '{"schemaVersion":1,"version":"2.5.0","install":{"scope":"standalone"}}' }
    if ($joined -match 'install') { return 'Mock: openspec install' }
    return 'All 1 tool(s) up to date'
}
function global:llmfit.exe { $global:LASTEXITCODE = 0; return 'Mock: llmfit update' }
function global:cleanmgr.exe { return 'Mock: cleanmgr /sagerun:1' }
function global:SDUpdateCmd.exe { $global:LASTEXITCODE = 0; return 'Mock: Spybot Signaturupdate' }
function global:SDScan.exe { $global:LASTEXITCODE = 0; return 'Mock: Spybot Scan ohne Funde' }
function global:SDCleaner.exe { $global:LASTEXITCODE = 0; return 'Mock: Spybot Bereinigung' }

& '__SCRIPT__'
exit $LASTEXITCODE
'@

    # Das Skript wird unveraendert in den Sandbox-Lauf kopiert; die
    # Rechtepruefung wird ueber WINMAINTENANCE_TEST_NO_ELEVATION uebersprungen.
    $scriptCopy = Join-Path $scriptsDir 'WinMaintenance.ps1'
    Copy-Item -LiteralPath $scriptPath -Destination $scriptCopy -Force
    Write-IntegrationConfig -Path (Join-Path $scriptsDir 'WinMaintenance.json')

    $wrapperText = $wrapperText.Replace('__SANDBOX__', $SandboxPath)
    $wrapperText = $wrapperText.Replace('__EVENTS__', $EventLogFile)
    $wrapperText = $wrapperText.Replace('__CONDA_MOCK__', $condaMockPath)
    $wrapperText = $wrapperText.Replace('__SCRIPT__', $scriptCopy)
    if ($ScriptArguments -and $ScriptArguments.Count -gt 0) {
        $wrapperText = $wrapperText.Replace("& '$scriptCopy'", ("& '$scriptCopy' " + ($ScriptArguments -join ' ')))
    }

    Set-Content -LiteralPath $WrapperPath -Value $wrapperText -Encoding Ascii
}

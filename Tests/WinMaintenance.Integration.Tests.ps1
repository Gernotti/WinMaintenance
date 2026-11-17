# Integrationstest fuer das Gesamtskript Scripts\WinMaintenance.ps1.
# Geschrieben fuer Pester 3.4.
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

$repoRoot = Split-Path -Parent $PSScriptRoot
$scriptPath = Join-Path $repoRoot 'Scripts\WinMaintenance.ps1'
$moduleSource = Join-Path $repoRoot 'WinMaintenance'

# EventIDs aller Schritte fuer eine Ereignisart (0 = Start, 1 = Abschluss).
function Get-StepEventIdSet {
    param([int]$Offset)
    return @(1..89 | ForEach-Object { [string](10000 + ($_ * 100) + $Offset) })
}

function Export-MaintenanceTestWrapper {
    param(
        [string]$WrapperPath,
        [string]$SandboxPath,
        [string]$EventLogFile
    )

    $runDir = Split-Path -Parent $WrapperPath
    $scriptsDir = Join-Path $runDir 'Scripts'

    # Verzeichnislayout reproduzieren: <RunDir>\Scripts und <RunDir>\WinMaintenance
    New-Item -ItemType Directory -Force -Path $scriptsDir | Out-Null
    Copy-Item -LiteralPath $moduleSource -Destination $runDir -Recurse -Force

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
param([switch]$FailSfc, [switch]$Hdd, [switch]$SeedExistingLog, [switch]$FailStore, [switch]$Diagnostics)
$ErrorActionPreference = 'Stop'
$env:SystemDrive = '__SANDBOX__'
$env:USERPROFILE = '__SANDBOX__'
New-Item -ItemType Directory -Path $env:USERPROFILE -Force | Out-Null

if ($SeedExistingLog) {
    # UTF-16-Log aus einer frueheren Version plus bereits belegter Suffix 'a'.
    $dateSuffix = Get-Date -Format 'yyyy-MM-dd'
    $legacyLog = Join-Path $env:USERPROFILE ("WinMaintenance_{0}.log" -f $dateSuffix)
    $utf16 = New-Object Text.UnicodeEncoding($false, $true)
    [IO.File]::WriteAllText($legacyLog, 'ALT-LOG', $utf16)
    $firstArchive = Join-Path $env:USERPROFILE ("WinMaintenance_{0}a.log" -f $dateSuffix)
    [IO.File]::WriteAllText($firstArchive, 'ALT-LOG-A', (New-Object Text.UTF8Encoding($true)))

    # Begleit-ZIP des vorhandenen Logs: muss mit demselben Suffix wandern.
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    $seedDir = Join-Path $env:USERPROFILE 'zip-seed'
    New-Item -ItemType Directory -Path (Join-Path $seedDir 'Altbestand_Frueher') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $seedDir 'Altbestand_Frueher\alt.txt'), 'ALT-ZIP', (New-Object Text.UTF8Encoding($false)))
    $seedZip = Join-Path $env:USERPROFILE ("WinMaintenance_{0}.zip" -f $dateSuffix)
    [IO.Compression.ZipFile]::CreateFromDirectory($seedDir, $seedZip, [IO.Compression.CompressionLevel]::Optimal, $false)

    # Altverzeichnis aus einer frueheren Version, das uebernommen werden muss.
    $legacyDir = Join-Path $env:USERPROFILE 'WinMaintenance_Diagnose'
    New-Item -ItemType Directory -Path $legacyDir -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $legacyDir '2026-11-16_12-00-00_Test.zip'), 'LEGACY-ZIP', (New-Object Text.UTF8Encoding($false)))
}

$env:WINMAINTENANCE_TEST_CONTEXT = 'Current'
$env:WINMAINTENANCE_TEST_NO_ELEVATION = '1'
$env:WINMAINTENANCE_TEST_NO_WSL = '1'
# Store-Schritt laeuft in einem eigenen Kindprozess: dort weder den echten
# Scan-Task starten noch 15 Sekunden auf die Cache-Aktualisierung warten.
$env:WINMAINTENANCE_TEST_NO_STORE_SCAN_WAIT = '1'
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
$env:WINMAINTENANCE_TEST_JDOWNLOADER = '1'
$env:WINMAINTENANCE_TEST_BLEACHBIT = '1'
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
    return 'Mock: sfc /scannow'
}
function global:DISM { return 'Mock: DISM /RestoreHealth' }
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
function global:npm.cmd { $global:LASTEXITCODE = 0; return 'Mock: npm install -g @fission-ai/openspec' }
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

    $wrapperText = $wrapperText.Replace('__SANDBOX__', $SandboxPath)
    $wrapperText = $wrapperText.Replace('__EVENTS__', $EventLogFile)
    $wrapperText = $wrapperText.Replace('__CONDA_MOCK__', $condaMockPath)
    $wrapperText = $wrapperText.Replace('__SCRIPT__', $scriptCopy)

    Set-Content -LiteralPath $WrapperPath -Value $wrapperText -Encoding Ascii
}

Describe 'Gesamtskript Scripts\WinMaintenance.ps1 (Integration)' {

    It 'fuehrt alle 20 Wartungsschritte nacheinander erfolgreich aus' {
        $runDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $runDir | Out-Null
        try {
            $sandboxPath = Join-Path $runDir 'sandbox'
            $wrapperPath = Join-Path $runDir 'wrapper.ps1'
            $eventLogFile = Join-Path $runDir 'events.txt'
            $stdoutFile = Join-Path $runDir 'stdout.txt'

            Export-MaintenanceTestWrapper -WrapperPath $wrapperPath -SandboxPath $sandboxPath -EventLogFile $eventLogFile

            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath *> $stdoutFile

            $rows = @(Get-Content -LiteralPath $eventLogFile -ErrorAction SilentlyContinue)
            $ids = @($rows | ForEach-Object { (($_ -split '\|')[0]) })
            $types = @($rows | ForEach-Object { (($_ -split '\|')[1]) })

            $startIds = Get-StepEventIdSet -Offset 0
            $completeIds = @(Get-StepEventIdSet -Offset 1) + @(Get-StepEventIdSet -Offset 2)
            (($ids | Where-Object { $_ -eq '1001' }) | Measure-Object).Count   | Should Be 1
            (($ids | Where-Object { $startIds -contains $_ }) | Measure-Object).Count   | Should Be 25
            # Abschluss (1) oder uebersprungen/abgebrochen (2)
            (($ids | Where-Object { $completeIds -contains $_ }) | Measure-Object).Count   | Should Be 25
            (($ids | Where-Object { $_ -eq '1999' }) | Measure-Object).Count   | Should Be 1
            (($types | Where-Object { $_ -eq 'Error' }) | Measure-Object).Count | Should Be 0

            $summaryRow = $rows | Where-Object { (($_ -split '\|')[0]) -eq '1999' } | Select-Object -First 1
            $summaryMsg = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(($summaryRow -split '\|')[2]))
            $summaryMsg | Should Match '^Vollwartung ohne Fehler abgeschlossen in '

            # Reihenfolge der Wartungsschritte (Start-EventIDs) absichern.
            $startIds = Get-StepEventIdSet -Offset 0
            $startRows = @($rows | Where-Object { $startIds -contains (($_ -split '\|')[0]) })
            $startedSteps = @($startRows | ForEach-Object { ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String((($_ -split '\|')[2])))) -replace ' gestartet\.$', '' })
            $expectedOrder = @(
                'Temporaere Verzeichnisse leeren',
                'Datentraegerbereinigung',
                'SFC',
                'DISM RestoreHealth',
                'SFC (zweiter Durchlauf)',
                'Defragmentierung',
                'Retrim: C: (SSD)',
                'Chocolatey Upgrade',
                'Bloatware deinstallieren',
                'MiKTeX/LaTeX Update',
                'Java-Updates',
                'Spiele aktualisieren',
                'VirtualBox-Update',
                'CLI-Tools aktualisieren',
                'JDownloader',
                'BleachBit winapp2.ini',
                'Conda Update (Python)',
                'Entwickler-Caches leeren',
                'Ubuntu-Update (WSL)',
                'Windows Update',
                'Defender Update + Schnellscan',
                'Defender Signaturupdate',
                'Defender Schnellscan',
                'Spybot-Update',
                'Microsoft Store Updates'
            )
            ($startedSteps -join '|') | Should Be ($expectedOrder -join '|')

            $logFiles = @(Get-ChildItem -LiteralPath $sandboxPath -Filter 'WinMaintenance_*.log' -File)
            $logFiles.Count | Should Be 1
            $logBytes = [IO.File]::ReadAllBytes($logFiles[0].FullName)
            ($logBytes[0] -eq 0xEF -and $logBytes[1] -eq 0xBB -and $logBytes[2] -eq 0xBF) | Should Be $true
            $logContent = Get-Content -LiteralPath $logFiles[0].FullName -Raw
            foreach ($section in @(
                    'SFC',
                    'DISM RestoreHealth',
                    'SFC (zweiter Durchlauf)',
                    'Datentraegerbereinigung',
                    'Temporaere Verzeichnisse leeren',
                    'Retrim: C: (SSD)',
                    'Chocolatey Upgrade',
                    'Bloatware deinstallieren',
                    'MiKTeX/LaTeX Update',
                    'Java-Updates',
                    'VirtualBox-Update',
                    'CLI-Tools aktualisieren',
                    'Conda Update (Python)',
                    'Conda Environment: TestEnv',
                    'Entwickler-Caches leeren',
                    'Ubuntu-Update (WSL)',
                    'Defender Signaturupdate',
                    'Defender Schnellscan',
                    'Windows Update',
                    'Spybot-Update',
                    'ArtCraft-Apps aktualisieren',
                    'Spiele aktualisieren',
                    'Microsoft Store Updates',
                    'Zusammenfassung',
                    'Vollwartung ohne Fehler abgeschlossen')) {
                $logContent | Should Match ([regex]::Escape($section))
            }

            $logContent | Should Match 'Temporaere Verzeichnisse: 5 Dateien und 0 Verzeichnisse geloescht'
            $logContent | Should Match 'Bloatware: 0/4 unerwuenschten Programmen war installiert, 0 wurde deinstalliert\.'
            $logContent | Should Match 'MiKTeX/LaTeX: 3 von 3 Befehlen erfolgreich, 0 fehlgeschlagen\.'
            $logContent | Should Match 'Java: \d+ aktualisiert, \d+ uebersprungen( \(bereits aktuell\))?, 0 fehlgeschlagen\.'
            $logContent | Should Match '=== Bloatware deinstallieren uebersprungen \|'
            $logContent | Should Match '=== Datentraegerbereinigung erledigt nach \d{2}:\d{2}:\d{2}\.\d \|'
            $logContent | Should Match '=== SFC erledigt nach \d{2}:\d{2}:\d{2}\.\d \|'
            $logContent | Should Match '=== Ubuntu-Update \(WSL\) uebersprungen \|'
            $logContent | Should Match 'Grund: WSL nicht verfuegbar'
            (Test-Path -LiteralPath (Join-Path $sandboxPath 'temp-root\user-temp\user.tmp')) | Should Be $false
            (Test-Path -LiteralPath (Join-Path $sandboxPath 'temp-root\windows-temp\win.tmp')) | Should Be $false
            (Test-Path -LiteralPath (Join-Path $sandboxPath 'temp-root\system-temp\sys.tmp')) | Should Be $false
            (Test-Path -LiteralPath (Join-Path $sandboxPath 'temp-root\service-temp\service.tmp')) | Should Be $false
            (Test-Path -LiteralPath (Join-Path $sandboxPath 'temp-root\update-download\update.tmp')) | Should Be $false

            $stdout = Get-Content -LiteralPath $stdoutFile -Raw
            $stdout | Should Match 'SFC in [\d.,]+ Sekunden abgeschlossen, Exit-Code = 0'
            $stdout | Should Match 'Microsoft Store Updates in [\d.,]+ Sekunden abgeschlossen, Exit-Code = 0'
            $stdout | Should Match 'Zusammenfassung in [\d.,]+ Sekunden abgeschlossen, Exit-Code = 0'

            # Regression: Die Gesamtzeit endet erst nach dem Store-Schritt und
            # muss daher mindestens die Summe der Schrittzeiten abdecken.
            # Die Schrittzeiten sind auf eine Nachkommastelle gerundet; die
            # Toleranz deckt diesen Rundungsfehler ab.
            $stepSeconds = 0.0
            foreach ($stepMatch in [regex]::Matches($stdout, '(?m)^(?<name>.+?) in (?<sec>[\d.,]+) Sekunden abgeschlossen')) {
                if ($stepMatch.Groups['name'].Value -notmatch 'Zusammenfassung') {
                    $rawSeconds = $stepMatch.Groups['sec'].Value.Replace(',', '.')
                    $stepSeconds += [double]::Parse($rawSeconds, [Globalization.CultureInfo]::InvariantCulture)
                }
            }
            $totalMatch = [regex]::Match($stdout, 'Vollwartung ohne Fehler abgeschlossen in (?<total>\d{2}:\d{2}:\d{2}(?:\.\d+)?)')
            $totalMatch.Success | Should Be $true
            $totalSeconds = [TimeSpan]::Parse($totalMatch.Groups['total'].Value, [Globalization.CultureInfo]::InvariantCulture).TotalSeconds
            ($totalSeconds -ge ($stepSeconds - 1.0)) | Should Be $true
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'setzt bei SFC-Fehlern die Fehler-EventIDs 10206/10406 und den Exit-Code 4' {
        $runDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $runDir | Out-Null
        try {
            $sandboxPath = Join-Path $runDir 'sandbox'
            $wrapperPath = Join-Path $runDir 'wrapper.ps1'
            $eventLogFile = Join-Path $runDir 'events.txt'
            $stdoutFile = Join-Path $runDir 'stdout.txt'

            Export-MaintenanceTestWrapper -WrapperPath $wrapperPath -SandboxPath $sandboxPath -EventLogFile $eventLogFile

            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -FailSfc *> $stdoutFile

            $rows = @(Get-Content -LiteralPath $eventLogFile -ErrorAction SilentlyContinue)
            $ids = @($rows | ForEach-Object { (($_ -split '\|')[0]) })
            $types = @($rows | ForEach-Object { (($_ -split '\|')[1]) })

            $startIds = Get-StepEventIdSet -Offset 0
            $completeIds = @(Get-StepEventIdSet -Offset 1) + @(Get-StepEventIdSet -Offset 2)
            # Alle 25 Schrittstarts; beide SFC-Runden (Schritt 2 und 4) schlagen
            # fehl: deren Abschluss-/Skip-Event entfaellt, stattdessen werden die
            # Fehler-EventIDs 10206 und 10406 geloggt. End-Exit-Code = 4
            # (letzter Fehler gewinnt).
            (($ids | Where-Object { $_ -eq '1001' }) | Measure-Object).Count   | Should Be 1
            (($ids | Where-Object { $startIds -contains $_ }) | Measure-Object).Count   | Should Be 25
            (($ids | Where-Object { $completeIds -contains $_ }) | Measure-Object).Count   | Should Be 23
            (($ids | Where-Object { $_ -eq '1999' }) | Measure-Object).Count   | Should Be 1
            (($ids | Where-Object { $_ -eq '10206' }) | Measure-Object).Count   | Should Be 1
            (($ids | Where-Object { $_ -eq '10406' }) | Measure-Object).Count   | Should Be 1
            (($types | Where-Object { $_ -eq 'Error' }) | Measure-Object).Count | Should Be 2

            $summaryRow = $rows | Where-Object { (($_ -split '\|')[0]) -eq '1999' } | Select-Object -First 1
            $summaryMsg = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(($summaryRow -split '\|')[2]))
            $summaryMsg | Should Match '^Vollwartung mit Fehlercode 4 abgeschlossen in '

            $stdout = Get-Content -LiteralPath $stdoutFile -Raw
            $stdout | Should Match 'SFC in [\d.,]+ Sekunden abgeschlossen, Exit-Code = 2'
            $stdout | Should Match 'SFC \(zweiter Durchlauf\) in [\d.,]+ Sekunden abgeschlossen, Exit-Code = 4'
            $stdout | Should Match 'Microsoft Store Updates in [\d.,]+ Sekunden abgeschlossen, Exit-Code = 0'
            $stdout | Should Match 'Zusammenfassung in [\d.,]+ Sekunden abgeschlossen, Exit-Code = 4'
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'legt bei einem Schrittfehler genau ein Diagnose-Paket neben dem Log ab' {
        $runDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $runDir | Out-Null
        try {
            $sandboxPath = Join-Path $runDir 'sandbox'
            $wrapperPath = Join-Path $runDir 'wrapper.ps1'
            $eventLogFile = Join-Path $runDir 'events.txt'
            $stdoutFile = Join-Path $runDir 'stdout.txt'

            Export-MaintenanceTestWrapper -WrapperPath $wrapperPath -SandboxPath $sandboxPath -EventLogFile $eventLogFile
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -FailSfc -Diagnostics *> $stdoutFile

            $stdout = Get-Content -LiteralPath $stdoutFile -Raw
            $stdout | Should Match 'Diagnose-Paket:'

            # Genau eine ZIP neben dem Tageslog, kein extra Diagnoseverzeichnis.
            $dateSuffix = Get-Date -Format 'yyyy-MM-dd'
            $zipPath = Join-Path $sandboxPath ("WinMaintenance_{0}.zip" -f $dateSuffix)
            (Test-Path -LiteralPath $zipPath) | Should Be $true
            (@(Get-ChildItem -LiteralPath $sandboxPath -Filter '*.zip' -ErrorAction SilentlyContinue).Count) | Should Be 1
            (Test-Path -LiteralPath (Join-Path $sandboxPath 'WinMaintenance_Diagnose')) | Should Be $false

            Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
            $archive = [IO.Compression.ZipFile]::OpenRead($zipPath)
            try {
                $names = @($archive.Entries | ForEach-Object { $_.FullName })
                ($names -contains 'tageslog.txt') | Should Be $true
                # Beide SFC-Runden schlagen fehl: je ein Abschnittsordner.
                (@($names | Where-Object { $_ -match '[/\\]zusammenfassung\.txt$' }).Count) | Should Be 2
                (@($names | Where-Object { $_ -match 'SFC' -and $_ -match '[/\\]zusammenfassung\.txt$' }).Count) | Should Be 2
                (@($names | Where-Object { $_ -match '[/\\]schritt-ausgabe\.txt$' }).Count) | Should Be 2
            }
            finally {
                $archive.Dispose()
            }

            $rows = @(Get-Content -LiteralPath $eventLogFile)
            (@($rows | Where-Object { ($_ -split '\|')[0] -eq '2004' }).Count) | Should Be 1
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'legt auch beim Store-Fehler ein Diagnose-Paket ab' {
        $runDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $runDir | Out-Null
        try {
            $sandboxPath = Join-Path $runDir 'sandbox'
            $wrapperPath = Join-Path $runDir 'wrapper.ps1'
            $eventLogFile = Join-Path $runDir 'events.txt'
            $stdoutFile = Join-Path $runDir 'stdout.txt'

            Export-MaintenanceTestWrapper -WrapperPath $wrapperPath -SandboxPath $sandboxPath -EventLogFile $eventLogFile
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -FailStore -Diagnostics *> $stdoutFile

            $stdout = Get-Content -LiteralPath $stdoutFile -Raw
            $stdout | Should Match 'Diagnose-Paket:'

            $dateSuffix = Get-Date -Format 'yyyy-MM-dd'
            $zipPath = Join-Path $sandboxPath ("WinMaintenance_{0}.zip" -f $dateSuffix)
            (Test-Path -LiteralPath $zipPath) | Should Be $true
            (@(Get-ChildItem -LiteralPath $sandboxPath -Filter '*.zip' -ErrorAction SilentlyContinue).Count) | Should Be 1

            Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
            $archive = [IO.Compression.ZipFile]::OpenRead($zipPath)
            try {
                $names = @($archive.Entries | ForEach-Object { $_.FullName })
                (@($names | Where-Object { $_ -match 'Store' -and $_ -match '[/\\]zusammenfassung\.txt$' }).Count) | Should Be 1
                ($names -contains 'tageslog.txt') | Should Be $true
            }
            finally {
                $archive.Dispose()
            }

            $rows = @(Get-Content -LiteralPath $eventLogFile)
            (@($rows | Where-Object { ($_ -split '\|')[0] -eq '2004' }).Count) | Should Be 1
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'uebernimmt einen Store-CLI-Fehler als Schritt- und Gesamt-Exit-Code 20' {
        $runDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $runDir | Out-Null
        try {
            $sandboxPath = Join-Path $runDir 'sandbox'
            $wrapperPath = Join-Path $runDir 'wrapper.ps1'
            $eventLogFile = Join-Path $runDir 'events.txt'
            $stdoutFile = Join-Path $runDir 'stdout.txt'

            Export-MaintenanceTestWrapper -WrapperPath $wrapperPath -SandboxPath $sandboxPath -EventLogFile $eventLogFile
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -FailStore *> $stdoutFile
            $LASTEXITCODE | Should Be 20

            $rows = @(Get-Content -LiteralPath $eventLogFile)
            @($rows | Where-Object { ($_ -split '\|')[0] -eq '12006' }).Count | Should Be 1
            $summaryRow = $rows | Where-Object { ($_ -split '\|')[0] -eq '1999' } | Select-Object -First 1
            $summaryMsg = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(($summaryRow -split '\|')[2]))
            $summaryMsg | Should Match '^Vollwartung mit Fehlercode 20 abgeschlossen'

            $logFile = Get-ChildItem -LiteralPath $sandboxPath -Filter 'WinMaintenance_*.log' | Select-Object -First 1
            $logText = Get-Content -LiteralPath $logFile.FullName -Raw
            $logText | Should Match 'Store-Update-Suche fehlgeschlagen \(Exit-Code 5\)'
            $logText | Should Match '=== Microsoft Store Updates gescheitert'
            $logText | Should Not Match '=== Microsoft Store Updates erledigt'
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'archiviert eine bestehende Tageslogdatei als a/b und wandelt UTF-16 nach UTF-8' {
        $runDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $runDir | Out-Null
        try {
            $sandboxPath = Join-Path $runDir 'sandbox'
            $wrapperPath = Join-Path $runDir 'wrapper.ps1'
            $eventLogFile = Join-Path $runDir 'events.txt'
            $stdoutFile = Join-Path $runDir 'stdout.txt'

            Export-MaintenanceTestWrapper -WrapperPath $wrapperPath -SandboxPath $sandboxPath -EventLogFile $eventLogFile

            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -SeedExistingLog *> $stdoutFile

            $dateSuffix = Get-Date -Format 'yyyy-MM-dd'
            $baseFile = Join-Path $sandboxPath ("WinMaintenance_{0}.log" -f $dateSuffix)
            $archiveA = Join-Path $sandboxPath ("WinMaintenance_{0}a.log" -f $dateSuffix)
            $archiveB = Join-Path $sandboxPath ("WinMaintenance_{0}b.log" -f $dateSuffix)

            # Basisdatei enthaelt den neuen Lauf, Archives a und b bleiben erhalten.
            (Test-Path -LiteralPath $baseFile) | Should Be $true
            (Test-Path -LiteralPath $archiveA) | Should Be $true
            (Test-Path -LiteralPath $archiveB) | Should Be $true

            # Die Kopfzeile nennt die Skriptversion aus dem Modulmanifest.
            $logText = Get-Content -LiteralPath $baseFile -Raw
            $logText | Should Match 'Windows-Wartung V\d+\.\d+\.\d+ gestartet'
            $manifestVersion = [string](Import-PowerShellDataFile -LiteralPath (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1')).ModuleVersion
            $logText | Should Match ("Windows-Wartung V{0} gestartet" -f [regex]::Escape($manifestVersion))
            (Get-Content -LiteralPath $archiveA -Raw) | Should Match 'ALT-LOG-A'
            (Get-Content -LiteralPath $archiveB -Raw) | Should Match 'ALT-LOG'

            # Das vormals UTF-16-Log liegt als UTF-8 mit BOM im Archiv.
            $archiveBytes = [IO.File]::ReadAllBytes($archiveB)
            ($archiveBytes[0] -eq 0xEF -and $archiveBytes[1] -eq 0xBB -and $archiveBytes[2] -eq 0xBF) | Should Be $true

            # Die Begleit-ZIP wandert mit demselben Suffix wie das Log.
            $archiveZip = Join-Path $sandboxPath ("WinMaintenance_{0}b.zip" -f $dateSuffix)
            (Test-Path -LiteralPath $archiveZip) | Should Be $true
            (Test-Path -LiteralPath (Join-Path $sandboxPath ("WinMaintenance_{0}.zip" -f $dateSuffix))) | Should Be $false

            # Der Altbestand wurde uebernommen und das alte Verzeichnis entfernt.
            (Test-Path -LiteralPath (Join-Path $sandboxPath 'WinMaintenance_Diagnose')) | Should Be $false
            Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
            $zipArchive = [IO.Compression.ZipFile]::OpenRead($archiveZip)
            try {
                $zipNames = @($zipArchive.Entries | ForEach-Object { $_.FullName })
                (@($zipNames | Where-Object { $_ -match '^Altbestand_WinMaintenance_Diagnose[\\/]2026-11-16_12-00-00_Test\.zip$' }).Count) | Should Be 1
                (@($zipNames | Where-Object { $_ -match '^Altbestand_Frueher[\\/]alt\.txt$' }).Count) | Should Be 1
            }
            finally {
                $zipArchive.Dispose()
            }
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'defragmentiert bei HDD-Mock und protokolliert die Tagesdatei' {
        $runDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $runDir | Out-Null
        try {
            $sandboxPath = Join-Path $runDir 'sandbox'
            $wrapperPath = Join-Path $runDir 'wrapper.ps1'
            $eventLogFile = Join-Path $runDir 'events.txt'
            $stdoutFile = Join-Path $runDir 'stdout.txt'

            Export-MaintenanceTestWrapper -WrapperPath $wrapperPath -SandboxPath $sandboxPath -EventLogFile $eventLogFile

            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -Hdd *> $stdoutFile

            $rows = @(Get-Content -LiteralPath $eventLogFile -ErrorAction SilentlyContinue)
            $ids = @($rows | ForEach-Object { (($_ -split '\|')[0]) })
            $types = @($rows | ForEach-Object { (($_ -split '\|')[1]) })

            $startIds = Get-StepEventIdSet -Offset 0
            $completeIds = @(Get-StepEventIdSet -Offset 1) + @(Get-StepEventIdSet -Offset 2)
            (($ids | Where-Object { $startIds -contains $_ }) | Measure-Object).Count   | Should Be 25
            (($ids | Where-Object { $completeIds -contains $_ }) | Measure-Object).Count   | Should Be 25
            (($types | Where-Object { $_ -eq 'Error' }) | Measure-Object).Count | Should Be 0

            $summaryRow = $rows | Where-Object { (($_ -split '\|')[0]) -eq '1999' } | Select-Object -First 1
            $summaryMsg = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(($summaryRow -split '\|')[2]))
            $summaryMsg | Should Match '^Vollwartung ohne Fehler abgeschlossen in '

            $logFiles = @(Get-ChildItem -LiteralPath $sandboxPath -Filter 'WinMaintenance_*.log' -File)
            $logFiles.Count | Should Be 1
            $logContent = Get-Content -LiteralPath $logFiles[0].FullName -Raw
            $logContent | Should Match 'Defragmentierung: C: \(HDD\)'
            $logContent | Should Not Match 'Retrim: C: \(SSD\)'
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

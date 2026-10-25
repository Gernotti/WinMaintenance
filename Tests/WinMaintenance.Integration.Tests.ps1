# Integrationstest fuer das Gesamtskript Scripts\WinMaintenance.ps1.
# Geschrieben fuer Pester 3.4.
#
# Das Skript darf in der Pester-Session nicht direkt laufen: Es ruft echte
# Systemtools (sfc, DISM, cleanmgr, defrag, choco, winget) auf und schreibt in
# EventLog und Registry. Stattdessen wird es in einem Windows-PowerShell-
# Kindprozess (powershell.exe -File) ausgefuehrt. Ein zur Testlaufzeit
# generierter Wrapper (reines ASCII) shadowt alle systemveraendernden Kommandos
# und setzt $env:SystemDrive auf einen Temp-Ordner, sodass der komplette
# Wartungslauf gefahrlos durchlaeuft. Die #Requires -RunAsAdministrator-Anweisung
# wird allein fuer die Testkopie entfernt, weil der Sandbox-Lauf nicht erhoeht ist.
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
    # CONDA_EXE auf ein harmloses Cmdlet-Skript.
    $condaMockPath = Join-Path $runDir 'conda_mock.cmd'
    Set-Content -LiteralPath $condaMockPath -Value "@echo off`r`necho Mock: conda update`r`nexit /b 0" -Encoding Ascii

    $wrapperText = @'
param([switch]$FailSfc, [switch]$Hdd)
$ErrorActionPreference = 'Stop'
$env:SystemDrive = '__SANDBOX__'
$env:WINMAINTENANCE_TEST_CONTEXT = 'Current'
$env:CONDA_EXE = '__CONDA_MOCK__'
$global:EventLogFile = '__EVENTS__'
$global:SimulateHdd = [bool]$Hdd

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
        [string]$Filter
    )
    if ($Path -and (($Path -join ';') -like '*VolumeCaches*')) {
        return @(
            [pscustomobject]@{ PsPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\A' },
            [pscustomobject]@{ PsPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\B' }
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
function global:Get-WindowsUpdate { return $null }
function global:Install-WindowsUpdate { return 'Mock: Install-WindowsUpdate' }

function global:sfc {
    if ($FailSfc) { throw 'Mock-Fehler in sfc' }
    return 'Mock: sfc /scannow'
}
function global:DISM { return 'Mock: DISM /RestoreHealth' }
function global:defrag { return 'Mock: defrag' }
function global:choco { $global:LASTEXITCODE = 0; return 'Mock: choco upgrade' }
function global:winget { return 'Mock: winget upgrade' }
function global:cleanmgr.exe { return 'Mock: cleanmgr /sagerun:1' }

& '__SCRIPT__'
'@

    # Das Original-Skript erfordert Administrator-Rechte (#Requires -RunAsAdministrator).
    # Der Test-Kindprozess laeuft nicht erhoeht; daher wird allein fuer den Lauf eine
    # Kopie ohne diese Anweisung erzeugt. Der restliche Inhalt bleibt unveraendert.
    $strippedScript = Join-Path $scriptsDir 'WinMaintenance.noadmin.ps1'
    $scriptLines = Get-Content -LiteralPath $scriptPath
    $copyContent = ($scriptLines | Where-Object { $_ -notmatch '^#Requires.*RunAsAdministrator' }) -join "`r`n"
    [IO.File]::WriteAllText($strippedScript, $copyContent, (New-Object Text.UTF8Encoding $true))

    $wrapperText = $wrapperText.Replace('__SANDBOX__', $SandboxPath)
    $wrapperText = $wrapperText.Replace('__EVENTS__', $EventLogFile)
    $wrapperText = $wrapperText.Replace('__CONDA_MOCK__', $condaMockPath)
    $wrapperText = $wrapperText.Replace('__SCRIPT__', $strippedScript)

    Set-Content -LiteralPath $WrapperPath -Value $wrapperText -Encoding Ascii
}

Describe 'Gesamtskript Scripts\WinMaintenance.ps1 (Integration)' {

    It 'fuehrt alle 10 Wartungsschritte nacheinander erfolgreich aus' {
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

            (($ids | Where-Object { $_ -eq '1001' }) | Measure-Object).Count   | Should Be 1
            (($ids | Where-Object { $_ -eq '2000' }) | Measure-Object).Count   | Should Be 10
            (($ids | Where-Object { $_ -eq '2001' }) | Measure-Object).Count   | Should Be 10
            (($ids | Where-Object { $_ -eq '1999' }) | Measure-Object).Count   | Should Be 1
            (($types | Where-Object { $_ -eq 'Error' }) | Measure-Object).Count | Should Be 0

            $summaryRow = $rows | Where-Object { (($_ -split '\|')[0]) -eq '1999' } | Select-Object -First 1
            $summaryMsg = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(($summaryRow -split '\|')[2]))
            $summaryMsg | Should Match 'ExitCode=0'

            $logDir = Join-Path $sandboxPath 'RepairLogs'
            $expectedLogs = @('sfc_first.log', 'dism.log', 'sfc_second.log',
                'choco_upgrade.log', 'conda_update.log', 'defender_update.log',
                'defender_scan.log', 'windows_update.log', 'trim_C.log',
                'store_update.log')
            foreach ($f in $expectedLogs) {
                (Test-Path (Join-Path $logDir $f)) | Should Be $true
            }
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'setzt bei SFC-Fehlern die Fehler-EventIDs 9100/9300 und den Exit-Code 3' {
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

            # Alle 10 Schritte starten. Beide SFC-Runden (Schritt 1 und 3) schlagen
            # fehl: deren Complete-Step entfaellt, stattdessen werden die Fehler-
            # EventIDs 9100 und 9300 geloggt. End-Exit-Code = 3 (letzter Fehler gewinnt).
            (($ids | Where-Object { $_ -eq '1001' }) | Measure-Object).Count   | Should Be 1
            (($ids | Where-Object { $_ -eq '2000' }) | Measure-Object).Count   | Should Be 10
            (($ids | Where-Object { $_ -eq '2001' }) | Measure-Object).Count   | Should Be 8
            (($ids | Where-Object { $_ -eq '1999' }) | Measure-Object).Count   | Should Be 1
            (($ids | Where-Object { $_ -eq '9100' }) | Measure-Object).Count   | Should Be 1
            (($ids | Where-Object { $_ -eq '9300' }) | Measure-Object).Count   | Should Be 1
            (($types | Where-Object { $_ -eq 'Error' }) | Measure-Object).Count | Should Be 2

            $summaryRow = $rows | Where-Object { (($_ -split '\|')[0]) -eq '1999' } | Select-Object -First 1
            $summaryMsg = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(($summaryRow -split '\|')[2]))
            $summaryMsg | Should Match 'ExitCode=3'
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'defragmentiert bei HDD-Mock und legt defrag_C.log an' {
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

            (($ids | Where-Object { $_ -eq '2000' }) | Measure-Object).Count   | Should Be 10
            (($ids | Where-Object { $_ -eq '2001' }) | Measure-Object).Count   | Should Be 10
            (($types | Where-Object { $_ -eq 'Error' }) | Measure-Object).Count | Should Be 0

            $summaryRow = $rows | Where-Object { (($_ -split '\|')[0]) -eq '1999' } | Select-Object -First 1
            $summaryMsg = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(($summaryRow -split '\|')[2]))
            $summaryMsg | Should Match 'ExitCode=0'

            $logDir = Join-Path $sandboxPath 'RepairLogs'
            (Test-Path (Join-Path $logDir 'defrag_C.log')) | Should Be $true
            (Test-Path (Join-Path $logDir 'trim_C.log'))   | Should Be $false
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

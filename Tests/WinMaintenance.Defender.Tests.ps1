# Pester-Tests fuer den Defender-Schritt (laufende Ueberpruefungen).
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).
# Seit 0.73.0 erkennt der Schritt laufende Ueberpruefungen primaer ueber das
# Defender-Ereignisprotokoll; Get-MpComputerStatus bleibt Rueckfall.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1') -Force
}

Describe 'Get-DefenderRunningScanKind' {

    InModuleScope WinMaintenance {

        It 'erkennt keine laufende Ueberpruefung bei abgeschlossenem Status' {
            $status = [pscustomobject]@{
                QuickScanStartTime = (Get-Date).AddMinutes(-30)
                QuickScanEndTime = (Get-Date).AddMinutes(-28)
                FullScanStartTime = (Get-Date).AddDays(-2)
                FullScanEndTime = (Get-Date).AddDays(-2).AddMinutes(5)
            }
            Get-DefenderRunningScanKind -Status $status | Should -Be ''
        }

        It 'erkennt eine laufende Schnellpruefung' {
            $status = [pscustomobject]@{
                QuickScanStartTime = (Get-Date)
                QuickScanEndTime = (Get-Date).AddHours(-20)
                FullScanStartTime = (Get-Date).AddDays(-2)
                FullScanEndTime = (Get-Date).AddDays(-2).AddMinutes(5)
            }
            Get-DefenderRunningScanKind -Status $status | Should -Be 'QuickScan'
        }

        It 'erkennt eine laufende Vollpruefung' {
            $status = [pscustomobject]@{
                QuickScanStartTime = (Get-Date).AddHours(-5)
                QuickScanEndTime = (Get-Date).AddHours(-5).AddMinutes(3)
                FullScanStartTime = (Get-Date)
                FullScanEndTime = (Get-Date).AddDays(-1)
            }
            Get-DefenderRunningScanKind -Status $status | Should -Be 'FullScan'
        }

        It 'kommt mit fehlenden Zeitfeldern zurecht' {
            Get-DefenderRunningScanKind -Status ([pscustomobject]@{}) | Should -Be ''
            Get-DefenderRunningScanKind -Status $null | Should -Be ''
        }
    }
}

Describe 'Get-DefenderRunningScanFromEvents' {

    InModuleScope WinMaintenance {

        BeforeAll {
            function New-TestDefenderScanEvent {
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
                    Justification = 'Testdaten-Fabrik; veraendert keinen Systemzustand.')]
                param(
                    [int]$Id,
                    [datetime]$TimeCreated,
                    [string]$ScanId = '',
                    [string]$ParametersIndex = '1',
                    [long]$RecordId = 0,
                    [switch]$BrokenXml
                )
                $xml = '<Event><broken'
                if (-not $BrokenXml) {
                    $data = @(
                        @{ Name = 'Scan ID'; Value = $ScanId }
                        @{ Name = 'Scan Parameters Index'; Value = $ParametersIndex }
                    )
                    $dataXml = ($data | ForEach-Object {
                            '<Data Name="' + $_.Name + '">' + [System.Security.SecurityElement]::Escape([string]$_.Value) + '</Data>'
                        }) -join ''
                    $xml = '<Event xmlns="http://schemas.microsoft.com/win/2004/08/events/event"><System><EventID>' + $Id + '</EventID></System><EventData>' + $dataXml + '</EventData></Event>'
                }
                $eventObject = [pscustomobject]@{
                    Id = $Id
                    TimeCreated = $TimeCreated
                    RecordId = $RecordId
                    Xml = $xml
                }
                $eventObject | Add-Member -MemberType ScriptMethod -Name ToXml -Value { return $this.Xml }
                return $eventObject
            }
        }

        It 'meldet ohne Ereignisse keine laufende Ueberpruefung' {
            $result = Get-DefenderRunningScanFromEvents -Events @()
            $result.Running | Should -Be $false
            $result.Kind | Should -Be ''
            $result.ScanId | Should -Be ''
            $result.StartTime | Should -Be $null
        }

        It 'erkennt eine laufende Schnellpruefung an Ereignis 1000 ohne Endmeldung' {
            $start = Get-Date '2026-12-31 11:48:35'
            $events = @(
                New-TestDefenderScanEvent -Id 1000 -TimeCreated $start -ScanId '{SCAN-A}' -ParametersIndex '1' -RecordId 1
            )
            $result = Get-DefenderRunningScanFromEvents -Events $events
            $result.Running | Should -Be $true
            $result.Kind | Should -Be 'QuickScan'
            $result.ScanId | Should -Be '{SCAN-A}'
            $result.StartTime | Should -Be $start
        }

        It 'meldet eine abgeschlossene Schnellpruefung (1000 + 1001) nicht mehr als laufend' {
            $start = Get-Date '2026-12-31 11:48:35'
            $events = @(
                New-TestDefenderScanEvent -Id 1000 -TimeCreated $start -ScanId '{SCAN-A}' -RecordId 1
                New-TestDefenderScanEvent -Id 1001 -TimeCreated $start.AddMinutes(3) -ScanId '{SCAN-A}' -RecordId 2
            )
            $result = Get-DefenderRunningScanFromEvents -Events $events
            $result.Running | Should -Be $false
            $result.Kind | Should -Be ''
        }

        It 'behandelt Abbruch (1002) und Fehlerende (1005) als beendet' {
            $start = Get-Date '2026-12-31 11:48:35'
            foreach ($endId in @(1002, 1005)) {
                $events = @(
                    New-TestDefenderScanEvent -Id 1000 -TimeCreated $start -ScanId '{SCAN-A}' -RecordId 1
                    New-TestDefenderScanEvent -Id $endId -TimeCreated $start.AddMinutes(1) -ScanId '{SCAN-A}' -RecordId 2
                )
                $result = Get-DefenderRunningScanFromEvents -Events $events
                $result.Running | Should -Be $false
            }
        }

        It 'ignoriert die Endmeldung einer fremden Scan-ID' {
            $start = Get-Date '2026-12-31 11:48:35'
            $events = @(
                New-TestDefenderScanEvent -Id 1000 -TimeCreated $start -ScanId '{SCAN-A}' -RecordId 1
                New-TestDefenderScanEvent -Id 1001 -TimeCreated $start.AddMinutes(1) -ScanId '{SCAN-B}' -RecordId 2
            )
            $result = Get-DefenderRunningScanFromEvents -Events $events
            $result.Running | Should -Be $true
            $result.ScanId | Should -Be '{SCAN-A}'
        }

        It 'wertet nur den neuesten Start aus, wenn ein alter Start ohne Ende vorliegt' {
            $start = Get-Date '2026-12-31 11:48:35'
            $events = @(
                New-TestDefenderScanEvent -Id 1000 -TimeCreated $start.AddHours(-2) -ScanId '{ALT}' -RecordId 1
                New-TestDefenderScanEvent -Id 1000 -TimeCreated $start -ScanId '{NEU}' -RecordId 2
                New-TestDefenderScanEvent -Id 1001 -TimeCreated $start.AddMinutes(2) -ScanId '{NEU}' -RecordId 3
            )
            $result = Get-DefenderRunningScanFromEvents -Events $events
            $result.Running | Should -Be $false
        }

        It 'erkennt eine laufende Vollpruefung an Scan Parameters Index 2' {
            $start = Get-Date '2026-12-31 11:48:35'
            $events = @(
                New-TestDefenderScanEvent -Id 1000 -TimeCreated $start -ScanId '{FULL}' -ParametersIndex '2' -RecordId 1
            )
            $result = Get-DefenderRunningScanFromEvents -Events $events
            $result.Running | Should -Be $true
            $result.Kind | Should -Be 'FullScan'
        }

        It 'behandelt eine benutzerdefinierte Pruefung (Index 3) wie eine Schnellpruefung' {
            $start = Get-Date '2026-12-31 11:48:35'
            $events = @(
                New-TestDefenderScanEvent -Id 1000 -TimeCreated $start -ScanId '{CUSTOM}' -ParametersIndex '3' -RecordId 1
            )
            $result = Get-DefenderRunningScanFromEvents -Events $events
            $result.Running | Should -Be $true
            $result.Kind | Should -Be 'QuickScan'
        }

        It 'ueberspringt unlesbare und fremde Ereignisse' {
            $start = Get-Date '2026-12-31 11:48:35'
            $events = @(
                New-TestDefenderScanEvent -Id 1000 -TimeCreated $start.AddMinutes(-5) -ScanId '{KAPUTT}' -BrokenXml -RecordId 1
                New-TestDefenderScanEvent -Id 5007 -TimeCreated $start.AddMinutes(-4) -ScanId '{ANDERS}' -RecordId 2
                New-TestDefenderScanEvent -Id 1000 -TimeCreated $start -ScanId '{GUT}' -RecordId 3
            )
            $result = Get-DefenderRunningScanFromEvents -Events $events
            $result.Running | Should -Be $true
            $result.ScanId | Should -Be '{GUT}'
        }
    }
}

Describe 'Get-DefenderRunningScanFromEventLog' {

    InModuleScope WinMaintenance {

        It 'meldet ein nicht lesbares Protokoll als nicht verfuegbar, ohne zu werfen' {
            $oldNoEventLog = $env:WINMAINTENANCE_TEST_NO_DEFENDER_EVENTLOG
            Remove-Item Env:\WINMAINTENANCE_TEST_NO_DEFENDER_EVENTLOG -ErrorAction SilentlyContinue
            try {
                $result = Get-DefenderRunningScanFromEventLog -LogName ('WinMaintenance-Nicht-Existierend-' + [guid]::NewGuid().ToString('N'))
                $result.Available | Should -Be $false
                $result.Running | Should -Be $false
            }
            finally {
                if ($null -ne $oldNoEventLog) { $env:WINMAINTENANCE_TEST_NO_DEFENDER_EVENTLOG = $oldNoEventLog }
            }
        }
    }
}

Describe 'Wait-DefenderScanCompletion' {

    InModuleScope WinMaintenance {

        BeforeAll {
            function New-TestDefenderEventLogState {
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
                    Justification = 'Testdaten-Fabrik; veraendert keinen Systemzustand.')]
                param(
                    [bool]$Available = $true,
                    [bool]$Running = $false,
                    [string]$Kind = '',
                    [string]$ScanId = '',
                    $StartTime = $null
                )
                return [pscustomobject]@{
                    Available = $Available
                    Running = $Running
                    Kind = $Kind
                    ScanId = $ScanId
                    StartTime = $StartTime
                }
            }
        }

        It 'kehrt sofort zurueck, wenn das Ereignisprotokoll keine Ueberpruefung meldet' {
            Mock Test-MaintenanceAbortRequested { $false }
            Mock Get-DefenderRunningScanFromEventLog { New-TestDefenderEventLogState }
            Mock Get-MpComputerStatus {
                [pscustomobject]@{
                    QuickScanStartTime = (Get-Date).AddHours(-1)
                    QuickScanEndTime = (Get-Date).AddMinutes(-50)
                    FullScanStartTime = (Get-Date).AddDays(-1)
                    FullScanEndTime = (Get-Date).AddDays(-1).AddMinutes(5)
                }
            }
            $result = Wait-DefenderScanCompletion -TimeoutSeconds 10 -PollSeconds 1
            $result.Completed | Should -Be $true
            $result.Reason | Should -Be 'Completed'
            Should -Invoke Get-MpComputerStatus -Times 1 -Exactly
        }

        It 'wartet, bis die im Ereignisprotokoll gemeldete Ueberpruefung endet' {
            Mock Start-Sleep { }
            Mock Test-MaintenanceAbortRequested { $false }
            $script:defenderEventCalls = 0
            Mock Get-DefenderRunningScanFromEventLog {
                $script:defenderEventCalls++
                if ($script:defenderEventCalls -le 2) {
                    return New-TestDefenderEventLogState -Running $true -Kind 'QuickScan' -ScanId '{TEST}' -StartTime (Get-Date).AddMinutes(-1)
                }
                return New-TestDefenderEventLogState
            }
            Mock Get-MpComputerStatus {
                [pscustomobject]@{
                    QuickScanStartTime = (Get-Date).AddMinutes(-2)
                    QuickScanEndTime = (Get-Date)
                    QuickScanResult = 'Abgeschlossen'
                }
            }
            $result = Wait-DefenderScanCompletion -TimeoutSeconds 30 -PollSeconds 1
            $result.Completed | Should -Be $true
            $result.Reason | Should -Be 'Completed'
            $result.Status.QuickScanResult | Should -Be 'Abgeschlossen'
            Should -Invoke Get-DefenderRunningScanFromEventLog -Times 3 -Exactly
            Should -Invoke Get-MpComputerStatus -Times 1 -Exactly
        }

        It 'meldet Timeout, wenn die Ueberpruefung laut Ereignisprotokoll weiter laeuft' {
            Mock Test-MaintenanceAbortRequested { $false }
            Mock Get-DefenderRunningScanFromEventLog {
                New-TestDefenderEventLogState -Running $true -Kind 'QuickScan' -ScanId '{TEST}' -StartTime (Get-Date)
            }
            Mock Get-MpComputerStatus { throw 'darf nicht gefragt werden' }
            $result = Wait-DefenderScanCompletion -TimeoutSeconds 0 -PollSeconds 1
            $result.Completed | Should -Be $false
            $result.Reason | Should -Be 'Timeout'
            Should -Invoke Get-MpComputerStatus -Times 0 -Exactly
        }

        It 'bricht bei Benutzerabbruch ab' {
            Mock Test-MaintenanceAbortRequested { $true }
            Mock Get-DefenderRunningScanFromEventLog { throw 'darf nicht gefragt werden' }
            Mock Get-MpComputerStatus { throw 'darf nicht gefragt werden' }
            $result = Wait-DefenderScanCompletion -TimeoutSeconds 10 -PollSeconds 1
            $result.Completed | Should -Be $false
            $result.Reason | Should -Be 'Aborted'
            Should -Invoke Get-DefenderRunningScanFromEventLog -Times 0 -Exactly
            Should -Invoke Get-MpComputerStatus -Times 0 -Exactly
        }

        It 'faellt bei nicht lesbarem Ereignisprotokoll auf den Status zurueck' {
            Mock Test-MaintenanceAbortRequested { $false }
            Mock Get-DefenderRunningScanFromEventLog { New-TestDefenderEventLogState -Available $false }
            Mock Get-MpComputerStatus {
                [pscustomobject]@{
                    QuickScanStartTime = (Get-Date).AddHours(-1)
                    QuickScanEndTime = (Get-Date).AddMinutes(-50)
                    FullScanStartTime = (Get-Date).AddDays(-1)
                    FullScanEndTime = (Get-Date).AddDays(-1).AddMinutes(5)
                }
            }
            $result = Wait-DefenderScanCompletion -TimeoutSeconds 10 -PollSeconds 1
            $result.Completed | Should -Be $true
            $result.Reason | Should -Be 'Completed'
            Should -Invoke Get-DefenderRunningScanFromEventLog -Times 1 -Exactly
            Should -Invoke Get-MpComputerStatus -Times 1 -Exactly
        }

        It 'meldet Timeout ueber den Status-Rueckfall, wenn die Ueberpruefung weiter laeuft' {
            Mock Test-MaintenanceAbortRequested { $false }
            Mock Get-DefenderRunningScanFromEventLog { New-TestDefenderEventLogState -Available $false }
            Mock Get-MpComputerStatus {
                [pscustomobject]@{
                    QuickScanStartTime = (Get-Date)
                    QuickScanEndTime = (Get-Date).AddHours(-1)
                }
            }
            $result = Wait-DefenderScanCompletion -TimeoutSeconds 0 -PollSeconds 1
            $result.Completed | Should -Be $false
            $result.Reason | Should -Be 'Timeout'
        }

        It 'meldet einen nicht lesbaren Status, wenn das Ereignisprotokoll nicht verfuegbar ist' {
            Mock Test-MaintenanceAbortRequested { $false }
            Mock Get-DefenderRunningScanFromEventLog { New-TestDefenderEventLogState -Available $false }
            Mock Get-MpComputerStatus { throw 'Status kaputt' }
            $result = Wait-DefenderScanCompletion -TimeoutSeconds 10 -PollSeconds 1
            $result.Completed | Should -Be $false
            $result.Reason | Should -Be 'StatusError'
        }
    }
}

Describe 'Invoke-DefenderMaintenance: laufende Ueberpruefung' {

    InModuleScope WinMaintenance {

        BeforeAll {
            function New-TestDefenderEventLogState {
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
                    Justification = 'Testdaten-Fabrik; veraendert keinen Systemzustand.')]
                param(
                    [bool]$Available = $true,
                    [bool]$Running = $false,
                    [string]$Kind = '',
                    [string]$ScanId = '',
                    $StartTime = $null
                )
                return [pscustomobject]@{
                    Available = $Available
                    Running = $Running
                    Kind = $Kind
                    ScanId = $ScanId
                    StartTime = $StartTime
                }
            }
        }

        It 'wartet auf eine laufende Schnellpruefung aus dem Ereignisprotokoll, statt sie doppelt zu starten' {
            Mock Update-MpSignature { }
            Mock Start-MpScan { throw 'darf nicht starten' }
            Mock Write-EventLog { }
            Mock Test-MaintenanceAbortRequested { $false }
            Mock Get-DefenderRunningScanFromEventLog {
                New-TestDefenderEventLogState -Running $true -Kind 'QuickScan' -ScanId '{EVENT-TEST}' -StartTime (Get-Date).AddMinutes(-2)
            }
            Mock Get-MpComputerStatus {
                [pscustomobject]@{
                    AntivirusSignatureVersion = '1.0'
                    AntivirusSignatureLastUpdated = Get-Date
                    QuickScanStartTime = (Get-Date).AddMinutes(-2)
                    QuickScanEndTime = (Get-Date)
                    QuickScanResult = 'Abgeschlossen'
                }
            }
            Mock Wait-DefenderScanCompletion {
                [pscustomobject]@{
                    Completed = $true
                    Reason = 'Completed'
                    Status = [pscustomobject]@{
                        QuickScanResult = 'Abgeschlossen'
                        QuickScanEndTime = (Get-Date)
                    }
                }
            }
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_defevent_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            try {
                { Invoke-DefenderMaintenance } | Should -Not -Throw
                Should -Invoke Start-MpScan -Times 0 -Exactly
                Should -Invoke Wait-DefenderScanCompletion -Times 1 -Exactly
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'laufende Ueberpruefung erkannt'
                $log | Should -Match 'QuickScan'
                $log | Should -Match 'Abschluss abgewartet'
                $log | Should -Match 'Schnellscan: Abgeschlossen'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt den Schnellscan bei laufender Vollpruefung aus dem Ereignisprotokoll' {
            Mock Update-MpSignature { }
            Mock Start-MpScan { throw 'darf nicht starten' }
            Mock Write-EventLog { }
            Mock Test-MaintenanceAbortRequested { $false }
            Mock Get-DefenderRunningScanFromEventLog {
                New-TestDefenderEventLogState -Running $true -Kind 'FullScan' -ScanId '{EVENT-FULL}' -StartTime (Get-Date).AddMinutes(-5)
            }
            Mock Get-MpComputerStatus {
                [pscustomobject]@{
                    AntivirusSignatureVersion = '1.0'
                    AntivirusSignatureLastUpdated = Get-Date
                }
            }
            Mock Wait-DefenderScanCompletion { throw 'darf nicht warten' }
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_defeventfull_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            try {
                { Invoke-DefenderMaintenance } | Should -Not -Throw
                Should -Invoke Start-MpScan -Times 0 -Exactly
                Should -Invoke Wait-DefenderScanCompletion -Times 0 -Exactly
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'vollstaendige Defender-Ueberpruefung laeuft bereits'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { [int]$EventId -eq 11505 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'erkennt eine Ueberpruefung, die zwischen Pruefung und Start beginnt' {
            Mock Update-MpSignature { }
            Mock Write-EventLog { }
            Mock Test-MaintenanceAbortRequested { $false }
            $script:defenderEventCalls = 0
            Mock Get-DefenderRunningScanFromEventLog {
                $script:defenderEventCalls++
                if ($script:defenderEventCalls -eq 1) {
                    return New-TestDefenderEventLogState
                }
                return New-TestDefenderEventLogState -Running $true -Kind 'QuickScan' -ScanId '{RACE}' -StartTime (Get-Date)
            }
            Mock Start-MpScan { throw 'Auf dem Geraet wird bereits eine Ueberpruefung ausgefuehrt.' }
            Mock Get-MpComputerStatus {
                [pscustomobject]@{
                    AntivirusSignatureVersion = '1.0'
                    AntivirusSignatureLastUpdated = Get-Date
                }
            }
            Mock Wait-DefenderScanCompletion {
                [pscustomobject]@{
                    Completed = $true
                    Reason = 'Completed'
                    Status = [pscustomobject]@{
                        QuickScanResult = 'Abgeschlossen'
                        QuickScanEndTime = (Get-Date)
                    }
                }
            }
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_defrace_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            try {
                { Invoke-DefenderMaintenance } | Should -Not -Throw
                Should -Invoke Start-MpScan -Times 1 -Exactly
                Should -Invoke Wait-DefenderScanCompletion -Times 1 -Exactly
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'startete nicht'
                $log | Should -Match 'laeuft bereits und wird abgewartet'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wartet bei nicht lesbarem Protokoll auf eine laufende Schnellpruefung laut Status' {
            Mock Update-MpSignature { }
            Mock Start-MpScan { throw 'darf nicht starten' }
            Mock Write-EventLog { }
            Mock Test-MaintenanceAbortRequested { $false }
            Mock Get-DefenderRunningScanFromEventLog { New-TestDefenderEventLogState -Available $false }
            Mock Get-MpComputerStatus {
                [pscustomobject]@{
                    AntivirusSignatureVersion = '1.0'
                    AntivirusSignatureLastUpdated = Get-Date
                    QuickScanStartTime = (Get-Date)
                    QuickScanEndTime = (Get-Date).AddHours(-12)
                    QuickScanResult = ''
                    FullScanStartTime = (Get-Date).AddDays(-2)
                    FullScanEndTime = (Get-Date).AddDays(-2).AddMinutes(5)
                }
            }
            Mock Wait-DefenderScanCompletion {
                [pscustomobject]@{
                    Completed = $true
                    Reason = 'Completed'
                    Status = [pscustomobject]@{
                        QuickScanResult = 'Abgeschlossen'
                        QuickScanEndTime = (Get-Date)
                    }
                }
            }
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_defrunning_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            try {
                { Invoke-DefenderMaintenance } | Should -Not -Throw
                Should -Invoke Start-MpScan -Times 0 -Exactly
                Should -Invoke Wait-DefenderScanCompletion -Times 1 -Exactly
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Abschluss abgewartet'
                $log | Should -Match 'Schnellscan: Abgeschlossen'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'erkennt beim Status-Rueckfall eine Ueberpruefung, die zwischen Status und Start beginnt' {
            Mock Update-MpSignature { }
            Mock Write-EventLog { }
            Mock Test-MaintenanceAbortRequested { $false }
            Mock Get-DefenderRunningScanFromEventLog { New-TestDefenderEventLogState -Available $false }
            $idle = [pscustomobject]@{
                AntivirusSignatureVersion = '1.0'
                AntivirusSignatureLastUpdated = Get-Date
                QuickScanStartTime = (Get-Date).AddHours(-2)
                QuickScanEndTime = (Get-Date).AddHours(-2).AddMinutes(3)
                FullScanStartTime = (Get-Date).AddDays(-1)
                FullScanEndTime = (Get-Date).AddDays(-1).AddMinutes(5)
            }
            $running = [pscustomobject]@{
                AntivirusSignatureVersion = '1.0'
                AntivirusSignatureLastUpdated = Get-Date
                QuickScanStartTime = (Get-Date)
                QuickScanEndTime = (Get-Date).AddHours(-2).AddMinutes(3)
                FullScanStartTime = (Get-Date).AddDays(-1)
                FullScanEndTime = (Get-Date).AddDays(-1).AddMinutes(5)
            }
            $script:defenderStatusCalls = 0
            Mock Get-MpComputerStatus {
                $script:defenderStatusCalls++
                if ($script:defenderStatusCalls -le 2) { return $idle }
                return $running
            }
            Mock Start-MpScan { throw 'Auf dem Geraet wird bereits eine Ueberpruefung ausgefuehrt.' }
            Mock Wait-DefenderScanCompletion {
                [pscustomobject]@{
                    Completed = $true
                    Reason = 'Completed'
                    Status = [pscustomobject]@{
                        QuickScanResult = 'Abgeschlossen'
                        QuickScanEndTime = (Get-Date)
                    }
                }
            }
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_defracewmi_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            try {
                { Invoke-DefenderMaintenance } | Should -Not -Throw
                Should -Invoke Start-MpScan -Times 1 -Exactly
                Should -Invoke Wait-DefenderScanCompletion -Times 1 -Exactly
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'startete nicht'
                $log | Should -Match 'laeuft bereits und wird abgewartet'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt den Schnellscan mit Warnung, wenn die Wartefrist ablaeuft' {
            Mock Update-MpSignature { }
            Mock Start-MpScan { throw 'darf nicht starten' }
            Mock Write-EventLog { }
            Mock Test-MaintenanceAbortRequested { $false }
            Mock Get-DefenderRunningScanFromEventLog {
                New-TestDefenderEventLogState -Running $true -Kind 'QuickScan' -ScanId '{TIMEOUT}' -StartTime (Get-Date)
            }
            Mock Get-MpComputerStatus {
                [pscustomobject]@{
                    AntivirusSignatureVersion = '1.0'
                    AntivirusSignatureLastUpdated = Get-Date
                }
            }
            Mock Wait-DefenderScanCompletion {
                [pscustomobject]@{
                    Completed = $false
                    Reason = 'Timeout'
                    Status = [pscustomobject]@{ QuickScanStartTime = (Get-Date) }
                }
            }
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_deftimeout_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            try {
                { Invoke-DefenderMaintenance -ExistingScanWaitMinutes 1 } | Should -Not -Throw
                Should -Invoke Start-MpScan -Times 0 -Exactly
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Wartefrist von 1 Minuten abgelaufen'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { [int]$EventId -eq 11505 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'gibt einen Startfehler weiter, wenn keine Ueberpruefung laeuft' {
            Mock Update-MpSignature { }
            Mock Write-EventLog { }
            Mock Test-MaintenanceAbortRequested { $false }
            Mock Get-DefenderRunningScanFromEventLog { New-TestDefenderEventLogState }
            Mock Get-MpComputerStatus {
                [pscustomobject]@{
                    AntivirusSignatureVersion = '1.0'
                    AntivirusSignatureLastUpdated = Get-Date
                    QuickScanStartTime = (Get-Date).AddHours(-2)
                    QuickScanEndTime = (Get-Date).AddHours(-2).AddMinutes(3)
                }
            }
            Mock Start-MpScan { throw 'Zugriff verweigert.' }
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_deferror_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            try {
                $caught = $null
                try {
                    Invoke-DefenderMaintenance
                }
                catch {
                    $caught = $_
                }
                $caught | Should -Not -BeNullOrEmpty
                $caught.Exception.Message | Should -Match 'Zugriff verweigert'
                Should -Invoke Start-MpScan -Times 1 -Exactly
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { [int]$EventId -eq 11506 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

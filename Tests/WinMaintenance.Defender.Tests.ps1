# Pester-Tests fuer den Defender-Schritt (laufende Ueberpruefungen).
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).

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

Describe 'Wait-DefenderScanCompletion' {

    InModuleScope WinMaintenance {

        It 'kehrt sofort zurueck, wenn keine Ueberpruefung laeuft' {
            Mock Test-MaintenanceAbortRequested { $false }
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

        It 'meldet Timeout, wenn die Ueberpruefung weiter laeuft' {
            Mock Test-MaintenanceAbortRequested { $false }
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

        It 'bricht bei Benutzerabbruch ab' {
            Mock Test-MaintenanceAbortRequested { $true }
            Mock Get-MpComputerStatus { throw 'darf nicht gefragt werden' }
            $result = Wait-DefenderScanCompletion -TimeoutSeconds 10 -PollSeconds 1
            $result.Completed | Should -Be $false
            $result.Reason | Should -Be 'Aborted'
            Should -Invoke Get-MpComputerStatus -Times 0 -Exactly
        }

        It 'meldet einen nicht lesbaren Status' {
            Mock Test-MaintenanceAbortRequested { $false }
            Mock Get-MpComputerStatus { throw 'Status kaputt' }
            $result = Wait-DefenderScanCompletion -TimeoutSeconds 10 -PollSeconds 1
            $result.Completed | Should -Be $false
            $result.Reason | Should -Be 'StatusError'
        }
    }
}

Describe 'Invoke-DefenderMaintenance: laufende Ueberpruefung' {

    InModuleScope WinMaintenance {

        It 'wartet auf eine laufende Schnellpruefung, statt sie doppelt zu starten' {
            Mock Update-MpSignature { }
            Mock Start-MpScan { throw 'darf nicht starten' }
            Mock Write-EventLog { }
            Mock Test-MaintenanceAbortRequested { $false }
            $running = [pscustomobject]@{
                AntivirusSignatureVersion = '1.0'
                AntivirusSignatureLastUpdated = Get-Date
                QuickScanStartTime = (Get-Date)
                QuickScanEndTime = (Get-Date).AddHours(-12)
                QuickScanResult = ''
                FullScanStartTime = (Get-Date).AddDays(-2)
                FullScanEndTime = (Get-Date).AddDays(-2).AddMinutes(5)
            }
            Mock Get-MpComputerStatus { $running }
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

        It 'erkennt eine Ueberpruefung, die zwischen Status und Start beginnt' {
            Mock Update-MpSignature { }
            Mock Write-EventLog { }
            Mock Test-MaintenanceAbortRequested { $false }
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

        It 'ueberspringt den Schnellscan mit Warnung, wenn die Wartefrist ablaeuft' {
            Mock Update-MpSignature { }
            Mock Start-MpScan { throw 'darf nicht starten' }
            Mock Write-EventLog { }
            Mock Test-MaintenanceAbortRequested { $false }
            $running = [pscustomobject]@{
                AntivirusSignatureVersion = '1.0'
                AntivirusSignatureLastUpdated = Get-Date
                QuickScanStartTime = (Get-Date)
                QuickScanEndTime = (Get-Date).AddHours(-12)
                FullScanStartTime = (Get-Date).AddDays(-2)
                FullScanEndTime = (Get-Date).AddDays(-2).AddMinutes(5)
            }
            Mock Get-MpComputerStatus { $running }
            Mock Wait-DefenderScanCompletion {
                [pscustomobject]@{ Completed = $false; Reason = 'Timeout'; Status = $running }
            }
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_deftimeout_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            try {
                { Invoke-DefenderMaintenance -ExistingScanWaitMinutes 1 } | Should -Not -Throw
                Should -Invoke Start-MpScan -Times 0 -Exactly
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Wartefrist von 1 Minuten abgelaufen'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { [int]$EventId -eq 11905 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt den Schnellscan bei laufender Vollpruefung' {
            Mock Update-MpSignature { }
            Mock Start-MpScan { throw 'darf nicht starten' }
            Mock Write-EventLog { }
            Mock Test-MaintenanceAbortRequested { $false }
            $fullRunning = [pscustomobject]@{
                AntivirusSignatureVersion = '1.0'
                AntivirusSignatureLastUpdated = Get-Date
                QuickScanStartTime = (Get-Date).AddHours(-5)
                QuickScanEndTime = (Get-Date).AddHours(-5).AddMinutes(3)
                FullScanStartTime = (Get-Date)
                FullScanEndTime = (Get-Date).AddDays(-1)
            }
            Mock Get-MpComputerStatus { $fullRunning }
            Mock Wait-DefenderScanCompletion { throw 'darf nicht warten' }
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_deffull_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            try {
                { Invoke-DefenderMaintenance } | Should -Not -Throw
                Should -Invoke Start-MpScan -Times 0 -Exactly
                Should -Invoke Wait-DefenderScanCompletion -Times 0 -Exactly
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'vollstaendige Defender-Ueberpruefung laeuft bereits'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

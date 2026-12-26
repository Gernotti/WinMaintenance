# Pester-Tests fuer Install-PendingWindowsUpdate (Pruefung auf PSWindowsUpdate).
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Ausfuehren:  Invoke-Pester -Path .\Tests
#
# Fehlt PSWindowsUpdate, muss der Schritt mit EventID 12105 (Warning)
# uebersprungen werden, ohne den Lauf abzubrechen. Ist das Modul vorhanden,
# werden die verfuegbaren Updates installiert und in die Tageslogdatei
# protokolliert.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {
    if (-not ('WinMaintenanceTestComUpdate' -as [type])) {
        Add-Type -TypeDefinition @'
public class WinMaintenanceTestComUpdate {
    public string ComputerName { get; set; }
    public string Status { get; set; }
    public string KB { get; set; }
    public string Title { get; set; }
    public override string ToString() { return "System.__ComObject"; }
}
'@
    }
}

Describe 'Install-PendingWindowsUpdate (PSWindowsUpdate-Verfuegbarkeit)' {

    InModuleScope WinMaintenance {

        It 'ueberspringt den Schritt mit Warning 12105, wenn PSWindowsUpdate fehlt' {
            Mock Write-EventLog { }
            Mock Get-Command { $null } -ParameterFilter {
                $Name -eq 'Get-WindowsUpdate' -or $Name -eq 'Install-WindowsUpdate'
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $markerFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.marker')
            $originalLog = $script:MaintenanceLogFile
            $previousMarker = $env:WINMAINTENANCE_STEP_DONE_MARKER
            $script:MaintenanceLogFile = $logFile
            $env:WINMAINTENANCE_STEP_DONE_MARKER = $markerFile

            try {
                { Install-PendingWindowsUpdate -WarningAction SilentlyContinue } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Grund: PSWindowsUpdate fehlt'
                $log | Should -Match '=== Windows-Updates uebersprungen \|'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 12105 -and
                    $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning -and
                    $Message -like '*PSWindowsUpdate fehlt*'
                }
                # Ohne Modul darf der Schritt gar nicht erst starten (kein EventID 12100).
                Should -Invoke Write-EventLog -Times 0 -Exactly -ParameterFilter {
                    $EventId -eq 12100
                }

                $marker = Get-Content -LiteralPath $markerFile -Raw
                $marker | Should -Match "Windows Update`tpartial`tWindows-Updates uebersprungen: PSWindowsUpdate fehlt"
                (Get-MaintenanceStepPartialSkip -Path $markerFile -Name 'Windows Update') | Should -Be 'Windows-Updates uebersprungen: PSWindowsUpdate fehlt'
                (Test-MaintenanceStepCompletionMarker -Path $markerFile -Name 'Windows Update') | Should -Be $false
            }
            finally {
                $script:MaintenanceLogFile = $originalLog
                if ($null -eq $previousMarker) {
                    Remove-Item Env:\WINMAINTENANCE_STEP_DONE_MARKER -ErrorAction SilentlyContinue
                }
                else {
                    $env:WINMAINTENANCE_STEP_DONE_MARKER = $previousMarker
                }
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $markerFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'installiert Updates und protokolliert sie, wenn PSWindowsUpdate vorhanden ist' {
            function Get-WindowsUpdate { return [pscustomobject]@{ Title = 'Testupdate' } }
            function Install-WindowsUpdate { return 'Mock: Install-WindowsUpdate' }
            Mock Write-EventLog { }
            Mock Install-WindowsUpdate { return 'Mock: Install-WindowsUpdate' }
            # Der Mock aus dem Skip-Test wird hier bewusst ueberschrieben.
            Mock Get-Command { [pscustomobject]@{ Name = $Name; CommandType = 'Function' } } -ParameterFilter {
                $Name -eq 'Get-WindowsUpdate' -or $Name -eq 'Install-WindowsUpdate'
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Install-PendingWindowsUpdate -WarningAction SilentlyContinue

                Should -Invoke Install-WindowsUpdate -Times 1 -Exactly
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'Mock: Install-WindowsUpdate'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 12100
                }
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 12101
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'formatiert ein PSWindowsUpdate-Objekt ueber seine Eigenschaften' {
            $update = [WinMaintenanceTestComUpdate]::new()
            $update.ComputerName = 'PC'
            $update.Status = 'Installed'
            $update.KB = 'KB123456'
            $update.Title = 'Testupdate'

            (Format-MaintenanceUpdateOutput -InputObject $update) |
                Should -Be 'ComputerName=PC; Status=Installed; KB=KB123456; Title=Testupdate'
        }

        It 'protokolliert PSWindowsUpdate-Objekte lesbar statt als System.__ComObject' {
            $update = [WinMaintenanceTestComUpdate]::new()
            $update.ComputerName = 'PC'
            $update.Status = 'Installed'
            $update.KB = 'KB123456'
            $update.Title = 'Testupdate'

            function Get-WindowsUpdate { return $update }
            function Install-WindowsUpdate { return $update }
            Mock Write-EventLog { }
            Mock Install-WindowsUpdate { return $update }
            Mock Get-Command { [pscustomobject]@{ Name = $Name; CommandType = 'Function' } } -ParameterFilter {
                $Name -eq 'Get-WindowsUpdate' -or $Name -eq 'Install-WindowsUpdate'
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Install-PendingWindowsUpdate -WarningAction SilentlyContinue

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Status=Installed'
                $log | Should -Match 'KB=KB123456'
                $log | Should -Match 'Title=Testupdate'
                $log | Should -Not -Match 'System\.__ComObject'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wertet eine NullReferenceException nach erfolgreicher Installation als erledigt' {
            $script:updateChecks = 0
            function Get-WindowsUpdate {
                $script:updateChecks++
                if ($script:updateChecks -eq 1) {
                    [pscustomobject]@{ Title = 'Testupdate' }
                }
            }
            function Install-WindowsUpdate {
                Write-Output 'Installed KB123'
                throw [System.NullReferenceException]::new('Object reference not set to an instance of an object.')
            }
            Mock Write-EventLog { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Install-PendingWindowsUpdate -WarningAction SilentlyContinue } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Installed KB123'
                $log | Should -Match 'PSWindowsUpdate meldete nach der Installation einen Fehler'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 12105 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 12101
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'bleibt gescheitert, wenn nach dem Fehler noch Updates offen sind' {
            function Get-WindowsUpdate { [pscustomobject]@{ Title = 'Testupdate' } }
            function Install-WindowsUpdate {
                throw [System.NullReferenceException]::new('Object reference not set to an instance of an object.')
            }
            Mock Write-EventLog { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                $thrown = $null
                try { Install-PendingWindowsUpdate -WarningAction SilentlyContinue } catch { $thrown = $_.Exception.Message }

                $thrown | Should -Match 'Object reference'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 12106 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error
                }
                Should -Invoke Write-EventLog -Times 0 -Exactly -ParameterFilter {
                    $EventId -eq 12101
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

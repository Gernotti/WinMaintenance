# Pester-Tests fuer Clear-WindowsUpdateCache.
# Geschrieben fuer Pester 3.4. Bei Umstieg auf Pester 5 muss die
# Assertion-Syntax auf "Should -Be" angepasst werden.
#
# Ausfuehren:  Invoke-Pester -Path .\Tests

$repoRoot = Split-Path -Parent $PSScriptRoot
$moduleRoot = Join-Path $repoRoot 'WinMaintenance'
$manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

Import-Module $manifest -Force

Describe 'Clear-WindowsUpdateCache' {

    InModuleScope WinMaintenance {

        BeforeEach {
            $script:testLogFile = Join-Path ([IO.Path]::GetTempPath()) ('wmcache_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:originalLog = $script:MaintenanceLogFile
            $script:MaintenanceLogFile = $script:testLogFile
        }

        AfterEach {
            $script:MaintenanceLogFile = $script:originalLog
            Remove-Item -LiteralPath $script:testLogFile -Force -ErrorAction SilentlyContinue
        }

        It 'stoppt laufende Dienste, leert den Cache und startet die Dienste wieder' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { return [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { } -ParameterFilter { $Name -eq 'Windows-Update-Cache leeren' }
            Mock Write-MaintenanceLogOutput { } -Verifiable
            Mock Write-MaintenanceEvent { }
            Mock Get-Service {
                [pscustomobject]@{ Name = $Name; Status = 'Running' }
            } -ParameterFilter { $Name -in @('wuauserv', 'bits', 'dosvc') }
            Mock Stop-Service { } -Verifiable
            Mock Start-Service { } -Verifiable
            Mock Test-Path { $true }
            Mock Remove-TempDirectoryContent {
                [pscustomobject]@{ DeletedFiles = 5; DeletedDirectories = 1; SkippedItems = 0; FreedBytes = 10485760 }
            }

            Clear-WindowsUpdateCache

            Assert-MockCalled Stop-Service -Times 3 -Exactly -Scope It -ParameterFilter { $Name -in @('wuauserv', 'bits', 'dosvc') }
            Assert-MockCalled Start-Service -Times 3 -Exactly -Scope It -ParameterFilter { $Name -in @('wuauserv', 'bits', 'dosvc') }
            Assert-MockCalled Remove-TempDirectoryContent -Times 1 -Exactly -Scope It
            Assert-MockCalled Complete-MaintenanceStep -Times 1 -Exactly -Scope It
        }

        It 'startet nur Dienste wieder, die zuvor liefen' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { return [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Get-Service {
                $status = if ($Name -eq 'wuauserv') { 'Running' } else { 'Stopped' }
                [pscustomobject]@{ Name = $Name; Status = $status }
            } -ParameterFilter { $Name -in @('wuauserv', 'bits', 'dosvc') }
            Mock Stop-Service { }
            Mock Start-Service { }
            Mock Test-Path { $true }
            Mock Remove-TempDirectoryContent {
                [pscustomobject]@{ DeletedFiles = 0; DeletedDirectories = 0; SkippedItems = 0; FreedBytes = 0 }
            }

            Clear-WindowsUpdateCache

            Assert-MockCalled Start-Service -Times 1 -Exactly -Scope It -ParameterFilter { $Name -eq 'wuauserv' }
            Assert-MockCalled Start-Service -Times 0 -Exactly -Scope It -ParameterFilter { $Name -eq 'bits' }
            Assert-MockCalled Start-Service -Times 0 -Exactly -Scope It -ParameterFilter { $Name -eq 'dosvc' }
        }

        It 'ueberspringt nicht vorhandene Dienste und fuehrt die Leerung trotzdem aus' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { return [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Get-Service { $null } -ParameterFilter { $Name -in @('bits', 'dosvc') }
            Mock Get-Service {
                [pscustomobject]@{ Name = $Name; Status = 'Running' }
            } -ParameterFilter { $Name -eq 'wuauserv' }
            Mock Stop-Service { }
            Mock Start-Service { }
            Mock Test-Path { $true }
            Mock Remove-TempDirectoryContent {
                [pscustomobject]@{ DeletedFiles = 2; DeletedDirectories = 0; SkippedItems = 0; FreedBytes = 2048 }
            }

            Clear-WindowsUpdateCache

            Assert-MockCalled Stop-Service -Times 1 -Exactly -Scope It
            Assert-MockCalled Start-Service -Times 1 -Exactly -Scope It
            Assert-MockCalled Remove-TempDirectoryContent -Times 1 -Exactly -Scope It
            Assert-MockCalled Complete-MaintenanceStep -Times 1 -Exactly -Scope It
        }

        It 'fuehrt bei WhatIf keine Dienst- oder Cache-Aenderungen durch' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { return [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Get-Service { }
            Mock Stop-Service { }
            Mock Start-Service { }
            Mock Test-Path { }
            Mock Remove-TempDirectoryContent { }

            Clear-WindowsUpdateCache -WhatIf

            Assert-MockCalled Stop-Service -Times 0 -Exactly -Scope It
            Assert-MockCalled Start-Service -Times 0 -Exactly -Scope It
            Assert-MockCalled Remove-TempDirectoryContent -Times 0 -Exactly -Scope It
            Assert-MockCalled Complete-MaintenanceStep -Times 1 -Exactly -Scope It -ParameterFilter {
                $Name -eq 'Windows-Update-Cache leeren' -and $Status -eq 'abgebrochen'
            }
        }

        It 'dokumentiert Fehler und wirft bei unerwartetem Fehler' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { return [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceStepOutcome { }
            Mock Write-MaintenanceEvent { } -ParameterFilter { $EventID -eq 11706 }
            Mock Get-Service { throw (New-Object System.Exception 'Dienstzugriff verweigert') } -ParameterFilter { $Name -in @('wuauserv', 'bits', 'dosvc') }

            $caught = $null
            try {
                Clear-WindowsUpdateCache -ErrorAction Stop
            }
            catch {
                $caught = $_
            }

            $caught | Should Not BeNullOrEmpty
            $caught.Exception.Message | Should Match 'Dienstzugriff verweigert'
            Assert-MockCalled Write-MaintenanceStepOutcome -Times 1 -Exactly -Scope It -ParameterFilter {
                $Name -eq 'Windows-Update-Cache leeren' -and $Status -eq 'gescheitert'
            }
            Assert-MockCalled Write-MaintenanceEvent -Times 1 -Exactly -Scope It -ParameterFilter { $EventID -eq 11706 }
        }
    }
}

# Pester-Tests fuer Install-PendingWindowsUpdate (Pruefung auf PSWindowsUpdate).
# Geschrieben fuer Pester 3.4. Bei Umstieg auf Pester 5 muss die
# Assertion-Syntax auf "Should -Be" angepasst werden.
#
# Ausfuehren:  Invoke-Pester -Path .\Tests
#
# Fehlt PSWindowsUpdate, muss der Schritt mit EventID 9920 (Warning)
# uebersprungen werden, ohne den Lauf abzubrechen. Ist das Modul vorhanden,
# werden die verfuegbaren Updates installiert und nach 'windows_update.log'
# protokolliert.

$repoRoot = Split-Path -Parent $PSScriptRoot
$moduleRoot = Join-Path $repoRoot 'WinMaintenance'
$manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

Import-Module $manifest -Force

Describe 'Install-PendingWindowsUpdate (PSWindowsUpdate-Verfuegbarkeit)' {

    InModuleScope WinMaintenance {

        It 'ueberspringt den Schritt mit Warning 9920, wenn PSWindowsUpdate fehlt' {
            Mock Write-EventLog { }
            Mock Get-Command { $null } -ParameterFilter {
                $Name -eq 'Get-WindowsUpdate' -or $Name -eq 'Install-WindowsUpdate'
            }

            { Install-PendingWindowsUpdate -WarningAction SilentlyContinue } | Should Not Throw

            Assert-MockCalled Write-EventLog -Times 1 -Exactly -ParameterFilter {
                $EventId -eq 9920 -and
                $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning -and
                $Message -like '*PSWindowsUpdate fehlt*'
            }
            # Ohne Modul darf der Schritt gar nicht erst starten (kein EventID 2000).
            Assert-MockCalled Write-EventLog -Times 0 -Exactly -ParameterFilter {
                $EventId -eq 2000
            }
        }

        It 'installiert Updates und protokolliert sie, wenn PSWindowsUpdate vorhanden ist' {
            function Get-WindowsUpdate { return [pscustomobject]@{ Title = 'Testupdate' } }
            function Install-WindowsUpdate { return 'Mock: Install-WindowsUpdate' }
            Mock Write-EventLog { }
            Mock Install-WindowsUpdate { return 'Mock: Install-WindowsUpdate' }
            # Pester 3.4 behaelt Mocks innerhalb eines Describe-Blocks bei; der
            # Mock aus dem Skip-Test wird hier bewusst ueberschrieben.
            Mock Get-Command { [pscustomobject]@{ Name = $Name; CommandType = 'Function' } } -ParameterFilter {
                $Name -eq 'Get-WindowsUpdate' -or $Name -eq 'Install-WindowsUpdate'
            }

            $logPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $logPath | Out-Null
            $script:MaintenanceLogPath = $logPath

            try {
                Install-PendingWindowsUpdate -WarningAction SilentlyContinue

                Assert-MockCalled Install-WindowsUpdate -Times 1 -Exactly
                (Test-Path (Join-Path $logPath 'windows_update.log')) | Should Be $true
                Assert-MockCalled Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 2000
                }
                Assert-MockCalled Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 2001
                }
            }
            finally {
                Remove-Item -LiteralPath $logPath -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}
